import Foundation
import AppKit
import Combine

/// Glue between the UI and the networking/capture/injection services.
final class HostSession: ObservableObject {
    @Published var isRunning = false
    @Published var viewerConnected = false
    @Published var errorMessage: String?
    @Published var pin: String = ""
    @Published var permissions = PermissionsChecker.currentStatus()
    /// True once Screen Recording has been requested this launch and the
    /// running process still can't capture: a grant only takes effect after
    /// a relaunch, so the UI keeps a restart note visible from then on.
    @Published var screenRecordingNeedsRelaunch = false
    /// Raised once, when the user has evidently just granted Screen
    /// Recording in System Settings — the UI turns it into a restart prompt.
    @Published var showRelaunchPrompt = false
    @Published var tunnelState: CloudflaredTunnelManager.TunnelState = .idle
    @Published var shortCodeState: ShortCodeState = .off
    @Published var pingMs: Double?
    @Published var outgoingFps: Double = 0
    @Published var outgoingKbps: Double = 0
    /// Non-nil while a client with a correct password is waiting on our
    /// approve/decline decision — its remote address, for display. The UI
    /// shows a confirmation prompt whenever this is set.
    @Published var connectionRequestAddress: String?

    /// Every Cloudflare quick tunnel lives under this domain — the code shown
    /// to the user strips it off (see `connectionCode(pin:tunnelURL:)`), and
    /// the viewer's connect panel re-adds it when parsing what was pasted.
    static let tunnelDomainSuffix = ".trycloudflare.com"

    private let server = WebSocketServer()
    private let capture = ScreenCapture()
    private let mouseInjector = MouseInjector()
    private let keyInjector = KeyInjector()
    private let tunnelManager = CloudflaredTunnelManager()
    private var cancellables = Set<AnyCancellable>()

    /// Whether we've already fired `CGRequestScreenCaptureAccess()` once
    /// this process launch — see `start(password:)`.
    private var hasRequestedScreenRecordingThisLaunch = false
    private var relaunchPromptShown = false
    private var grantWatchTimer: Timer?

    private var claimToken = Rendezvous.makeToken()
    private var claimTask: Task<Void, Never>?
    private var renewTimer: Timer?

    private var statsTimer: Timer?
    private var pingTimer: Timer?
    private var frameCountThisSecond = 0
    private var byteCountThisSecond = 0

    init() {
        tunnelManager.$state
            .receive(on: DispatchQueue.main)
            .sink { [weak self] state in
                self?.tunnelState = state
                self?.claimShortCode(for: state)
            }
            .store(in: &cancellables)

        server.onViewerConnected = { [weak self] in
            DispatchQueue.main.async {
                self?.viewerConnected = true
                self?.startLiveStatsTracking()
            }
            self?.capture.start()
        }
        server.onViewerDisconnected = { [weak self] in
            DispatchQueue.main.async {
                self?.viewerConnected = false
                self?.stopLiveStatsTracking()
            }
            self?.capture.stop()
        }
        server.onError = { [weak self] message in
            DispatchQueue.main.async { self?.errorMessage = message }
        }
        server.onConnectionRequest = { [weak self] ip in
            DispatchQueue.main.async { self?.connectionRequestAddress = ip ?? "—" }
        }
        server.onConnectionRequestCancelled = { [weak self] in
            DispatchQueue.main.async { self?.connectionRequestAddress = nil }
        }
        server.onMouseMessage = { [weak self] message in
            guard let self else { return }
            self.mouseInjector.handle(message, screenSize: Self.mainDisplaySize())
        }
        server.onKeyMessage = { [weak self] message in
            self?.keyInjector.handle(message)
        }
        server.onPongMessage = { [weak self] ts in
            DispatchQueue.main.async {
                self?.pingMs = max(0, (Date().timeIntervalSince1970 - ts) * 1000)
            }
        }
        // CGDisplayBounds(CGMainDisplayID()), not NSScreen.main: this callback
        // (and screenSizeProvider below) fire on WebSocketServer's background
        // queue, and NSScreen.main is an AppKit call that's only safe on the
        // main thread — off-thread it can intermittently return nil, which
        // silently fell back to CGSize.zero and collapsed every coordinate to
        // (0,0). CGDisplayBounds is a plain CoreGraphics C call (thread-safe)
        // and also matches ScreenCapture's own CGMainDisplayID() selection,
        // in the same top-left-origin space CGEvent expects.
        server.screenSizeProvider = {
            let size = Self.mainDisplaySize()
            return (width: Int(size.width), height: Int(size.height))
        }

        capture.onFrame = { [weak self] jpegData in
            self?.server.sendFrame(jpegData)
            self?.recordOutgoingFrame(bytes: jpegData.count)
        }
        capture.onError = { [weak self] message in
            DispatchQueue.main.async { self?.errorMessage = message }
        }
    }

    func refreshPermissions() {
        permissions = PermissionsChecker.currentStatus()
        if permissions.screenRecording {
            screenRecordingNeedsRelaunch = false
            stopWatchingForGrant()
            return
        }
        guard hasRequestedScreenRecordingThisLaunch else { return }
        screenRecordingNeedsRelaunch = true
        if !relaunchPromptShown, PermissionsChecker.screenRecordingGrantedSinceLaunch() {
            relaunchPromptShown = true
            stopWatchingForGrant()
            showRelaunchPrompt = true
            NSApp.requestUserAttention(.informationalRequest)
        }
    }

    /// Screen Recording grants only take effect in a freshly launched
    /// process, so this starts the same `.app` again once this one has quit.
    func relaunchApp() {
        AppRelauncher.relaunch()
    }

    /// The user usually grants access in System Settings while LiteDesk is
    /// in the background, so poll until the grant shows up and prompt then.
    private func startWatchingForGrant() {
        guard grantWatchTimer == nil else { return }
        grantWatchTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            self?.refreshPermissions()
        }
    }

    private func stopWatchingForGrant() {
        grantWatchTimer?.invalidate()
        grantWatchTimer = nil
    }

    /// 0 lets the system pick a free loopback port; only the local
    /// cloudflared connects to it, so a fixed port buys nothing.
    private static let port: UInt16 = 0

    /// Starts hosting with a fresh PIN if not already running — called when
    /// the home screen appears, so an address is always ready to share
    /// without requiring an explicit "start hosting" step.
    func startIfNeeded() {
        guard !isRunning else { return }
        start(password: Self.generatePin())
    }

    /// Stops and restarts with a new PIN — the "Yangi manzil" action.
    func regenerate() {
        stop()
        start(password: Self.generatePin())
    }

    func start(password: String) {
        let port = Self.port
        errorMessage = nil
        pin = password

        // Proactively request whatever's missing (rather than only showing a
        // banner) — hosting starts automatically, so this is effectively the
        // app's first-launch permission prompt.
        refreshPermissions()
        if !permissions.screenRecording {
            // CGPreflightScreenCaptureAccess() never flips to true inside a
            // process that's already running, even right after the user
            // grants it in System Settings — only a relaunch picks it up.
            // So re-requesting here on every subsequent start() (e.g. every
            // "Yangi manzil" click) would just reopen the same dialog
            // forever. Ask once per launch, then point at a relaunch.
            if !hasRequestedScreenRecordingThisLaunch {
                hasRequestedScreenRecordingThisLaunch = true
                PermissionsChecker.requestScreenRecordingAccess()
            }
            screenRecordingNeedsRelaunch = true
            startWatchingForGrant()
        }
        if !permissions.accessibility {
            PermissionsChecker.requestAccessibilityAccess()
        }

        do {
            try server.start(port: port, password: password) { [weak self] boundPort in
                DispatchQueue.main.async {
                    guard let self, self.isRunning, self.pin == password else { return }
                    self.tunnelManager.start(port: boundPort)
                }
            }
            isRunning = true
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func stop() {
        releaseShortCode()
        capture.stop()
        server.stop()
        tunnelManager.stop()
        stopLiveStatsTracking()
        isRunning = false
        viewerConnected = false
        connectionRequestAddress = nil
    }

    /// The host allowed the pending connection request through.
    func approveConnectionRequest() {
        connectionRequestAddress = nil
        server.approveConnection()
    }

    /// The host turned down the pending connection request.
    func declineConnectionRequest() {
        connectionRequestAddress = nil
        server.declineConnection()
    }

    /// The code shared with the other side (see `ConnectionCode`): the
    /// nine digits once the rendezvous Worker holds them, otherwise
    /// "<digits>-<tunnel subdomain>". `nil` until the tunnel is up and the
    /// claim has been answered.
    var connectionCode: String? {
        guard case let .running(url) = tunnelState else { return nil }
        switch shortCodeState {
        case .claimed: return ConnectionCode.formatShort(pin)
        case .claiming: return nil
        case .off, .unavailable: return Self.connectionCode(pin: pin, tunnelURL: url)
        }
    }

    static func connectionCode(pin: String, tunnelURL: String) -> String {
        var host = tunnelHost(from: tunnelURL)
        if host.hasSuffix(tunnelDomainSuffix) {
            host.removeLast(tunnelDomainSuffix.count)
        }
        return "\(pin)-\(host)"
    }

    static func tunnelHost(from tunnelURL: String) -> String {
        var host = tunnelURL
        for prefix in ["https://", "http://"] where host.hasPrefix(prefix) {
            host.removeFirst(prefix.count)
        }
        return host.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    }

    private static func generatePin() -> String {
        ConnectionCode.generateDigits()
    }

    // MARK: - Short code (rendezvous Worker)

    enum ShortCodeState: Equatable {
        case off, claiming, claimed, unavailable
    }

    private func claimShortCode(for state: CloudflaredTunnelManager.TunnelState) {
        guard case let .running(url) = state else {
            cancelShortCodeWork()
            shortCodeState = .off
            return
        }
        guard Rendezvous.isEnabled else {
            shortCodeState = .off
            return
        }
        cancelShortCodeWork()
        shortCodeState = .claiming
        claimToken = Rendezvous.makeToken()
        let code = pin
        let token = claimToken
        let host = Self.tunnelHost(from: url)
        claimTask = Task { @MainActor [weak self] in
            let result = await Rendezvous.claim(code: code, tunnelHost: host, token: token)
            self?.finishClaim(result, code: code, token: token)
        }
    }

    private func finishClaim(_ result: Rendezvous.ClaimResult, code: String, token: String) {
        guard isRunning, pin == code, claimToken == token else { return }
        switch result {
        case .claimed:
            shortCodeState = .claimed
            scheduleRenewal(code: code, token: token)
        case .taken:
            regenerate()
        case .unavailable:
            shortCodeState = .unavailable
        }
    }

    private func scheduleRenewal(code: String, token: String) {
        renewTimer?.invalidate()
        renewTimer = Timer.scheduledTimer(withTimeInterval: Rendezvous.renewInterval, repeats: true) { [weak self] _ in
            guard let self, case let .running(url) = self.tunnelState else { return }
            let host = Self.tunnelHost(from: url)
            Task { @MainActor [weak self] in
                let result = await Rendezvous.claim(code: code, tunnelHost: host, token: token)
                guard let self, self.isRunning, self.pin == code, self.claimToken == token else { return }
                if result == .taken { self.regenerate() }
            }
        }
    }

    private func cancelShortCodeWork() {
        claimTask?.cancel()
        claimTask = nil
        renewTimer?.invalidate()
        renewTimer = nil
    }

    private func releaseShortCode() {
        let wasClaimed = shortCodeState == .claimed
        cancelShortCodeWork()
        shortCodeState = .off
        guard wasClaimed else { return }
        let code = pin
        let token = claimToken
        claimToken = Rendezvous.makeToken()
        Task { await Rendezvous.release(code: code, token: token) }
    }

    // MARK: - Live stats (ping / FPS / throughput while a viewer is connected)

    private func startLiveStatsTracking() {
        pingMs = nil
        frameCountThisSecond = 0
        byteCountThisSecond = 0
        statsTimer?.invalidate()
        statsTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            guard let self else { return }
            self.outgoingFps = Double(self.frameCountThisSecond)
            self.outgoingKbps = Double(self.byteCountThisSecond) * 8 / 1000
            self.frameCountThisSecond = 0
            self.byteCountThisSecond = 0
        }
        pingTimer?.invalidate()
        pingTimer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in
            self?.server.sendPing()
        }
    }

    private func stopLiveStatsTracking() {
        statsTimer?.invalidate()
        statsTimer = nil
        pingTimer?.invalidate()
        pingTimer = nil
        pingMs = nil
        outgoingFps = 0
        outgoingKbps = 0
    }

    /// Counts real captured/sent frames — `ScreenCapture` genuinely produces
    /// frames at up to ~30fps, so this reports the actual outgoing rate, not
    /// a fixed/fake number.
    private func recordOutgoingFrame(bytes: Int) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.frameCountThisSecond += 1
            self.byteCountThisSecond += bytes
        }
    }

    private static func mainDisplaySize() -> CGSize {
        CGDisplayBounds(CGMainDisplayID()).size
    }
}

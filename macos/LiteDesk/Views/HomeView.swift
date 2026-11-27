import SwiftUI
import AppKit

/// The app's single persistent screen — hosting is always live in the
/// background (no explicit "start" step) and the connect panel sits right
/// next to it. Only a successful outgoing connection replaces this with the
/// full-screen session view.
struct HomeView: View {
    @EnvironmentObject var loc: LocalizationManager
    @StateObject private var hostSession = HostSession()
    @StateObject private var viewerSession = ViewerSession()
    @State private var panelHeight: CGFloat?

    var body: some View {
        Group {
            if viewerSession.isConnected {
                ViewerRemoteView(session: viewerSession) {
                    viewerSession.disconnect()
                }
            } else {
                mainLayout
            }
        }
        // At the top level (not inside MyAddressPanel) so an incoming request
        // is still visible even while this Mac is itself the outgoing viewer
        // on someone else's screen.
        .overlay {
            if let address = hostSession.connectionRequestAddress {
                ConnectionRequestOverlay(address: address, session: hostSession)
            }
        }
        .onAppear {
            hostSession.startIfNeeded()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            hostSession.refreshPermissions()
        }
    }

    private var mainLayout: some View {
        GeometryReader { geo in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Spacer(minLength: 0)
                    header
                    HStack(alignment: .top, spacing: 26) {
                        MyAddressPanel(session: hostSession, minHeight: panelHeight)
                            .equalHeight()
                        ConnectPanel(session: viewerSession, minHeight: panelHeight)
                            .equalHeight()
                    }
                    .onPreferenceChange(PanelHeightKey.self) { panelHeight = $0 }
                    .padding(.top, 30)
                    Spacer(minLength: 36)
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: 1040)
                .frame(maxWidth: .infinity)
                .padding(.leading, Notebook.marginX + 28)
                .padding(.trailing, 32)
                .padding(.top, 14)
                .frame(minHeight: geo.size.height)
            }
        }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 10) {
            MascotView(mood: hostMood, size: 58)
            Text("LiteDesk")
                .font(.marker(26, .extraBold))
                .swoosh()
            Spacer()
            LanguageSwitch()
        }
    }

    /// The mascot in the header reports what the hosting side is doing.
    private var hostMood: MascotMood {
        if hostSession.connectionRequestAddress != nil { return .wow }
        if hostSession.viewerConnected { return .happy }
        switch hostSession.tunnelState {
        case .running: return .idle
        case .failed: return .wow
        case .idle, .starting: return .wait
        }
    }
}

/// Keeps the two work panels the same height even though their content grows
/// independently (e.g. ping/FPS appearing under the address once a viewer
/// connects).
private struct PanelHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

private extension View {
    func equalHeight() -> some View {
        background(GeometryReader { geo in
            Color.clear.preference(key: PanelHeightKey.self, value: geo.size.height)
        })
    }
}

/// Two-letter language codes in one small drawn box; the active one sits on a
/// yellow highlighter swipe (same control as the landing page).
private struct LanguageSwitch: View {
    @EnvironmentObject var loc: LocalizationManager

    var body: some View {
        HStack(spacing: 2) {
            ForEach(AppLanguage.allCases) { lang in
                let selected = lang == loc.language
                Button {
                    loc.language = lang
                } label: {
                    Text(lang.code)
                        .font(.marker(13.5, .bold))
                        .foregroundColor(selected ? Notebook.ink : Notebook.inkMute)
                        .highlighter(Notebook.yellow, isOn: selected)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 4)
                        .contentShape(Rectangle())
                }
                .buttonStyle(LanguageCodeButtonStyle())
                .accessibilityLabel(lang.displayName)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 3)
        .sketchBox(echo: nil, lineWidth: 2)
    }
}

private struct LanguageCodeButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        LanguageCodeButtonBody(configuration: configuration)
    }
}

private struct LanguageCodeButtonBody: View {
    let configuration: ButtonStyleConfiguration
    @Environment(\.isFocused) private var isFocused

    var body: some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.7 : 1)
            .dashedFocus(isFocused)
    }
}

/// The address others use to reach this computer, plus the connected-state
/// readout (ping/FPS) once someone is viewing this screen.
private struct MyAddressPanel: View {
    @ObservedObject var session: HostSession
    @EnvironmentObject var loc: LocalizationManager
    var minHeight: CGFloat?
    @State private var justCopied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            PanelTitle(title: loc.t(.myAddressTitle), subtitle: loc.t(.myAddressSubtitle))

            VStack(alignment: .leading, spacing: 10) {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .center) {
                        FieldLabel(text: loc.t(.connectionAddressLabel))
                            .fixedSize()
                        Spacer(minLength: 8)
                        newAddressButton
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        FieldLabel(text: loc.t(.connectionAddressLabel))
                        newAddressButton
                    }
                }
                addressBody
            }

            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) {
                    copyButton
                    shareButton
                }
                VStack(alignment: .leading, spacing: 12) {
                    copyButton
                    shareButton
                }
            }

            if session.viewerConnected {
                connectedStatus
            }

            if session.screenRecordingNeedsRelaunch {
                relaunchNote
            }

            if let error = session.errorMessage {
                ErrorText(text: error)
            }
        }
        .padding(26)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(minHeight: minHeight, alignment: .top)
        .sketchBox(variant: .a)
    }

    private var newAddressButton: some View {
        Button { session.regenerate() } label: {
            HStack(spacing: 6) {
                DoodleIcon(doodle: .refresh, size: 15)
                Text(loc.t(.newAddressButton))
            }
            .fixedSize()
        }
        .buttonStyle(.marker(.small))
    }

    private var copyButton: some View {
        Button { copyCode() } label: {
            HStack(spacing: 8) {
                if justCopied {
                    DrawnCheck(size: 18)
                } else {
                    DoodleIcon(doodle: .copy, size: 18)
                }
                Text(loc.t(.copyButton))
            }
            .fixedSize()
        }
        .buttonStyle(.marker(.primary))
        .disabled(session.connectionCode == nil)
    }

    private var shareButton: some View {
        Button { shareCode() } label: {
            HStack(spacing: 8) {
                DoodleIcon(doodle: .share, size: 18)
                Text(loc.t(.shareButton))
            }
            .fixedSize()
        }
        .buttonStyle(.marker(.secondary))
        .disabled(session.connectionCode == nil)
    }

    @ViewBuilder
    private var addressBody: some View {
        if let code = session.connectionCode {
            AddressText(address: code)
        } else if case .failed(let message) = session.tunnelState {
            ErrorText(text: message)
        } else {
            VStack(alignment: .leading, spacing: 8) {
                Text(loc.t(.tunnelStarting))
                    .font(.prose(14))
                    .foregroundColor(Notebook.inkMute)
                DashedRule()
                    .frame(maxWidth: 260)
            }
        }
    }

    private var connectedStatus: some View {
        HStack(spacing: 16) {
            HStack(spacing: 8) {
                LiveDot()
                Text(loc.t(.connectedBadge))
                    .font(.marker(15, .bold))
                    .highlighter(Notebook.teal)
            }
            if let ping = session.pingMs {
                MetricText(label: loc.t(.pingLabel), value: "\(Int(ping)) ms")
            }
            MetricText(label: loc.t(.fpsLabel), value: "\(Int(session.outgoingFps))")
        }
    }

    private var relaunchNote: some View {
        VStack(alignment: .leading, spacing: 10) {
            DashedRule()
            Text(loc.t(.screenRecordingRelaunchMessage))
                .font(.prose(13.5, .medium))
                .foregroundColor(Notebook.pinkInk)
                .fixedSize(horizontal: false, vertical: true)
            Button(loc.t(.relaunchButton)) { session.relaunchApp() }
                .buttonStyle(.marker(.small))
        }
    }

    private func copyCode() {
        guard let code = session.connectionCode else { return }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(code, forType: .string)
        justCopied = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { justCopied = false }
    }

    private func shareCode() {
        guard let code = session.connectionCode else { return }
        let picker = NSSharingServicePicker(items: [code])
        if let view = NSApp.keyWindow?.contentView {
            picker.show(relativeTo: .zero, of: view, preferredEdge: .minY)
        }
    }
}

/// Connect out to someone else's address.
private struct ConnectPanel: View {
    @ObservedObject var session: ViewerSession
    @EnvironmentObject var loc: LocalizationManager
    var minHeight: CGFloat?
    @State private var code: String = ""
    @State private var statusText: String = ""
    @State private var isConnecting = false
    @FocusState private var fieldFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            PanelTitle(title: loc.t(.connectTitle), subtitle: loc.t(.connectSubtitle))

            VStack(alignment: .leading, spacing: 10) {
                FieldLabel(text: loc.t(.connectionCodeLabel))
                TextField("", text: $code)
                    .textFieldStyle(.plain)
                    .font(.address(16, semibold: false))
                    .foregroundColor(Notebook.ink)
                    .focused($fieldFocused)
                    .onSubmit { connect() }
                    .accessibilityLabel(loc.t(.connectionCodeLabel))
                    .overlay(alignment: .leading) {
                        if code.isEmpty {
                            Text(loc.t(.connectionCodePlaceholder))
                                .font(.address(16, semibold: false))
                                .foregroundColor(Notebook.inkMute)
                                .allowsHitTesting(false)
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 11)
                    .sketchBox(variant: .b, echo: nil, lineWidth: 2.5)
                    .dashedFocus(fieldFocused)
            }

            if !statusText.isEmpty {
                ErrorText(text: statusText)
            }

            Button { connect() } label: {
                HStack(spacing: 10) {
                    Text(isConnecting ? loc.t(.connectingButton) : loc.t(.connectButton))
                    if !isConnecting {
                        DoodleIcon(doodle: .arrow, size: 18)
                    }
                }
            }
            .buttonStyle(.marker(.primary, fullWidth: true))
            .disabled(isConnecting)

            Text(loc.t(.connectHint))
                .font(.prose(12.5))
                .foregroundColor(Notebook.inkMute)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(26)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(minHeight: minHeight, alignment: .top)
        .sketchBox(variant: .b)
    }

    private func connect() {
        guard !isConnecting else { return }
        guard let parsed = Self.parseConnectionCode(code) else {
            statusText = loc.t(.codeInvalidError)
            return
        }

        isConnecting = true
        statusText = ""
        session.connect(host: parsed.host, password: parsed.pin) { success, error in
            isConnecting = false
            if !success {
                statusText = loc.t(.connectErrorPrefix) + (error ?? "")
            }
        }
    }

    /// A connection code (as shown by the host) is `"<6-digit PIN>-<tunnel
    /// subdomain>"`, e.g. `123456-actual-words`. Splitting on the fixed
    /// 6-digit PIN prefix (rather than the first "-") is what makes this
    /// safe even though the tunnel subdomain itself contains hyphens.
    private static func parseConnectionCode(_ raw: String) -> (host: String, pin: String)? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count > 7 else { return nil }
        let pin = String(trimmed.prefix(6))
        guard pin.allSatisfy(\.isNumber) else { return nil }
        let afterPinIndex = trimmed.index(trimmed.startIndex, offsetBy: 6)
        guard trimmed[afterPinIndex] == "-" else { return nil }
        var host = stripSchemeAndSlashes(String(trimmed[trimmed.index(after: afterPinIndex)...]))
        guard !host.isEmpty else { return nil }
        if !host.hasSuffix(HostSession.tunnelDomainSuffix) {
            host += HostSession.tunnelDomainSuffix
        }
        return (host, pin)
    }

    /// Lets the host part be a full URL (`https://xxxx.trycloudflare.com`) or
    /// just the bare hostname — both should work.
    private static func stripSchemeAndSlashes(_ raw: String) -> String {
        var address = raw.trimmingCharacters(in: .whitespaces)
        for prefix in ["https://", "wss://", "http://", "ws://"] where address.hasPrefix(prefix) {
            address.removeFirst(prefix.count)
        }
        return address.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    }
}

/// Modal confirmation shown to the host when an incoming connection's
/// password checks out — the session only starts once this is answered
/// (see `WebSocketServer.onConnectionRequest` / `approveConnection`).
private struct ConnectionRequestOverlay: View {
    let address: String
    @ObservedObject var session: HostSession
    @EnvironmentObject var loc: LocalizationManager

    var body: some View {
        ZStack {
            Notebook.paper.opacity(0.82).ignoresSafeArea()
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(loc.t(.connectionRequestTitle))
                        .font(.marker(22, .extraBold))
                        .fixedSize(horizontal: false, vertical: true)
                    Text(loc.t(.connectionRequestMessage))
                        .font(.prose(14))
                        .foregroundColor(Notebook.inkSoft)
                        .fixedSize(horizontal: false, vertical: true)
                }
                VStack(alignment: .leading, spacing: 6) {
                    FieldLabel(text: loc.t(.connectionRequestFromLabel))
                    AddressText(address: address, size: 15)
                }
                HStack(spacing: 12) {
                    Spacer()
                    Button(loc.t(.declineConnectionButton)) { session.declineConnectionRequest() }
                        .buttonStyle(.marker(.secondary))
                        .keyboardShortcut(.cancelAction)
                    Button(loc.t(.approveConnectionButton)) { session.approveConnectionRequest() }
                        .buttonStyle(.marker(.primary))
                }
                .padding(.top, 4)
            }
            .padding(28)
            .frame(width: 400, alignment: .leading)
            .sketchBox(variant: .a)
            .overlay(alignment: .topTrailing) {
                MascotView(mood: .wait, size: 52)
                    .offset(x: 22, y: -46)
            }
        }
    }
}

/// Problem text in the text-safe pink ink.
struct ErrorText: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.prose(13, .medium))
            .foregroundColor(Notebook.pinkInk)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// "Ping 42 ms" style readout: marker label, tabular value.
struct MetricText: View {
    let label: String
    let value: String

    var body: some View {
        HStack(spacing: 5) {
            Text(label)
                .font(.marker(13, .semibold))
                .foregroundColor(Notebook.inkMute)
            Text(value)
                .font(.prose(13.5, .semibold))
                .monospacedDigit()
                .foregroundColor(Notebook.ink)
        }
        .lineLimit(1)
        .fixedSize()
    }
}

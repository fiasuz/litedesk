import Foundation
import CoreGraphics
import ApplicationServices

enum PermissionsChecker {
    struct Status {
        let screenRecording: Bool
        let accessibility: Bool
        var allGranted: Bool { screenRecording && accessibility }
    }

    static func currentStatus() -> Status {
        Status(screenRecording: hasScreenRecordingAccess(), accessibility: hasAccessibilityAccess())
    }

    static func hasScreenRecordingAccess() -> Bool {
        CGPreflightScreenCaptureAccess()
    }

    @discardableResult
    static func requestScreenRecordingAccess() -> Bool {
        CGRequestScreenCaptureAccess()
    }

    /// `CGPreflightScreenCaptureAccess()` keeps answering false for the rest
    /// of a launch even after the user grants access. Window titles of other
    /// apps, though, become readable as soon as the grant lands, which makes
    /// them a usable "granted, now restart" signal.
    static func screenRecordingGrantedSinceLaunch() -> Bool {
        guard let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] else {
            return false
        }
        let ownPID = ProcessInfo.processInfo.processIdentifier
        return windows.contains { info in
            // Layer 0 = ordinary app windows; menu bar / Control Center /
            // Dock items sit on higher layers and expose names regardless.
            guard let pid = info[kCGWindowOwnerPID as String] as? Int32, pid != ownPID,
                  (info[kCGWindowLayer as String] as? Int) == 0,
                  let owner = info[kCGWindowOwnerName as String] as? String, owner != "Dock",
                  let name = info[kCGWindowName as String] as? String else { return false }
            return !name.isEmpty
        }
    }

    private static let staleGrantsResetKey = "didResetStalePermissionGrants"

    /// Builds up to 0.1.x were ad-hoc signed, so their grants are pinned to
    /// that build's cdhash. A Developer ID build no longer matches them, yet
    /// System Settings keeps showing the toggle on and the request prompt
    /// keeps coming back. Clearing LiteDesk's own entries once makes macOS
    /// store fresh grants tied to the stable Developer ID requirement.
    static func resetStaleGrantsOnce() {
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: staleGrantsResetKey),
              Bundle.main.bundlePath.hasSuffix(".app"),
              let bundleID = Bundle.main.bundleIdentifier else { return }
        defaults.set(true, forKey: staleGrantsResetKey)

        var services: [String] = []
        if !hasScreenRecordingAccess() { services.append("ScreenCapture") }
        if !hasAccessibilityAccess() { services.append("Accessibility") }
        for service in services {
            let task = Process()
            task.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
            task.arguments = ["reset", service, bundleID]
            task.standardOutput = FileHandle.nullDevice
            task.standardError = FileHandle.nullDevice
            guard (try? task.run()) != nil else { continue }
            task.waitUntilExit()
        }
    }

    static func hasAccessibilityAccess() -> Bool {
        AXIsProcessTrusted()
    }

    // Shows the system's "add to Accessibility list" prompt.
    @discardableResult
    static func requestAccessibilityAccess() -> Bool {
        let options: NSDictionary = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true]
        return AXIsProcessTrustedWithOptions(options)
    }
}

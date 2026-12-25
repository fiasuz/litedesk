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

import AppKit

/// Moves LiteDesk into the Applications folder when it was opened
/// from somewhere else (Downloads, a mounted disk image, ...), so it sits
/// with the other apps in Finder and Launchpad. It also keeps the Screen
/// Recording / Accessibility grants stable: macOS ties them to the app's
/// location, and an app opened straight from Downloads runs from a random
/// read-only copy ("App Translocation") that changes on every launch.
enum AppMover {
    /// True when LiteDesk was opened from outside the Applications folders
    /// and should show the install screen before the main window.
    static var needsMove: Bool {
        let bundleURL = Bundle.main.bundleURL
        return bundleURL.pathExtension == "app" && !isInApplicationsFolder(bundleURL)
    }

    /// Copies the running app into Applications and returns the new bundle.
    /// Blocking file work: call it off the main thread.
    static func moveToApplications() throws -> URL {
        try moveToApplications(Bundle.main.bundleURL)
    }

    static func isInApplicationsFolder(_ url: URL) -> Bool {
        let path = url.resolvingSymlinksInPath().path
        return applicationsDirectories().contains { path.hasPrefix($0.path + "/") }
    }

    private static func applicationsDirectories() -> [URL] {
        var dirs = FileManager.default.urls(for: .applicationDirectory, in: .localDomainMask)
        dirs += FileManager.default.urls(for: .applicationDirectory, in: .userDomainMask)
        return dirs.map { $0.resolvingSymlinksInPath() }
    }

    private static func moveToApplications(_ source: URL) throws -> URL {
        let fm = FileManager.default
        let systemApps = URL(fileURLWithPath: "/Applications", isDirectory: true)
        let targetDir: URL
        if fm.isWritableFile(atPath: systemApps.path) {
            targetDir = systemApps
        } else {
            // Standard (non-admin) accounts can't write /Applications.
            targetDir = fm.homeDirectoryForCurrentUser.appendingPathComponent("Applications", isDirectory: true)
            try fm.createDirectory(at: targetDir, withIntermediateDirectories: true)
        }

        let destination = targetDir.appendingPathComponent(source.lastPathComponent)
        if fm.fileExists(atPath: destination.path) {
            try fm.trashItem(at: destination, resultingItemURL: nil)
        }
        try fm.copyItem(at: source, to: destination)
        stripQuarantine(destination)

        // Clean up the copy that was launched, unless it lives on a
        // read-only volume such as the mounted .dmg.
        let original = originalURL(ofTranslocated: source) ?? source
        if fm.isWritableFile(atPath: original.deletingLastPathComponent().path) {
            try? fm.trashItem(at: original, resultingItemURL: nil)
        }
        return destination
    }

    /// The user already opened this copy past Gatekeeper; without this the
    /// moved copy would be translocated again on its first launch.
    private static func stripQuarantine(_ url: URL) {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/xattr")
        task.arguments = ["-dr", "com.apple.quarantine", url.path]
        task.standardOutput = FileHandle.nullDevice
        task.standardError = FileHandle.nullDevice
        try? task.run()
        task.waitUntilExit()
    }

    /// Maps a translocated bundle (/private/var/folders/.../AppTranslocation/...)
    /// back to where the user actually put it, via the Security framework's
    /// SecTranslocate API (present since 10.12, not in the public headers).
    private static func originalURL(ofTranslocated url: URL) -> URL? {
        guard url.path.contains("/AppTranslocation/") else { return nil }
        typealias CreateOriginalPath = @convention(c) (CFURL, UnsafeMutablePointer<Unmanaged<CFError>?>?) -> Unmanaged<CFURL>?
        guard let handle = dlopen("/System/Library/Frameworks/Security.framework/Security", RTLD_LAZY),
              let symbol = dlsym(handle, "SecTranslocateCreateOriginalPathForURL") else { return nil }
        let create = unsafeBitCast(symbol, to: CreateOriginalPath.self)
        guard let original = create(url as CFURL, nil)?.takeRetainedValue() else { return nil }
        return original as URL
    }
}

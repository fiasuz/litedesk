import AppKit

enum AppRelauncher {
    /// Quits and opens the app again at `bundlePath`. `open` is run by a small
    /// shell that first waits for this process to exit: started while we're
    /// still alive, it would just re-activate this instance and then nothing
    /// would come back after quitting.
    static func relaunch(bundlePath: String = Bundle.main.bundlePath) {
        guard bundlePath.hasSuffix(".app") else {
            NSApp.terminate(nil)
            return
        }
        let pid = ProcessInfo.processInfo.processIdentifier
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/sh")
        task.arguments = [
            "-c",
            "while /bin/kill -0 \(pid) 2>/dev/null; do /bin/sleep 0.2; done; /usr/bin/open \"$0\"",
            bundlePath,
        ]
        try? task.run()
        NSApp.terminate(nil)
    }
}

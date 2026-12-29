import AppKit
import Combine
import SwiftUI

@main
struct LiteDeskMain {
    static func main() {
        let delegate = AppDelegate()
        let app = NSApplication.shared
        app.delegate = delegate
        app.setActivationPolicy(.regular)
        app.run()
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var window: NSWindow?
    private var installWindow: InstallWindow?
    private let localization = LocalizationManager()
    private var languageObserver: AnyCancellable?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Without a main menu AppKit has no key equivalents at all: ⌘Q, ⌘H,
        // ⌘W and ⌘V in the code field all did nothing.
        installMainMenu()
        languageObserver = localization.$language
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.installMainMenu() }

        NotebookFonts.register()
        if AppMover.needsMove {
            showInstallWindow()
        } else {
            PermissionsChecker.resetStaleGrantsOnce()
            showMainWindow()
        }
    }

    private func showInstallWindow() {
        let hosting = NSHostingView(rootView: InstallView().environmentObject(localization))
        let window = InstallWindow(
            contentRect: NSRect(x: 0, y: 0, width: 560, height: 380),
            styleMask: [.titled, .closable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = "LiteDesk"
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.contentView = hosting
        window.isReleasedWhenClosed = false
        window.onClose = { [weak self] in self?.showMainWindow() }
        window.center()
        window.makeKeyAndOrderFront(nil)
        installWindow = window
        NSApp.activate(ignoringOtherApps: true)
    }

    private func showMainWindow() {
        installWindow = nil
        guard window == nil else {
            window?.makeKeyAndOrderFront(nil)
            return
        }
        let root = RootView().environmentObject(localization).preferredColorScheme(.light)
        let hosting = NSHostingView(rootView: root)

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 980, height: 660),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = "LiteDesk"
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.contentView = hosting
        window.isReleasedWhenClosed = false
        window.center()
        window.makeKeyAndOrderFront(nil)
        self.window = window

        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { window?.makeKeyAndOrderFront(nil) }
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        // Belt-and-suspenders: Process doesn't auto-kill children when this
        // app exits, so make sure no cloudflared tunnel is left running.
        CloudflaredTunnelManager.stopAll()
    }

    // MARK: - Main menu

    private func installMainMenu() {
        let t = localization.t
        let mainMenu = NSMenu()

        let appMenu = NSMenu()
        appMenu.addItem(withTitle: t(.menuAbout), action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: t(.menuHide), action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        let hideOthers = appMenu.addItem(withTitle: t(.menuHideOthers), action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h")
        hideOthers.keyEquivalentModifierMask = [.command, .option]
        appMenu.addItem(withTitle: t(.menuShowAll), action: #selector(NSApplication.unhideAllApplications(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: t(.menuQuit), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        addSubmenu(appMenu, titled: "LiteDesk", to: mainMenu)

        let editMenu = NSMenu(title: t(.menuEdit))
        editMenu.addItem(withTitle: t(.menuUndo), action: Selector(("undo:")), keyEquivalent: "z")
        let redo = editMenu.addItem(withTitle: t(.menuRedo), action: Selector(("redo:")), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: t(.menuCut), action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: t(.menuCopy), action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: t(.menuPaste), action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: t(.menuSelectAll), action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        addSubmenu(editMenu, titled: t(.menuEdit), to: mainMenu)

        let windowMenu = NSMenu(title: t(.menuWindow))
        windowMenu.addItem(withTitle: t(.menuMinimize), action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windowMenu.addItem(withTitle: t(.menuZoom), action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
        windowMenu.addItem(withTitle: t(.menuClose), action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        addSubmenu(windowMenu, titled: t(.menuWindow), to: mainMenu)

        NSApp.mainMenu = mainMenu
        NSApp.windowsMenu = windowMenu
    }

    private func addSubmenu(_ submenu: NSMenu, titled title: String, to menu: NSMenu) {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.submenu = submenu
        menu.addItem(item)
    }
}

/// Closing the install screen (red button, ⌘W or Esc) means "use it from
/// here for now": the main window opens instead of the app quitting.
final class InstallWindow: NSWindow {
    var onClose: (() -> Void)?

    override func close() {
        let handler = onClose
        onClose = nil
        handler?()
        super.close()
    }

    override func cancelOperation(_ sender: Any?) {
        close()
    }
}

import AppKit
import SwiftUI

@main
enum HyperSpaceMain {
    static func main() {
        if CommandLine.arguments.count == 3, CommandLine.arguments[1] == "--relaunch", let parentPID = Int32(CommandLine.arguments[2]) {
            let deadline = Date().addingTimeInterval(10)
            while kill(parentPID, 0) == 0 && Date() < deadline { Thread.sleep(forTimeInterval: 0.05) }
            guard kill(parentPID, 0) != 0 else { exit(1) }
            let options = NSWorkspace.OpenConfiguration()
            options.arguments = ["--settings"]
            NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: options) { _, error in exit(error == nil ? 0 : 1) }
            RunLoop.current.run()
            return
        }
        if CommandLine.arguments.count == 3, CommandLine.arguments[1] == "--watchdog", let pid = Int32(CommandLine.arguments[2]) {
            CapsLockRemapper.runWatchdog(parentPID: pid)
            return
        }
        if CommandLine.arguments.contains("--restore-caps-lock") {
            do { try CapsLockRemapper.recover(); print("Caps Lock mapping restored.") }
            catch { fputs("\(error.localizedDescription)\n", stderr); exit(1) }
            return
        }
        let app = NSApplication.shared
        if let identifier = Bundle.main.bundleIdentifier,
           let existing = NSRunningApplication.runningApplications(withBundleIdentifier: identifier).first(where: { $0.processIdentifier != getpid() }) {
            existing.activate(options: [.activateIgnoringOtherApps])
            return
        }
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) { app.run() }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let state = AppState()
    private var statusItem: NSStatusItem?
    private var window: NSWindow?
    private var pauseItem: NSMenuItem?

    func applicationDidFinishLaunching(_ notification: Notification) {
        installMainMenu()
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.image = NSImage(systemSymbolName: "command.square", accessibilityDescription: "HyperSpace")
        item.button?.image?.isTemplate = true
        item.button?.toolTip = "HyperSpace · Caps Lock as Hyper"
        let menu = NSMenu()
        let title = NSMenuItem(title: "HyperSpace", action: nil, keyEquivalent: "")
        title.isEnabled = false
        menu.addItem(title)
        menu.addItem(.separator())
        menu.addItem(withTitle: "Settings…", action: #selector(showSettings), keyEquivalent: ",").target = self
        let pause = menu.addItem(withTitle: "Pause Hyper key", action: #selector(toggleEnabled), keyEquivalent: "")
        pause.target = self; pauseItem = pause
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit HyperSpace", action: #selector(quit), keyEquivalent: "q").target = self
        item.menu = menu
        statusItem = item
        state.onStatusChange = { [weak self] in self?.refreshMenu() }
        state.start()
        refreshMenu()
        let openedBefore = UserDefaults.standard.bool(forKey: "hasOpened")
        if !openedBefore || !state.permissionsReady || CommandLine.arguments.contains("--settings") {
            showSettings()
            UserDefaults.standard.set(true, forKey: "hasOpened")
        }
    }

    private func installMainMenu() {
        let main = NSMenu()
        let appItem = NSMenuItem()
        let appMenu = NSMenu(title: "HyperSpace")
        appMenu.addItem(withTitle: "Settings…", action: #selector(showSettings), keyEquivalent: ",").target = self
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Hide HyperSpace", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        appMenu.addItem(withTitle: "Quit HyperSpace", action: #selector(quit), keyEquivalent: "q").target = self
        appItem.submenu = appMenu
        main.addItem(appItem)
        let editItem = NSMenuItem()
        let edit = NSMenu(title: "Edit")
        for (title, action, key) in [("Undo", "undo:", "z"), ("Cut", "cut:", "x"), ("Copy", "copy:", "c"), ("Paste", "paste:", "v"), ("Select All", "selectAll:", "a")] {
            edit.addItem(withTitle: title, action: Selector(action), keyEquivalent: key)
        }
        editItem.submenu = edit
        main.addItem(editItem)
        let windowItem = NSMenuItem()
        let windowMenu = NSMenu(title: "Window")
        windowMenu.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windowMenu.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        windowItem.submenu = windowMenu
        main.addItem(windowItem)
        NSApp.mainMenu = main
        NSApp.windowsMenu = windowMenu
    }

    private func refreshMenu() {
        pauseItem?.title = state.configuration.enabled ? "Pause Hyper key" : "Enable Hyper key"
        statusItem?.button?.appearsDisabled = !state.active
    }

    @objc func showSettings() {
        if window == nil {
            let settings = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 970, height: 740),
                                    styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
            settings.title = "HyperSpace"
            settings.titlebarAppearsTransparent = true
            settings.animationBehavior = .none
            settings.isReleasedWhenClosed = false
            settings.contentView = NSHostingView(rootView: SettingsView(state: state))
            settings.minSize = NSSize(width: 850, height: 690)
            settings.setFrameAutosaveName("HyperSpaceSettings")
            settings.center()
            settings.delegate = self
            window = settings
        }
        NSApp.setActivationPolicy(.regular)
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func windowWillClose(_ notification: Notification) { NSApp.setActivationPolicy(.accessory) }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool { showSettings(); return true }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
    func applicationWillTerminate(_ notification: Notification) { state.shutdown() }
    @objc private func toggleEnabled() { state.setEnabled(!state.configuration.enabled); refreshMenu() }
    @objc private func quit() { NSApp.terminate(nil) }
}

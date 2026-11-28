import AppKit
import ApplicationServices

struct DisplayArea {
    var full: CGRect
    var visible: CGRect
    static func current() -> [Self] {
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
        return NSScreen.screens.map {
            Self(full: WindowGeometry.accessibilityRect($0.frame, primaryHeight: primaryHeight),
                 visible: WindowGeometry.accessibilityRect($0.visibleFrame, primaryHeight: primaryHeight))
        }
    }
}

final class WindowManager {
    private struct SavedFrame {
        var window: AXUIElement
        var pid: pid_t
        var frame: CGRect
    }
    private var saved: [SavedFrame] = []

    func perform(_ action: ActionKind, pid: pid_t, displays: [DisplayArea], configuration: Configuration) throws {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.5)
        guard let window = Self.attribute(app, kAXFocusedWindowAttribute) else {
            throw AppError.message("This app has no focused window to arrange.")
        }
        guard CFGetTypeID(window) == AXUIElementGetTypeID() else { throw AppError.message("The focused window is unavailable.") }
        let element = window as! AXUIElement
        if action == .minimize {
            try Self.require(AXUIElementSetAttributeValue(element, kAXMinimizedAttribute as CFString, kCFBooleanTrue), message: "This window cannot be minimized.")
            return
        }
        if let fullScreen = Self.attribute(element, "AXFullScreen") as? Bool, fullScreen {
            throw AppError.message("Leave macOS full screen first, then use HyperSpace to arrange this window.")
        }
        let current = try Self.frame(of: element)
        guard let displayIndex = WindowGeometry.bestScreen(window: current, screens: displays.map(\.full)) else {
            throw AppError.message("No display is available.")
        }
        var target: CGRect
        if action == .restore {
            guard let original = saved.first(where: { CFEqual($0.window, element) }) else {
                throw AppError.message("Arrange this window once before restoring its original size.")
            }
            let index = WindowGeometry.bestScreen(window: original.frame, screens: displays.map(\.full)) ?? displayIndex
            let visible = displays[index].visible
            let width = min(original.frame.width, visible.width)
            let height = min(original.frame.height, visible.height)
            target = CGRect(x: min(max(original.frame.minX, visible.minX), visible.maxX - width),
                            y: min(max(original.frame.minY, visible.minY), visible.maxY - height), width: width, height: height)
        } else if action == .nextDisplay {
            guard displays.count > 1 else { throw AppError.message("Connect another display to move this window.") }
            let source = displays[displayIndex].visible
            let destination = displays[(displayIndex + 1) % displays.count].visible
            let width = min(current.width, destination.width), height = min(current.height, destination.height)
            let relativeX = (current.minX - source.minX) / max(1, source.width - current.width)
            let relativeY = (current.minY - source.minY) / max(1, source.height - current.height)
            target = CGRect(x: destination.minX + min(1, max(0, relativeX)) * (destination.width - width),
                            y: destination.minY + min(1, max(0, relativeY)) * (destination.height - height), width: width, height: height)
        } else {
            target = WindowGeometry.frame(for: action, visible: displays[displayIndex].visible, current: current,
                                          gap: configuration.gap, scale: configuration.almostFullScale)
        }
        saved.removeAll { NSRunningApplication(processIdentifier: $0.pid) == nil }
        if !saved.contains(where: { CFEqual($0.window, element) }) {
            if saved.count >= 100 { saved.removeFirst() }
            saved.append(SavedFrame(window: element, pid: pid, frame: current))
        }
        try Self.setFrame(target.integral, window: element, application: app)
    }

    static func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else { return nil }
        return value
    }

    static func frame(of window: AXUIElement) throws -> CGRect {
        guard let position = attribute(window, kAXPositionAttribute), CFGetTypeID(position) == AXValueGetTypeID(),
              let size = attribute(window, kAXSizeAttribute), CFGetTypeID(size) == AXValueGetTypeID() else {
            throw AppError.message("This window does not expose its size to Accessibility.")
        }
        var point = CGPoint.zero, dimensions = CGSize.zero
        guard AXValueGetValue(position as! AXValue, .cgPoint, &point), AXValueGetValue(size as! AXValue, .cgSize, &dimensions) else {
            throw AppError.message("Could not read this window’s frame.")
        }
        return CGRect(origin: point, size: dimensions)
    }

    static func setFrame(_ rect: CGRect, window: AXUIElement, application: AXUIElement) throws {
        var positionSettable = DarwinBoolean(false), sizeSettable = DarwinBoolean(false)
        AXUIElementIsAttributeSettable(window, kAXPositionAttribute as CFString, &positionSettable)
        AXUIElementIsAttributeSettable(window, kAXSizeAttribute as CFString, &sizeSettable)
        guard positionSettable.boolValue && sizeSettable.boolValue else {
            throw AppError.message("This window does not allow moving or resizing.")
        }
        try WindowFrameApplier.apply(rect, using: AXWindowFrameTransport(window: window, application: application))
        _ = AXUIElementPerformAction(window, kAXRaiseAction as CFString)
    }

    static func require(_ error: AXError, message: String) throws {
        guard error == .success else { throw AppError.message("\(message) (Accessibility \(error.rawValue))") }
    }
}

private struct AXWindowFrameTransport: WindowFrameTransport {
    let window: AXUIElement
    let application: AXUIElement
    var enhancedUserInterface: Bool? {
        WindowManager.attribute(application, "AXEnhancedUserInterface") as? Bool
    }
    func setEnhancedUserInterface(_ enabled: Bool) -> Bool {
        AXUIElementSetAttributeValue(application, "AXEnhancedUserInterface" as CFString, enabled ? kCFBooleanTrue : kCFBooleanFalse) == .success
    }
    func readFrame() throws -> CGRect { try WindowManager.frame(of: window) }
    func setSize(_ size: CGSize) throws {
        var size = size
        guard let value = AXValueCreate(.cgSize, &size) else { throw AppError.message("Could not create the requested window size.") }
        try WindowManager.require(AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, value), message: "This app does not allow the requested window size.")
    }
    func setPosition(_ position: CGPoint) throws {
        var position = position
        guard let value = AXValueCreate(.cgPoint, &position) else { throw AppError.message("Could not create the requested window position.") }
        try WindowManager.require(AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, value), message: "macOS could not move this window.")
    }
}

final class ActionExecutor {
    private let windowManager = WindowManager()
    private let queue = DispatchQueue(label: "HyperSpace window actions", qos: .userInitiated)
    private var currentApp: NSRunningApplication?
    private var previousApp: NSRunningApplication?
    private var observer: NSObjectProtocol?
    private var runningShortcuts = Set<String>()
    var onError: ((String) -> Void)?
    var onSuccess: ((String) -> Void)?

    init() {
        if let app = NSWorkspace.shared.frontmostApplication, app.processIdentifier != getpid() { currentApp = app }
        observer = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            guard let self, let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  app.processIdentifier != getpid(), app.activationPolicy == .regular else { return }
            if self.currentApp?.processIdentifier != app.processIdentifier {
                self.previousApp = self.currentApp
                self.currentApp = app
            }
        }
    }

    deinit { if let observer { NSWorkspace.shared.notificationCenter.removeObserver(observer) } }

    func execute(_ binding: KeyBinding, configuration: Configuration) {
        let app = NSWorkspace.shared.frontmostApplication.flatMap { $0.processIdentifier == getpid() ? currentApp : $0 }
        if binding.action.isWindow {
            guard AXIsProcessTrusted() else { onError?("Enable Accessibility in Settings to control windows."); return }
            guard let app, !app.isTerminated else { onError?("Focus an application window first."); return }
            let displays = DisplayArea.current()
            queue.async { [weak self] in
                guard let self else { return }
                do {
                    try self.windowManager.perform(binding.action, pid: app.processIdentifier, displays: displays, configuration: configuration)
                    DispatchQueue.main.async { self.onSuccess?(binding.action.title) }
                } catch { DispatchQueue.main.async { self.onError?(error.localizedDescription) } }
            }
            return
        }
        switch binding.action {
        case .previousApp:
            guard let previousApp, !previousApp.isTerminated else { onError?("Switch between two apps first to use Previous App."); return }
            previousApp.activate(options: [.activateIgnoringOtherApps])
        case .hideApp: app?.hide()
        case .openApp, .toggleApp, .focusApp: openApplication(binding)
        case .appleShortcut: runShortcut(binding.target)
        default: break
        }
    }

    private func openApplication(_ binding: KeyBinding) {
        let url = URL(fileURLWithPath: binding.target)
        guard let bundleID = Bundle(url: url)?.bundleIdentifier else { onError?("The chosen app has moved or is unavailable. Choose it again."); return }
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first
        if binding.action == .toggleApp, let running, running.isActive { running.hide(); return }
        if binding.action == .focusApp && running == nil { onError?("\(binding.targetName) is not running."); return }
        if let running {
            let element = AXUIElementCreateApplication(running.processIdentifier)
            AXUIElementSetMessagingTimeout(element, 0.3)
            if let windows = WindowManager.attribute(element, kAXWindowsAttribute) as? [AXUIElement],
               let window = windows.first(where: { (WindowManager.attribute($0, kAXMinimizedAttribute) as? Bool) == true }) {
                _ = AXUIElementSetAttributeValue(window, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
                _ = AXUIElementPerformAction(window, kAXRaiseAction as CFString)
            }
            running.unhide()
            running.activate(options: [.activateIgnoringOtherApps])
        } else {
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration()) { [weak self] _, error in
                if let error { DispatchQueue.main.async { self?.onError?(error.localizedDescription) } }
            }
        }
    }

    private func runShortcut(_ name: String) {
        guard !runningShortcuts.contains(name) else { onError?("That Shortcut is already running."); return }
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/shortcuts")
        task.arguments = ["run", name] // Literal argument: names are never interpreted by a shell.
        task.standardOutput = FileHandle.nullDevice
        let errors = Pipe()
        task.standardError = errors
        runningShortcuts.insert(name)
        // Drain stderr while the process runs so a verbose Shortcut cannot fill a pipe and hang.
        DispatchQueue.global(qos: .utility).async { [weak self] in
            do {
                try task.run()
                let data = errors.fileHandleForReading.readDataToEndOfFile()
                task.waitUntilExit()
                DispatchQueue.main.async {
                    self?.runningShortcuts.remove(name)
                    if task.terminationStatus != 0 {
                        let detail = String(data: data.prefix(4096), encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                        self?.onError?(detail.isEmpty ? "The Shortcut ‘\(name)’ failed. Check its name in the Shortcuts app." : detail)
                    } else { self?.onSuccess?("Ran \(name)") }
                }
            } catch {
                DispatchQueue.main.async { self?.runningShortcuts.remove(name); self?.onError?(error.localizedDescription) }
            }
        }
    }
}

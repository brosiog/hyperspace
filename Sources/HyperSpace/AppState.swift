import AppKit
import Combine
import ServiceManagement
import UniformTypeIdentifiers

final class AppState: ObservableObject {
    @Published private(set) var configuration: Configuration
    @Published private(set) var active = false
    @Published private(set) var accessibility = false
    @Published private(set) var inputMonitoring = false
    @Published private(set) var keyboardAccess = false
    @Published var notice: String?
    @Published var lastAction = "Ready when you are"
    @Published var recording = false { didSet { updateEngine() } }
    @Published var loginEnabled = false
    private let defaults: UserDefaults
    private let engine = HyperKeyEngine()
    private let remapper = CapsLockRemapper()
    private let executor = ActionExecutor()
    private var timer: Timer?
    private var observers: [NSObjectProtocol] = []
    private var activationObserver: NSObjectProtocol?
    private var reconciling = false
    /// False while the session is locked/sleeping; remapper checks are skipped then.
    private var sessionActive = true
    /// Tracks repeated Caps Lock conflicts; transient failures never pause HyperSpace.
    private var remapFailures = RemapFailurePolicy()
    /// The notice last shown for a remapper check, so it clears once checks succeed again.
    private var remapNotice: String?
    var onStatusChange: (() -> Void)?
    var permissionsReady: Bool {
        PermissionAssessment(accessibility: accessibility, inputMonitoring: inputMonitoring, eventTapAvailable: keyboardAccess).ready
    }
    var keyboardPermissionDetail: String {
        if !accessibility { return "Enable Accessibility first; then allow Input Monitoring." }
        if !keyboardAccess { return "Enable Input Monitoring for HyperSpace in System Settings." }
        if keyboardAccess && !inputMonitoring { return "Keyboard control is available through Accessibility." }
        return "Recognize Caps Lock and your key chords."
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        var loadError: String?
        if let data = defaults.data(forKey: "configuration") {
            do {
                let saved = try JSONDecoder().decode(Configuration.self, from: data)
                try saved.validate()
                configuration = saved
            } catch {
                var fallback = Configuration(); fallback.enabled = false
                configuration = fallback
                loadError = "Saved settings could not be loaded. Export or restore defaults in Preferences. \(error.localizedDescription)"
            }
        } else { configuration = Configuration() }
        notice = loadError
        engine.onAction = { [weak self] binding in
            guard let self else { return }
            self.executor.execute(binding, configuration: self.configuration)
        }
        executor.onError = { [weak self] in self?.notice = $0 }
        executor.onSuccess = { [weak self] in self?.lastAction = $0 }
        updateEngine()
    }

    func start() {
        refreshPermissions(forceProbe: true)
        if !configuration.enabled { remapper.clearOrphanedMapping() }
        reconcile()
        loginEnabled = SMAppService.mainApp.status == .enabled
        timer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in
            guard let self else { return }
            let wasTrusted = self.permissionsReady
            self.refreshPermissions()
            if wasTrusted != self.permissionsReady { self.reconcile() }
            // Bring the app back if the last attempt failed transiently (e.g. during unlock).
            if self.configuration.enabled && self.accessibility && !self.active { self.reconcile() }
            // HID mappings disappear when the last keyboard disconnects.
            // Skip the check while locked/asleep: hidutil and keyboard enumeration are unreliable
            // then, and the failure must not pause HyperSpace.
            if self.active && self.sessionActive {
                do {
                    try self.remapper.checkAfterWake()
                    self.remapFailures.reset()
                    if let shown = self.remapNotice, self.notice == shown {
                        self.notice = nil
                        self.remapNotice = nil
                    }
                } catch {
                    // Failures never write enabled=false by themselves; the remapping stays in place
                    // and the next tick retries. Only a persistent conflict with another utility pauses.
                    self.remapNotice = error.localizedDescription
                    self.notice = error.localizedDescription
                    if self.remapFailures.record(error) == .pause {
                        self.remapFailures.reset()
                        self.setEnabled(false)
                    }
                }
            }
        }
        let center = NSWorkspace.shared.notificationCenter
        observers.append(center.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
            self?.sessionActive = false
            self?.engine.resetHeldKeys()
        })
        observers.append(center.addObserver(forName: NSWorkspace.sessionDidResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
            self?.sessionActive = false
            self?.engine.resetHeldKeys()
        })
        observers.append(center.addObserver(forName: NSWorkspace.sessionDidBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            self?.sessionActive = true
            self?.refreshPermissions(forceProbe: true)
            self?.reconcile()
        })
        observers.append(center.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            self?.sessionActive = true
            self?.reconcile()
        })
        activationObserver = NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            self?.refreshPermissions(forceProbe: true)
            self?.reconcile()
        }
    }

    func shutdown() {
        timer?.invalidate()
        engine.stop()
        do { try remapper.disable() } catch { NSLog("Caps Lock restoration: %@", error.localizedDescription) }
        for observer in observers { NSWorkspace.shared.notificationCenter.removeObserver(observer) }
        if let activationObserver { NotificationCenter.default.removeObserver(activationObserver) }
    }

    func refreshPermissions(forceProbe: Bool = false) {
        let trusted = AXIsProcessTrusted()
        let listening = CGPreflightListenEventAccess()
        let changed = trusted != accessibility || listening != inputMonitoring
        // Do not redraw the entire settings window on every timer tick.
        if accessibility != trusted { accessibility = trusted }
        if inputMonitoring != listening { inputMonitoring = listening }
        if !trusted {
            if keyboardAccess { keyboardAccess = false }
        } else if forceProbe || changed || engine.isRunning {
            let available = engine.isRunning || HyperKeyEngine.checkAccess()
            if keyboardAccess != available { keyboardAccess = available }
        }
    }

    func requestAccessibility() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
        openPrivacy("Accessibility")
    }
    func requestInputMonitoring() {
        _ = CGRequestListenEventAccess()
        openPrivacy("ListenEvent")
    }
    private func openPrivacy(_ pane: String) {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_\(pane)") { NSWorkspace.shared.open(url) }
    }
    func recheck() { refreshPermissions(forceProbe: true); reconcile() }
    func revealApplication() { NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL]) }
    func relaunch() {
        guard let executable = Bundle.main.executableURL else { return }
        do {
            let helper = Process()
            helper.executableURL = executable
            helper.arguments = ["--relaunch", String(getpid())]
            helper.standardOutput = FileHandle.nullDevice
            helper.standardError = FileHandle.nullDevice
            try helper.run()
            defaults.synchronize()
            NSApp.terminate(nil)
        } catch { notice = "Could not restart HyperSpace: \(error.localizedDescription)" }
    }

    private func reconcile() {
        guard !reconciling else { return }
        reconciling = true
        defer { reconciling = false; onStatusChange?() }
        if configuration.enabled && accessibility {
            do {
                try engine.start()
                if !keyboardAccess { keyboardAccess = true }
                try remapper.enable()
                notice = nil
                active = true
            } catch {
                engine.stop()
                if !accessibility {
                    // Definitive: no Accessibility access. Tear everything down.
                    try? remapper.disable()
                    keyboardAccess = false
                }
                // Otherwise the failure is transient (e.g. HID services during unlock): keep
                // the remapping in place, leave configuration.enabled untouched, and let the
                // timer retry.
                active = false
                notice = error.localizedDescription
            }
        } else {
            engine.stop()
            do { try remapper.disable() } catch { notice = error.localizedDescription }
            active = false
        }
    }

    private func updateEngine() { engine.update(bindings: configuration.bindings, recording: recording) }

    func setEnabled(_ enabled: Bool) {
        configuration.enabled = enabled
        persist()
        reconcile()
    }
    func updateAppearance(gap: Double? = nil, scale: Double? = nil) {
        if let gap { configuration.gap = gap }
        if let scale { configuration.almostFullScale = scale }
        persist()
    }
    func save(_ binding: KeyBinding) throws {
        var next = configuration
        if let index = next.bindings.firstIndex(where: { $0.id == binding.id }) { next.bindings[index] = binding }
        else { next.bindings.append(binding) }
        try next.validate()
        configuration = next
        persist(); updateEngine()
    }
    func delete(_ binding: KeyBinding) {
        configuration.bindings.removeAll { $0.id == binding.id }
        persist(); updateEngine()
    }
    func restoreDefaults() {
        let enabled = configuration.enabled
        configuration = Configuration()
        configuration.enabled = enabled
        persist(); updateEngine()
    }
    func test(_ binding: KeyBinding) { executor.execute(binding, configuration: configuration) }
    func setLogin(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
            loginEnabled = SMAppService.mainApp.status == .enabled
            if SMAppService.mainApp.status == .requiresApproval {
                notice = "Allow HyperSpace in System Settings → General → Login Items."
                SMAppService.openSystemSettingsLoginItems()
            }
        } catch { notice = error.localizedDescription; loginEnabled = SMAppService.mainApp.status == .enabled }
    }
    private func persist() {
        do { defaults.set(try JSONEncoder().encode(configuration), forKey: "configuration") }
        catch { notice = "Could not save settings: \(error.localizedDescription)" }
    }
    func exportSettings() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "HyperSpace-settings.json"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(configuration).write(to: url, options: .atomic)
        } catch { notice = error.localizedDescription }
    }
    func importSettings() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let data = try Data(contentsOf: url)
            guard data.count <= 1_000_000 else { throw AppError.message("This settings file is too large.") }
            var imported = try JSONDecoder().decode(Configuration.self, from: data)
            try imported.validate()
            // Importing preferences does not automatically enable keyboard capture.
            imported.enabled = configuration.enabled
            configuration = imported
            persist(); updateEngine(); reconcile()
            notice = nil
        } catch { notice = error.localizedDescription }
    }
}

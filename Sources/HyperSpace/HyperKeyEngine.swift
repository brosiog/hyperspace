import AppKit
import CoreGraphics

/// The tap has its own run loop: slow Accessibility clients never stall key delivery.
final class HyperKeyEngine {
    static let hyperFlags: CGEventFlags = [.maskControl, .maskAlternate, .maskCommand, .maskShift]
    private let lock = NSRecursiveLock()
    private var tap: CFMachPort?
    private var runLoop: CFRunLoop?
    private var bindings: [UInt16: KeyBinding] = [:]
    private var held = false
    private var recording = false
    private var swallowed = Set<UInt16>()
    private var forwarded = Set<UInt16>()
    private let marker: Int64 = 0x4859504552535043
    var onAction: ((KeyBinding) -> Void)?

    static let requiredKeyMask: CGEventMask = (CGEventMask(1) << CGEventType.keyDown.rawValue) | (CGEventMask(1) << CGEventType.keyUp.rawValue)

    var isRunning: Bool {
        lock.lock(); defer { lock.unlock() }
        return tap.map { CFMachPortIsValid($0) } ?? false
    }

    static func tapContainsKeyEvents(_ taps: [CGEventTapInformation], pid: pid_t = getpid(), requiredMask: CGEventMask = requiredKeyMask) -> Bool {
        taps.contains { $0.tappingProcess == pid && $0.enabled && ($0.eventsOfInterest & requiredMask) == requiredMask }
    }

    static func tapReceivesKeyEvents(pid: pid_t = getpid(), requiredMask: CGEventMask = requiredKeyMask) -> Bool {
        var count: UInt32 = 0
        guard CGGetEventTapList(0, nil, &count) == .success, count > 0 else { return false }
        let placeholder = CGEventTapInformation(eventTapID: 0, tapPoint: .cghidEventTap, options: .defaultTap,
                                                eventsOfInterest: 0, tappingProcess: 0, processBeingTapped: 0,
                                                enabled: false, minUsecLatency: 0, avgUsecLatency: 0, maxUsecLatency: 0)
        var taps = [CGEventTapInformation](repeating: placeholder, count: Int(count))
        guard CGGetEventTapList(count, &taps, &count) == .success else { return false }
        return tapContainsKeyEvents(Array(taps.prefix(Int(count))), pid: pid, requiredMask: requiredMask)
    }

    static func checkAccess() -> Bool {
        guard let probe = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap,
                                            options: .defaultTap, eventsOfInterest: requiredKeyMask,
                                            callback: { _, _, event, _ in Unmanaged.passUnretained(event) }, userInfo: nil) else { return false }
        // Accessibility alone can create a tap with keyDown/keyUp stripped on newer macOS.
        let receivesKeys = tapReceivesKeyEvents(requiredMask: requiredKeyMask) || CGPreflightListenEventAccess()
        // Never attach the probe to a run loop or inspect any events.
        CGEvent.tapEnable(tap: probe, enable: false)
        CFMachPortInvalidate(probe)
        return receivesKeys
    }

    func update(bindings: [KeyBinding], recording: Bool) {
        lock.lock(); defer { lock.unlock() }
        self.bindings = Dictionary(bindings.filter(\.enabled).map { ($0.keyCode, $0) }, uniquingKeysWith: { first, _ in first })
        self.recording = recording
    }

    func start() throws {
        // A tap left over from before sleep/lock can go stale: invalidate it and create a fresh one
        // instead of silently relying on a tap that macOS may have disabled or stopped delivering to.
        if let existing = tap {
            if CFMachPortIsValid(existing) && Self.tapReceivesKeyEvents() {
                CGEvent.tapEnable(tap: existing, enable: true)
                return
            }
            stop()
        }
        let types: [CGEventType] = [.keyDown, .keyUp, .flagsChanged, .leftMouseDown, .leftMouseUp, .rightMouseDown, .rightMouseUp, .otherMouseDown, .otherMouseUp, .scrollWheel, .mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged]
        let mask = types.reduce(CGEventMask(0)) { $0 | (CGEventMask(1) << $1.rawValue) }
        let callback: CGEventTapCallBack = { proxy, type, event, context in
            guard let context else { return Unmanaged.passUnretained(event) }
            return Unmanaged<HyperKeyEngine>.fromOpaque(context).takeUnretainedValue().handle(proxy: proxy, type: type, event: event)
        }
        guard let port = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap, eventsOfInterest: mask, callback: callback, userInfo: Unmanaged.passUnretained(self).toOpaque()) else {
            throw AppError.message("Enable Accessibility and Input Monitoring for HyperSpace in System Settings, then click Recheck permissions.")
        }
        tap = port
        let ready = DispatchSemaphore(value: 0)
        let thread = Thread { [self] in
            let loop = CFRunLoopGetCurrent()!
            lock.lock(); runLoop = loop; lock.unlock()
            let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0)!
            CFRunLoopAddSource(loop, source, .commonModes)
            // Secure Input can hide a key-up event. Never leave synthetic modifiers held.
            let releaseCheck = Timer(timeInterval: 0.2, repeats: true) { [weak self] _ in
                guard let self else { return }
                self.lock.lock(); defer { self.lock.unlock() }
                if self.held && !CGEventSource.keyState(.hidSystemState, key: KeyboardKey.hyperKey) {
                    self.releaseHyper(proxy: nil)
                }
            }
            RunLoop.current.add(releaseCheck, forMode: .common)
            CGEvent.tapEnable(tap: port, enable: true)
            ready.signal()
            CFRunLoopRun()
            releaseCheck.invalidate()
            CFRunLoopRemoveSource(loop, source, .commonModes)
        }
        thread.name = "HyperSpace keyboard"
        thread.qualityOfService = .userInteractive
        thread.start()
        ready.wait()
        guard Self.tapReceivesKeyEvents() else {
            stop()
            throw AppError.message("Enable Input Monitoring for HyperSpace in System Settings, then click Recheck permissions.")
        }
    }

    func stop() {
        lock.lock(); defer { lock.unlock() }
        releaseHyper(proxy: nil)
        // A forwarded key might still be down when the app is paused or quits.
        for code in forwarded {
            if let event = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: false) {
                event.flags = physicalFlags()
                event.setIntegerValueField(.eventSourceUserData, value: marker)
                event.post(tap: .cgSessionEventTap)
            }
        }
        forwarded.removeAll(); swallowed.removeAll()
        if let tap { CFMachPortInvalidate(tap) }
        if let runLoop { CFRunLoopStop(runLoop) }
        tap = nil; runLoop = nil
    }

    func resetHeldKeys() {
        lock.lock(); defer { lock.unlock() }
        releaseHyper(proxy: nil)
        swallowed.removeAll()
        forwarded.removeAll()
    }

    private func handle(proxy: CGEventTapProxy, type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        lock.lock(); defer { lock.unlock() }
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            releaseHyper(proxy: proxy)
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return Unmanaged.passUnretained(event)
        }
        if event.getIntegerValueField(.eventSourceUserData) == marker { return Unmanaged.passUnretained(event) }
        let code = UInt16(event.getIntegerValueField(.keyboardEventKeycode))
        if (type == .keyDown || type == .keyUp), code == KeyboardKey.hyperKey {
            if type == .keyDown && !held {
                held = true
                emitModifiers(down: true, proxy: proxy)
            } else if type == .keyUp { releaseHyper(proxy: proxy) }
            return nil
        }
        if type == .keyUp && swallowed.remove(code) != nil { return nil }
        if type == .keyUp { forwarded.remove(code) }
        if type == .keyDown, swallowed.contains(code) { return nil }
        if held && type == .keyDown && !recording, let binding = bindings[code] {
            swallowed.insert(code)
            if event.getIntegerValueField(.keyboardEventAutorepeat) == 0 {
                DispatchQueue.main.async { [weak self] in self?.onAction?(binding) }
            }
            return nil
        }
        if held && !recording {
            event.flags = event.flags.subtracting(.maskAlphaShift).union(Self.hyperFlags)
            if type == .keyDown { forwarded.insert(code) }
        }
        return Unmanaged.passUnretained(event)
    }

    private func physicalFlags() -> CGEventFlags {
        // Query actual physical modifier key states; synthetic flags are excluded.
        let keys: [(CGKeyCode, CGKeyCode, CGEventFlags)] = [(59, 62, .maskControl), (58, 61, .maskAlternate), (55, 54, .maskCommand), (56, 60, .maskShift)]
        var flags = CGEventSource.flagsState(.hidSystemState).subtracting(Self.hyperFlags).subtracting(.maskAlphaShift)
        for (left, right, flag) in keys where CGEventSource.keyState(.hidSystemState, key: left) || CGEventSource.keyState(.hidSystemState, key: right) { flags.insert(flag) }
        return flags
    }

    private func releaseHyper(proxy: CGEventTapProxy?) {
        guard held else { return }
        held = false
        emitModifiers(down: false, proxy: proxy)
    }

    private func emitModifiers(down: Bool, proxy: CGEventTapProxy?) {
        let modifiers: [(CGKeyCode, CGEventFlags)] = [(59, .maskControl), (58, .maskAlternate), (55, .maskCommand), (56, .maskShift)]
        var flags = physicalFlags()
        if !down { flags.formUnion(Self.hyperFlags) }
        let ordered = down ? modifiers : Array(modifiers.reversed())
        for (code, flag) in ordered {
            if down { flags.insert(flag) }
            else if !physicalFlags().contains(flag) { flags.remove(flag) }
            guard let event = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down) else { continue }
            event.type = .flagsChanged
            event.flags = flags
            event.setIntegerValueField(.eventSourceUserData, value: marker)
            if let proxy { event.tapPostEvent(proxy) }
            else { event.post(tap: .cgSessionEventTap) }
        }
    }
}

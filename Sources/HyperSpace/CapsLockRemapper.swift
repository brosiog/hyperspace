import Foundation
import Darwin
import IOKit
import IOKit.hid

struct HIDMapping: Codable, Equatable {
    var source: UInt64
    var destination: UInt64
    var dictionary: [String: UInt64] {
        ["HIDKeyboardModifierMappingSrc": source, "HIDKeyboardModifierMappingDst": destination]
    }
}

struct RemapRecovery: Codable {
    var ownerPID: Int32
    var keyboards: [KeyboardBackup]
}

struct KeyboardBackup: Codable {
    var matching: String?
    var originalCaps: [HIDMapping]
}

/// Edits only our Caps Lock mapping, preserving all other keyboard mappings.
/// A second, tiny instance restores Caps Lock if the main process is force-quit.
final class CapsLockRemapper {
    static let caps: UInt64 = 0x700000039
    static let f18: UInt64 = 0x70000006D
    static let ownMapping = HIDMapping(source: caps, destination: f18)
    static var recoveryURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("HyperSpace/remap-recovery.json")
    }
    private var watchdog: Process?
    private(set) var active = false

    static func readMappings(matching: String? = nil) throws -> [HIDMapping] {
        var arguments = ["property"]
        if let matching { arguments += ["--matching", matching] }
        let text = try command(arguments + ["--get", "UserKeyMapping"])
        // One physical keyboard is listed as an HID service AND an IOHIDUserDevice sharing
        // identical identifiers; only the service carries the mapping, so read services only.
        return try parseMappings(text, serviceIDs: matching == nil ? nil : try? serviceRegistryIDs(matching: matching!))
    }

    /// Registry IDs of HID event services (not their backing devices) matching `matching`.
    static func serviceRegistryIDs(matching: String) throws -> Set<UInt64> {
        let devices = try command(["list", "--matching", matching, "--ndjson"])
        var ids = Set<UInt64>()
        for line in devices.split(separator: "\n") {
            guard let data = String(line).data(using: .utf8),
                  let device = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  device["type"] as? String == "service",
                  let id = (device["IORegistryEntryID"] as? NSNumber)?.uint64Value else { continue }
            ids.insert(id)
        }
        return ids
    }

    static func parseMappings(_ text: String, serviceIDs: Set<UInt64>? = nil) throws -> [HIDMapping] {
        let output = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if output.isEmpty || output == "(null)" || output == "null" { return [] }
        if output.hasPrefix("RegistryID") {
            let expression = try NSRegularExpression(pattern: "(?m)^[0-9a-fA-F]+[ \\t]+UserKeyMapping[ \\t]+")
            let source = output as NSString
            let rows = expression.matches(in: output, range: NSRange(location: 0, length: source.length))
            var values: [[HIDMapping]] = []
            var serviceValues: [[HIDMapping]] = []
            for (index, row) in rows.enumerated() {
                let start = NSMaxRange(row.range)
                let end = index + 1 < rows.count ? rows[index + 1].range.location : source.length
                let parsed = try parseMappings(source.substring(with: NSRange(location: start, length: end - start)))
                values.append(parsed)
                let idText = source.substring(with: NSRange(location: row.range.location, length: row.range.length))
                    .split(whereSeparator: { $0 == " " || $0 == "\t" }).first.map(String.init) ?? ""
                if let serviceIDs, let id = UInt64(idText, radix: 16), serviceIDs.contains(id) { serviceValues.append(parsed) }
            }
            // Drop device-level rows when we know which rows are services.
            if !serviceValues.isEmpty { values = serviceValues }
            guard let first = values.first else { return [] }
            guard values.allSatisfy({ $0 == first }) else {
                throw AppError.message("Two keyboards with identical device identifiers have different remappings. Make their mappings match before enabling HyperSpace.")
            }
            return first
        }
        // hidutil uses OpenStep plist notation; some versions prefix the property name.
        let plist = output.hasPrefix("UserKeyMapping:") ? String(output.dropFirst("UserKeyMapping:".count)) : output
        guard let data = plist.data(using: .utf8),
              let objects = try PropertyListSerialization.propertyList(from: data, format: nil) as? [[String: Any]] else {
            throw AppError.message("Could not read existing keyboard mappings. Caps Lock was left unchanged.")
        }
        return try objects.map { item in
            func number(_ value: Any?) -> UInt64? {
                if let value = value as? NSNumber { return value.uint64Value }
                if let value = value as? String {
                    return value.lowercased().hasPrefix("0x") ? UInt64(value.dropFirst(2), radix: 16) : UInt64(value)
                }
                return nil
            }
            guard let source = number(item["HIDKeyboardModifierMappingSrc"]), let destination = number(item["HIDKeyboardModifierMappingDst"]) else {
                throw AppError.message("An existing keyboard mapping could not be read.")
            }
            return HIDMapping(source: source, destination: destination)
        }
    }

    static func writeMappings(_ mappings: [HIDMapping], matching: String? = nil) throws {
        let data = try JSONSerialization.data(withJSONObject: ["UserKeyMapping": mappings.map(\.dictionary)], options: [.sortedKeys])
        guard let json = String(data: data, encoding: .utf8) else { throw AppError.message("Could not encode keyboard mappings.") }
        var arguments = ["property"]
        if let matching { arguments += ["--matching", matching] }
        _ = try command(arguments + ["--set", json])
    }

    /// New macOS versions expose mappings per HID service. Match keyboard devices
    /// by Apple's documented identity fields, so each keeps its own other mappings.
    static func keyboardScopes() throws -> [String?] {
        let output = try command(["property", "--matching", "{\"PrimaryUsagePage\":1,\"PrimaryUsage\":6}", "--get", "UserKeyMapping"])
        guard output.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("RegistryID") else { return [nil] }
        let devices = try command(["list", "--matching", "{\"PrimaryUsagePage\":1,\"PrimaryUsage\":6}", "--ndjson"])
        var result: [String?] = []
        for line in devices.split(separator: "\n") {
            guard let data = String(line).data(using: .utf8),
                  let device = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  device["type"] as? String == "service" else { continue }
            var identity: [String: Any] = ["PrimaryUsagePage": 1, "PrimaryUsage": 6]
            for key in ["VendorID", "ProductID", "LocationID", "Transport"] { if let value = device[key] { identity[key] = value } }
            let json = try JSONSerialization.data(withJSONObject: identity, options: .sortedKeys)
            if let matching = String(data: json, encoding: .utf8), !result.contains(where: { $0 == matching }) { result.append(matching) }
        }
        return result
    }

    private static func command(_ arguments: [String]) throws -> String {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/hidutil")
        task.arguments = arguments
        let output = Pipe()
        task.standardOutput = output
        task.standardError = FileHandle.nullDevice
        try task.run()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        task.waitUntilExit()
        guard task.terminationStatus == 0 else { throw AppError.message("macOS could not update the Caps Lock mapping (hidutil \(task.terminationStatus)).") }
        return String(data: data, encoding: .utf8) ?? ""
    }

    func enable() throws {
        guard !active else { return }
        if FileManager.default.fileExists(atPath: Self.recoveryURL.path) {
            // A missing/corrupt file or one owned by a dead process is stale and must not block startup.
            if let recovery = try? JSONDecoder().decode(RemapRecovery.self, from: Data(contentsOf: Self.recoveryURL)),
               recovery.ownerPID != getpid(), kill(recovery.ownerPID, 0) == 0 {
                for keyboard in recovery.keyboards where (try? Self.readMappings(matching: keyboard.matching))?.contains(Self.ownMapping) == true {
                    throw AppError.message("Another HyperSpace instance is managing Caps Lock.")
                }
            }
            try Self.recover()
        }
        let scopes = try Self.keyboardScopes()
        guard !scopes.isEmpty else { throw AppError.message("Connect a keyboard, then enable HyperSpace.") }
        var originals: [(String?, [HIDMapping])] = []
        for matching in scopes {
            let original = try Self.readMappings(matching: matching)
            guard !original.contains(where: { $0.source != Self.caps && $0.destination == Self.f18 }) else {
                throw AppError.message("F18 is already used by another key remapping. Remove that mapping before enabling HyperSpace.")
            }
            originals.append((matching, original))
        }
        let recovery = RemapRecovery(ownerPID: getpid(), keyboards: originals.map { KeyboardBackup(matching: $0.0, originalCaps: $0.1.filter { $0.source == Self.caps }) })
        try FileManager.default.createDirectory(at: Self.recoveryURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(recovery).write(to: Self.recoveryURL, options: .atomic)
        do {
            for (matching, original) in originals {
                try Self.writeMappings(original.filter { $0.source != Self.caps } + [Self.ownMapping], matching: matching)
            }
            // Clear any latched Caps Lock state before the physical Caps Lock key stops toggling it.
            Self.clearCapsLockState()
            active = true
            let task = Process()
            task.executableURL = Bundle.main.executableURL
            task.arguments = ["--watchdog", String(getpid())]
            task.standardOutput = FileHandle.nullDevice
            task.standardError = FileHandle.nullDevice
            try task.run()
            watchdog = task
        } catch {
            try? Self.recover()
            active = false
            throw error
        }
    }

    func disable() throws {
        guard active else { return }
        try Self.recover()
        active = false
        if watchdog?.isRunning == true { watchdog?.terminate() }
        watchdog = nil
    }

    /// Removes a Caps Lock → F18 mapping left by a run that exited without restoring it.
    /// Skipped while a recovery file exists, because then HyperSpace still tracks the mapping.
    func clearOrphanedMapping() {
        guard !active, !FileManager.default.fileExists(atPath: Self.recoveryURL.path) else { return }
        for matching in (try? Self.keyboardScopes()) ?? [] {
            guard let mappings = try? Self.readMappings(matching: matching), mappings.contains(Self.ownMapping) else { continue }
            try? Self.writeMappings(mappings.filter { $0.source != Self.caps }, matching: matching)
        }
    }

    func checkAfterWake() throws {
        guard active else { return }
        var recovery = try JSONDecoder().decode(RemapRecovery.self, from: Data(contentsOf: Self.recoveryURL))
        for matching in try Self.keyboardScopes() {
            let mappings = try Self.readMappings(matching: matching)
            let caps = mappings.filter { $0.source == Self.caps }
            if !recovery.keyboards.contains(where: { $0.matching == matching }) {
                recovery.keyboards.append(KeyboardBackup(matching: matching, originalCaps: caps))
                try JSONEncoder().encode(recovery).write(to: Self.recoveryURL, options: .atomic)
                try Self.writeMappings(mappings.filter { $0.source != Self.caps } + [Self.ownMapping], matching: matching)
            } else if caps.isEmpty { try Self.writeMappings(mappings + [Self.ownMapping], matching: matching) }
            else if caps != [Self.ownMapping] {
                throw AppError.externalChange("Another utility changed Caps Lock. Pause that utility, then re-enable HyperSpace.")
            }
        }
    }

    static func restoredMappings(current: [HIDMapping], originalCaps: [HIDMapping]) -> [HIDMapping] {
        // Never overwrite a Caps Lock change another app made after ours.
        guard current.contains(ownMapping) else { return current }
        return current.filter { $0.source != caps } + originalCaps
    }

    static func recover() throws {
        guard FileManager.default.fileExists(atPath: recoveryURL.path) else { return }
        // Corrupt file: nothing trustworthy to restore; treat as absent.
        guard let saved = try? JSONDecoder().decode(RemapRecovery.self, from: Data(contentsOf: recoveryURL)) else {
            try? FileManager.default.removeItem(at: recoveryURL)
            return
        }
        for keyboard in saved.keyboards {
            // Offline keyboards or orphan entries can't be read; skip them rather than block.
            guard let current = try? readMappings(matching: keyboard.matching) else { continue }
            let restored = restoredMappings(current: current, originalCaps: keyboard.originalCaps)
            if restored != current { try writeMappings(restored, matching: keyboard.matching) }
        }
        try FileManager.default.removeItem(at: recoveryURL)
    }

    private static func clearCapsLockState() {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOHIDSystem"))
        guard service != IO_OBJECT_NULL else { return }
        defer { IOObjectRelease(service) }
        var connect: io_connect_t = 0
        guard IOServiceOpen(service, mach_task_self_, UInt32(kIOHIDParamConnectType), &connect) == KERN_SUCCESS else { return }
        defer { IOServiceClose(connect) }
        _ = IOHIDSetModifierLockState(connect, Int32(kIOHIDCapsLockState), false)
    }

    static func runWatchdog(parentPID: Int32) {
        while kill(parentPID, 0) == 0 {
            guard FileManager.default.fileExists(atPath: recoveryURL.path) else { return }
            Thread.sleep(forTimeInterval: 1)
        }
        // Re-read ownership to avoid racing a new main instance after a crash.
        if let data = try? Data(contentsOf: recoveryURL),
           let saved = try? JSONDecoder().decode(RemapRecovery.self, from: data), saved.ownerPID == parentPID {
            try? recover()
        }
    }
}

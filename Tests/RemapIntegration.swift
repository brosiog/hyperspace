// Run with scripts/test-remapping.sh. This performs a brief, reversible HID remap.
import Foundation
import Darwin

@main enum RemapIntegration {
    static func main() {
        if CommandLine.arguments.count == 3, CommandLine.arguments[1] == "--watchdog", let pid = Int32(CommandLine.arguments[2]) {
            CapsLockRemapper.runWatchdog(parentPID: pid)
            return
        }
        if CommandLine.arguments.contains("--crash-parent") {
            do {
                let remapper = CapsLockRemapper()
                try remapper.enable()
                kill(getpid(), SIGKILL)
            } catch { exit(2) }
            exit(3)
        }
        let remapper = CapsLockRemapper()
        do {
            let scopes = try CapsLockRemapper.keyboardScopes()
            let original = try scopes.map { try CapsLockRemapper.readMappings(matching: $0) }
            guard !scopes.isEmpty else { throw AppError.message("No keyboard was found.") }
            try remapper.enable()
            do {
                for scope in scopes {
                    guard try CapsLockRemapper.readMappings(matching: scope).contains(CapsLockRemapper.ownMapping) else {
                        throw AppError.message("The Caps Lock mapping did not reach the keyboard.")
                    }
                }
            } catch { try? remapper.disable(); throw error }
            try remapper.disable()
            let restored = try scopes.map { try CapsLockRemapper.readMappings(matching: $0) }
            guard restored == original else { throw AppError.message("The restored mappings differ from their original values.") }
            print("PASS: Caps Lock remapped on \(scopes.count) keyboard group(s), then restored exactly.")
            let crashing = Process()
            crashing.executableURL = Bundle.main.executableURL
            crashing.arguments = ["--crash-parent"]
            crashing.standardOutput = FileHandle.nullDevice
            crashing.standardError = FileHandle.nullDevice
            try crashing.run()
            crashing.waitUntilExit()
            guard crashing.terminationReason == .uncaughtSignal, crashing.terminationStatus == SIGKILL else {
                throw AppError.message("The crash-recovery test process did not reach its planned exit.")
            }
            let deadline = Date().addingTimeInterval(5)
            while FileManager.default.fileExists(atPath: CapsLockRemapper.recoveryURL.path), Date() < deadline {
                Thread.sleep(forTimeInterval: 0.1)
            }
            let afterCrash = try scopes.map { try CapsLockRemapper.readMappings(matching: $0) }
            guard afterCrash == original, !FileManager.default.fileExists(atPath: CapsLockRemapper.recoveryURL.path) else {
                try? CapsLockRemapper.recover()
                throw AppError.message("Crash recovery did not restore the keyboard within five seconds.")
            }
            print("PASS: Watchdog restored Caps Lock after its test parent was killed with SIGKILL.")
        } catch {
            try? remapper.disable()
            fputs("FAIL: \(error.localizedDescription)\n", stderr)
            exit(1)
        }
    }
}

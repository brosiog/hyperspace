import Foundation
import CoreGraphics

enum ActionKind: String, Codable, CaseIterable, Identifiable {
    case leftHalf, rightHalf, maximize, almostFull
    case topLeft, topRight, bottomLeft, bottomRight
    case minimize, restore, center, nextDisplay
    case openApp, focusApp, toggleApp, previousApp, hideApp, appleShortcut

    var id: String { rawValue }
    var title: String {
        switch self {
        case .leftHalf: return "Left half"
        case .rightHalf: return "Right half"
        case .maximize: return "Maximize"
        case .almostFull: return "Almost full"
        case .topLeft: return "Top left"
        case .topRight: return "Top right"
        case .bottomLeft: return "Bottom left"
        case .bottomRight: return "Bottom right"
        case .minimize: return "Minimize window"
        case .restore: return "Restore size"
        case .center: return "Center window"
        case .nextDisplay: return "Next display"
        case .openApp: return "Open or focus app"
        case .focusApp: return "Focus running app"
        case .toggleApp: return "Show / hide app"
        case .previousApp: return "Previous app"
        case .hideApp: return "Hide focused app"
        case .appleShortcut: return "Run Apple Shortcut"
        }
    }
    var symbol: String {
        switch self {
        case .openApp, .focusApp, .toggleApp: return "app.dashed"
        case .previousApp: return "arrow.left.arrow.right"
        case .hideApp: return "eye.slash"
        case .appleShortcut: return "square.stack.3d.up.fill"
        case .minimize: return "minus.square"
        case .restore: return "arrow.uturn.backward"
        case .nextDisplay: return "display.2"
        default: return "macwindow"
        }
    }
    var usesApp: Bool { [.openApp, .focusApp, .toggleApp].contains(self) }
    var needsTarget: Bool { usesApp || self == .appleShortcut }
    var isWindow: Bool { Self.windowActions.contains(self) }
    static let windowActions: [Self] = [.leftHalf, .rightHalf, .maximize, .almostFull, .topLeft, .topRight, .bottomLeft, .bottomRight, .minimize, .restore, .center, .nextDisplay]
    static let otherActions: [Self] = [.openApp, .focusApp, .toggleApp, .previousApp, .hideApp, .appleShortcut]
}

struct KeyBinding: Codable, Identifiable, Equatable {
    var id = UUID()
    var keyCode: UInt16
    var keyLabel: String
    var action: ActionKind
    var target = ""
    var targetName = ""
    var enabled = true

    var displayTitle: String { action.needsTarget && !targetName.isEmpty ? targetName : action.title }
    static let defaults: [Self] = [
        .init(keyCode: 0, keyLabel: "A", action: .leftHalf),
        .init(keyCode: 2, keyLabel: "D", action: .rightHalf),
        .init(keyCode: 13, keyLabel: "W", action: .maximize),
        .init(keyCode: 1, keyLabel: "S", action: .almostFull),
        .init(keyCode: 12, keyLabel: "Q", action: .topLeft),
        .init(keyCode: 14, keyLabel: "E", action: .topRight),
        .init(keyCode: 6, keyLabel: "Z", action: .bottomLeft),
        .init(keyCode: 8, keyLabel: "C", action: .bottomRight),
        .init(keyCode: 7, keyLabel: "X", action: .minimize),
        .init(keyCode: 15, keyLabel: "R", action: .restore),
        .init(keyCode: 9, keyLabel: "V", action: .center),
        .init(keyCode: 45, keyLabel: "N", action: .nextDisplay),
        .init(keyCode: 48, keyLabel: "Tab", action: .previousApp),
        .init(keyCode: 4, keyLabel: "H", action: .hideApp)
    ]
}

struct Configuration: Codable, Equatable {
    var version = 1
    var enabled = true
    var gap: Double = 8
    var almostFullScale: Double = 0.9
    var bindings = KeyBinding.defaults

    func validate() throws {
        guard version == 1 else { throw AppError.message("This settings file uses an unsupported version.") }
        guard gap.isFinite, (0...40).contains(gap), almostFullScale.isFinite, (0.6...0.98).contains(almostFullScale) else {
            throw AppError.message("Window spacing must be 0–40 points and Almost Full must be 60–98%.")
        }
        guard bindings.count <= 256, Set(bindings.map(\.id)).count == bindings.count else {
            throw AppError.message("The settings file has too many bindings or duplicate identifiers.")
        }
        var keys = Set<UInt16>()
        for binding in bindings {
            guard KeyboardKey.isRecordable(binding.keyCode), !binding.keyLabel.isEmpty else {
                throw AppError.message("A binding uses an unsupported key. Record a regular key, number, arrow, or function key.")
            }
            if binding.enabled && !keys.insert(binding.keyCode).inserted {
                throw AppError.message("Caps + \(binding.keyLabel) is assigned more than once.")
            }
            if binding.action.needsTarget && binding.target.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                throw AppError.message("\(binding.action.title) needs an application or Shortcut name.")
            }
            if binding.action.usesApp && (!binding.target.hasPrefix("/") || !binding.target.hasSuffix(".app")) {
                throw AppError.message("Choose an application bundle for \(binding.displayTitle).")
            }
        }
    }
}

enum AppError: LocalizedError {
    case message(String)
    /// A remapping problem a user must fix (e.g. another keyboard utility changed Caps Lock).
    /// Transient errors (hidutil failures, offline keyboards) stay `.message`.
    case externalChange(String)
    var errorDescription: String? {
        switch self {
        case .message(let text), .externalChange(let text): return text
        }
    }
}

/// Decides when a failed Caps Lock check may pause HyperSpace. Only another utility that keeps
/// changing Caps Lock pauses it; every other failure (hidutil errors, keyboards re-enumerating
/// at unlock, identical-keyboard mismatches) keeps HyperSpace enabled and simply retries.
struct RemapFailurePolicy {
    enum Decision: Equatable { case retry, pause }
    static let conflictLimit = 3
    private(set) var conflictStreak = 0

    mutating func record(_ error: Error) -> Decision {
        guard let error = error as? AppError, case .externalChange = error else {
            conflictStreak = 0
            return .retry
        }
        conflictStreak += 1
        return conflictStreak >= Self.conflictLimit ? .pause : .retry
    }

    mutating func reset() { conflictStreak = 0 }
}

enum KeyboardKey {
    static let hyperKey: UInt16 = 79 // F18, supplied by the Caps Lock HID remapping.
    static let modifierCodes: Set<UInt16> = [54, 55, 56, 57, 58, 59, 60, 61, 62, 63]
    static func isRecordable(_ code: UInt16) -> Bool { code < 128 && code != hyperKey && !modifierCodes.contains(code) }
    static func label(code: UInt16, characters: String?) -> String {
        let special: [UInt16: String] = [36: "Return", 48: "Tab", 49: "Space", 51: "Delete", 53: "Esc", 76: "Enter", 115: "Home", 119: "End", 116: "Page ↑", 121: "Page ↓", 117: "Forward delete", 123: "←", 124: "→", 125: "↓", 126: "↑", 122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6", 98: "F7", 100: "F8", 101: "F9", 109: "F10", 103: "F11", 111: "F12", 105: "F13", 107: "F14", 113: "F15", 106: "F16", 64: "F17", 80: "F19", 90: "F20"]
        if let result = special[code] { return result }
        if let characters, !characters.isEmpty, !characters.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) {
            return characters.uppercased()
        }
        return "Key \(code)"
    }
}

/// All layout calculations use Accessibility's top-left coordinate system.
enum WindowGeometry {
    static func frame(for action: ActionKind, visible: CGRect, current: CGRect, gap: Double, scale: Double) -> CGRect {
        let outer = visible.insetBy(dx: gap, dy: gap)
        let halfWidth = max(1, (outer.width - gap) / 2)
        let halfHeight = max(1, (outer.height - gap) / 2)
        switch action {
        case .leftHalf: return CGRect(x: outer.minX, y: outer.minY, width: halfWidth, height: outer.height)
        case .rightHalf: return CGRect(x: outer.maxX - halfWidth, y: outer.minY, width: halfWidth, height: outer.height)
        case .topLeft: return CGRect(x: outer.minX, y: outer.minY, width: halfWidth, height: halfHeight)
        case .topRight: return CGRect(x: outer.maxX - halfWidth, y: outer.minY, width: halfWidth, height: halfHeight)
        case .bottomLeft: return CGRect(x: outer.minX, y: outer.maxY - halfHeight, width: halfWidth, height: halfHeight)
        case .bottomRight: return CGRect(x: outer.maxX - halfWidth, y: outer.maxY - halfHeight, width: halfWidth, height: halfHeight)
        case .almostFull:
            let size = CGSize(width: outer.width * scale, height: outer.height * scale)
            return CGRect(x: outer.midX - size.width / 2, y: outer.midY - size.height / 2, width: size.width, height: size.height)
        case .center:
            let size = CGSize(width: min(current.width, outer.width), height: min(current.height, outer.height))
            return CGRect(x: outer.midX - size.width / 2, y: outer.midY - size.height / 2, width: size.width, height: size.height)
        default: return outer
        }
    }

    static func accessibilityRect(_ cocoaRect: CGRect, primaryHeight: CGFloat) -> CGRect {
        CGRect(x: cocoaRect.minX, y: primaryHeight - cocoaRect.maxY, width: cocoaRect.width, height: cocoaRect.height)
    }
    static func bestScreen(window: CGRect, screens: [CGRect]) -> Int? {
        screens.indices.max { lhs, rhs in
            let a = window.intersection(screens[lhs]), b = window.intersection(screens[rhs])
            return (a.isNull ? 0 : a.width * a.height) < (b.isNull ? 0 : b.width * b.height)
        }
    }
}

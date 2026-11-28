import Foundation
import CoreGraphics

protocol WindowFrameTransport {
    var enhancedUserInterface: Bool? { get }
    @discardableResult func setEnhancedUserInterface(_ enabled: Bool) -> Bool
    func readFrame() throws -> CGRect
    func setSize(_ size: CGSize) throws
    func setPosition(_ position: CGPoint) throws
}

/// Apply the final frame immediately, with animation-prone Accessibility mode
/// suspended. Correct display constraints without sleeping or polling so later
/// chords never wait behind an animation. Verify the frame before reporting success.
enum WindowFrameApplier {
    static func apply(_ target: CGRect, using window: WindowFrameTransport) throws {
        var actual = try window.readFrame()
        if matches(actual, target) { return }
        let restoreEnhancedUI = window.enhancedUserInterface == true && window.setEnhancedUserInterface(false)
        defer { if restoreEnhancedUI { window.setEnhancedUserInterface(true) } }

        for _ in 0..<2 {
            // The source display can constrain the initial resize. Move directly
            // to the destination, then correct its size and position if needed.
            if !matchesSize(actual.size, target.size) {
                try? window.setSize(target.size)
            }
            if !matchesPosition(actual.origin, target.origin) {
                try window.setPosition(target.origin)
            }
            actual = try window.readFrame()
            if !matchesSize(actual.size, target.size) {
                try window.setSize(target.size)
                actual = try window.readFrame()
            }
            if !matchesPosition(actual.origin, target.origin) {
                try window.setPosition(target.origin)
                actual = try window.readFrame()
            }
            if matches(actual, target) { return }
        }
        NSLog("HyperSpace window rejected frame: requested %@, actual %@", String(describing: target), String(describing: actual))
        if !matchesSize(actual.size, target.size) {
            throw AppError.message("This app did not accept the requested window size. Try a larger layout; some windows enforce a minimum size.")
        }
        throw AppError.message("This app did not finish moving its window. Try the binding again.")
    }

    static func matches(_ actual: CGRect, _ expected: CGRect) -> Bool {
        matchesSize(actual.size, expected.size) && matchesPosition(actual.origin, expected.origin)
    }
    private static func matchesSize(_ actual: CGSize, _ expected: CGSize) -> Bool {
        abs(actual.width - expected.width) <= 2 && abs(actual.height - expected.height) <= 2
    }
    private static func matchesPosition(_ actual: CGPoint, _ expected: CGPoint) -> Bool {
        abs(actual.x - expected.x) <= 2 && abs(actual.y - expected.y) <= 2
    }
}

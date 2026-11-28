import Foundation
import Testing
@testable import HyperSpace

@Suite struct WindowFrameApplierTests {
    private let target = CGRect(x: 8, y: 33, width: 708, height: 800)

    @Test func appliesSizeAndPositionImmediatelyWithoutPolling() throws {
        let window = SimulatedWindow(enhancedUI: nil)
        try WindowFrameApplier.apply(target, using: window)
        #expect(WindowFrameApplier.matches(window.frame, target))
        #expect(window.frameReads == 2)
        #expect(window.requests == ["size", "position"])
    }

    @Test func suppressesAnimatedResizingAndRestoresEnhancedUI() throws {
        let window = SimulatedWindow(enhancedUI: true)
        window.animated = true
        try WindowFrameApplier.apply(target, using: window)
        #expect(window.enhancedChanges == [false, true])
        #expect(window.enhancedUserInterface == true)
        #expect(WindowFrameApplier.matches(window.frame, target))
        #expect(window.frameReads == 2)
        #expect(window.requests == ["enhancedUI:false", "size", "position", "enhancedUI:true"])
    }

    @Test func rejectedSizeDoesNotReportSuccessAndRestoresEnhancedUI() {
        let window = SimulatedWindow(enhancedUI: true)
        window.ignoreSize = true
        #expect(throws: AppError.self) { try WindowFrameApplier.apply(target, using: window) }
        #expect(window.enhancedChanges == [false, true])
        #expect(window.frame.size != target.size)
        #expect(window.sizeRequests == 4)
        #expect(window.frameReads == 5)
    }

    @Test func retriesSizeAfterMovingToAnotherDisplay() throws {
        let window = SimulatedWindow(enhancedUI: false)
        window.ignoreFirstSize = true
        try WindowFrameApplier.apply(target, using: window)
        #expect(WindowFrameApplier.matches(window.frame, target))
        #expect(window.requests == ["size", "position", "size"])
        #expect(window.frameReads == 3)
        #expect(window.enhancedChanges.isEmpty)
    }

    @Test func retriesSizeRejectedOnSourceDisplayAfterMoving() throws {
        let window = SimulatedWindow(enhancedUI: nil)
        window.rejectFirstSize = true
        try WindowFrameApplier.apply(target, using: window)
        #expect(WindowFrameApplier.matches(window.frame, target))
        #expect(window.requests == ["size", "position", "size"])
    }

    @Test func correctsPositionChangedByAResize() throws {
        let window = SimulatedWindow(enhancedUI: nil)
        window.frame.origin = target.origin
        window.moveOnResize = true
        try WindowFrameApplier.apply(target, using: window)
        #expect(WindowFrameApplier.matches(window.frame, target))
        #expect(window.requests == ["size", "position"])
    }

    @Test func centerOnlyMovesWithoutResizing() throws {
        let window = SimulatedWindow(enhancedUI: nil)
        window.frame.size = target.size
        try WindowFrameApplier.apply(target, using: window)
        #expect(WindowFrameApplier.matches(window.frame, target))
        #expect(window.requests == ["position"])
        #expect(window.frameReads == 2)
    }

    @Test func rejectedPositionDoesNotReportSuccessOrPoll() {
        let window = SimulatedWindow(enhancedUI: nil)
        window.ignorePosition = true
        #expect(throws: AppError.self) { try WindowFrameApplier.apply(target, using: window) }
        #expect(window.frame.origin != target.origin)
        #expect(window.frameReads == 5)
    }

    @Test func restoresEnhancedUIWhenASetterFails() {
        let window = SimulatedWindow(enhancedUI: true)
        window.rejectPosition = true
        #expect(throws: AppError.self) { try WindowFrameApplier.apply(target, using: window) }
        #expect(window.enhancedChanges == [false, true])
    }

    @Test func restoresEnhancedUIWhenVerificationFails() {
        let window = SimulatedWindow(enhancedUI: true)
        window.rejectVerification = true
        #expect(throws: AppError.self) { try WindowFrameApplier.apply(target, using: window) }
        #expect(window.enhancedChanges == [false, true])
    }

    @Test func matchingFrameDoesNotTouchAccessibilityModeOrMoveAgain() throws {
        let window = SimulatedWindow(enhancedUI: true)
        window.frame = target
        try WindowFrameApplier.apply(target, using: window)
        #expect(window.enhancedChanges.isEmpty)
        #expect(window.requests.isEmpty)
        #expect(window.frameReads == 1)
    }
}

private final class SimulatedWindow: WindowFrameTransport {
    var frame = CGRect(x: 0, y: 25, width: 1400, height: 900)
    var enhancedUserInterface: Bool?
    var enhancedChanges: [Bool] = []
    var requests: [String] = []
    var frameReads = 0
    var animated = false
    var ignoreSize = false
    var ignoreFirstSize = false
    var rejectFirstSize = false
    var rejectPosition = false
    var ignorePosition = false
    var moveOnResize = false
    var rejectVerification = false
    var sizeRequests = 0

    init(enhancedUI: Bool?) { enhancedUserInterface = enhancedUI }
    func setEnhancedUserInterface(_ enabled: Bool) -> Bool {
        enhancedUserInterface = enabled
        enhancedChanges.append(enabled)
        requests.append("enhancedUI:\(enabled)")
        return true
    }
    func readFrame() throws -> CGRect {
        frameReads += 1
        if rejectVerification && frameReads > 1 { throw AppError.message("Window unavailable") }
        return frame
    }
    func setSize(_ size: CGSize) throws {
        sizeRequests += 1
        requests.append("size")
        if rejectFirstSize && sizeRequests == 1 { throw AppError.message("Size rejected on source display") }
        if ignoreSize || (ignoreFirstSize && sizeRequests == 1) { return }
        if animated && enhancedUserInterface != false { throw AppError.message("Resize would animate") }
        frame.size = size
        if moveOnResize { frame.origin = CGPoint(x: 100, y: 100) }
    }
    func setPosition(_ position: CGPoint) throws {
        requests.append("position")
        if rejectPosition { throw AppError.message("Position rejected") }
        if ignorePosition { return }
        frame.origin = position
    }
}

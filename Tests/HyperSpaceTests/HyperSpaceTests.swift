import Foundation
import CoreGraphics
import Testing
@testable import HyperSpace

@Suite struct HyperSpaceTests {
    private let visible = CGRect(x: -1440, y: 25, width: 1440, height: 875)
    private let current = CGRect(x: -1200, y: 100, width: 700, height: 600)

    @Test func testHalvesTileWithExactGapAndOuterMargin() {
        let left = WindowGeometry.frame(for: .leftHalf, visible: visible, current: current, gap: 8, scale: 0.9)
        let right = WindowGeometry.frame(for: .rightHalf, visible: visible, current: current, gap: 8, scale: 0.9)
        equal(left.minX, visible.minX + 8)
        equal(right.maxX, visible.maxX - 8)
        equal(right.minX - left.maxX, 8)
        equal(left.width, right.width)
        equal(left.height, visible.height - 16)
    }

    @Test func testAllCornersStayInsideVisibleDisplayWithoutOverlap() {
        let actions: [ActionKind] = [.topLeft, .topRight, .bottomLeft, .bottomRight]
        let frames = actions.map { WindowGeometry.frame(for: $0, visible: visible, current: current, gap: 10, scale: 0.9) }
        for frame in frames { isTrue(visible.contains(frame)) }
        for first in frames.indices {
            for second in frames.indices where second > first { isFalse(frames[first].intersects(frames[second])) }
        }
        equal(frames[2].minY - frames[0].maxY, 10)
        equal(frames[1].minX - frames[0].maxX, 10)
    }

    @Test func testAlmostFullIsCenteredAndLeavesBackground() {
        let result = WindowGeometry.frame(for: .almostFull, visible: visible, current: current, gap: 0, scale: 0.9)
        equal(result.midX, visible.midX)
        equal(result.midY, visible.midY)
        equal(result.width, visible.width * 0.9)
        equal(result.height, visible.height * 0.9)
        isTrue(visible.contains(result))
        lessThan(result.width, visible.width)
    }

    @Test func testMaximizeUsesAvailableDesktopWithoutNativeFullScreen() {
        equal(WindowGeometry.frame(for: .maximize, visible: visible, current: current, gap: 0, scale: 0.9), visible)
    }

    @Test func testScreenCoordinateConversionForStackedAndNegativeDisplays() {
        equal(WindowGeometry.accessibilityRect(CGRect(x: -1440, y: 900, width: 1440, height: 900), primaryHeight: 900),
                       CGRect(x: -1440, y: -900, width: 1440, height: 900))
        equal(WindowGeometry.accessibilityRect(CGRect(x: 0, y: -1080, width: 1920, height: 1080), primaryHeight: 900).minY, 900)
    }

    @Test func testScreenSelectionUsesLargestWindowOverlap() {
        let screens = [CGRect(x: 0, y: 0, width: 1440, height: 900), visible]
        equal(WindowGeometry.bestScreen(window: current, screens: screens), 1)
        isNil(WindowGeometry.bestScreen(window: current, screens: []))
    }

    @Test func testCenterClampsOversizedWindows() {
        let huge = CGRect(x: -5000, y: 0, width: 5000, height: 4000)
        let centered = WindowGeometry.frame(for: .center, visible: visible, current: huge, gap: 8, scale: 0.9)
        isTrue(visible.contains(centered))
        equal(centered.midX, visible.midX)
    }

    @Test func testDefaultConfigurationAndRoundTrip() throws {
        let config = Configuration()
        try config.validate()
        let decoded = try JSONDecoder().decode(Configuration.self, from: JSONEncoder().encode(config))
        equal(config, decoded)
        equal(config.bindings.first(where: { $0.keyCode == 0 })?.action, .leftHalf)
        equal(config.bindings.first(where: { $0.keyCode == 2 })?.action, .rightHalf)
    }

    @Test func testDuplicateEnabledKeysRejectedButDisabledKeysAllowed() throws {
        var config = Configuration()
        config.bindings.append(KeyBinding(keyCode: 0, keyLabel: "A", action: .hideApp))
        throwsError(try config.validate())
        config.bindings[config.bindings.count - 1].enabled = false
        doesNotThrow(try config.validate())
    }

    @Test func testInvalidConfigurationFailsBeforeApplying() {
        var config = Configuration()
        config.almostFullScale = .nan
        throwsError(try config.validate())
        config = Configuration(); config.gap = -1
        throwsError(try config.validate())
        config = Configuration(); config.version = 2
        throwsError(try config.validate())
        config = Configuration(); config.bindings[0].keyCode = KeyboardKey.hyperKey
        throwsError(try config.validate())
        config = Configuration(); config.bindings[0].keyCode = 55
        throwsError(try config.validate())
        config = Configuration(); config.bindings[0].action = .appleShortcut
        throwsError(try config.validate())
    }

    @Test func testRestorePreservesUnrelatedMappingsAndOriginalCapsMapping() {
        let other = HIDMapping(source: 0x700000004, destination: 0x700000005)
        let changedOther = HIDMapping(source: 0x700000006, destination: 0x700000007)
        let originalCaps = HIDMapping(source: CapsLockRemapper.caps, destination: 0x700000029)
        let restored = CapsLockRemapper.restoredMappings(current: [other, changedOther, CapsLockRemapper.ownMapping], originalCaps: [originalCaps])
        equal(restored, [other, changedOther, originalCaps])
    }

    @Test func testHIDOutputParsesOpenStepAndNullWithoutLosingMappings() throws {
        let output = "UserKeyMapping:( { HIDKeyboardModifierMappingSrc = 30064771129; HIDKeyboardModifierMappingDst = 30064771181; } )"
        try equal(try CapsLockRemapper.parseMappings(output), [CapsLockRemapper.ownMapping])
        try equal(try CapsLockRemapper.parseMappings("(null)\n"), [])
        try equal(try CapsLockRemapper.parseMappings("( )"), [])
        throwsError(try CapsLockRemapper.parseMappings("unrecognized output"))
    }

    @Test func testModernPerKeyboardHIDOutput() throws {
        try equal(try CapsLockRemapper.parseMappings("RegistryID  Key Value\n100000a05 UserKeyMapping (null)"), [])
        let table = "RegistryID Key Value\n100000a05 UserKeyMapping ( { HIDKeyboardModifierMappingSrc = 30064771129; HIDKeyboardModifierMappingDst = 30064771181; } )\n"
        try equal(try CapsLockRemapper.parseMappings(table), [CapsLockRemapper.ownMapping])
        throwsError(try CapsLockRemapper.parseMappings(table + "100000a06 UserKeyMapping (null)"))
    }

    @Test func testServiceAndDeviceRowsOfOneKeyboardAreNotTwoKeyboards() throws {
        let table = "RegistryID Key Value\n100000a05 UserKeyMapping ( { HIDKeyboardModifierMappingSrc = 30064771129; HIDKeyboardModifierMappingDst = 30064771181; } )\n100000a06 UserKeyMapping (null)"
        try equal(try CapsLockRemapper.parseMappings(table, serviceIDs: [0x100000a05]), [CapsLockRemapper.ownMapping])
        throwsError(try CapsLockRemapper.parseMappings(table))
    }

    @Test func testRestoreNeverOverwritesCapsMappingChangedByAnotherApp() {
        let foreignCaps = HIDMapping(source: CapsLockRemapper.caps, destination: 0x7000000E0)
        equal(CapsLockRemapper.restoredMappings(current: [foreignCaps], originalCaps: []), [foreignCaps])
        equal(CapsLockRemapper.restoredMappings(current: [CapsLockRemapper.ownMapping], originalCaps: []), [])
    }

    @Test func testArbitraryNumberArrowAndFunctionKeysCanBeRecorded() {
        for code: UInt16 in [18, 19, 20, 49, 48, 36, 53, 123, 124, 125, 126, 122] { isTrue(KeyboardKey.isRecordable(code)) }
        for code: UInt16 in [54, 55, 56, 57, 58, 59, 60, 61, 62, 63, 79, 255] { isFalse(KeyboardKey.isRecordable(code)) }
        equal(KeyboardKey.label(code: 123, characters: nil), "←")
        equal(KeyboardKey.label(code: 18, characters: "1"), "1")
    }

    @Test func testEventTapVerificationRejectsStrippedKeyEvents() {
        let stripped = CGEventTapInformation(eventTapID: 1, tapPoint: .cgSessionEventTap, options: .defaultTap,
                                             eventsOfInterest: 0x0e4010fe, tappingProcess: 42, processBeingTapped: 0,
                                             enabled: true, minUsecLatency: 0, avgUsecLatency: 0, maxUsecLatency: 0)
        isFalse(HyperKeyEngine.tapContainsKeyEvents([stripped], pid: 42))
        let complete = CGEventTapInformation(eventTapID: 2, tapPoint: .cgSessionEventTap, options: .defaultTap,
                                             eventsOfInterest: 0x0e401cfe, tappingProcess: 42, processBeingTapped: 0,
                                             enabled: true, minUsecLatency: 0, avgUsecLatency: 0, maxUsecLatency: 0)
        isTrue(HyperKeyEngine.tapContainsKeyEvents([complete], pid: 42))
    }
}

private func equal<T: Equatable>(_ a: @autoclosure () throws -> T, _ b: @autoclosure () throws -> T, sourceLocation: SourceLocation = #_sourceLocation) rethrows {
    #expect(try a() == b(), sourceLocation: sourceLocation)
}
private func lessThan<T: Comparable>(_ a: T, _ b: T, sourceLocation: SourceLocation = #_sourceLocation) {
    #expect(a < b, sourceLocation: sourceLocation)
}
private func isTrue(_ value: Bool, sourceLocation: SourceLocation = #_sourceLocation) { #expect(value, sourceLocation: sourceLocation) }
private func isFalse(_ value: Bool, sourceLocation: SourceLocation = #_sourceLocation) { #expect(!value, sourceLocation: sourceLocation) }
private func isNil<T>(_ value: T?, sourceLocation: SourceLocation = #_sourceLocation) { #expect(value == nil, sourceLocation: sourceLocation) }
private func throwsError<T>(_ value: @autoclosure () throws -> T, sourceLocation: SourceLocation = #_sourceLocation) {
    #expect(throws: (any Error).self, sourceLocation: sourceLocation) { try value() }
}
private func doesNotThrow<T>(_ value: @autoclosure () throws -> T, sourceLocation: SourceLocation = #_sourceLocation) {
    #expect(throws: Never.self, sourceLocation: sourceLocation) { try value() }
}

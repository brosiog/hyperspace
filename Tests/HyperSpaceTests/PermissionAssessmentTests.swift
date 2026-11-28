import Testing
@testable import HyperSpace

@Suite struct PermissionAssessmentTests {
    @Test func anAuthorizedFilterIsUsableWhenListenOnlyPreflightIsFalse() {
        let permissions = PermissionAssessment(accessibility: true, inputMonitoring: false, eventTapAvailable: true)
        #expect(permissions.ready)
        #expect(permissions.keyboardStatus == "Available")
    }
    @Test func inputMonitoringAloneDoesNotAuthorizeWindowControl() {
        #expect(!PermissionAssessment(accessibility: false, inputMonitoring: true, eventTapAvailable: true).ready)
    }
    @Test func aFailedFilterIsNotPresentedAsWorking() {
        let permissions = PermissionAssessment(accessibility: true, inputMonitoring: true, eventTapAvailable: false)
        #expect(!permissions.ready)
        #expect(permissions.keyboardStatus == "Restart or renew access")
    }
    @Test func missingPermissionsDoNotClaimSuccess() {
        let permissions = PermissionAssessment(accessibility: false, inputMonitoring: false, eventTapAvailable: false)
        #expect(!permissions.ready)
        #expect(permissions.keyboardStatus == "Not available")
    }
}

import Foundation

struct PermissionAssessment: Equatable {
    let accessibility: Bool
    let inputMonitoring: Bool
    let eventTapAvailable: Bool

    // The active filter can be authorized through Accessibility. The separate
    // listen-only preflight must not veto a filter that macOS actually permits.
    var ready: Bool { accessibility && eventTapAvailable }
    var keyboardStatus: String {
        if eventTapAvailable { return "Available" }
        return inputMonitoring ? "Restart or renew access" : "Not available"
    }
}

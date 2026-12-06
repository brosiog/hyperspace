import Testing
@testable import HyperSpace

@Suite struct RemapFailurePolicyTests {
    @Test func transientFailuresNeverPauseHyperSpace() {
        var policy = RemapFailurePolicy()
        for _ in 0..<100 {
            #expect(policy.record(AppError.message("macOS could not update the Caps Lock mapping (hidutil 1).")) == .retry)
        }
    }

    @Test func persistentConflictPausesOnlyAfterTheLimit() {
        var policy = RemapFailurePolicy()
        let conflict = AppError.externalChange("Another utility changed Caps Lock.")
        #expect(policy.record(conflict) == .retry)
        #expect(policy.record(conflict) == .retry)
        #expect(policy.record(conflict) == .pause)
    }

    @Test func transientFailureBetweenConflictsResetsTheStreak() {
        var policy = RemapFailurePolicy()
        let conflict = AppError.externalChange("Another utility changed Caps Lock.")
        _ = policy.record(conflict)
        _ = policy.record(conflict)
        #expect(policy.record(AppError.message("transient")) == .retry)
        #expect(policy.conflictStreak == 0)
        #expect(policy.record(conflict) == .retry)
    }

    @Test func resetClearsTheStreak() {
        var policy = RemapFailurePolicy()
        let conflict = AppError.externalChange("x")
        _ = policy.record(conflict)
        _ = policy.record(conflict)
        policy.reset()
        #expect(policy.record(conflict) == .retry)
    }
}

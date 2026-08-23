import Testing
@testable import XiaomiRemoteBridgeMac

@Suite("System sleep lifecycle")
struct SystemSleepLifecycleTests {
    @Test func resumesOnlyOneMatchingSuspension() {
        var lifecycle = SystemSleepLifecycle()

        let firstResume = lifecycle.resume()
        let firstSuspend = lifecycle.suspend()
        let duplicateSuspend = lifecycle.suspend()
        let matchingResume = lifecycle.resume()
        let duplicateResume = lifecycle.resume()

        #expect(!firstResume)
        #expect(firstSuspend)
        #expect(!duplicateSuspend)
        #expect(matchingResume)
        #expect(!duplicateResume)
    }
}

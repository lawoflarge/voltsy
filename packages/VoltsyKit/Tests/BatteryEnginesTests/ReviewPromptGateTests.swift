// Tests/BatteryEnginesTests/ReviewPromptGateTests.swift
import Foundation
import Testing
@testable import BatteryEngines

@Suite("ReviewPromptGate")
struct ReviewPromptGateTests {
    private let start = ContinuousClock.now
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    @Test("Launch, a quick peek, and a duplicate dismissal do not count")
    func requiresOneReadPerDismissal() {
        var gate = ReviewPromptGate()
        #expect(gate.finish(isIdle: true, at: start) == .ignore)
        gate.begin(afterInterstitial: false, at: start)
        #expect(gate.finish(isIdle: true, at: start + .seconds(2)) == .ignore)
        gate.begin(afterInterstitial: false, at: start)
        #expect(gate.finish(isIdle: true, at: start + .seconds(3)) == .eligible)
        #expect(gate.finish(isIdle: true, at: start + .seconds(4)) == .ignore)
    }

    @Test("Interruptions and a busy Home screen discard the visit")
    func noDeferredRequests() {
        var gate = ReviewPromptGate()
        gate.begin(afterInterstitial: false, at: start)
        gate.cancel()
        #expect(gate.finish(isIdle: true, at: start + .seconds(4)) == .ignore)
        gate.begin(afterInterstitial: false, at: start)
        #expect(gate.finish(isIdle: false, at: start + .seconds(4)) == .ignore)
        #expect(gate.finish(isIdle: true, at: start + .seconds(5)) == .ignore)
    }

    @Test("A recap after a full-screen ad can count but cannot prompt")
    func adBeforeRecap() {
        var gate = ReviewPromptGate()
        gate.begin(afterInterstitial: true, at: start)
        #expect(gate.finish(isIdle: true, at: start + .seconds(4)) == .countOnly)
    }

    @Test("An in-app banner presentation invalidates this entire recap, even if it reappears")
    func bannerCoversRecap() {
        var gate = ReviewPromptGate()
        gate.begin(afterInterstitial: false, at: start)
        gate.cancel() // bannerViewWillPresentScreen can leave the scene active.
        gate.begin(afterInterstitial: false, at: start + .seconds(30))
        #expect(gate.finish(isIdle: true, at: start + .seconds(35)) == .ignore)
        gate.begin(afterInterstitial: false, at: start + .seconds(40))
        #expect(gate.finish(isIdle: true, at: start + .seconds(45)) == .eligible)
    }

    @Test("An undated legacy attempt starts only one cooldown", arguments: [3, 7, 30])
    func priorMilestone(milestone: Int) throws {
        let suite = "Voltsy.review.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        #expect(ReviewPromptGate.legacyCooldownEnd(in: defaults, now: now) == .distantPast)
        defaults.set(milestone, forKey: "voltsy.review.lastMilestone")
        let end = ReviewPromptGate.legacyCooldownEnd(in: defaults, now: now)
        #expect(end == now.addingTimeInterval(125 * 86_400))
        #expect(ReviewPromptGate.legacyCooldownEnd(in: defaults, now: now.addingTimeInterval(1)) == end)
        var gate = ReviewPromptGate(eligibleFrom: end)
        gate.begin(afterInterstitial: false, at: start)
        #expect(gate.finish(isIdle: true, at: start + .seconds(4), now: end.addingTimeInterval(-1)) == .ignore)
        gate.begin(afterInterstitial: false, at: start)
        #expect(gate.finish(isIdle: true, at: start + .seconds(4), now: end) == .eligible)
    }
}

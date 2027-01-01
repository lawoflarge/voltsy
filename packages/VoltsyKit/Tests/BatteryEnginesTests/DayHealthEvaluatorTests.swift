// Tests/BatteryEnginesTests/DayHealthEvaluatorTests.swift
import Testing
import Foundation
import VoltsyCore
@testable import BatteryEngines

@Suite("DayHealthEvaluator")
struct DayHealthEvaluatorTests {
    private let t0 = Date(timeIntervalSince1970: 1_700_000_000)
    private func s(_ m: Double, _ l: Double, _ st: BatteryChargeState,
                   _ th: ThermalLevel = .nominal) -> BatterySample {
        BatterySample(timestamp: t0.addingTimeInterval(m * 60), level: l,
                      state: st, lowPowerMode: false, thermal: th)
    }

    @Test("a balanced day with no abuse is healthy")
    func healthy() {
        let day = [s(0, 0.80, .unplugged), s(120, 0.40, .unplugged),
                   s(130, 0.40, .charging), s(240, 0.80, .charging)]
        let h = DayHealthEvaluator.evaluate(daySamples: day)
        #expect(h.isHealthy)
        #expect(h.reasons.isEmpty)
    }

    @Test("draining to empty is unhealthy")
    func empty() {
        let h = DayHealthEvaluator.evaluate(daySamples: [s(0, 0.30, .unplugged), s(60, 0.01, .unplugged)])
        #expect(!h.isHealthy)
        #expect(h.reasons.contains(.drainedToEmpty))
    }

    @Test("unplugging between two full readings interrupts full time")
    func interruptedFull() {
        let readings = [s(0, 1.0, .full), s(15, 0.93, .unplugged), s(240, 1.0, .full)]
        #expect(DayHealthEvaluator.evaluate(daySamples: readings).isHealthy)
    }

    @Test("full intervals accumulate across the day, excluding the time before they start")
    func totalFullTime() {
        let day = [s(0, 1.0, .full), s(90, 1.0, .full), s(91, 0.97, .unplugged),
                   s(200, 1.0, .full), s(289, 1.0, .full)]
        #expect(DayHealthEvaluator.evaluate(daySamples: day).isHealthy)
        #expect(DayHealthEvaluator.evaluate(daySamples: day + [s(290, 1.0, .full)]).reasons == [.longFullDwell])
    }

    @Test("a single high temperature reading does not establish a prolonged interval")
    func firstHotReading() {
        let day = [s(0, 0.5, .unplugged, .nominal), s(40, 0.45, .unplugged, .critical)]
        #expect(DayHealthEvaluator.evaluate(daySamples: day).isHealthy)
        #expect(DayHealthEvaluator.evaluate(daySamples: day + [s(69, 0.4, .unplugged, .serious)]).isHealthy)
        #expect(DayHealthEvaluator.evaluate(daySamples: day + [s(70, 0.4, .unplugged, .serious)]).reasons
                == [.prolongedOverheating])
    }

    @Test("simultaneous conflicting readings cannot start or finish a long interval")
    func ambiguousTimes() {
        let start = s(0, 1, .full, .serious)
        let end = s(240, 1, .full, .critical)
        let earlier = s(0, 0.9, .unplugged)
        let later = s(240, 0.9, .unplugged)
        for day in [[start, earlier, end], [earlier, start, end], [start, later, end], [start, end, later]] {
            #expect(DayHealthEvaluator.evaluate(daySamples: day).isHealthy)
            #expect(SessionEngine.minutesAtFull(from: day) == 0)
        }
        #expect(SessionEngine.minutesAtFull(from: [start, start, end, end]) == 240)
        let withGap = [start, s(60, -1.0, .unplugged), end]
        #expect(DayHealthEvaluator.evaluate(daySamples: withGap).isHealthy)
        let agreed = DayHealthEvaluator.evaluate(daySamples: [start, start, end, end])
        #expect(agreed.reasons == [.longFullDwell, .prolongedOverheating])
    }

    @Test("hours sitting at 100% is unhealthy")
    func fullDwell() {
        let h = DayHealthEvaluator.evaluate(daySamples: [s(0, 1.0, .full), s(240, 1.0, .full)])
        #expect(h.reasons.contains(.longFullDwell))
    }

    @Test("prolonged overheating is unhealthy")
    func overheat() {
        let h = DayHealthEvaluator.evaluate(daySamples: [s(0, 0.5, .unplugged, .serious),
                                                         s(40, 0.45, .unplugged, .critical)])
        #expect(h.reasons.contains(.prolongedOverheating))
    }
}

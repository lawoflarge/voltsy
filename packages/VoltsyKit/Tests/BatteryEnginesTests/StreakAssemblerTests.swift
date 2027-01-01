// Tests/BatteryEnginesTests/StreakAssemblerTests.swift
import Testing
import Foundation
import VoltsyCore
@testable import BatteryEngines

@Suite("StreakAssembler")
struct StreakAssemblerTests {
    private var utc: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }
    private func at(_ y: Int, _ mo: Int, _ d: Int, _ h: Int) -> Date {
        utc.date(from: DateComponents(year: y, month: mo, day: d, hour: h))!
    }
    private func s(_ date: Date, _ l: Double, _ st: BatteryChargeState) -> BatterySample {
        BatterySample(timestamp: date, level: l, state: st, lowPowerMode: false, thermal: .nominal)
    }

    @Test("groups by calendar day and flags the bad day, oldest first")
    func grouping() {
        let samples = [
            s(at(2024, 1, 1, 9), 0.80, .unplugged), s(at(2024, 1, 1, 12), 0.45, .unplugged),   // healthy
            s(at(2024, 1, 2, 9), 0.20, .unplugged), s(at(2024, 1, 2, 12), 0.01, .unplugged),   // drained -> bad
            s(at(2024, 1, 3, 9), 0.70, .unplugged), s(at(2024, 1, 3, 12), 0.40, .unplugged),   // healthy
        ]
        #expect(StreakAssembler.dayOutcomes(from: samples, calendar: utc) == [true, false, true])
    }

    @Test("the first full reading after time away preserves the free weekly freeze")
    func firstFullReading() throws {
        let date = at(2026, 6, 1, 0)
        let samples = [s(at(2026, 6, 1, 12), 1.0, .full),
                       s(at(2026, 6, 1, 8), 0.50, .unplugged)]
        let healthy = try #require(StreakAssembler.dayOutcomes(from: samples, calendar: utc).first)
        let previous = StreakProgress(currentStreak: 2, longestStreak: 2, tokens: 1,
                                      lastRefillWeek: 0, lastFinalizedDay: nil, lastDayFrozen: false)
        let result = StreakLedgerEngine.advance(previous, completedDays: [(day: date, healthy: healthy)],
                                                capacity: 1, calendar: utc)
        #expect(result.currentStreak == 3)
        #expect(result.tokens == 1)
        #expect(!result.lastDayFrozen)
    }

    @Test("a missing level does not erase the unplugged reading between two full readings")
    func preservesInterruptions() {
        let start = s(at(2026, 6, 1, 8), 1.0, .full)
        let end = s(at(2026, 6, 1, 12), 1.0, .full)
        let breakInCharge = s(at(2026, 6, 1, 9), -1, .unplugged)
        let day = [end, breakInCharge, start]
        #expect(StreakAssembler.dayOutcomes(from: day, calendar: utc) == [true])
        #expect(DayHealthEvaluator.evaluate(daySamples: day).reasons.isEmpty)
    }

    @Test("empty input yields no outcomes")
    func emptyInput() {
        #expect(StreakAssembler.dayOutcomes(from: [], calendar: utc).isEmpty)
    }

    @Test("a day with only unknown-level samples is skipped (no data, not a streak day)")
    func skipsNoDataDays() {
        let samples = [
            s(at(2024, 1, 1, 9), 0.80, .unplugged),   // real healthy day
            s(at(2024, 1, 2, 9), -1, .unknown),       // unknown-only day -> skipped
        ]
        #expect(StreakAssembler.dayOutcomes(from: samples, calendar: utc) == [true])
    }
}

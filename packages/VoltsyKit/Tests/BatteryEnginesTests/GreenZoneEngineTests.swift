import Testing
import Foundation
import VoltsyCore
@testable import BatteryEngines

@Suite("GreenZoneEngine")
struct GreenZoneEngineTests {
    private func s(_ l: Double) -> BatterySample {
        BatterySample(timestamp: Date(timeIntervalSince1970: 1_700_000_000), level: l,
                      state: .unplugged, lowPowerMode: false, thermal: .nominal)
    }
    @Test func allInZoneIsFull() {
        #expect(GreenZoneEngine.greenShare(daySamples: [s(0.3), s(0.5), s(0.8)]) == 1.0)
    }
    @Test func halfInZone() {
        #expect(GreenZoneEngine.greenShare(daySamples: [s(0.5), s(0.95)]) == 0.5)
    }
    @Test func boundsAreInclusive() {
        #expect(GreenZoneEngine.greenShare(daySamples: [s(0.20), s(0.80)]) == 1.0)
    }
    @Test func devicePrecisionBoundsApplyToBothRingAndRecap() {
        let low: Float = 0.20
        let high: Float = 0.80
        let cases: [(Float, Double)] = [
            (low.nextDown, 0), (low, 1), (low.nextUp, 1),
            (high.nextDown, 1), (high, 1), (high.nextUp, 0),
        ]
        for (reading, expected) in cases {
            let sample = s(Double(reading))
            #expect(GreenZoneEngine.greenShare(daySamples: [sample]) == expected)
            #expect(GreenZoneEngine.weeklyGreenShare(samples: [sample], through: sample.timestamp) == expected)
        }
    }
    @Test func emptyOrUnknownIsZero() {
        #expect(GreenZoneEngine.greenShare(daySamples: []) == 0.0)
        #expect(GreenZoneEngine.greenShare(daySamples: [s(-1)]) == 0.0)
    }
    @Test func weeklyAveragesPerDayWithData() {
        var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!
        let d1 = Date(timeIntervalSince1970: 1_700_000_000)
        let d2 = d1.addingTimeInterval(60 * 60 * 24)
        func at(_ t: Date, _ l: Double) -> BatterySample {
            BatterySample(timestamp: t, level: l, state: .unplugged, lowPowerMode: false, thermal: .nominal)
        }
        let samples = [at(d1, 0.5), at(d1, 0.6), at(d2, 0.95)]
        #expect(GreenZoneEngine.weeklyGreenShare(samples: samples, through: d2, calendar: c) == 0.5)
    }

    @Test func recapUsesSevenLocalDatesAcrossDaylightSavingTime() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Europe/Berlin"))
        func at(_ day: Int, _ hour: Int, _ level: Double) throws -> BatterySample {
            let components = DateComponents(year: 2026, month: 3, day: day, hour: hour)
            let time = try #require(calendar.date(from: components))
            return BatterySample(timestamp: time, level: level, state: .unplugged,
                                 lowPowerMode: false, thermal: .nominal)
        }
        let now = try at(31, 12, 0.95)
        let samples = try [at(24, 23, 0.4), at(25, 0, 0.5), at(27, 8, -1), now, at(31, 13, 0.6)]
        let share = GreenZoneEngine.weeklyGreenShare(samples: samples, through: now.timestamp, calendar: calendar)
        #expect(share == 0.5)
        #expect(GreenZoneEngine.weeklyGreenShare(samples: [now], through: now.timestamp, calendar: calendar) == 0)
        let missing = try [at(24, 23, 0.4), at(29, 8, -1)]
        #expect(GreenZoneEngine.weeklyGreenShare(samples: missing, through: now.timestamp, calendar: calendar) == nil)
    }
}

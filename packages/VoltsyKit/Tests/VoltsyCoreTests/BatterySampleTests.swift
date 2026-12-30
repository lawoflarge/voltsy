// Tests/VoltsyCoreTests/BatterySampleTests.swift
import Testing
import Foundation
@testable import VoltsyCore

@Suite("BatterySample")
struct BatterySampleTests {
    @Test("percent rounds the 0...1 level to a whole number")
    func percentRounds() {
        let s = BatterySample(timestamp: Date(timeIntervalSince1970: 0), level: 0.474,
                              state: .unplugged, lowPowerMode: false, thermal: .nominal)
        #expect(s.percent == 47)
    }

    @Test("isLevelKnown is false for the -1 sentinel")
    func unknownLevel() {
        let s = BatterySample(timestamp: Date(timeIntervalSince1970: 0), level: -1,
                              state: .unknown, lowPowerMode: false, thermal: .nominal)
        #expect(s.isLevelKnown == false)
        #expect(s.percent == 0)
    }

    @Test func onlyRealChangesOrANewDayNeedAnotherReading() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        func reading(_ seconds: TimeInterval = 30, _ level: Double = 0.6,
                     state: BatteryChargeState = .unplugged, low: Bool = false,
                     thermal: ThermalLevel = .nominal) -> BatterySample {
            BatterySample(timestamp: Date(timeIntervalSince1970: seconds), level: level,
                          state: state, lowPowerMode: low, thermal: thermal)
        }
        let first = reading(0)
        #expect(!reading().shouldRecord(after: first, calendar: calendar))
        #expect(!reading(86_399).shouldRecord(after: first, calendar: calendar))
        for changed in [reading(86_400), reading(30, 0.65), reading(state: .charging),
                        reading(low: true), reading(thermal: .serious)] {
            #expect(changed.shouldRecord(after: first, calendar: calendar))
        }
        for unavailable in [-1, Double.nan, 1.01, .infinity] {
            let invalid = reading(1, unavailable)
            #expect(!invalid.isLevelKnown)
            #expect(invalid.shouldRecord(after: first, calendar: calendar))
            #expect(!reading(5, -1).shouldRecord(after: invalid, calendar: calendar))
            #expect(reading().shouldRecord(after: invalid, calendar: calendar))
        }
    }

    @Test("ThermalLevel is comparable by severity")
    func thermalComparable() {
        #expect(ThermalLevel.serious > ThermalLevel.fair)
        #expect(ThermalLevel.nominal < ThermalLevel.critical)
    }
}

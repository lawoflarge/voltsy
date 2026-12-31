import Foundation
import Testing
import VoltsyCore
import BatteryEngines

struct ChargingActivitySessionTests {
    private func reading(_ level: Double = 0.6, _ state: BatteryChargeState = .charging,
                         after minutes: Double = 0) -> BatterySample {
        BatterySample(timestamp: Date(timeIntervalSince1970: 1_700_000_000 + minutes * 60),
                      level: level, state: state, lowPowerMode: false, thermal: .nominal)
    }

    @Test func enablingPermissionOnReturnDoesNotNeedAnotherMeasurement() {
        var session = ChargingActivitySession()
        let current = reading()
        #expect(!reading(after: 1).shouldRecord(after: current))
        #expect(session.action(for: current, event: .reading([current]), exists: false, enabled: false) == .none)
        #expect(session.action(for: current, event: .foreground, exists: false, enabled: false) == .none)
        #expect(session.action(for: current, event: .foreground, exists: false, enabled: true) == .request(eta: nil))
    }

    @Test func aFailedRequestRetriesWithoutTheOldETA() {
        var session = ChargingActivitySession()
        let current = reading(after: 10)
        let event = ChargingActivitySession.Event.reading([reading(0.5), current])
        #expect(session.action(for: current, event: event, exists: false, enabled: true) == .request(eta: 20))
        // No success acknowledgment if Activity.request threw.
        #expect(session.action(for: current, event: .foreground, exists: false, enabled: true) == .request(eta: nil))
        session.didStart()
        #expect(session.action(for: current, event: .foreground, exists: false, enabled: true) == .none)
    }

    @Test func aDismissedActivityStaysDismissedUntilAnObservedUnplug() {
        var session = ChargingActivitySession()
        let start = reading()
        #expect(session.action(for: start, event: .reading([start]), exists: false, enabled: true) == .request(eta: nil))
        session.didStart()
        let next = reading(0.65, after: 10)
        #expect(session.action(for: next, event: .reading([start, next]), exists: false, enabled: true) == .none)
        #expect(session.action(for: reading(-1, .unknown), event: .reading([]), exists: false, enabled: true) == .none)
        #expect(session.action(for: next, event: .reading([]), exists: false, enabled: true) == .none)
        #expect(session.action(for: reading(0.65, .unplugged), event: .reading([]), exists: false, enabled: true) == .none)
        #expect(session.action(for: next, event: .reading([next]), exists: false, enabled: true) == .request(eta: nil))
    }

    @Test func aRelaunchAdoptsAnExistingActivityAndUpdatesOnlyOnMeasurements() {
        var session = ChargingActivitySession()
        let current = reading(after: 10)
        #expect(session.action(for: current, event: .reading([reading(0.5), current]), exists: true, enabled: true) == .update(eta: 20))
        #expect(session.action(for: current, event: .foreground, exists: true, enabled: true) == .none)
        #expect(session.action(for: reading(1, .full), event: .reading([]), exists: true, enabled: true) == .update(eta: nil))
        #expect(session.action(for: reading(0.95), event: .reading([]), exists: false, enabled: true) == .none)
        #expect(session.action(for: reading(0.95, .unplugged), event: .reading([]), exists: true, enabled: true) == .end)
    }

    @Test func foregroundCannotStartWithoutAPendingCharge() {
        var session = ChargingActivitySession()
        #expect(session.action(for: reading(), event: .foreground, exists: false, enabled: true) == .none)
        for sample in [reading(-1), reading(1, .full), reading(0.5, .unplugged), reading(-1, .unknown)] {
            #expect(session.action(for: sample, event: .reading([]), exists: false, enabled: true) == .none)
            #expect(session.action(for: sample, event: .foreground, exists: false, enabled: true) == .none)
        }
    }

    @Test func aPendingRequestCannotReviveAnUnpluggedOrFullSession() {
        for sample in [reading(-1), reading(1, .full), reading(0.6, .unplugged), reading(-1, .unknown)] {
            var session = ChargingActivitySession()
            #expect(session.action(for: reading(), event: .reading([]), exists: false, enabled: false) == .none)
            #expect(session.action(for: sample, event: .reading([]), exists: false, enabled: true) == .none)
            #expect(session.action(for: sample, event: .foreground, exists: false, enabled: true) == .none)
        }
    }

    @Test func onlyCurrentHistoryCanGiveAnEstimateAboveEightyPercent() {
        var session = ChargingActivitySession()
        let current = reading(0.9, after: 10)
        let event = ChargingActivitySession.Event.reading([reading(0.8), current])
        #expect(session.action(for: current, event: event, exists: false, enabled: true) == .request(eta: 10))
        session.didStart()
        #expect(session.action(for: reading(0.95, after: 11), event: event, exists: true, enabled: true) == .update(eta: nil))
    }
}

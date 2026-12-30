// Tests/BatteryEnginesTests/ChargeAlertEngineTests.swift
import Testing
import Foundation
import VoltsyCore
@testable import BatteryEngines

@Suite("ChargeAlertEngine")
struct ChargeAlertEngineTests {
    private let t0 = Date(timeIntervalSince1970: 1_700_000_000)
    private func s(_ level: Double, _ state: BatteryChargeState, _ thermal: ThermalLevel = .nominal) -> BatterySample {
        BatterySample(timestamp: t0, level: level, state: state, lowPowerMode: false, thermal: thermal)
    }

    @Test("fires the unplug nudge when crossing up through the high threshold while charging")
    func crossHigh() {
        let prev = s(0.78, .charging), cur = s(0.82, .charging)
        let msg = ChargeAlertEngine.alert(previous: prev, current: cur)
        #expect(msg?.kind == .fullChargeNudge)
    }

    @Test("does not re-fire while held above the high threshold")
    func heldHigh() {
        let prev = s(0.82, .charging), cur = s(0.85, .charging)
        #expect(ChargeAlertEngine.alert(previous: prev, current: cur) == nil)
    }

    @Test("fires the low alert when crossing down through the low threshold while unplugged")
    func crossLow() {
        let prev = s(0.18, .unplugged), cur = s(0.13, .unplugged)
        #expect(ChargeAlertEngine.alert(previous: prev, current: cur)?.kind == .lowBattery)
    }

    @Test("does not re-fire while held below the low threshold")
    func heldLow() {
        let prev = s(0.13, .unplugged), cur = s(0.10, .unplugged)
        #expect(ChargeAlertEngine.alert(previous: prev, current: cur) == nil)
    }

    @Test("fires overheating when crossing into serious thermal")
    func crossHeat() {
        let prev = s(0.50, .unplugged, .fair), cur = s(0.50, .unplugged, .serious)
        #expect(ChargeAlertEngine.alert(previous: prev, current: cur)?.kind == .overheating)
    }

    @Test("custom thresholds shift the firing point")
    func customThresholds() {
        // With a 90% high threshold, crossing 82% must NOT fire.
        let prev = s(0.78, .charging), cur = s(0.82, .charging)
        #expect(ChargeAlertEngine.alert(previous: prev, current: cur, highThreshold: 0.90) == nil)
        // …but crossing 92% does.
        let prev2 = s(0.88, .charging), cur2 = s(0.92, .charging)
        #expect(ChargeAlertEngine.alert(previous: prev2, current: cur2, highThreshold: 0.90)?.kind == .fullChargeNudge)
    }

    @Test("a nil previous (cold start) does not spuriously fire on a held state")
    func coldStartHeld() {
        // First sample already high — treat as no transition (avoid nagging on launch).
        #expect(ChargeAlertEngine.alert(previous: nil, current: s(0.95, .charging)) == nil)
    }

    // UIDevice reports Float levels, widened to Double by BatteryMonitor.
    private func reading(_ percent: Int, _ state: BatteryChargeState) -> BatterySample {
        s(Double(Float(percent) / 100), state)
    }

    @Test func resolutionReplaysOneCrossingWithoutLosingTheEdge() {
        var tracker = ChargeAlertTracker()
        let thresholds = (high: 0.80, low: 0.15)
        #expect(tracker.update(reading(79, .charging), thresholds: thresholds) == nil)
        #expect(tracker.update(reading(80, .charging), thresholds: nil) == nil)
        #expect(tracker.update(reading(81, .charging), thresholds: nil) == nil)
        #expect(tracker.update(reading(81, .charging), thresholds: thresholds)?.kind == .fullChargeNudge)
        #expect(tracker.update(reading(81, .charging), thresholds: thresholds) == nil)
        #expect(tracker.update(reading(82, .charging), thresholds: thresholds) == nil)
    }

    @Test func coldStartHighOrUnknownDoesNotTriggerAnAlert() {
        var tracker = ChargeAlertTracker()
        #expect(tracker.update(s(-1, .unknown), thresholds: nil) == nil)
        #expect(tracker.update(reading(95, .charging), thresholds: nil) == nil)
        #expect(tracker.update(reading(96, .charging), thresholds: (0.8, 0.15)) == nil)
    }

    @Test func heatCrossingsAreImmediateDuringAnAccessCheckAndDoNotReplay() {
        var tracker = ChargeAlertTracker()
        let hot = s(0.75, .charging, .serious)
        let cool = s(0.76, .charging, .fair)
        #expect(tracker.update(hot, thresholds: nil) == nil)
        #expect(tracker.update(cool, thresholds: nil) == nil)
        #expect(tracker.update(hot, thresholds: nil)?.kind == .overheating)
        #expect(tracker.update(hot, thresholds: nil) == nil)
        #expect(tracker.update(hot, thresholds: (0.8, 0.15)) == nil)
        #expect(tracker.update(cool, thresholds: nil) == nil)
        #expect(tracker.update(hot, thresholds: nil)?.kind == .overheating)
        #expect(tracker.update(cool, thresholds: (0.8, 0.15)) == nil)
    }

    @Test func independentHeatChecksKeepTheDeferredChargeEdge() {
        var tracker = ChargeAlertTracker()
        let thresholds = (high: 0.80, low: 0.15)
        #expect(tracker.update(reading(79, .charging), thresholds: nil) == nil)
        #expect(tracker.update(s(0.80, .charging, .serious), thresholds: nil)?.kind == .overheating)
        #expect(tracker.update(reading(81, .charging), thresholds: thresholds)?.kind == .fullChargeNudge)
        #expect(tracker.update(reading(81, .charging), thresholds: thresholds) == nil)
    }

    @Test func deferredAlertUsesVerifiedCustomSettingsAndCurrentConditions() {
        var tracker = ChargeAlertTracker()
        let thresholds = (high: 0.90, low: 0.20)
        #expect(tracker.update(reading(79, .charging), thresholds: nil) == nil)
        #expect(tracker.update(reading(81, .charging), thresholds: thresholds) == nil)
        #expect(tracker.update(reading(90, .charging), thresholds: nil) == nil)
        #expect(tracker.update(reading(89, .unplugged), thresholds: thresholds) == nil)
        #expect(tracker.update(reading(19, .unplugged), thresholds: nil) == nil)
        #expect(tracker.update(reading(18, .unplugged), thresholds: thresholds)?.kind == .lowBattery)
        #expect(tracker.update(reading(17, .unplugged), thresholds: thresholds) == nil)
    }

    @Test("one high nudge at every selectable battery percentage", arguments: Array(stride(from: 50, through: 100, by: 5)))
    func exactHigh(_ percent: Int) {
        let threshold = Double(percent) / 100
        let before = reading(percent - 1, .charging)
        let at = reading(percent, .charging)
        #expect(ChargeAlertEngine.alert(previous: reading(percent - 2, .charging), current: before, highThreshold: threshold) == nil)
        #expect(ChargeAlertEngine.alert(previous: before, current: at, highThreshold: threshold)?.kind == .fullChargeNudge)
        #expect(ChargeAlertEngine.alert(previous: at, current: reading(min(percent + 1, 100), .charging), highThreshold: threshold) == nil)
    }

    @Test("one low warning at every selectable battery percentage", arguments: Array(stride(from: 5, through: 40, by: 5)))
    func exactLow(_ percent: Int) {
        let threshold = Double(percent) / 100
        let before = reading(percent + 1, .unplugged)
        let at = reading(percent, .unplugged)
        #expect(ChargeAlertEngine.alert(previous: reading(percent + 2, .unplugged), current: before, lowThreshold: threshold) == nil)
        #expect(ChargeAlertEngine.alert(previous: before, current: at, lowThreshold: threshold)?.kind == .lowBattery)
        #expect(ChargeAlertEngine.alert(previous: at, current: reading(percent - 1, .unplugged), lowThreshold: threshold) == nil)
    }

    @Test("a full reading can cross the alert threshold without repeating an earlier nudge")
    func pluggedInAtFull() {
        let full = reading(100, .full)
        let almost = reading(99, .charging)
        #expect(ChargeAlertEngine.alert(previous: almost, current: full, highThreshold: 1)?.kind == .fullChargeNudge)
        #expect(ChargeAlertEngine.alert(previous: almost, current: full) == nil)
        #expect(ChargeAlertEngine.alert(previous: full, current: full) == nil)
        #expect(ChargeAlertEngine.alert(previous: full, current: almost) == nil)
        #expect(ChargeAlertEngine.alert(previous: nil, current: full) == nil)
    }

    @Test func reconnectingAtAnAlreadyHighOrLowLevelIsNotACrossing() {
        let charged = reading(85, .charging)
        let low = reading(12, .unplugged)
        #expect(ChargeAlertEngine.alert(previous: reading(85, .unplugged), current: charged) == nil)
        #expect(ChargeAlertEngine.alert(previous: reading(12, .charging), current: low) == nil)
        #expect(ChargeAlertEngine.alert(previous: reading(88, .unplugged), current: charged) == nil)
        #expect(ChargeAlertEngine.alert(previous: reading(10, .charging), current: low) == nil)
    }

    @Test func unavailableReadingsBreakTheChainAndResolutionCannotReplayIt() {
        let thresholds = (high: 0.8, low: 0.15)
        for interrupted in [s(-1, .unknown), s(0.7, .unknown), s(-1, .charging), s(1.2, .charging)] {
            let below = reading(78, .charging)
            let above = reading(82, .charging)
            #expect(ChargeAlertEngine.alert(previous: interrupted, current: above) == nil)
            #expect(ChargeAlertEngine.alert(previous: below, current: interrupted) == nil)
            var tracker = ChargeAlertTracker()
            #expect(tracker.update(below, thresholds: thresholds) == nil)
            #expect(tracker.update(interrupted, thresholds: nil) == nil)
            #expect(tracker.update(above, thresholds: thresholds) == nil)
            #expect(tracker.update(below, thresholds: thresholds) == nil)
            #expect(tracker.update(above, thresholds: thresholds)?.kind == .fullChargeNudge)
            #expect(tracker.update(above, thresholds: thresholds) == nil)
        }
    }

    @Test func onlyOneShotBatteryAlertsAreEligibleForForegroundBanners() {
        for kind in [VoltMessage.Kind.overheating, .fullChargeNudge, .lowBattery] {
            #expect(VoltMessage.isChargeAlert(identifier: kind.notificationIdentifier))
            #expect(!VoltMessage.isChargeAlert(identifier: kind.notificationIdentifier + ".unrelated"))
        }
        for id in ["voltsy.streak.evening", "voltsy.alert.", "voltsy.alert.unknown",
                   VoltMessage.Kind.streakReminder.notificationIdentifier] {
            #expect(!VoltMessage.isChargeAlert(identifier: id))
        }
    }

    @Test("unknown level never fires")
    func unknown() {
        #expect(ChargeAlertEngine.alert(previous: s(0.5, .unplugged), current: s(-1, .unknown)) == nil)
    }
}

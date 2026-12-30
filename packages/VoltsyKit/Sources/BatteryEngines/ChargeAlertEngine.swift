// Sources/BatteryEngines/ChargeAlertEngine.swift
// One-shot charge/discharge/heat alerts decided on the TRANSITION EDGE between two
// consecutive samples, so a held state never re-nags (spec F1; thresholds are Pro-tunable
// per P1). Pure — unit-tested. Copy is shared with VoltNotificationEngine.crossingBody.
import VoltsyCore

/// Keep the last evaluated reading during a short entitlement check. A first
/// known sample is a baseline even if the Pro thresholds have not arrived yet.
public struct ChargeAlertTracker: Sendable {
    private var previous: BatterySample?
    private var previousThermal: ThermalLevel?

    public init() {}

    public mutating func update(_ sample: BatterySample,
                                thresholds: (high: Double, low: Double)?) -> VoltMessage? {
        // Heat has no Pro threshold. Track it independently so a temporary
        // delay in charging alerts cannot swallow or replay a thermal crossing.
        let heat = ChargeAlertEngine.heatAlert(previous: previousThermal, current: sample)
        previousThermal = sample.thermal
        guard sample.isLevelKnown, sample.state != .unknown else {
            previous = nil
            return heat
        }
        guard let previous else {
            self.previous = sample
            return heat
        }
        guard let thresholds else { return heat }
        self.previous = sample
        return heat ?? ChargeAlertEngine.levelAlert(previous: previous, current: sample,
                                                    highThreshold: thresholds.high, lowThreshold: thresholds.low)
    }
}

public enum ChargeAlertEngine {
    /// The one-shot alert warranted by the transition from `previous` to `current`, or nil.
    /// Fires only on the crossing edge. A nil `previous` (cold start) never fires, so launch
    /// on an already-high/low battery doesn't nag.
    public static func alert(previous: BatterySample?, current: BatterySample,
                             highThreshold: Double = 0.80,
                             lowThreshold: Double = 0.15) -> VoltMessage? {
        guard let previous else { return nil }
        return heatAlert(previous: previous.thermal, current: current)
            ?? levelAlert(previous: previous, current: current,
                          highThreshold: highThreshold, lowThreshold: lowThreshold)
    }

    fileprivate static func heatAlert(previous: ThermalLevel?, current: BatterySample) -> VoltMessage? {
        guard let previous, current.thermal >= .serious, previous < .serious else { return nil }
        return VoltMessage(kind: .overheating,
                           body: VoltNotificationEngine.crossingBody(kind: .overheating, pct: current.percent))
    }

    fileprivate static func levelAlert(previous: BatterySample, current: BatterySample,
                                       highThreshold: Double, lowThreshold: Double) -> VoltMessage? {
        guard previous.isLevelKnown, current.isLevelKnown,
              previous.state != .unknown, current.state != .unknown else { return nil }
        // Compare at UIDevice.batteryLevel precision. Widening 0.90f to Double
        // otherwise leaves it just below a 90% preference.
        let before = Float(previous.level), now = Float(current.level)
        // Merely changing the cable state is not a level crossing. iOS may
        // report the final level as .full without a 100% .charging sample.
        if (current.state == .charging || current.state == .full),
           before < Float(highThreshold), now >= Float(highThreshold) {
            return VoltMessage(kind: .fullChargeNudge,
                               body: VoltNotificationEngine.crossingBody(kind: .fullChargeNudge, pct: current.percent))
        }
        // Low alert: unplugged and crossed down through the low threshold.
        if current.state == .unplugged, before > Float(lowThreshold), now <= Float(lowThreshold) {
            return VoltMessage(kind: .lowBattery,
                               body: VoltNotificationEngine.crossingBody(kind: .lowBattery, pct: current.percent))
        }
        return nil
    }
}

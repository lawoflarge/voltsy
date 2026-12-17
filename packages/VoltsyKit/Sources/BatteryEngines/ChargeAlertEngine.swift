// Sources/BatteryEngines/ChargeAlertEngine.swift
// One-shot charge/discharge/heat alerts decided on the TRANSITION EDGE between two
// consecutive samples, so a held state never re-nags (spec F1; thresholds are Pro-tunable
// per P1). Pure — unit-tested. Copy is shared with VoltNotificationEngine.crossingBody.
import VoltsyCore

public enum ChargeAlertEngine {
    /// The one-shot alert warranted by the transition from `previous` to `current`, or nil.
    /// Fires only on the crossing edge. A nil `previous` (cold start) never fires, so launch
    /// on an already-high/low battery doesn't nag.
    public static func alert(previous: BatterySample?, current: BatterySample,
                             highThreshold: Double = 0.80,
                             lowThreshold: Double = 0.15) -> VoltMessage? {
        guard current.isLevelKnown else { return nil }
        guard let previous else { return nil }

        // Overheating: crossed up into serious thermal.
        if current.thermal >= .serious, previous.thermal < .serious {
            return VoltMessage(kind: .overheating,
                               body: VoltNotificationEngine.crossingBody(kind: .overheating, pct: current.percent))
        }
        // Compare at UIDevice.batteryLevel precision. Widening 0.90f to Double
        // otherwise leaves it just below a 90% preference.
        func isHigh(_ sample: BatterySample) -> Bool {
            (sample.state == .charging || sample.state == .full) &&
                sample.isLevelKnown && Float(sample.level) >= Float(highThreshold)
        }
        func isLow(_ sample: BatterySample) -> Bool {
            sample.state == .unplugged && sample.isLevelKnown && Float(sample.level) <= Float(lowThreshold)
        }
        // iOS may report the final level as .full without a 100% .charging sample.
        if isHigh(current), !isHigh(previous) {
            return VoltMessage(kind: .fullChargeNudge,
                               body: VoltNotificationEngine.crossingBody(kind: .fullChargeNudge, pct: current.percent))
        }
        // Low alert: unplugged and crossed down through the low threshold.
        if isLow(current), !isLow(previous) {
            return VoltMessage(kind: .lowBattery,
                               body: VoltNotificationEngine.crossingBody(kind: .lowBattery, pct: current.percent))
        }
        return nil
    }
}

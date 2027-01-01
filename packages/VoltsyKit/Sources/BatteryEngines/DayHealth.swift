// Sources/BatteryEngines/DayHealth.swift
// Pure classification of a single day's battery samples as "care-healthy" or not.
// Feeds the daily streak. Honest + conservative: only flags abuse we can actually observe.
import Foundation
import VoltsyCore

public struct DayHealth: Sendable, Equatable {
    public enum Reason: String, Sendable, Equatable {
        case drainedToEmpty         // hit ~0%
        case longFullDwell          // sat at 100% for hours
        case prolongedOverheating   // ran hot for a sustained stretch
    }
    public let isHealthy: Bool
    public let reasons: [Reason]

    public init(isHealthy: Bool, reasons: [Reason]) {
        self.isHealthy = isHealthy
        self.reasons = reasons
    }
}

public enum DayHealthEvaluator {
    public static let emptyThreshold = 0.02       // <= 2% counts as drained
    public static let fullDwellMinutes = 180.0    // >= 3h at 100%
    public static let overheatMinutes = 30.0      // >= 30 min at thermal >= serious

    public static func evaluate(daySamples: [BatterySample]) -> DayHealth {
        let sorted = daySamples.sorted { $0.timestamp < $1.timestamp }
        var reasons: [DayHealth.Reason] = []

        if sorted.contains(where: { $0.isLevelKnown && $0.level <= emptyThreshold }) {
            reasons.append(.drainedToEmpty)
        }

        let fullMinutes = SessionEngine.observedMinutes(in: sorted) { $0.state == .full }
        let hotMinutes = SessionEngine.observedMinutes(in: sorted) { $0.thermal >= .serious }
        if fullMinutes >= fullDwellMinutes { reasons.append(.longFullDwell) }
        if hotMinutes >= overheatMinutes { reasons.append(.prolongedOverheating) }

        return DayHealth(isHealthy: reasons.isEmpty, reasons: reasons)
    }
}

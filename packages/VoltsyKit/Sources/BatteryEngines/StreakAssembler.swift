// Sources/BatteryEngines/StreakAssembler.swift
// Glue between the raw sample time-series and the streak: group samples into calendar
// days, evaluate each day's care health, and hand oldest-first outcomes to StreakEngine.
import Foundation
import VoltsyCore

public enum StreakAssembler {
    /// An unknown charge level can't qualify a day by itself, but the cable
    /// and temperature observations still interrupt an otherwise continuous run.
    public static func recordedDays(from samples: [BatterySample],
                                    calendar: Calendar = .current) -> [Date: [BatterySample]] {
        Dictionary(grouping: samples) { calendar.startOfDay(for: $0.timestamp) }
            .filter { $0.value.contains(where: \.isLevelKnown) }
    }

    /// Outcomes oldest-first (true = a care-healthy day) ready for `StreakEngine.compute`.
    public static func dayOutcomes(from samples: [BatterySample],
                                   calendar: Calendar = .current) -> [Bool] {
        recordedDays(from: samples, calendar: calendar)
            .sorted { $0.key < $1.key }
            .map { DayHealthEvaluator.evaluate(daySamples: $0.value).isHealthy }
    }
}

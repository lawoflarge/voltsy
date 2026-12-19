// Sources/BatteryEngines/GreenZoneEngine.swift
// The daily ring and weekly recap measure recorded charge levels.
import Foundation
import VoltsyCore

public enum GreenZoneEngine {
    public static let lower = 0.20
    public static let upper = 0.80

    /// Fraction (0...1) of a day's known-level samples within the healthy [20%, 80%] band.
    public static func greenShare(daySamples: [BatterySample]) -> Double {
        let known = daySamples.filter { $0.isLevelKnown }
        guard !known.isEmpty else { return 0 }
        // UIDevice reports Float levels. Widening 80% to Double puts it just above 0.8.
        let range = Float(lower)...Float(upper)
        let inZone = known.filter { range.contains(Float($0.level)) }.count
        return Double(inZone) / Double(known.count)
    }

    /// Each local date with readings carries equal weight. No readings and 0% are distinct.
    public static func weeklyGreenShare(samples: [BatterySample],
                                        through now: Date, calendar: Calendar = .current) -> Double? {
        guard let first = calendar.date(byAdding: .day, value: -6, to: now) else { return nil }
        let start = calendar.startOfDay(for: first)
        let recent = samples.filter {
            $0.isLevelKnown && start <= $0.timestamp && $0.timestamp <= now
        }
        guard !recent.isEmpty else { return nil }
        let byDay = Dictionary(grouping: recent) { calendar.startOfDay(for: $0.timestamp) }
        let shares = byDay.values.map { greenShare(daySamples: $0) }
        return shares.reduce(0, +) / Double(shares.count)
    }
}

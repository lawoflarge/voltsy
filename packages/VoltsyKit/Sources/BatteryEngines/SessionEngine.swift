// Sources/BatteryEngines/SessionEngine.swift
import Foundation
import VoltsyCore

public enum SessionEngine {
    public static let gapThreshold: TimeInterval = 30 * 60   // 30 minutes

    private static func kind(for state: BatteryChargeState) -> BatterySession.Kind? {
        switch state {
        case .charging, .full: return .charge
        case .unplugged: return .discharge
        case .unknown: return nil
        }
    }

    public static func sessions(from samples: [BatterySample]) -> [BatterySession] {
        let usable = samples
            .filter { $0.isLevelKnown && kind(for: $0.state) != nil }
            .sorted { $0.timestamp < $1.timestamp }
        guard usable.count >= 2 else { return [] }

        var result: [BatterySession] = []
        var runStartIdx = 0

        func flush(_ startIdx: Int, _ endIdx: Int) {
            guard endIdx > startIdx else { return }
            let first = usable[startIdx], last = usable[endIdx]
            guard let k = kind(for: first.state) else { return }
            result.append(BatterySession(kind: k, start: first.timestamp, end: last.timestamp,
                                         startLevel: first.level, endLevel: last.level))
        }

        for i in 1..<usable.count {
            let prev = usable[i - 1], cur = usable[i]
            let kindChanged = kind(for: prev.state) != kind(for: cur.state)
            let gapped = cur.timestamp.timeIntervalSince(prev.timestamp) > gapThreshold
            if kindChanged || gapped {
                flush(runStartIdx, i - 1)
                runStartIdx = i
            }
        }
        flush(runStartIdx, usable.count - 1)
        return result
    }

    /// Charts drop single readings and skip unknowns. A live estimate must instead
    /// end at the latest reading and stop at any interruption or ambiguous timestamp.
    static func currentRun(from samples: [BatterySample], state: BatteryChargeState) -> BatterySession? {
        var readings = samples.sorted { $0.timestamp > $1.timestamp }[...]
        guard let end = readings.first, end.state == state, end.isLevelKnown,
              let kind = kind(for: state) else { return nil }

        var start = end
        while let sample = readings.first, sample.state == state, sample.isLevelKnown,
              start.timestamp.timeIntervalSince(sample.timestamp) <= gapThreshold {
            let simultaneous = readings.prefix { $0.timestamp == sample.timestamp }
            guard simultaneous.allSatisfy({ $0.state == state && $0.level == sample.level }) else { break }
            start = sample
            readings = readings.dropFirst(simultaneous.count)
        }
        guard start.timestamp < end.timestamp else { return nil }
        return BatterySession(kind: kind, start: start.timestamp, end: end.timestamp,
                              startLevel: start.level, endLevel: end.level)
    }

    /// Input is chronological. A change at the end of a gap tells us
    /// nothing about how long the new state has lasted.
    static func observedMinutes(in sorted: [BatterySample], latestRunOnly: Bool = false,
                                matching matches: (BatterySample) -> Bool) -> Double {
        var seconds: TimeInterval = 0
        var previous: Date?
        var readings = sorted[...]
        while let sample = readings.first {
            // Conflicting observations at one instant interrupt the interval in either order.
            let simultaneous = readings.prefix { $0.timestamp == sample.timestamp }
            if simultaneous.allSatisfy(matches) {
                if let previous { seconds += sample.timestamp.timeIntervalSince(previous) }
                previous = sample.timestamp
            } else {
                if latestRunOnly { seconds = 0 }
                previous = nil
            }
            readings = readings.dropFirst(simultaneous.count)
        }
        return seconds / 60
    }

    /// Minutes of the most recent contiguous tail where state == .full.
    public static func minutesAtFull(from samples: [BatterySample]) -> Int {
        let sorted = samples.sorted { $0.timestamp < $1.timestamp }
        return Int(observedMinutes(in: sorted, latestRunOnly: true) { $0.state == .full })
    }
}

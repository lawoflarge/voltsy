// Sources/BatteryEngines/ReviewPromptGate.swift
import Foundation

/// Counts a single uninterrupted recap read, independent of the user's battery habits.
public struct ReviewPromptGate {
    public enum Result { case ignore, countOnly, eligible }

    private enum Visit {
        case unopened
        case reading(since: ContinuousClock.Instant, afterInterstitial: Bool)
        case interrupted
    }

    private let eligibleFrom: Date
    private var visit = Visit.unopened

    public init(eligibleFrom: Date = .distantPast) {
        self.eligibleFrom = eligibleFrom
    }

    // Older versions saved a milestone but no attempt date. Start a single conservative
    // cooldown at upgrade. StoreReviewSupport owns all subsequent attempt history.
    public static func legacyCooldownEnd(in defaults: UserDefaults, now: Date = .now) -> Date {
        guard defaults.integer(forKey: "voltsy.review.lastMilestone") > 0 else { return .distantPast }
        let key = "voltsy.review.legacyCooldownEnd"
        if let end = defaults.object(forKey: key) as? Date { return end }
        let end = now.addingTimeInterval(125 * 86_400)
        defaults.set(end, forKey: key)
        return end
    }

    public mutating func begin(afterInterstitial: Bool, at time: ContinuousClock.Instant = .now) {
        guard case .unopened = visit else { return }
        visit = .reading(since: time, afterInterstitial: afterInterstitial)
    }

    public mutating func cancel() {
        // A covering ad can cause another onAppear on the same sheet.
        visit = .interrupted
    }

    public mutating func finish(isIdle: Bool, at time: ContinuousClock.Instant = .now,
                                now: Date = .now) -> Result {
        defer { visit = .unopened }
        guard isIdle, now >= eligibleFrom, case let .reading(readingSince, afterInterstitial) = visit,
              time - readingSince >= .seconds(3) else { return .ignore }
        return afterInterstitial ? .countOnly : .eligible
    }
}

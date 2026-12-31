// apps/Voltsy/Sources/Home/HomeViewModel.swift
import Foundation
import VoltsyCore
import BatteryEngines
import BatteryStore
import Monetization
import WidgetKit

@MainActor
@Observable
final class HomeViewModel {
    private let store: BatteryStore
    private(set) var monitor: BatteryMonitor!
    private(set) var voltState: VoltState?
    private(set) var careScore: CareScore =
        CareScore(value: nil, confidence: .insufficient(accruedCycles: 0, needed: 3), tint: .green)
    private(set) var streak: StreakState =
        StreakState(current: 0, longest: 0, tokensRemaining: 1, frozeMostRecentDay: false)
    private(set) var greenShareToday: Double = 0
    private(set) var unlockedAchievements: Set<Achievement> = []
    private(set) var weeklyGreenShare: Double?
    private(set) var caption: String = ""
    private(set) var minutesLeft: Int? = nil          // discharge ETA (F5), nil when ungated
    private var alertTracker = ChargeAlertTracker()
    private var alertAccess: ProStore.Access = .unresolved
    let alertPrefs = AlertPreferences()
    private var access: ProStore.Access = .unresolved
    private var lastSampleSaved = false
    private let hasPersistentStore: Bool
    private(set) var hasReviewableRecap = false
    var recapReview = ReviewPromptGate(eligibleFrom: ReviewPromptGate.legacyCooldownEnd(in: .standard))
    private let notifications = VoltNotifications()
    #if canImport(ActivityKit)
    private let liveActivity = ChargingActivityController()
    #endif

    init(store: BatteryStore?) {
        hasPersistentStore = store != nil
        self.store = store ?? BatteryStore.inMemoryFallback()
        self.monitor = BatteryMonitor { [weak self] sample in
            self?.ingest(sample)
        }
    }

    func tick(onActivation: Bool = false) {
        let previous = monitor.current
        monitor.refresh()
        #if canImport(ActivityKit)
        if onActivation, monitor.current == previous {
            liveActivity.sync(current: monitor.current, event: .foreground, voltState: voltState)
        }
        #endif
        // An unchanged reading skips ingest, even after a long pause or clock change.
        let age = Date().timeIntervalSince(monitor.current.timestamp)
        if !(0...SessionEngine.gapThreshold).contains(age) { minutesLeft = nil }
    }

    func setAlertAccess(_ value: ProStore.Access) {
        guard value != alertAccess else { return }
        alertAccess = value
        checkAlert(monitor.current)
    }

    func setAccess(_ value: ProStore.Access) {
        guard value != access else { return }
        access = value
        hasReviewableRecap = false
        guard value != .unresolved else { return }
        // Recompute the ledger immediately without inserting a second battery sample.
        updateProgress(monitor.current, recent: recentSamples(fallback: monitor.current))
    }

    private func recentSamples(fallback sample: BatterySample) -> [BatterySample] {
        (try? store.samples(since: Date().addingTimeInterval(-60 * 60 * 24 * 30))) ?? [sample]
    }

    /// Called by VoltsyApp after the ATT prompt — launch prompts must never overlap.
    func requestNotificationPermission() async { await notifications.requestPermissionIfNeeded() }

    private func ingest(_ sample: BatterySample) {
        lastSampleSaved = (try? store.append(sample)) != nil
        let recent = recentSamples(fallback: sample)
        let score = CareScoreEngine.score(from: recent)
        careScore = score
        updateProgress(sample, recent: recent)
        if sample.isLevelKnown {
            let state = VoltStateMapper.map(level: sample.level, state: sample.state,
                                            thermal: sample.thermal, lowPowerMode: sample.lowPowerMode,
                                            minutesAtFull: SessionEngine.minutesAtFull(from: recent), tint: score.tint)
            voltState = state
            VoltSnapshotStore.write(state)
            WidgetCenter.shared.reloadAllTimelines()
            caption = VoltCaption.text(for: state.mood)
            // History is chronological. After a clock rollback its last row may be in the future.
            minutesLeft = recent.last == sample ? DischargeEstimateEngine.minutesToEmpty(from: recent) : nil
        } else {
            // Keep the widget's last measured state. Do not publish a synthetic fill.
            voltState = nil
            caption = ""
            minutesLeft = nil
        }

        #if canImport(ActivityKit)
        // Cable state is still meaningful when iOS cannot supply the level.
        liveActivity.sync(current: sample, event: .reading(recent), voltState: voltState)
        #endif
        checkAlert(sample)
    }

    private func checkAlert(_ sample: BatterySample) {
        let thresholds = alertAccess == .unresolved ? nil : alertPrefs.effective(isPro: alertAccess == .pro)
        if let alert = alertTracker.update(sample, thresholds: thresholds) {
            notifications.fireImmediate(alert)
        }
    }

    private func updateProgress(_ sample: BatterySample, recent: [BatterySample]) {
        // Finalize completed days (strictly before today, with data) into the persisted ledger.
        let cal = Calendar.current
        let now = Date()
        let today = cal.startOfDay(for: now)
        var progress = store.loadStreakProgress()
        let lastFinal = progress.lastFinalizedDay
        let byDay = Dictionary(grouping: recent.filter { $0.isLevelKnown }) {
            cal.startOfDay(for: $0.timestamp)
        }
        let completed = byDay.keys
            .filter { $0 < today && (lastFinal == nil || $0 > lastFinal!) }
            .sorted()
            .map { (day: $0, healthy: DayHealthEvaluator.evaluate(daySamples: byDay[$0]!).isHealthy) }
        var savedProgress = false
        if let capacity = access.weeklyFreezeCapacity {
            progress = StreakLedgerEngine.advance(progress, completedDays: completed,
                                                  capacity: capacity, calendar: cal)
            savedProgress = (try? store.saveStreakProgress(progress)) != nil
        }

        // Display: finalized streak + provisional +1 if today is already healthy.
        let todaySamples = byDay[today] ?? []
        let todayHealthy = !todaySamples.isEmpty
            && DayHealthEvaluator.evaluate(daySamples: todaySamples).isHealthy
        let displayCurrent = progress.currentStreak + (todayHealthy ? 1 : 0)
        streak = StreakState(current: displayCurrent,
                             longest: max(progress.longestStreak, displayCurrent),
                             tokensRemaining: progress.tokens,
                             frozeMostRecentDay: progress.lastDayFrozen)

        // 20–80% challenge ring (today) + badges (from the recent window + persisted streak).
        greenShareToday = GreenZoneEngine.greenShare(daySamples: byDay[today] ?? [])
        var badges = Set<Achievement>()
        for daySamples in byDay.values {
            badges.formUnion(AchievementsEngine.earned(daySamples: daySamples, streak: displayCurrent))
        }
        unlockedAchievements = badges

        weeklyGreenShare = GreenZoneEngine.weeklyGreenShare(samples: recent, through: now, calendar: cal)
        // Review eligibility still checks the preceding seven completed dates.
        let weekAgo = cal.date(byAdding: .day, value: -7, to: today)!
        // A return visit needs real history. A failed fetch falls back to today's sample alone.
        hasReviewableRecap = hasPersistentStore && lastSampleSaved && savedProgress && sample.isLevelKnown
            && byDay.keys.contains { $0 >= weekAgo && $0 < today }
        if savedProgress {
            notifications.scheduleEveningStreakReminder(streak: displayCurrent)
        }
    }

    var storeForHistory: BatteryStore { store }
}

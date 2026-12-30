// apps/Voltsy/Sources/Home/HomeView.swift
import SwiftUI
import StoreReviewSupport
import VoltsyCore
import VoltMascot
import BatteryEngines
import Monetization

struct HomeView: View {
    @State var model: HomeViewModel
    let launchPromptsFinished: Bool
    @State private var showingRecap = false
    @State private var showingPaywall = false
    @State private var showingPrivacyOptions = false
    @State private var recapFollowedAd = false
    @State private var review = ReviewOpportunity()
    @Environment(ProStore.self) private var pro
    @Environment(ConsentManager.self) private var consent
    @Environment(AdGate.self) private var gate
    @Environment(InterstitialAdManager.self) private var interstitial
    @Environment(\.scenePhase) private var phase

    private var adsAllowed: Bool { pro.access == .free && consent.canShowAds }

    private var canReadRecap: Bool {
        phase == .active && launchPromptsFinished && model.hasReviewableRecap && pro.access != .unresolved
            && !showingPaywall && !showingPrivacyOptions && !pro.purchaseInFlight
    }

    private var reviewIdle: Bool { canReadRecap && !showingRecap }

    private func recapDismissed() {
        let result = model.recapReview.finish(isIdle: reviewIdle)
        guard result != .ignore else { return }
        review.completed(allowRequest: result == .eligible)
    }

    private var tintColor: Color {
        switch model.careScore.tint { case .green: .green; case .amber: .orange; case .red: .red }
    }

    var body: some View {
        NavigationStack {
        TimelineView(.periodic(from: .now, by: 5)) { _ in
            // Scrolls so the whole column stays reachable at the largest text sizes.
            // Without it the two buttons below the fold fall off an iPhone SE at AX5.
            ScrollView {
            VStack(spacing: 24) {
                ZStack {
                    // "Keep it 20–80%" challenge ring — fills with today's green-zone share.
                    Circle()
                        .trim(from: 0, to: model.greenShareToday)
                        .stroke(tintColor.opacity(0.7),
                                style: StrokeStyle(lineWidth: 8, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .frame(width: 232, height: 232)
                        .animation(.easeInOut, value: model.greenShareToday)
                    if let state = model.voltState {
                        VoltView(state: state, size: 200)
                    } else {
                        Image(systemName: "questionmark.circle")
                            .font(.largeTitle).foregroundStyle(.secondary)
                            .accessibilityHidden(true)
                    }
                }
                .frame(height: 240)

                if let state = model.voltState {
                    VStack(spacing: 6) {
                        HStack(spacing: 6) {
                            Text("Charge")
                            Text(model.monitor.current.level, format: .percent.precision(.fractionLength(0)))
                                .monospacedDigit()
                        }
                        .font(.title2.bold())
                        .accessibilityElement(children: .combine)
                        Text(LocalizedStringKey(state.mood.rawValue.capitalized)).font(.headline)
                    }

                    Text(LocalizedStringKey(model.caption))
                        .font(.subheadline).foregroundStyle(.secondary)
                        .multilineTextAlignment(.center).padding(.horizontal)
                } else {
                    Text("Waiting for your first battery reading.")
                        .multilineTextAlignment(.center)
                }

                if let mins = model.minutesLeft {
                    Label("~\(mins / 60)h \(mins % 60)m left", systemImage: "hourglass")
                        .font(.caption).foregroundStyle(.secondary)
                }

                streakRow

                careCard

                achievementsRow

                Button {
                    review.cancel()
                    recapFollowedAd = false
                    // Present ONE capped interstitial at this natural navigational break,
                    // then open the recap. Count a presentation only when one actually starts.
                    if adsAllowed && gate.canShowInterstitial &&
                        interstitial.present(onDismiss: { showingRecap = true }) {
                        recapFollowedAd = true
                        gate.recordInterstitial()
                    } else {
                        showingRecap = true
                    }
                } label: {
                    Label("This week with Volt", systemImage: "square.and.arrow.up")
                        .font(.subheadline.weight(.semibold))
                }
                .buttonStyle(.bordered)

                if pro.access == .free {
                    Button { showingPaywall = true } label: {
                        Label("Remove ads with Pro", systemImage: "sparkles")
                            .font(.subheadline.weight(.semibold))
                    }
                    .buttonStyle(.borderedProminent)
                } else if !pro.isPro && !pro.purchaseInFlight {
                    Button("Check Pro access") { showingPaywall = true }
                        .buttonStyle(.bordered)
                }

                Text("Volt estimates battery care on your iPhone. The score is separate from battery capacity and cycle count.")
                    .font(.caption).foregroundStyle(.secondary)
                    .multilineTextAlignment(.center).padding(.horizontal)
            }
            .padding()
            }
            .navigationTitle("Voltsy")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        NavigationLink { CareTipsView() } label: { Label("Care Tips", systemImage: "lightbulb") }
                        NavigationLink {
                            ChargeHistoryView(store: model.storeForHistory) {
                                review.cancel()
                                showingPaywall = true
                            }
                        } label: { Label("Charge History", systemImage: "chart.xyaxis.line") }
                        NavigationLink { AlertSettingsView(isActive: !showingPaywall, prefs: model.alertPrefs) { showingPaywall = true } } label: { Label("Alerts", systemImage: "bell.badge") }
                        NavigationLink { TrustView() } label: { Label("Honest by design", systemImage: "checkmark.shield") }
                        if let url = URL(string: "https://voltsy.vercel.app/privacy.html") {
                            Link(destination: url) {
                                Label(String(localized: "Privacy Policy", table: "CrossPromotion"), systemImage: "lock.shield")
                            }
                        }
                        if consent.privacyOptionsRequired {
                            Button {
                                showingPrivacyOptions = true
                                Task {
                                    await consent.presentPrivacyOptions(for: pro)
                                    showingPrivacyOptions = false
                                }
                            } label: {
                                Label("Ad privacy options", systemImage: "hand.raised")
                            }
                        }
                    } label: { Image(systemName: "ellipsis.circle") }
                    .simultaneousGesture(TapGesture().onEnded { review.cancel() })
                }
            }
            .onAppear { model.tick() }
            .onChange(of: pro.access, initial: true) { _, access in model.setAccess(access) }
            .onChange(of: pro.alertAccess, initial: true) { _, access in model.setAlertAccess(access) }
            .task(id: adsAllowed && !interstitial.isPresenting) {
                guard adsAllowed else { interstitial.discard(); return }
                await interstitial.preload { adsAllowed }
            }
            .onChange(of: canReadRecap) { _, available in
                if !available && showingRecap { model.recapReview.cancel() }
            }
            .sheet(isPresented: $showingRecap, onDismiss: recapDismissed) {
                WeeklyRecapView(voltState: model.voltState,
                                weeklyGreenShare: model.weeklyGreenShare,
                                streak: model.streak.current,
                                badges: model.unlockedAchievements.count) {
                    if showingRecap { model.recapReview.cancel() }
                    review.cancel()
                }
                .onAppear {
                    if canReadRecap { model.recapReview.begin(afterInterstitial: recapFollowedAd) }
                }
            }
            .sheet(isPresented: $showingPaywall) { PaywallView(store: pro) }
            .reviewWhenIdle(review, isIdle: reviewIdle)
        }
        }
    }

    @ViewBuilder private var careCard: some View {
        VStack(spacing: 4) {
            Text("Battery Care").font(.headline)
            switch model.careScore.confidence {
            case .insufficient:
                Text("Getting to know your battery…").foregroundStyle(.secondary)
            case .estimating:
                // Honest-estimate invariant: never render a fabricated number — only show
                // a score when the engine actually produced one.
                if let value = model.careScore.value {
                    Text("\(value)").font(.system(size: 44, weight: .bold))
                        .foregroundStyle(tintColor)
                } else {
                    Text("Getting to know your battery…").foregroundStyle(.secondary)
                }
            }
        }
        .padding().frame(maxWidth: .infinity)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 16))
    }

    @ViewBuilder private var streakRow: some View {
        if model.streak.current > 0 {
            HStack(spacing: 6) {
                Image(systemName: model.streak.frozeMostRecentDay ? "snowflake" : "flame.fill")
                    .foregroundStyle(model.streak.frozeMostRecentDay ? Color.cyan : Color.orange)
                Text("\(model.streak.current)-day care streak")
                    .font(.subheadline.weight(.semibold))
            }
        } else {
            Label("Keep Volt healthy to start a streak", systemImage: "flame")
                .font(.subheadline).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private var achievementsRow: some View {
        if model.unlockedAchievements.isEmpty {
            Label("Earn badges by keeping Volt healthy", systemImage: "rosette")
                .font(.caption).foregroundStyle(.secondary)
        } else {
            HStack(spacing: 16) {
                ForEach(Achievement.allCases.filter { model.unlockedAchievements.contains($0) },
                        id: \.self) { badge in
                    VStack(spacing: 3) {
                        Image(systemName: badgeIcon(badge)).font(.title3)
                        Text(badgeName(badge)).font(.caption2)
                    }
                    .foregroundStyle(.primary)
                }
            }
        }
    }

    private func badgeIcon(_ a: Achievement) -> String {
        switch a {
        case .goldilocks: "circle.lefthalf.filled"
        case .coolCustomer: "snowflake"
        case .noDrama: "checkmark.seal.fill"
        case .nightOwlReformed: "moon.stars.fill"
        case .centenarian: "100.circle.fill"
        }
    }

    private func badgeName(_ a: Achievement) -> LocalizedStringKey {
        switch a {
        case .goldilocks: "Goldilocks"
        case .coolCustomer: "Cool"
        case .noDrama: "No Drama"
        case .nightOwlReformed: "Night Owl"
        case .centenarian: "100-day"
        }
    }
}

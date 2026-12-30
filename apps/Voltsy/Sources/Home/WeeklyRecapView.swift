// apps/Voltsy/Sources/Home/WeeklyRecapView.swift
// "This week with Volt" recap card (spec §200) — screenshot-optimized for organic shares.
import SwiftUI
import VoltsyCore
import VoltMascot
import BatteryEngines
import Monetization

struct WeeklyRecapView: View {
    let voltState: VoltState?
    let weeklyGreenShare: Double?
    let streak: Int
    let badges: Int
    let onBannerPresentation: () -> Void
    @Environment(ProStore.self) private var pro
    @Environment(ConsentManager.self) private var consent

    var body: some View {
        VStack(spacing: 0) {
            recapCard
            if Monetization.AdGate.shouldShowAds(access: pro.access, hasConsent: consent.canShowAds,
                                    completedSessions: consent.sessionCount,
                                    graceSessions: AdConfig.graceSessions) {
                AdBanner(adUnitID: AdConfig.bannerUnitID, onWillPresentScreen: onBannerPresentation)
                    .frame(height: 60)
            }
        }
    }

    private var recapCard: some View {
        VStack(spacing: 20) {
            Text("This week with Volt").font(.title2.bold())
            if let voltState {
                VoltView(state: voltState, size: 160).frame(height: 170)
            }
            VStack(spacing: 6) {
                if let weeklyGreenShare {
                    let percent = Int((weeklyGreenShare * 100).rounded())
                    Text("Daily average of \(percent)% in range")
                        .font(.title3.weight(.semibold))
                    Text("Volt averages each day’s share of readings between 20% and 80% charge. Days without readings are skipped.")
                        .font(.caption).foregroundStyle(.secondary)
                } else {
                    Text("Waiting for your first battery reading.")
                }
            }
            .multilineTextAlignment(.center)
            HStack(spacing: 28) {
                stat("\(streak)", streak == 1 ? "day in a row" : "days in a row", "flame.fill", .orange)
                stat("\(badges)", badges == 1 ? "badge" : "badges", "rosette", .yellow)
            }
            Text("voltsy").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
        }
        .padding(28)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            LinearGradient(colors: [Color(red: 0.36, green: 0.80, blue: 0.55).opacity(0.18), .clear],
                           startPoint: .top, endPoint: .bottom)
        )
    }

    private func stat(_ value: String, _ label: LocalizedStringKey, _ icon: String, _ color: Color) -> some View {
        VStack(spacing: 4) {
            Image(systemName: icon).font(.title2).foregroundStyle(color)
            Text(value).font(.title.bold())
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
    }
}

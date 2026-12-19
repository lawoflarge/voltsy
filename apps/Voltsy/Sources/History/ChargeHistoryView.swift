// apps/Voltsy/Sources/History/ChargeHistoryView.swift
// P2 — honest "charge level over time" line chart. Free shows the last 7 days; Pro unlocks
// the full retained history. Never labeled capacity/health. Carries a dezent banner.
import SwiftUI
import Charts
import VoltsyCore
import BatteryEngines
import BatteryStore
import Monetization

struct ChargeHistoryView: View {
    let store: BatteryStore
    let onUpgrade: () -> Void
    @Environment(ProStore.self) private var pro
    @Environment(ConsentManager.self) private var consent
    @State private var points: [ChargePoint] = []

    private var windowDays: Int { pro.isPro ? 90 : 7 }

    var body: some View {
        List {
            Section {
                if points.isEmpty {
                    Text("Getting to know your battery… check back after a little while.")
                        .foregroundStyle(.secondary)
                } else {
                    Chart(points) { p in
                        LineMark(x: .value("Time", p.timestamp),
                                 y: .value("Charge", p.level * 100))
                        .interpolationMethod(.monotone)
                        .foregroundStyle(.green)
                    }
                    .chartYScale(domain: 0...100)
                    .chartYAxisLabel("Charge level (%)")
                    .frame(height: 220)
                }
            } header: {
                if pro.isPro { Text("Last 90 days") } else { Text("Last 7 days") }
            } footer: {
                Text("Your charge level over time — not battery capacity or health.")
            }

            if pro.access == .free {
                Section {
                    Button(action: onUpgrade) {
                        Label("Unlock 90 days of history with Pro", systemImage: "sparkles")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    }
                    .disabled(pro.purchaseInFlight)
                }
            }

            if Monetization.AdGate.shouldShowAds(access: pro.access, hasConsent: consent.canShowAds,
                                    completedSessions: consent.sessionCount,
                                    graceSessions: AdConfig.graceSessions) {
                Section { AdBanner(adUnitID: AdConfig.bannerUnitID).frame(height: 60) }
            }
        }
        .navigationTitle("Charge History")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: windowDays) { reload() }
    }

    private func reload() {
        let since = Calendar.current.date(byAdding: .day, value: -windowDays, to: Date()) ?? Date()
        let samples = (try? store.samples(since: since)) ?? []
        points = ChargeHistoryEngine.points(from: samples, since: since)
    }
}

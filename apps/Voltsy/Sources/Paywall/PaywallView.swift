// apps/Voltsy/Sources/Paywall/PaywallView.swift
// Value-first, one-time paywall (spec §10): the user has already felt Volt; lead with the
// emotional ad-free promise, not dry diagnostics. Restore is prominent and bulletproof.
import SwiftUI
import VoltsyCore
import VoltMascot
import Monetization

struct PaywallView: View {
    let store: ProStore
    @Environment(\.dismiss) private var dismiss
    @State private var visible = false

    private var status: LocalizedStringKey? {
        switch store.checkout {
        case .idle: nil
        case .pending: "Waiting for purchase approval."
        case .awaitingAccess: "Your purchase is being confirmed. You can try restoring it."
        case .unverified: "Apple couldn’t verify this purchase. Try restoring it."
        case .purchaseFailed: "Purchase interrupted. Restore Purchases to check your access."
        case .restoreFailed: "Couldn’t restore purchases. Check your connection and try again."
        case .nothingToRestore: "No Pro purchase was found for this Apple Account."
        }
    }

    // Every line here must map to code that actually gates on `isPro`. Cosmetics/skins and
    // "deluxe widgets" were advertised without any implementation behind them and are gone;
    // the custom alert thresholds are a real Pro gate that was never named.
    private let perks: [(String, LocalizedStringKey)] = [
        ("bolt.slash.fill", "Zero ads, forever"),
        ("clock.arrow.circlepath", "90 days of charge history"),
        ("snowflake", "Unlimited Power Nap streak freezes"),
        ("bell.badge", "Custom charge alert thresholds"),
    ]

    var body: some View {
        ScrollView {
            VStack(spacing: 22) {
                VoltView(state: VoltState(mood: .energetic, bellyFill: 1.0, tint: .green), size: 130)
                    .frame(height: 140).padding(.top, 12)

                VStack(spacing: 6) {
                    Text("Keep Volt happy forever").font(.title.bold())
                        .multilineTextAlignment(.center)
                    Text("Pay once. Never see an ad again.")
                        .font(.subheadline).foregroundStyle(.secondary)
                }

                VStack(alignment: .leading, spacing: 14) {
                    ForEach(perks, id: \.0) { perk in
                        HStack(spacing: 12) {
                            Image(systemName: perk.0).font(.headline)
                                .foregroundStyle(.green).frame(width: 26)
                            Text(perk.1).font(.subheadline)
                            Spacer()
                        }
                    }
                }
                .padding().frame(maxWidth: .infinity)
                .background(.quaternary, in: RoundedRectangle(cornerRadius: 18))

                if store.purchaseInFlight {
                    ProgressView("Checking with the App Store…")
                } else if store.access == .free {
                    if store.loadingPrice {
                        ProgressView("Loading price…")
                    } else if let offer = store.product {
                        Button {
                            Task { await store.purchase(offer, ifPresented: { visible }) }
                        } label: {
                            Text("Unlock Pro for \(store.displayPrice)")
                                .font(.headline)
                                .frame(maxWidth: .infinity).padding(.vertical, 14)
                        }
                        .buttonStyle(.borderedProminent)
                    } else {
                        Button("Retry loading price") { Task { await store.loadPrice() } }
                    }
                }

                if let status, !store.purchaseInFlight {
                    Text(status).font(.subheadline).multilineTextAlignment(.center)
                }
                Button("Restore Purchases") { Task { await store.restore() } }
                    .font(.subheadline.weight(.semibold))
                    .disabled(store.purchaseInFlight)

                Text("One-time purchase, no subscription. Pro is tied to your Apple ID and restores on every device.")
                    .font(.caption2).foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .padding()
        }
        .overlay(alignment: .topTrailing) {
            Button { dismiss() } label: { Image(systemName: "xmark.circle.fill") }
                .accessibilityLabel("Close")
                .font(.title2).foregroundStyle(.secondary).padding()
        }
        .onAppear { visible = true }
        .onDisappear { visible = false }
        .onChange(of: store.isPro, initial: true) { _, unlocked in
            if unlocked { dismiss() }
        }
        .task { await store.loadPrice() }
    }
}

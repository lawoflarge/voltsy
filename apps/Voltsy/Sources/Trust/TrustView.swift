// apps/Voltsy/Sources/Trust/TrustView.swift
// F2 — turns the iOS limitation into a trust asset. No fake numbers; points to Settings.
import SwiftUI

struct TrustView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Label("Why Volt never shows a \"battery health %\"", systemImage: "checkmark.shield.fill")
                    .font(.title3.bold())

                row("What Volt can measure",
                    "Volt estimates your charging habits on this iPhone. It cannot read Apple's battery health, maximum capacity or cycle count.")
                row("Where to check battery health",
                    "Open Settings and tap Battery. On iPhone 15 and later, tap Battery Health for maximum capacity and cycle count. On iPhone 14 and earlier, tap Battery Health & Charging for maximum capacity.")
                row("Why the charge level can differ",
                    "iOS can round the charge level it shares with apps. You might see 80% here while the status bar shows 78%.")
                row("What I do instead",
                    "I give honest, on-device estimates and gentle care habits — and I tell you when I'm unsure rather than inventing a number.")

                Button {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                } label: {
                    Label("Open Voltsy Settings", systemImage: "gear")
                }
                .buttonStyle(.borderedProminent)
                .padding(.top, 4)
            }
            .padding()
        }
        .navigationTitle("Honest by design")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func row(_ title: LocalizedStringKey, _ body: LocalizedStringKey) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.headline)
            Text(body).font(.subheadline).foregroundStyle(.secondary)
        }
    }
}

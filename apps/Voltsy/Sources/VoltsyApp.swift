// apps/Voltsy/Sources/VoltsyApp.swift
import SwiftUI
import BatteryStore
import Monetization

@main
struct VoltsyApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @State private var countedLaunch = false
    @State private var promptsInFlight = false
    @State private var launchPromptsFinished = false
    @State private var model: HomeViewModel = {
        // App Group is deferred until the Widget/Live Activity ships. Calling shared()
        // without the entitlement is a hard SwiftData fatalError (NOT a catchable throw),
        // so `try?` can't save us — use the on-device store directly for now.
        return HomeViewModel(store: try? BatteryStore.local())
    }()
    @State private var proStore = ProStore()
    @State private var consent = ConsentManager()
    @State private var gate = AdGate()
    @State private var interstitial = InterstitialAdManager()

    private var home: some View {
        HomeView(model: model, launchPromptsFinished: launchPromptsFinished)
            .environment(proStore)
            .environment(consent)
            .environment(gate)
            .environment(interstitial)
    }

    private var isCapturing: Bool {
        #if DEBUG
        ScreenshotMode.requested != nil
        #else
        false
        #endif
    }

    var body: some Scene {
        WindowGroup {
            #if DEBUG
            if let captureScreen = ScreenshotMode.requested {
                ScreenshotHost(screen: captureScreen)
            } else {
                home
            }
            #else
            home
            #endif
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            guard !isCapturing, phase == .active else { return }
            model.tick(onActivation: true)
            if !countedLaunch {
                countedLaunch = true
                AdGate.bumpSession()
            } else {
                Task { await proStore.retryAccessIfNeeded() }
            }
            scheduleLaunchPrompts()
        }
        .onChange(of: proStore.access) { _, _ in scheduleLaunchPrompts() }
    }

    // Let the first StoreKit result arrive before asking for ad permissions. System
    // prompts must be sequenced in the foreground to avoid dropping the ATT sheet.
    private func scheduleLaunchPrompts() {
        guard !isCapturing, scenePhase == .active, !promptsInFlight,
              proStore.access != .unresolved,
              !launchPromptsFinished || (proStore.access == .free && !consent.canShowAds) else { return }
        promptsInFlight = true
        Task {
            defer { promptsInFlight = false }
            try? await Task.sleep(for: .milliseconds(600))
            guard UIApplication.shared.applicationState == .active,
                  proStore.access != .unresolved else { return }
            if proStore.access == .free { await consent.requestATTIfNeeded() }
            if !launchPromptsFinished { await model.requestNotificationPermission() }
            if proStore.access == .free { await consent.startAds(for: proStore) }
            launchPromptsFinished = true
        }
    }
}

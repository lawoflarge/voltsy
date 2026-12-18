// apps/Voltsy/Sources/Ads/AdBanner.swift
// Anchored adaptive AdMob banner for secondary screens. Home has no banner.
import SwiftUI
@preconcurrency import GoogleMobileAds

struct AdBanner: UIViewRepresentable {
    let adUnitID: String
    var onWillPresentScreen: (() -> Void)? = nil

    @MainActor
    final class Coordinator: NSObject, BannerViewDelegate {
        var onWillPresentScreen: (() -> Void)?

        func bannerViewWillPresentScreen(_ bannerView: BannerView) {
            onWillPresentScreen?()
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> BannerView {
        let banner = BannerView()
        context.coordinator.onWillPresentScreen = onWillPresentScreen
        banner.delegate = context.coordinator
        banner.adUnitID = adUnitID
        banner.adSize = currentOrientationAnchoredAdaptiveBanner(width: UIScreen.main.bounds.width)
        banner.rootViewController = Self.rootViewController()
        banner.load(Request())
        return banner
    }

    func updateUIView(_ uiView: BannerView, context: Context) {
        context.coordinator.onWillPresentScreen = onWillPresentScreen
    }

    @MainActor
    private static func rootViewController() -> UIViewController? {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap { $0.windows }
            .first { $0.isKeyWindow }?.rootViewController
    }
}

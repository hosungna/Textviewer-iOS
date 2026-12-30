import SwiftUI
import UIKit
import AppTrackingTransparency
import GoogleMobileAds

/// Requests App Tracking Transparency authorization, then initializes the Google Mobile Ads SDK.
/// The banner is only loaded after this flow finishes (so personalized ads are never requested
/// before the user has answered the ATT prompt).
final class AdsManager: ObservableObject {
    /// AdMob (hosungna.cpa@gmail.com / pub-2947983745736162) — iOS app "Textviewer".
    static let admobAppID = "ca-app-pub-2947983745736162~TEXTVIEWER_IOS_PLACEHOLDER"
    /// AdMob iOS Banner ad unit "Textviewer iOS Banner".
    static let bannerUnitID = "ca-app-pub-2947983745736162/TEXTVIEWER_BANNER_PLACEHOLDER"

    @Published var isReady = false
    private var didStart = false

    func start() {
        guard !didStart else { return }
        didStart = true
        ATTrackingManager.requestTrackingAuthorization { [weak self] _ in
            DispatchQueue.main.async {
                MobileAds.shared.start()
                self?.isReady = true
            }
        }
    }
}

/// SwiftUI wrapper around the Google Mobile Ads `BannerView` (GADBannerView).
struct BannerAdView: UIViewRepresentable {
    let adSize: AdSize
    let adUnitID: String

    func makeUIView(context: Context) -> BannerView {
        let banner = BannerView(adSize: adSize)
        banner.adUnitID = adUnitID
        banner.delegate = context.coordinator
        banner.rootViewController = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap { $0.windows }
            .first(where: { $0.isKeyWindow })?.rootViewController
        banner.load(Request())
        return banner
    }

    func updateUIView(_ uiView: BannerView, context: Context) {}

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    final class Coordinator: NSObject, BannerViewDelegate {
        func bannerViewDidReceiveAd(_ bannerView: BannerView) {
            // Banner loaded.
        }

        func bannerView(_ bannerView: BannerView, didFailToReceiveAdWithError error: Error) {
            // No fill or offline: keep the rest of the screen usable.
        }
    }
}

/// Bottom anchored adaptive banner used as the app's banner slot.
struct BannerAdContainer: View {
    let adUnitID: String
    var background: Color = Color(.systemBackground)

    var body: some View {
        let adSize = largeAnchoredAdaptiveBanner(width: UIScreen.main.bounds.width)
        BannerAdView(adSize: adSize, adUnitID: adUnitID)
            .frame(width: adSize.size.width, height: adSize.size.height)
            .frame(maxWidth: .infinity)
            .background(background)
    }
}

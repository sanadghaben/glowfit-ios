import GoogleMobileAds
import UIKit

/// يدير تحميل وعرض الإعلان البيني (بملء الشاشة) — بيحترم حالة الاشتراك تلقائياً.
/// التصميم النهائي: بيطلع بس بعد ما تسكّر نتيجة فحص البشرة، مرة كل 10 دقايق على الأكثر،
/// ومش بأول 24 ساعة بعد تنزيل التطبيق.
final class InterstitialAdManager: NSObject, GADFullScreenContentDelegate {
    static let shared = InterstitialAdManager()

    // معرّف الإعلان البيني الحقيقي من حساب AdMob
    private let adUnitID = "ca-app-pub-8721673493100580/2341030714" // حقيقي بكل النسخ

    private var interstitial: GADInterstitialAd?
    private var isPremium = false

    private let minGap: TimeInterval = 10 * 60
    private let firstDayGrace: TimeInterval = 24 * 60 * 60
    private let d = UserDefaults.standard

    private override init() {
        super.init()
        if d.object(forKey: "gf_first_open_at") == nil {
            d.set(Date().timeIntervalSince1970, forKey: "gf_first_open_at")
        }
        loadAd()
    }

    private var canShowNow: Bool {
        let now = Date().timeIntervalSince1970
        let firstOpen = d.double(forKey: "gf_first_open_at")
        let lastShown = d.double(forKey: "gf_interstitial_last_shown")
        return now - firstOpen >= firstDayGrace && now - lastShown >= minGap
    }

    /// نحدّث حالة الاشتراك كل ما نعرف فيها شي جديد (بتنادى من أي مكان بعد ما نجيب البروفايل)
    func updatePremiumStatus(_ premium: Bool) {
        isPremium = premium
    }

    private func loadAd() {
        let request = GADRequest()
        GADInterstitialAd.load(withAdUnitID: adUnitID, request: request) { [weak self] ad, error in
            guard let self = self, error == nil else { return }
            self.interstitial = ad
            self.interstitial?.fullScreenContentDelegate = self
        }
    }

    /// تعرض الإعلان البيني لو: المستخدمة مش Premium، وفيه إعلان جاهز حالياً
    func showIfAppropriate() {
        guard !isPremium, canShowNow, let interstitial = interstitial,
              let rootVC = UIApplication.shared.connectedScenes
                .compactMap({ $0 as? UIWindowScene })
                .first?.windows.first(where: { $0.isKeyWindow })?.rootViewController else {
            return
        }
        // لو في شاشة مفتوحة فوق (sheet)، منعرض من فوقها
        var top = rootVC
        while let presented = top.presentedViewController { top = presented }
        d.set(Date().timeIntervalSince1970, forKey: "gf_interstitial_last_shown")
        interstitial.present(fromRootViewController: top)
    }

    // بعد ما ينعرض الإعلان (أو يفشل)، نحضّر وحد جديد للمرة الجاية
    func ad(_ ad: GADFullScreenPresentingAd, didFailToPresentFullScreenContentWithError error: Error) {
        self.interstitial = nil
        loadAd()
    }

    func adDidDismissFullScreenContent(_ ad: GADFullScreenPresentingAd) {
        self.interstitial = nil
        loadAd()
    }
}

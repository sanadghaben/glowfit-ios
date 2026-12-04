import UIKit
import FirebaseCore
import FirebaseMessaging
import UserNotifications
import GoogleSignIn
import GoogleMobileAds
import AppTrackingTransparency

/// يهيّئ Firebase وGoogle Sign-In وإعلانات AdMob ويدير رمز الجهاز (FCM Token) — لازم لاستقبال إشعارات الدفع الحقيقية
class AppDelegate: NSObject, UIApplicationDelegate, MessagingDelegate, UNUserNotificationCenterDelegate {

    private static var didStartAds = false

    /// أرقام أجهزة الاختبار (موبايل سند). ضيف الرقم اللي بيطلع بـ Xcode Console
    static let testDeviceIDs: [String] = []

    /// يشغّل AdMob مرة وحدة فقط — بعد ما ينتهي طلب إذن التتبع (ATT)
    static func startAdsIfNeeded() {
        guard !didStartAds else { return }
        didStartAds = true
        // أجهزة سند: AdMob بيعرض عليها إعلانات حقيقية بس معلّمة "Test Ad"، فما بينحسب ضغط أو مشاهدة
        // وما بيتأثر حساب AdMob. رقم الجهاز بيطلع بـ Xcode Console أول مرة بيتحمّل إعلان.
        GADMobileAds.sharedInstance().requestConfiguration.testDeviceIdentifiers = testDeviceIDs
        GADMobileAds.sharedInstance().start { _ in
            // نجهّز إعلان المكافأة لفحص البشرة من أول ما يشتغل AdMob
            DispatchQueue.main.async { RewardedAdManager.shared.preload() }
        }
    }

    /// نافذة إذن التتبع (ATT) — بتنطلب من GlowFitApp عند تحوّل الواجهة لحالة النشاط (scenePhase == .active)،
    /// لأن applicationDidBecomeActive ما بتنادى بتطبيقات SwiftUI المبنية على الـ Scenes.
    /// بتنعرض مرة وحدة بس لأي مستخدم، وAdMob ما بيبدأ إلا بعد ما يرد المستخدم.
    static func requestTrackingPermissionThenStartAds() {
        guard ATTrackingManager.trackingAuthorizationStatus == .notDetermined else {
            startAdsIfNeeded()
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
            ATTrackingManager.requestTrackingAuthorization { _ in
                DispatchQueue.main.async { startAdsIfNeeded() }
            }
        }
    }

    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        FirebaseApp.configure()
        Messaging.messaging().delegate = self
        UNUserNotificationCenter.current().delegate = self

        // إعداد تسجيل الدخول بجوجل — رمز التطبيق الخاص بـ iOS (من Google Cloud Console)
        GIDSignIn.sharedInstance.configuration = GIDConfiguration(clientID: "449373874582-iu1qpl1g8r3j5todft0btrsb1b630slm.apps.googleusercontent.com")

        // لو المستخدمة سبق ووافقت على الإذن من قبل، نسجّل الجهاز تلقائياً كل مرة يفتح فيها التطبيق
        UNUserNotificationCenter.current().getNotificationSettings { settings in
            if settings.authorizationStatus == .authorized {
                DispatchQueue.main.async {
                    UIApplication.shared.registerForRemoteNotifications()
                }
            }
        }
        return true
    }

    // لازمة عشان يرجع تسجيل الدخول بجوجل على التطبيق بنجاح بعد ما يخلص بمتصفح آبل الداخلي
    func application(_ app: UIApplication, open url: URL, options: [UIApplication.OpenURLOptionsKey: Any] = [:]) -> Bool {
        return GIDSignIn.sharedInstance.handle(url)
    }

    // آبل بترجّعلنا الـ Device Token بعد ما نطلب الإذن ويوافق المستخدم — نمرره لـ Firebase
    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        Messaging.messaging().apnsToken = deviceToken
    }

    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
        print("فشل تسجيل الجهاز للإشعارات: \(error.localizedDescription)")
    }

    // Firebase بيرجّعلنا رمز فريد لهاد الجهاز (FCM Token) — بنحفظه بحساب المستخدمة عشان نقدر نبعتلها إشعارات لاحقاً
    func messaging(_ messaging: Messaging, didReceiveRegistrationToken fcmToken: String?) {
        guard let token = fcmToken else { return }
        GlowFitAPI.saveFCMToken(token)
    }

    // إشعار وصل والتطبيق مفتوح قدّامها — نعرضه برضو (مش بس لما التطبيق مقفول)
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification, withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound, .badge])
    }

    // المستخدمة ضغطت على الإشعار (سواء التطبيق مفتوح، بالخلفية، أو مقفول بالكامل) — ننقّلها للشاشة المناسبة
    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse, withCompletionHandler completionHandler: @escaping () -> Void) {
        let userInfo = response.notification.request.content.userInfo
        // نفس المسارات اللي بتبعتها لوحة التحكم (ونفس اللي بتتعامل معها شاشة الإشعارات)
        if let route = userInfo["route"] as? String {
            let tab: Tab? = {
                switch route {
                case "reports": return .reports
                case "community", "support": return .community
                case "routine": return .routine
                case "home", "store": return .home // المتجر بيتفتح كـ sheet من الرئيسية
                default: return nil
                }
            }()
            if let tab = tab {
                DispatchQueue.main.async { NotificationRouter.shared.pendingTab = tab }
            }
        }
        completionHandler()
    }
}

//
//  AppAnalytics.swift
//  GlowFit
//
//  متابعة استخدام التطبيق عبر Firebase Analytics.
//  منبعت أسماء أحداث بس (بدون صور، بدون إيميلات، بدون نتائج البشرة).
//  الأرقام بتبين بـ Firebase Console ← Analytics (بتتأخر لحد 24 ساعة، والـ DebugView فوري).
//

import FirebaseAnalytics

enum AppAnalytics {

    /// حدث عام باسم وقيم بسيطة
    static func log(_ event: String, _ params: [String: Any]? = nil) {
        Analytics.logEvent(event, parameters: params)
    }

    /// أي شاشة انفتحت (التبويبات ما بتنبني من جديد، فمنبعتها يدوياً)
    static func screen(_ name: String) {
        Analytics.logEvent(AnalyticsEventScreenView, parameters: [AnalyticsParameterScreenName: name,
                                                                  AnalyticsParameterScreenClass: name])
    }

    /// منربط الأحداث بحساب المستخدمة (رقم الحساب بس، مش الإيميل). nil عند تسجيل الخروج
    static func setUser(_ id: String?) {
        Analytics.setUserID(id)
    }

    static func login(method: String)  { log(AnalyticsEventLogin, [AnalyticsParameterMethod: method]) }
    static func signUp(method: String) { log(AnalyticsEventSignUp, [AnalyticsParameterMethod: method]) }
}

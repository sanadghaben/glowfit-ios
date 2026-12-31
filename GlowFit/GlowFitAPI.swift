//
//  GlowFitAPI.swift
//  GlowFit
//
//  خدمة موحّدة لكل عمليات التوثيق (تسجيل دخول، تحقق من الرمز، استعادة كلمة مرور).
//  بنفس أسلوب الاتصال المستخدم أصلاً بـ SignupView.swift (URLSession مباشرة، بدون مكتبات إضافية).
//

import Foundation
import UIKit

// نخلي String نوع خطأ صالح (Error) عشان نقدر نستخدم Result<Void, String> بسهولة
// بكل أنحاء هذا الملف بدون تعقيد إضافي
extension String: Error {}

enum GlowFitAPI {

    // =====================================================
    // MARK: - تحويل تواريخ Supabase لصيغة مفهومة بالعربي
    // =====================================================
    // Postgres/PostgREST بيرجّع تواريخ بأشكال مختلفة شوي (مع/بدون كسور ثانية،
    // Z أو +00:00)، فبنجرب أكتر من صيغة لحد ما وحدة تنجح، بدل ما نرجع نص خام.

    static func parseSupabaseDate(_ raw: String) -> Date? {
        let formats = [
            "yyyy-MM-dd'T'HH:mm:ss.SSSSSSZZZZZ",
            "yyyy-MM-dd'T'HH:mm:ss.SSSZZZZZ",
            "yyyy-MM-dd'T'HH:mm:ssZZZZZ",
            "yyyy-MM-dd HH:mm:ss.SSSSSSZZZZZ",
            "yyyy-MM-dd HH:mm:ss.SSSZZZZZ",
            "yyyy-MM-dd HH:mm:ssZZZZZ"
        ]
        for format in formats {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.dateFormat = format
            if let date = formatter.date(from: raw) {
                return date
            }
        }
        // محاولة أخيرة بالمنسّق الرسمي (بيغطي حالات ISO8601 القياسية)
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return iso.date(from: raw)
    }

    /// وقت نسبي مفهوم بالعربي (زي "قبل 3 أيام"، "قبل ساعتين") بدل النص التقني الخام
    static func humanRelativeDate(_ raw: String) -> String {
        guard let date = parseSupabaseDate(raw) else { return L("time_a_while_ago") }
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = AppLanguage.locale
        formatter.unitsStyle = .full
        return formatter.localizedString(for: date, relativeTo: Date())
    }

    // نفس القيم المستخدمة بكل مكان تاني بالمشروع (لوحة التحكم، صفحة الهبوط، SignupView)
    // ⚠️ كل النسخ (Xcode والمتجر) بتتصل بالإنتاج — قرار سند 27 نوفمبر: ما في Staging للآيفون.
    // الإعلانات حقيقية بكل النسخ (قرار سند). جهاز سند منسجّله كجهاز تجريبي بـ AppDelegate.testDeviceIDs.
    static let supabaseURL = "https://ojaxkhkbyfkcwgavxihq.supabase.co"
    static let anonKey = "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6Im9qYXhraGtieWZrY3dnYXZ4aWhxIiwicm9sZSI6ImFub24iLCJpYXQiOjE3Nzc2NTIxNjQsImV4cCI6MjA5MzIyODE2NH0.g5fsf1h9nQ1E3XpBCKMIVkVb7lMCp0uUc5SLUEdNZpM"
    static let isStaging = false

    // =====================================================
    // MARK: - تخزين الجلسة (Session)
    // =====================================================
    // ملاحظة: UserDefaults مناسب للتجربة الحالية، بس الأفضل مستقبلاً نقلها
    // لـ Keychain (أكثر أماناً لتخزين التوكنات) قبل الإطلاق الرسمي.

    static func saveSession(accessToken: String, refreshToken: String, userId: String, email: String, expiresIn: Int = 3600) {
        UserDefaults.standard.set(accessToken, forKey: "gf_access_token")
        UserDefaults.standard.set(refreshToken, forKey: "gf_refresh_token")
        UserDefaults.standard.set(userId, forKey: "gf_user_id")
        UserDefaults.standard.set(email, forKey: "gf_user_email")
        UserDefaults.standard.set(Date().timeIntervalSince1970 + Double(expiresIn), forKey: "gf_token_expires_at")
        // بعد أي تسجيل دخول: لو رمز الجهاز (FCM) وصل قبل ما تسجّل دخولها، هلأ وقت نحفظه بحسابها
        syncFCMTokenIfNeeded()
        AppAnalytics.setUser(userId)
    }

    static func clearSession() {
        UserDefaults.standard.removeObject(forKey: "gf_access_token")
        UserDefaults.standard.removeObject(forKey: "gf_refresh_token")
        UserDefaults.standard.removeObject(forKey: "gf_user_id")
        UserDefaults.standard.removeObject(forKey: "gf_user_email")
        UserDefaults.standard.removeObject(forKey: "gf_token_expires_at")
        UserDefaults.standard.removeObject(forKey: "gf_fcm_token_saved_for")
        AppAnalytics.setUser(nil)
    }

    static var currentAccessToken: String? {
        UserDefaults.standard.string(forKey: "gf_access_token")
    }

    static var currentUserId: String? {
        UserDefaults.standard.string(forKey: "gf_user_id")
    }

    // =====================================================
    // MARK: - تجديد الجلسة تلقائياً قبل انتهائها
    // =====================================================
    // بيتأكد إنه الـ token صالح لدقيقتين إضافيتين عالأقل قبل أي طلب — لو قارب
    // ينتهي، بيجدده بصمت باستخدام الـ refresh_token قبل ما نكمل الطلب الأصلي.

    static func ensureFreshToken(completion: @escaping () -> Void) {
        let expiresAt = UserDefaults.standard.double(forKey: "gf_token_expires_at")
        let hasToken = currentAccessToken != nil
        let hasRefresh = UserDefaults.standard.string(forKey: "gf_refresh_token") != nil

        if hasToken && (expiresAt - Date().timeIntervalSince1970) > 120 {
            completion() // لسا في وقت كافي
            return
        }
        guard hasRefresh else {
            completion() // ما في شي نجدد منه، خلي الطلب يفشل ويوضح المشكلة الحقيقية
            return
        }

        guard let refreshToken = UserDefaults.standard.string(forKey: "gf_refresh_token"),
              let url = URL(string: "\(supabaseURL)/auth/v1/token?grant_type=refresh_token") else {
            completion()
            return
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue(anonKey, forHTTPHeaderField: "apikey")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? JSONSerialization.data(withJSONObject: ["refresh_token": refreshToken])

        URLSession.shared.dataTask(with: request) { data, response, _ in
            defer { completion() }
            guard let data = data,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let newAccessToken = json["access_token"] as? String,
                  let newRefreshToken = json["refresh_token"] as? String,
                  let expiresIn = json["expires_in"] as? Int else {
                return
            }
            UserDefaults.standard.set(newAccessToken, forKey: "gf_access_token")
            UserDefaults.standard.set(newRefreshToken, forKey: "gf_refresh_token")
            UserDefaults.standard.set(Date().timeIntervalSince1970 + Double(expiresIn), forKey: "gf_token_expires_at")
        }.resume()
    }

    static var currentUserEmail: String? {
        UserDefaults.standard.string(forKey: "gf_user_email")
    }

    // =====================================================
    // MARK: - تسجيل الدخول
    // =====================================================

    static func signIn(
        email: String,
        password: String,
        completion: @escaping (Result<Void, String>) -> Void
    ) {
        guard let url = URL(string: "\(supabaseURL)/auth/v1/token?grant_type=password") else {
            completion(.failure(L("api_invalid_url")))
            return
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue(anonKey, forHTTPHeaderField: "apikey")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? JSONSerialization.data(withJSONObject: [
            "email": email.trimmingCharacters(in: .whitespacesAndNewlines),
            "password": password
        ])

        URLSession.shared.dataTask(with: request) { data, response, error in
            DispatchQueue.main.async {
                if let error = error {
                    completion(.failure(String(format: L("api_network_error2"), error.localizedDescription)))
                    return
                }

                guard let httpResponse = response as? HTTPURLResponse, let data = data else {
                    completion(.failure(L("api_invalid_response")))
                    return
                }

                guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                    completion(.failure(L("api_read_response_failed")))
                    return
                }

                if (200...299).contains(httpResponse.statusCode),
                   let accessToken = json["access_token"] as? String,
                   let refreshToken = json["refresh_token"] as? String,
                   let user = json["user"] as? [String: Any],
                   let userId = user["id"] as? String,
                   let userEmail = user["email"] as? String {

                    let expiresIn = json["expires_in"] as? Int ?? 3600
                    saveSession(accessToken: accessToken, refreshToken: refreshToken, userId: userId, email: userEmail, expiresIn: expiresIn)
                    AppAnalytics.login(method: "email")
                    completion(.success(()))

                } else {
                    let rawMsg = (json["msg"] as? String) ?? (json["error_description"] as? String) ?? L("api_wrong_login_data")
                    completion(.failure(translateAuthError(rawMsg)))
                }
            }
        }.resume()
    }

    // =====================================================
    // MARK: - التحقق من رمز OTP (بعد التسجيل الجديد)
    // =====================================================

    static func verifyOTP(
        email: String,
        token: String,
        completion: @escaping (Result<Void, String>) -> Void
    ) {
        guard let url = URL(string: "\(supabaseURL)/auth/v1/verify") else {
            completion(.failure(L("api_invalid_url")))
            return
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue(anonKey, forHTTPHeaderField: "apikey")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? JSONSerialization.data(withJSONObject: [
            "email": email.trimmingCharacters(in: .whitespacesAndNewlines),
            "token": token,
            "type": "signup"
        ])

        URLSession.shared.dataTask(with: request) { data, response, error in
            DispatchQueue.main.async {
                if let error = error {
                    completion(.failure(String(format: L("api_network_error2"), error.localizedDescription)))
                    return
                }

                guard let httpResponse = response as? HTTPURLResponse, let data = data else {
                    completion(.failure(L("api_invalid_response")))
                    return
                }

                guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                    completion(.failure(L("api_read_response_failed")))
                    return
                }

                if (200...299).contains(httpResponse.statusCode),
                   let accessToken = json["access_token"] as? String,
                   let refreshToken = json["refresh_token"] as? String,
                   let user = json["user"] as? [String: Any],
                   let userId = user["id"] as? String,
                   let userEmail = user["email"] as? String {

                    let expiresIn = json["expires_in"] as? Int ?? 3600
                    saveSession(accessToken: accessToken, refreshToken: refreshToken, userId: userId, email: userEmail, expiresIn: expiresIn)
                    AppAnalytics.signUp(method: "email")
                    AppAnalytics.log("signup_done", ["method": "email"])
                    completion(.success(()))

                } else {
                    let rawMsg = (json["msg"] as? String) ?? (json["error_description"] as? String) ?? L("api_wrong_otp")
                    completion(.failure(translateAuthError(rawMsg)))
                }
            }
        }.resume()
    }

    // =====================================================
    // MARK: - استعادة كلمة المرور
    // =====================================================

    static func sendPasswordReset(
        email: String,
        completion: @escaping (Result<Void, String>) -> Void
    ) {
        guard let url = URL(string: "\(supabaseURL)/auth/v1/recover") else {
            completion(.failure(L("api_invalid_url")))
            return
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue(anonKey, forHTTPHeaderField: "apikey")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? JSONSerialization.data(withJSONObject: [
            "email": email.trimmingCharacters(in: .whitespacesAndNewlines)
        ])

        URLSession.shared.dataTask(with: request) { data, response, error in
            DispatchQueue.main.async {
                if let error = error {
                    completion(.failure(String(format: L("api_network_error2"), error.localizedDescription)))
                    return
                }
                guard let httpResponse = response as? HTTPURLResponse else {
                    completion(.failure(L("api_invalid_response")))
                    return
                }
                // Supabase بيرجع 200 دايماً بعملية الاستعادة (حتى لو الإيميل مش مسجل، لأسباب أمنية)
                if (200...299).contains(httpResponse.statusCode) {
                    completion(.success(()))
                } else {
                    completion(.failure(L("api_send_reset_link_retry")))
                }
            }
        }.resume()
    }

    // =====================================================
    // MARK: - تسجيل الخروج
    // =====================================================

    static func signOut() {
        clearFCMTokenOnServer() // عشان ما توصل إشعارات هالحساب لهالجهاز بعد تسجيل الخروج
        clearSession()
        // (اختياري) استدعاء /auth/v1/logout لإبطال الـ refresh token من طرف السيرفر أيضاً
        guard let token = currentAccessToken,
              let url = URL(string: "\(supabaseURL)/auth/v1/logout") else { return }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue(anonKey, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        URLSession.shared.dataTask(with: request).resume()
    }

    // =====================================================
    // MARK: - إعادة إرسال رمز التحقق
    // =====================================================

    static func resendOTP(
        email: String,
        completion: @escaping (Result<Void, String>) -> Void
    ) {
        guard let url = URL(string: "\(supabaseURL)/auth/v1/resend") else {
            completion(.failure(L("api_invalid_url")))
            return
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue(anonKey, forHTTPHeaderField: "apikey")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? JSONSerialization.data(withJSONObject: [
            "type": "signup",
            "email": email.trimmingCharacters(in: .whitespacesAndNewlines)
        ])

        URLSession.shared.dataTask(with: request) { data, response, error in
            DispatchQueue.main.async {
                if let error = error {
                    completion(.failure(String(format: L("api_network_error2"), error.localizedDescription)))
                    return
                }
                guard let httpResponse = response as? HTTPURLResponse else {
                    completion(.failure(L("api_invalid_response")))
                    return
                }
                if (200...299).contains(httpResponse.statusCode) {
                    completion(.success(()))
                } else {
                    var msg = L("otp_resend_failed")
                    if let data = data,
                       let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                       let rawMsg = (json["msg"] as? String) ?? (json["error_description"] as? String) {
                        msg = translateAuthError(rawMsg)
                    }
                    completion(.failure(msg))
                }
            }
        }.resume()
    }

    // =====================================================
    // MARK: - جلب بيانات البروفايل الحقيقية
    // =====================================================

    struct GFProfile: Decodable {
        let id: String
        let email: String?
        let full_name: String?
        let phone: String?
        let avatar_url: String?
        let skin_type: String?
        let skin_concerns: [String]?
        let subscription_tier: String?
        let notifications_enabled: Bool?
    }

    static func fetchMyProfile(completion: @escaping (Result<GFProfile, String>) -> Void) {
        ensureFreshToken {
        guard let userId = currentUserId, let token = currentAccessToken else {
            completion(.failure(L("api_no_logged_user")))
            return
        }
        guard let url = URL(string: "\(supabaseURL)/rest/v1/profiles?select=*&id=eq.\(userId)") else {
            completion(.failure(L("api_invalid_url")))
            return
        }
        var request = URLRequest(url: url)
        request.setValue(anonKey, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")

        URLSession.shared.dataTask(with: request) { data, response, error in
            DispatchQueue.main.async {
                guard error == nil, let data = data else {
                    completion(.failure(L("api_server_connect_failed")))
                    return
                }
                guard let rows = try? JSONDecoder().decode([GFProfile].self, from: data), let first = rows.first else {
                    completion(.failure(L("api_load_account_failed")))
                    return
                }
                completion(.success(first))
            }
        }.resume()
        }
    }

    // =====================================================
    // MARK: - تسجيل جهاز ودولة المستخدمة (مرة وحدة)
    // =====================================================

    /// بعد الدخول أو فتح التطبيق: إذا signup_platform أو signup_country فاضي، منعبّي الناقص بس.
    /// الدولة من إعدادات الجوال (Region)، بدون أي إذن موقع.
    static func recordSignupDeviceIfNeeded() {
        guard let uid = currentUserId else { return }
        let doneKey = "gf_signup_device_done_\(uid)"
        if UserDefaults.standard.bool(forKey: doneKey) { return }
        ensureFreshToken {
            guard let token = currentAccessToken,
                  let url = URL(string: "\(supabaseURL)/rest/v1/profiles?id=eq.\(uid)&select=signup_platform,signup_country") else { return }
            var get = URLRequest(url: url)
            get.setValue(anonKey, forHTTPHeaderField: "apikey")
            get.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            URLSession.shared.dataTask(with: get) { data, response, _ in
                guard (response as? HTTPURLResponse)?.statusCode == 200, let data,
                      let row = (try? JSONSerialization.jsonObject(with: data) as? [[String: Any]])?.first else { return }
                var patch: [String: Any] = [:]
                if (row["signup_platform"] as? String ?? "").isEmpty { patch["signup_platform"] = "ios" }
                if (row["signup_country"] as? String ?? "").isEmpty {
                    let code = (Locale.current.region?.identifier ?? "").uppercased()
                    if code.count == 2, code.allSatisfy({ $0.isASCII && $0.isLetter }) { patch["signup_country"] = code }
                }
                if patch.isEmpty { UserDefaults.standard.set(true, forKey: doneKey); return }
                guard let pURL = URL(string: "\(supabaseURL)/rest/v1/profiles?id=eq.\(uid)") else { return }
                var req = URLRequest(url: pURL)
                req.httpMethod = "PATCH"
                req.setValue(anonKey, forHTTPHeaderField: "apikey")
                req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
                req.setValue("application/json", forHTTPHeaderField: "Content-Type")
                req.setValue("return=minimal", forHTTPHeaderField: "Prefer")
                req.httpBody = try? JSONSerialization.data(withJSONObject: patch)
                URLSession.shared.dataTask(with: req) { _, r, _ in
                    if let c = (r as? HTTPURLResponse)?.statusCode, (200..<300).contains(c) {
                        UserDefaults.standard.set(true, forKey: doneKey)
                    }
                }.resume()
            }.resume()
        }
    }

    /// آخر مرة فتح فيها المستخدم التطبيق — بنحدّث profiles.last_opened_at لصف المستخدم نفسه بس.
    /// مرة وحدة كل ساعة كحد أقصى عشان ما نكثّر الطلبات. لو العمود لسا مش موجود (400) ما بيصير إشي.
    static func recordLastOpened() {
        guard let uid = currentUserId else { return }
        let key = "gf_last_opened_sent_at"
        let last = UserDefaults.standard.double(forKey: key)
        let now = Date()
        if last > 0, now.timeIntervalSince1970 - last < 3600 { return }
        ensureFreshToken {
            guard let token = currentAccessToken,
                  let url = URL(string: "\(supabaseURL)/rest/v1/profiles?id=eq.\(uid)") else { return }
            let iso = ISO8601DateFormatter().string(from: now)
            var req = URLRequest(url: url)
            req.httpMethod = "PATCH"
            req.setValue(anonKey, forHTTPHeaderField: "apikey")
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.setValue("return=minimal", forHTTPHeaderField: "Prefer")
            req.httpBody = try? JSONSerialization.data(withJSONObject: ["last_opened_at": iso])
            URLSession.shared.dataTask(with: req) { _, r, _ in
                if let c = (r as? HTTPURLResponse)?.statusCode, (200..<300).contains(c) {
                    UserDefaults.standard.set(now.timeIntervalSince1970, forKey: key)
                }
            }.resume()
        }
    }

    // =====================================================
    // MARK: - تحديث بيانات البروفايل الشخصية
    // =====================================================

    // =====================================================
    // MARK: - رفع صورة البروفايل الحقيقية
    // =====================================================

    static func uploadAvatar(imageData: Data, completion: @escaping (Result<String, String>) -> Void) {
        ensureFreshToken {
        guard let userId = currentUserId, let token = currentAccessToken else {
            completion(.failure(L("api_no_logged_user")))
            return
        }
        let path = "\(userId)/avatar.jpg"
        guard let uploadURL = URL(string: "\(supabaseURL)/storage/v1/object/avatars/\(path)") else {
            completion(.failure(L("api_invalid_url")))
            return
        }

        var uploadRequest = URLRequest(url: uploadURL)
        uploadRequest.httpMethod = "POST"
        uploadRequest.setValue(anonKey, forHTTPHeaderField: "apikey")
        uploadRequest.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        uploadRequest.setValue("image/jpeg", forHTTPHeaderField: "Content-Type")
        uploadRequest.setValue("true", forHTTPHeaderField: "x-upsert") // نسمح باستبدال الصورة القديمة
        uploadRequest.httpBody = imageData

        URLSession.shared.dataTask(with: uploadRequest) { _, response, error in
            if let error = error {
                DispatchQueue.main.async { completion(.failure(String(format: L("api_upload_image_failed"), error.localizedDescription))) }
                return
            }
            guard let httpResponse = response as? HTTPURLResponse, (200...299).contains(httpResponse.statusCode) else {
                DispatchQueue.main.async { completion(.failure(L("api_upload_image_failed2"))) }
                return
            }

            // الصورة انرفعت — هلق نحدّث رابطها بجدول profiles
            let publicURL = "\(supabaseURL)/storage/v1/object/public/avatars/\(path)"
            guard let updateURL = URL(string: "\(supabaseURL)/rest/v1/profiles?id=eq.\(userId)") else {
                DispatchQueue.main.async { completion(.success(publicURL)) }
                return
            }
            var updateRequest = URLRequest(url: updateURL)
            updateRequest.httpMethod = "PATCH"
            updateRequest.setValue(anonKey, forHTTPHeaderField: "apikey")
            updateRequest.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            updateRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
            updateRequest.setValue("return=minimal", forHTTPHeaderField: "Prefer")
            // نضيف طابع زمني للرابط عشان الصورة الجديدة تتحدث فوراً بالواجهة (تفادي الكاش)
            updateRequest.httpBody = try? JSONSerialization.data(withJSONObject: ["avatar_url": "\(publicURL)?t=\(Int(Date().timeIntervalSince1970))"])

            URLSession.shared.dataTask(with: updateRequest) { _, _, _ in
                DispatchQueue.main.async { completion(.success("\(publicURL)?t=\(Int(Date().timeIntervalSince1970))")) }
            }.resume()
        }.resume()
        }
    }

    static func updateMyProfile(fullName: String, phone: String, completion: @escaping (Result<Void, String>) -> Void) {
        ensureFreshToken {
        guard let userId = currentUserId, let token = currentAccessToken else {
            completion(.failure(L("api_no_logged_user")))
            return
        }
        guard let url = URL(string: "\(supabaseURL)/rest/v1/profiles?id=eq.\(userId)") else {
            completion(.failure(L("api_invalid_url")))
            return
        }
        var request = URLRequest(url: url)
        request.httpMethod = "PATCH"
        request.setValue(anonKey, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("return=minimal", forHTTPHeaderField: "Prefer")
        request.httpBody = try? JSONSerialization.data(withJSONObject: [
            "full_name": fullName,
            "phone": phone
        ])

        URLSession.shared.dataTask(with: request) { data, response, error in
            DispatchQueue.main.async {
                if let error = error {
                    completion(.failure(String(format: L("api_network_error"), error.localizedDescription)))
                    return
                }
                guard let httpResponse = response as? HTTPURLResponse, (200...299).contains(httpResponse.statusCode) else {
                    completion(.failure(L("api_save_changes_failed")))
                    return
                }
                completion(.success(()))
            }
        }.resume()
        }
    }

    // =====================================================
    // MARK: - تحديث تفضيل الإشعارات
    // =====================================================

    static func updateNotifications(enabled: Bool, completion: @escaping (Result<Void, String>) -> Void) {
        ensureFreshToken {
        guard let userId = currentUserId, let token = currentAccessToken else {
            completion(.failure(L("api_no_logged_user")))
            return
        }
        guard let url = URL(string: "\(supabaseURL)/rest/v1/profiles?id=eq.\(userId)") else {
            completion(.failure(L("api_invalid_url")))
            return
        }
        var request = URLRequest(url: url)
        request.httpMethod = "PATCH"
        request.setValue(anonKey, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("return=minimal", forHTTPHeaderField: "Prefer")
        request.httpBody = try? JSONSerialization.data(withJSONObject: ["notifications_enabled": enabled])

        URLSession.shared.dataTask(with: request) { _, response, error in
            DispatchQueue.main.async {
                if let error = error {
                    completion(.failure(error.localizedDescription))
                    return
                }
                completion(.success(()))
            }
        }.resume()
        }
    }

    // =====================================================
    // MARK: - فحص البشرة بالذكاء الاصطناعي
    // =====================================================

    struct RecommendedProduct: Decodable, Identifiable {
        let id: String?
        let name: String?
        let brand: String?
        let category: String?
        let price: Double?
        let key_ingredient: String?
        let image_url: String?
    }

    struct ProblemSolution: Decodable {
        let problem: String?
        let solution: String?
        let source: String?
        let link: String?
    }

    struct ScanComparison: Decodable {
        let has_previous: Bool
        let previous_score: Int?
        let score_change: Int?
        let previous_scan_date: String?
    }

    struct SkinScanResult: Decodable, Identifiable {
        let id = UUID()

        let type_skin: String?
        let estimated_age: Int?
        let moisture_level: Int?
        let pores_condition: String?
        let dark_circles_percentage: Int?
        let pigmentation: String?
        let sensitivity: String?
        let acne_percentage: Int?
        let fine_lines_percentage: Int?
        let skin_health_score: Int?
        let summary_text: String?
        let concerns: [String]?
        /// السيرفر بيرجّعها بهالاسم بنتيجة الفحص الجديد (acne, dryness, ...)
        let concern_tags: [String]?
        let recommendations: [String]?
        let problems_and_solutions: [ProblemSolution]?
        let recommended_products: [RecommendedProduct]?
        let comparison: ScanComparison?
        let scan_id: String?
        let error: String?

        // نستثني id من الترميز لأنها مو موجودة أصلاً باستجابة السيرفر — بنولّدها محلياً بس
        enum CodingKeys: String, CodingKey {
            case type_skin, estimated_age, moisture_level, pores_condition, dark_circles_percentage,
                 pigmentation, sensitivity, acne_percentage, fine_lines_percentage, skin_health_score,
                 summary_text, concerns, concern_tags, recommendations, problems_and_solutions, recommended_products,
                 comparison, scan_id, error
        }
    }

    /// يضمن إنهاء المهمة بالخلفية مرة وحدة بالظبط، حتى لو استدعاها نداءين متزامنين بنفس الوقت
    /// (نهاية الشبكة الطبيعية + تحذير النظام "خلص الوقت المسموح") — تفادياً لأي سباق بيانات
    /// ممكن يخلي نظام iOS يعتبر المهمة "خالفت الشروط" وينهي التطبيق بالكامل كعقوبة.
    private final class BackgroundTaskGuard {
        private var taskID: UIBackgroundTaskIdentifier = .invalid
        private let lock = NSLock()

        func begin(name: String) {
            lock.lock()
            taskID = UIApplication.shared.beginBackgroundTask(withName: name) { [weak self] in
                self?.end()
            }
            lock.unlock()
        }

        func end() {
            lock.lock()
            let idToEnd = taskID
            taskID = .invalid
            lock.unlock()
            if idToEnd != .invalid {
                UIApplication.shared.endBackgroundTask(idToEnd)
            }
        }
    }

    static func analyzeSkin(imageBase64: String, completion: @escaping (Result<SkinScanResult, String>) -> Void) {
        ensureFreshToken {
        guard let token = currentAccessToken else {
            completion(.failure(L("api_must_login_first")))
            return
        }
        guard let url = URL(string: "\(supabaseURL)/functions/v1/app-skin-scan") else {
            completion(.failure(L("api_invalid_url")))
            return
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue(anonKey, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 60
        request.httpBody = try? JSONSerialization.data(withJSONObject: ["image_base64": imageBase64, "lang": AppLanguage.isArabic ? "ar" : "en"])

        // نطلب وقت إضافي من نظام iOS عشان الفحص يكمل حتى لو المستخدمة طلعت
        // من التطبيق (زر الرئيسية، أو بدّلت لتطبيق تاني) أثناء انتظار النتيجة
        let backgroundTask = BackgroundTaskGuard()
        backgroundTask.begin(name: "GlowFitSkinScan")

        func finish(_ result: Result<SkinScanResult, String>) {
            DispatchQueue.main.async {
                completion(result)
            }
            backgroundTask.end()
        }

        URLSession.shared.dataTask(with: request) { data, response, error in
            if let error = error {
                finish(.failure(String(format: L("api_network_error"), error.localizedDescription)))
                return
            }
            guard let data = data else {
                finish(.failure(L("api_empty_response")))
                return
            }
            guard let result = try? JSONDecoder().decode(SkinScanResult.self, from: data) else {
                finish(.failure(L("api_read_result_failed")))
                return
            }
            if let err = result.error {
                finish(.failure(err))
                return
            }
            // نحفظ آخر نتيجة فحص محلياً عشان تضل متاحة حتى لو المستخدمة طلعت من الشاشة ورجعت
            UserDefaults.standard.set(data, forKey: "gf_last_scan_result")
            AppAnalytics.log("skin_scan_completed")
            ReviewPrompt.recordSuccessfulScan(score: result.skin_health_score)
            finish(.success(result))
        }.resume()
        } // نهاية ensureFreshToken
    }

    /// آخر نتيجة فحص محفوظة محلياً (لو موجودة) — تستخدم لعرضها من جديد بدون إعادة تحليل
    static func getLastCachedScanResult() -> SkinScanResult? {
        guard let data = UserDefaults.standard.data(forKey: "gf_last_scan_result") else { return nil }
        return try? JSONDecoder().decode(SkinScanResult.self, from: data)
    }

    // =====================================================
    // MARK: - رابط موقّت وآمن لعرض صورة فحص خاصة (البَكِت خاص مش عام)
    // =====================================================

    static func getSignedScanImageURL(path: String, completion: @escaping (String?) -> Void) {
        ensureFreshToken {
        guard let token = currentAccessToken,
              let url = URL(string: "\(supabaseURL)/storage/v1/object/sign/skin-scan-photos/\(path)") else {
            completion(nil)
            return
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue(anonKey, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? JSONSerialization.data(withJSONObject: ["expiresIn": 3600])

        URLSession.shared.dataTask(with: request) { data, _, error in
            DispatchQueue.main.async {
                guard error == nil, let data = data,
                      let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let signedURL = json["signedURL"] as? String else {
                    completion(nil)
                    return
                }
                completion("\(supabaseURL)/storage/v1\(signedURL)")
            }
        }.resume()
        }
    }

    // =====================================================
    // =====================================================
    // =====================================================
    // =====================================================
    // =====================================================
    // MARK: - نظام الإشعارات الحقيقي (من لوحة التحكم + أحداث التطبيق)
    // =====================================================

    struct AppNotification: Decodable, Identifiable {
        let id: String
        let title: String
        let body: String
        let type: String
        let route: String?
        let created_at: String
    }

    /// يجيب إشعارات لوحة التحكم (العامة + الخاصة فيها) ممزوجة مع أحداث حقيقية من التطبيق (فحص جاهز، تحديث طلب)
    static func getNotificationsFeed(completion: @escaping ([AppNotification]) -> Void) {
        ensureFreshToken {
        guard let userId = currentUserId, let token = currentAccessToken else { completion([]); return }

        let group = DispatchGroup()
        var adminNotifications: [AppNotification] = []
        var scanNotifications: [AppNotification] = []
        var orderNotifications: [AppNotification] = []

        // 1) إشعارات لوحة التحكم
        group.enter()
        if let url = URL(string: "\(supabaseURL)/rest/v1/notifications?select=id,title,body,type,route,created_at&or=(user_id.is.null,user_id.eq.\(userId))&order=created_at.desc&limit=30") {
            var req = URLRequest(url: url)
            req.setValue(anonKey, forHTTPHeaderField: "apikey")
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            URLSession.shared.dataTask(with: req) { data, _, _ in
                adminNotifications = (try? JSONDecoder().decode([AppNotification].self, from: data ?? Data())) ?? []
                group.leave()
            }.resume()
        } else { group.leave() }

        // 2) آخر الفحوصات (كإشعارات "فحصك جاهز")
        group.enter()
        if let url = URL(string: "\(supabaseURL)/rest/v1/skin_scans?select=id,skin_health_score,created_at&user_id=eq.\(userId)&order=created_at.desc&limit=5") {
            var req = URLRequest(url: url)
            req.setValue(anonKey, forHTTPHeaderField: "apikey")
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            URLSession.shared.dataTask(with: req) { data, _, _ in
                struct ScanRow: Decodable { let id: String; let skin_health_score: Int?; let created_at: String }
                let rows = (try? JSONDecoder().decode([ScanRow].self, from: data ?? Data())) ?? []
                scanNotifications = rows.map {
                    AppNotification(id: "scan_\($0.id)", title: L("notif_scan_ready_title"),
                                     body: String(format: L("notif_scan_ready_body"), $0.skin_health_score ?? 0),
                                     type: "scan", route: "reports", created_at: $0.created_at)
                }
                group.leave()
            }.resume()
        } else { group.leave() }

        // 3) آخر الطلبات (كإشعارات تحديث حالة)
        group.enter()
        if let url = URL(string: "\(supabaseURL)/rest/v1/orders?select=id,status,created_at&user_id=eq.\(userId)&order=created_at.desc&limit=5") {
            var req = URLRequest(url: url)
            req.setValue(anonKey, forHTTPHeaderField: "apikey")
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            URLSession.shared.dataTask(with: req) { data, _, _ in
                struct OrderRow: Decodable { let id: String; let status: String?; let created_at: String }
                let rows = (try? JSONDecoder().decode([OrderRow].self, from: data ?? Data())) ?? []
                let statusLabels: [String: String] = ["pending": L("order_status_pending"), "shipped": L("order_status_shipped"), "delivered": L("order_status_delivered"), "cancelled": L("order_status_cancelled")]
                orderNotifications = rows.map {
                    AppNotification(id: "order_\($0.id)", title: L("notif_order_update_title"),
                                     body: statusLabels[$0.status ?? "pending"] ?? L("order_status_default"),
                                     type: "order", route: "store", created_at: $0.created_at)
                }
                group.leave()
            }.resume()
        } else { group.leave() }

        group.notify(queue: .main) {
            let all = (adminNotifications + scanNotifications + orderNotifications)
                .sorted { $0.created_at > $1.created_at }
            completion(all)
        }
        }
    }

    /// يضيف إشعار جديد للوحة التحكم (لكل المستخدمين أو لمستخدمة محددة)
    static func createNotification(title: String, body: String, userId: String?, route: String?, completion: @escaping (Bool) -> Void) {
        ensureFreshToken {
        guard let token = currentAccessToken, let url = URL(string: "\(supabaseURL)/rest/v1/notifications") else {
            completion(false); return
        }
        var row: [String: Any] = ["title": title, "body": body, "type": "admin"]
        if let userId = userId { row["user_id"] = userId }
        if let route = route { row["route"] = route }

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue(anonKey, forHTTPHeaderField: "apikey")
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try? JSONSerialization.data(withJSONObject: row)

        URLSession.shared.dataTask(with: req) { _, response, _ in
            DispatchQueue.main.async {
                completion((response as? HTTPURLResponse).map { (200...299).contains($0.statusCode) } ?? false)
            }
        }.resume()
        }
    }

    // MARK: - نظام المتجر: منتجات حقيقية، طلبات حقيقية
    // =====================================================

    struct RealProduct: Decodable, Identifiable, Hashable {
        let id: String
        let name: String?
        let brand: String?
        let category: String?
        let price: Double?
        let key_ingredient: String?
        let image_url: String?
        let description: String?
        let concern_tags: [String]?
        let stock: Int?
    }

    private static let categoryIcons: [String: String] = [
        "غسول": "🧼", "سيروم": "✨", "مرطب": "🧴", "واقي شمس": "☀️", "قناع": "🍯"
    ]
    static func iconFor(category: String?) -> String {
        categoryIcons[category ?? ""] ?? "🧴"
    }

    /// يجيب كل المنتجات الحقيقية + نسبة تطابق كل منتج مع آخر فحص (نوع البشرة والمشاكل)
    static func getStoreProducts(completion: @escaping ([RealProduct], [String: Int]) -> Void) {
        guard let url = URL(string: "\(supabaseURL)/rest/v1/products?select=id,name,brand,category,price,key_ingredient,image_url,description,concern_tags,stock,skin_type_match&is_active=eq.true") else {
            completion([], [:]); return
        }
        var req = URLRequest(url: url)
        req.setValue(anonKey, forHTTPHeaderField: "apikey")
        if let token = currentAccessToken { req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }

        URLSession.shared.dataTask(with: req) { data, _, _ in
            struct FullProduct: Decodable {
                let id: String; let name: String?; let brand: String?; let category: String?
                let price: Double?; let key_ingredient: String?; let image_url: String?
                let description: String?; let concern_tags: [String]?; let stock: Int?
                let skin_type_match: String?
            }
            let fullProducts = (try? JSONDecoder().decode([FullProduct].self, from: data ?? Data())) ?? []
            let products = fullProducts.map {
                RealProduct(id: $0.id, name: $0.name, brand: $0.brand, category: $0.category,
                            price: $0.price, key_ingredient: $0.key_ingredient, image_url: $0.image_url,
                            description: $0.description, concern_tags: $0.concern_tags, stock: $0.stock)
            }

            fetchMyProfile { profileResult in
                let skinType = (try? profileResult.get())?.skin_type
                getScanHistory(limit: 1) { scans in
                    let concerns = Set(scans.first?.concerns ?? [])
                    var matchMap: [String: Int] = [:]
                    for (index, p) in fullProducts.enumerated() {
                        var score = 50
                        if let skinType = skinType, p.skin_type_match == skinType { score += 30 }
                        let tagMatches = (p.concern_tags ?? []).filter(concerns.contains).count
                        score += min(tagMatches * 10, 20)
                        matchMap[products[index].id] = min(score, 99)
                    }
                    DispatchQueue.main.async { completion(products, matchMap) }
                }
            }
        }.resume()
    }

    struct OrderItemInput { let productId: String; let quantity: Int; let unitPrice: Double }

    /// ينشئ طلب حقيقي بجدول orders + order_items
    static func createOrder(items: [OrderItemInput], totalPrice: Double, completion: @escaping (Result<String, String>) -> Void) {
        ensureFreshToken {
        guard let userId = currentUserId, let token = currentAccessToken,
              let url = URL(string: "\(supabaseURL)/rest/v1/orders") else {
            completion(.failure(L("api_must_login_first"))); return
        }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue(anonKey, forHTTPHeaderField: "apikey")
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("return=representation", forHTTPHeaderField: "Prefer")
        req.httpBody = try? JSONSerialization.data(withJSONObject: [
            "user_id": userId, "total_price": totalPrice, "status": "pending"
        ])

        URLSession.shared.dataTask(with: req) { data, _, _ in
            guard let data = data,
                  let rows = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]],
                  let orderId = rows.first?["id"] as? String,
                  let itemsURL = URL(string: "\(supabaseURL)/rest/v1/order_items") else {
                DispatchQueue.main.async { completion(.failure(L("api_create_order_failed"))) }
                return
            }
            let payload = items.map { item -> [String: Any] in
                ["order_id": orderId, "product_id": item.productId, "quantity": item.quantity, "unit_price": item.unitPrice]
            }
            var itemsReq = URLRequest(url: itemsURL)
            itemsReq.httpMethod = "POST"
            itemsReq.setValue(anonKey, forHTTPHeaderField: "apikey")
            itemsReq.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            itemsReq.setValue("application/json", forHTTPHeaderField: "Content-Type")
            itemsReq.httpBody = try? JSONSerialization.data(withJSONObject: payload)

            URLSession.shared.dataTask(with: itemsReq) { _, response, _ in
                DispatchQueue.main.async {
                    let ok = (response as? HTTPURLResponse).map { (200...299).contains($0.statusCode) } ?? false
                    if ok { AppAnalytics.log("order_placed", ["value": totalPrice, "currency": "SAR", "items": items.count]) }
                    completion(ok ? .success(orderId) : .failure(L("api_order_partial_save")))
                }
            }.resume()
        }.resume()
        }
    }

    struct OrderItemData: Decodable {
        let quantity: Int?
        let unit_price: Double?
        let products: RealProduct?
    }
    struct OrderData: Decodable, Identifiable {
        let id: String
        let created_at: String
        let total_price: Double?
        let status: String?
        let order_items: [OrderItemData]?
    }

    /// يجيب كل طلبات المستخدم الحقيقية مع تفاصيل منتجاتها
    static func getMyOrders(completion: @escaping ([OrderData]) -> Void) {
        ensureFreshToken {
        guard let userId = currentUserId, let token = currentAccessToken,
              let url = URL(string: "\(supabaseURL)/rest/v1/orders?select=id,created_at,total_price,status,order_items(quantity,unit_price,products(id,name,brand,category,image_url))&user_id=eq.\(userId)&order=created_at.desc") else {
            completion([]); return
        }
        var req = URLRequest(url: url)
        req.setValue(anonKey, forHTTPHeaderField: "apikey")
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        URLSession.shared.dataTask(with: req) { data, _, _ in
            let orders = (try? JSONDecoder().decode([OrderData].self, from: data ?? Data())) ?? []
            DispatchQueue.main.async { completion(orders) }
        }.resume()
        }
    }

    // =====================================================
    // =====================================================
    // =====================================================
    // =====================================================
    // =====================================================
    /// يحفظ الاسم بالبروفايل فقط لو ما في اسم محفوظ أصلاً (بيستخدمها دخول آبل — آبل بتبعت الاسم مرة وحدة بس)
    static func saveFullNameIfMissing(_ name: String, completion: @escaping () -> Void) {
        fetchMyProfile { result in
            guard case .success(let profile) = result,
                  (profile.full_name ?? "").trimmingCharacters(in: .whitespaces).isEmpty else {
                completion()
                return
            }
            ensureFreshToken {
            guard let userId = currentUserId, let token = currentAccessToken,
                  let url = URL(string: "\(supabaseURL)/rest/v1/profiles?id=eq.\(userId)") else {
                completion()
                return
            }
            var request = URLRequest(url: url)
            request.httpMethod = "PATCH"
            request.setValue(anonKey, forHTTPHeaderField: "apikey")
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.setValue("return=minimal", forHTTPHeaderField: "Prefer")
            request.httpBody = try? JSONSerialization.data(withJSONObject: ["full_name": name])
            URLSession.shared.dataTask(with: request) { _, _, _ in
                DispatchQueue.main.async { completion() }
            }.resume()
            }
        }
    }

    // =====================================================
    // MARK: - حذف الحساب نهائياً (يستدعي دالة خلفية آمنة)
    // =====================================================

    static func deleteAccount(completion: @escaping (Result<Void, String>) -> Void) {
        guard let token = currentAccessToken, let url = URL(string: "\(supabaseURL)/functions/v1/delete-account") else {
            completion(.failure(L("api_must_login_first")))
            return
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue(anonKey, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")

        URLSession.shared.dataTask(with: request) { data, response, error in
            DispatchQueue.main.async {
                if let error = error {
                    completion(.failure(String(format: L("api_network_error"), error.localizedDescription)))
                    return
                }
                guard let httpResponse = response as? HTTPURLResponse, (200...299).contains(httpResponse.statusCode) else {
                    completion(.failure(L("api_delete_account_failed")))
                    return
                }
                signOut()
                completion(.success(()))
            }
        }.resume()
    }

    // MARK: - إكمال استعادة كلمة المرور (رمز من الإيميل + كلمة مرور جديدة)
    // =====================================================

    static func completePasswordReset(email: String, token: String, newPassword: String, completion: @escaping (Result<Void, String>) -> Void) {
        guard let verifyURL = URL(string: "\(supabaseURL)/auth/v1/verify") else {
            completion(.failure(L("api_invalid_url"))); return
        }
        var verifyRequest = URLRequest(url: verifyURL)
        verifyRequest.httpMethod = "POST"
        verifyRequest.setValue(anonKey, forHTTPHeaderField: "apikey")
        verifyRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
        verifyRequest.httpBody = try? JSONSerialization.data(withJSONObject: [
            "email": email.trimmingCharacters(in: .whitespacesAndNewlines),
            "token": token,
            "type": "recovery"
        ])

        URLSession.shared.dataTask(with: verifyRequest) { data, response, error in
            if let error = error {
                DispatchQueue.main.async { completion(.failure(String(format: L("api_network_error"), error.localizedDescription))) }
                return
            }
            guard let httpResponse = response as? HTTPURLResponse, let data = data,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                DispatchQueue.main.async { completion(.failure(L("api_read_response_failed"))) }
                return
            }
            guard (200...299).contains(httpResponse.statusCode),
                  let accessToken = json["access_token"] as? String,
                  let refreshToken = json["refresh_token"] as? String,
                  let user = json["user"] as? [String: Any],
                  let userId = user["id"] as? String,
                  let userEmail = user["email"] as? String else {
                let msg = (json["msg"] as? String) ?? (json["error_description"] as? String) ?? L("api_wrong_or_expired_code")
                DispatchQueue.main.async { completion(.failure(msg)) }
                return
            }

            // الرمز صحيح — عندنا هلق جلسة صالحة، نحدّث كلمة المرور فوراً
            let expiresIn = json["expires_in"] as? Int ?? 3600
            saveSession(accessToken: accessToken, refreshToken: refreshToken, userId: userId, email: userEmail, expiresIn: expiresIn)

            guard let updateURL = URL(string: "\(supabaseURL)/auth/v1/user") else {
                DispatchQueue.main.async { completion(.failure(L("api_invalid_url"))) }
                return
            }
            var updateRequest = URLRequest(url: updateURL)
            updateRequest.httpMethod = "PUT"
            updateRequest.setValue(anonKey, forHTTPHeaderField: "apikey")
            updateRequest.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
            updateRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
            updateRequest.httpBody = try? JSONSerialization.data(withJSONObject: ["password": newPassword])

            URLSession.shared.dataTask(with: updateRequest) { _, updateResponse, updateError in
                DispatchQueue.main.async {
                    if let updateError = updateError {
                        completion(.failure(String(format: L("api_network_error"), updateError.localizedDescription))); return
                    }
                    guard let updateHttpResponse = updateResponse as? HTTPURLResponse, (200...299).contains(updateHttpResponse.statusCode) else {
                        completion(.failure(L("api_update_password_failed"))); return
                    }
                    // لو البصمة مفعّلة أصلاً، نحدّث كلمة المرور المحفوظة بالـ Keychain كمان
                    if BiometricAuth.hasSavedCredentials {
                        BiometricAuth.saveCredentials(email: userEmail, password: newPassword)
                    }
                    completion(.success(()))
                }
            }.resume()
        }.resume()
    }

    // MARK: - تغيير كلمة المرور (حقيقي: يتحقق من الكلمة الحالية أول)
    // =====================================================

    static func changePassword(currentPassword: String, newPassword: String, completion: @escaping (Result<Void, String>) -> Void) {
        guard let email = currentUserEmail else {
            completion(.failure(L("api_verify_account_failed")))
            return
        }

        // خطوة 1: نتأكد إنه كلمة المرور الحالية صحيحة فعلاً (بمحاولة دخول بيها)
        signIn(email: email, password: currentPassword) { verifyResult in
            switch verifyResult {
            case .failure:
                completion(.failure(L("api_wrong_current_password")))
            case .success:
                // خطوة 2: كلمة المرور صحيحة — هلق نحدّثها فعلياً
                guard let token = currentAccessToken, let url = URL(string: "\(supabaseURL)/auth/v1/user") else {
                    completion(.failure(L("api_invalid_url")))
                    return
                }
                var request = URLRequest(url: url)
                request.httpMethod = "PUT"
                request.setValue(anonKey, forHTTPHeaderField: "apikey")
                request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
                request.setValue("application/json", forHTTPHeaderField: "Content-Type")
                request.httpBody = try? JSONSerialization.data(withJSONObject: ["password": newPassword])

                URLSession.shared.dataTask(with: request) { data, response, error in
                    DispatchQueue.main.async {
                        if let error = error {
                            completion(.failure(String(format: L("api_network_error"), error.localizedDescription))); return
                        }
                        guard let httpResponse = response as? HTTPURLResponse, (200...299).contains(httpResponse.statusCode) else {
                            completion(.failure(L("api_update_password_retry"))); return
                        }
                        // لو البصمة مفعّلة، نحدّث كلمة المرور المحفوظة بالـ Keychain كمان عشان تضل متطابقة
                        if BiometricAuth.hasSavedCredentials {
                            BiometricAuth.saveCredentials(email: email, password: newPassword)
                        }
                        completion(.success(()))
                    }
                }.resume()
            }
        }
    }

    // MARK: - تسجيل الدخول بآبل (يبادل رمز آبل بجلسة Supabase حقيقية)
    // =====================================================

    static func signInWithAppleIdToken(idToken: String, completion: @escaping (Result<Void, String>) -> Void) {
        guard let url = URL(string: "\(supabaseURL)/auth/v1/token?grant_type=id_token") else {
            completion(.failure(L("api_invalid_url"))); return
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue(anonKey, forHTTPHeaderField: "apikey")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? JSONSerialization.data(withJSONObject: [
            "provider": "apple",
            "id_token": idToken
        ])

        URLSession.shared.dataTask(with: request) { data, response, error in
            DispatchQueue.main.async {
                if let error = error {
                    completion(.failure(String(format: L("api_network_error"), error.localizedDescription))); return
                }
                guard let data = data,
                      let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                    completion(.failure(L("api_read_response_failed2"))); return
                }
                if let httpResponse = response as? HTTPURLResponse, (200...299).contains(httpResponse.statusCode),
                   let accessToken = json["access_token"] as? String,
                   let refreshToken = json["refresh_token"] as? String,
                   let user = json["user"] as? [String: Any],
                   let userId = user["id"] as? String,
                   let userEmail = user["email"] as? String {
                    let expiresIn = json["expires_in"] as? Int ?? 3600
                    saveSession(accessToken: accessToken, refreshToken: refreshToken, userId: userId, email: userEmail, expiresIn: expiresIn)
                    AppAnalytics.login(method: "apple")
                    if AppAnalytics.isNewUser(user) {
                        AppAnalytics.signUp(method: "apple")
                        AppAnalytics.log("signup_done", ["method": "apple"])
                    }
                    completion(.success(()))
                } else {
                    let msg = (json["msg"] as? String) ?? (json["error_description"] as? String) ?? L("api_apple_login_failed_generic")
                    completion(.failure(msg))
                }
            }
        }.resume()
    }

    // MARK: - تسجيل الدخول بجوجل (يبادل رمز جوجل بجلسة Supabase حقيقية)
    // =====================================================

    static func signInWithGoogleIdToken(idToken: String, completion: @escaping (Result<Void, String>) -> Void) {
        guard let url = URL(string: "\(supabaseURL)/auth/v1/token?grant_type=id_token") else {
            completion(.failure(L("api_invalid_url"))); return
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue(anonKey, forHTTPHeaderField: "apikey")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? JSONSerialization.data(withJSONObject: [
            "provider": "google",
            "id_token": idToken
        ])

        URLSession.shared.dataTask(with: request) { data, response, error in
            DispatchQueue.main.async {
                if let error = error {
                    completion(.failure(String(format: L("api_network_error"), error.localizedDescription))); return
                }
                guard let data = data,
                      let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                    completion(.failure(L("api_read_response_failed2"))); return
                }
                if let httpResponse = response as? HTTPURLResponse, (200...299).contains(httpResponse.statusCode),
                   let accessToken = json["access_token"] as? String,
                   let refreshToken = json["refresh_token"] as? String,
                   let user = json["user"] as? [String: Any],
                   let userId = user["id"] as? String,
                   let userEmail = user["email"] as? String {
                    let expiresIn = json["expires_in"] as? Int ?? 3600
                    saveSession(accessToken: accessToken, refreshToken: refreshToken, userId: userId, email: userEmail, expiresIn: expiresIn)
                    AppAnalytics.login(method: "google")
                    if AppAnalytics.isNewUser(user) {
                        AppAnalytics.signUp(method: "google")
                        AppAnalytics.log("signup_done", ["method": "google"])
                    }
                    completion(.success(()))
                } else {
                    let msg = (json["msg"] as? String) ?? (json["error_description"] as? String) ?? L("api_google_login_failed_generic")
                    completion(.failure(msg))
                }
            }
        }.resume()
    }

    // MARK: - إشعارات الدفع الحقيقية (Firebase)
    // =====================================================

    /// يحفظ رمز جهاز المستخدمة (FCM Token) بحسابها — لازم عشان نقدر نبعتلها إشعار Push لاحقاً.
    /// بنخزّن الرمز على الجهاز أولاً، لأنه ممكن يوصل من Firebase قبل تسجيل الدخول،
    /// وبعدين بنرفعه للسيرفر أول ما يكون في مستخدمة مسجّلة.
    static func saveFCMToken(_ token: String) {
        UserDefaults.standard.set(token, forKey: "gf_fcm_token")
        syncFCMTokenIfNeeded()
    }

    /// يرفع رمز الجهاز المخزّن لحساب المستخدمة الحالية — بس إذا لسا ما انرفع لنفس الحساب ونفس الرمز
    static func syncFCMTokenIfNeeded() {
        guard let token = UserDefaults.standard.string(forKey: "gf_fcm_token"),
              let userId = currentUserId else { return }
        let marker = "\(userId)|\(token)"
        guard UserDefaults.standard.string(forKey: "gf_fcm_token_saved_for") != marker else { return }

        ensureFreshToken { // التوكن ممكن يكون منتهي لما يفتح التطبيق بعد فترة، فبنجدده أول
            guard let apiToken = currentAccessToken,
                  let url = URL(string: "\(supabaseURL)/rest/v1/profiles?id=eq.\(userId)") else { return }
            var req = URLRequest(url: url)
            req.httpMethod = "PATCH"
            req.setValue(anonKey, forHTTPHeaderField: "apikey")
            req.setValue("Bearer \(apiToken)", forHTTPHeaderField: "Authorization")
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.setValue("return=minimal", forHTTPHeaderField: "Prefer")
            req.httpBody = try? JSONSerialization.data(withJSONObject: ["fcm_token": token])
            URLSession.shared.dataTask(with: req) { _, response, error in
                let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                if error == nil, (200..<300).contains(status) {
                    UserDefaults.standard.set(marker, forKey: "gf_fcm_token_saved_for")
                } else {
                    print("فشل حفظ رمز الإشعارات: \(status) \(error?.localizedDescription ?? "")")
                }
            }.resume()
        }
    }

    /// يمسح رمز الجهاز من حساب المستخدمة (بنناديه قبل تسجيل الخروج مباشرة)
    static func clearFCMTokenOnServer() {
        guard let userId = currentUserId, let apiToken = currentAccessToken,
              let url = URL(string: "\(supabaseURL)/rest/v1/profiles?id=eq.\(userId)") else { return }
        var req = URLRequest(url: url)
        req.httpMethod = "PATCH"
        req.setValue(anonKey, forHTTPHeaderField: "apikey")
        req.setValue("Bearer \(apiToken)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("return=minimal", forHTTPHeaderField: "Prefer")
        req.httpBody = try? JSONSerialization.data(withJSONObject: ["fcm_token": NSNull()])
        URLSession.shared.dataTask(with: req).resume()
    }

    // MARK: - إرسال رسالة تواصل معنا (تصل فعلياً للوحة التحكم)
    // =====================================================

    static func sendContactMessage(subject: String, message: String, completion: @escaping (Result<Void, String>) -> Void) {
        ensureFreshToken {
        guard let token = currentAccessToken,
              let url = URL(string: "\(supabaseURL)/rest/v1/contact_messages") else {
            completion(.failure(L("api_must_login_first"))); return
        }
        let email = currentUserEmail ?? ""
        let fullMessage = subject.isEmpty ? message : "الموضوع: \(subject)\n\n\(message)"

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue(anonKey, forHTTPHeaderField: "apikey")
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("return=minimal", forHTTPHeaderField: "Prefer")
        req.httpBody = try? JSONSerialization.data(withJSONObject: [
            "email": email, "message": fullMessage
        ])

        URLSession.shared.dataTask(with: req) { _, response, error in
            DispatchQueue.main.async {
                if let error = error {
                    completion(.failure(String(format: L("api_network_error"), error.localizedDescription))); return
                }
                guard let httpResponse = response as? HTTPURLResponse, (200...299).contains(httpResponse.statusCode) else {
                    completion(.failure(L("api_send_message_failed"))); return
                }
                completion(.success(()))
            }
        }.resume()
        }
    }

    // MARK: - نظام الروتين اليومي (توليد ذكي + تتبع حقيقي)
    // =====================================================

    struct RoutineProduct: Decodable {
        let id: String?
        let name: String?
        let brand: String?
        let category: String?
        let image_url: String?
    }

    struct RoutineStepData: Decodable, Identifiable {
        let id: String
        let routine_id: String
        let title: String?
        let icon: String?
        let step_type: String?
        let custom_note: String?
        let step_order: Int?
        let reminder_time: String?
        let products: RoutineProduct?

        /// العنوان والملاحظة بلغة التطبيق الحالية (لو كانت من قالب الروتين)
        var displayTitle: String? { RoutineTemplateText.localized(title) }
        var displayNote: String? { RoutineTemplateText.localized(custom_note) }
    }

    struct RoutineData: Decodable, Identifiable {
        let id: String
        let title: String?
        let time_of_day: String?
    }

    struct RoutineMatchedProduct: Decodable {
        let id: String; let name: String?; let brand: String?
        let category: String?; let image_url: String?; let concern_tags: [String]?
    }

    private struct RoutineTemplateStep {
        let title: String
        let icon: String
        let stepType: String
        let category: String // اسم الفئة بجدول المنتجات
        let fallbackNote: String
    }

    private static let morningTemplate: [RoutineTemplateStep] = [
        .init(title: L("routine_tpl_cleanse_title"), icon: "🧼", stepType: "cleanser", category: "غسول", fallbackNote: L("routine_tpl_cleanse_note_morning")),
        .init(title: L("routine_tpl_treatment_title"), icon: "✨", stepType: "treatment", category: "سيروم", fallbackNote: L("routine_tpl_treatment_note")),
        .init(title: L("routine_tpl_moisturize_title"), icon: "🧴", stepType: "moisturizer", category: "مرطب", fallbackNote: L("routine_tpl_moisturize_note")),
        .init(title: L("routine_tpl_sunscreen_title"), icon: "☀️", stepType: "sunscreen", category: "واقي شمس", fallbackNote: L("routine_tpl_sunscreen_note")),
    ]
    private static let eveningTemplate: [RoutineTemplateStep] = [
        .init(title: L("routine_tpl_cleanse_title"), icon: "🧼", stepType: "cleanser", category: "غسول", fallbackNote: L("routine_tpl_cleanse_note_evening")),
        .init(title: L("routine_tpl_treatment_title"), icon: "✨", stepType: "treatment", category: "سيروم", fallbackNote: L("routine_tpl_treatment_note")),
        .init(title: L("routine_tpl_moisturize_night_title"), icon: "🌙", stepType: "moisturizer", category: "مرطب", fallbackNote: L("routine_tpl_moisturize_night_note")),
    ]

    /// يولّد روتين صباحي ومسائي جديد بناءً على نوع البشرة وآخر فحص، ويربط خطوات حقيقية بمنتجات المتجر لما ينطبق
    static func generateRoutine(completion: @escaping (Result<Void, String>) -> Void) {
        ensureFreshToken {
        guard let userId = currentUserId, let token = currentAccessToken else {
            completion(.failure(L("api_no_logged_user"))); return
        }

        fetchMyProfile { profileResult in
            guard case .success(let profile) = profileResult, let skinType = profile.skin_type else {
                completion(.failure(L("api_need_scan_first")))
                return
            }

            getScanHistory(limit: 1) { scans in
                let concerns = scans.first?.concerns ?? []

                guard let productsURL = URL(string: "\(supabaseURL)/rest/v1/products?select=id,name,brand,category,image_url,concern_tags&is_active=eq.true&skin_type_match=eq.\(skinType)") else {
                    completion(.failure(L("api_invalid_url"))); return
                }
                var req = URLRequest(url: productsURL)
                req.setValue(anonKey, forHTTPHeaderField: "apikey")
                req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")

                URLSession.shared.dataTask(with: req) { data, _, _ in
                    let products = (try? JSONDecoder().decode([RoutineMatchedProduct].self, from: data ?? Data())) ?? []

                    func bestMatch(for category: String) -> RoutineMatchedProduct? {
                        let candidates = products.filter { $0.category == category }
                        if candidates.isEmpty { return nil }
                        return candidates.max(by: { a, b in
                            let scoreA = (a.concern_tags ?? []).filter(concerns.contains).count
                            let scoreB = (b.concern_tags ?? []).filter(concerns.contains).count
                            return scoreA < scoreB
                        })
                    }

                    // ننضّف أي روتين قديم قبل ما نبني الجديد
                    deleteMyRoutines {
                        createRoutine(title: L("routine_morning_name"), timeOfDay: "morning", steps: morningTemplate, bestMatch: bestMatch) { morningOK in
                            createRoutine(title: L("routine_evening_name"), timeOfDay: "evening", steps: eveningTemplate, bestMatch: bestMatch) { eveningOK in
                                if morningOK && eveningOK {
                                    AppAnalytics.log("routine_generated")
                                    completion(.success(()))
                                } else {
                                    completion(.failure(L("api_build_routine_retry")))
                                }
                            }
                        }
                    }
                }.resume()
            }
        }
        }
    }

    private static func deleteMyRoutines(completion: @escaping () -> Void) {
        guard let userId = currentUserId, let token = currentAccessToken,
              let url = URL(string: "\(supabaseURL)/rest/v1/routines?user_id=eq.\(userId)") else {
            completion(); return
        }
        var req = URLRequest(url: url)
        req.httpMethod = "DELETE"
        req.setValue(anonKey, forHTTPHeaderField: "apikey")
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        URLSession.shared.dataTask(with: req) { _, _, _ in completion() }.resume()
    }

    private static func createRoutine(
        title: String, timeOfDay: String, steps: [RoutineTemplateStep],
        bestMatch: @escaping (String) -> RoutineMatchedProduct?, completion: @escaping (Bool) -> Void
    ) {
        guard let userId = currentUserId, let token = currentAccessToken,
              let url = URL(string: "\(supabaseURL)/rest/v1/routines") else {
            completion(false); return
        }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue(anonKey, forHTTPHeaderField: "apikey")
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("return=representation", forHTTPHeaderField: "Prefer")
        req.httpBody = try? JSONSerialization.data(withJSONObject: [
            "user_id": userId, "title": title, "time_of_day": timeOfDay, "is_active": true
        ])

        URLSession.shared.dataTask(with: req) { data, _, _ in
            guard let data = data,
                  let rows = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]],
                  let routineId = rows.first?["id"] as? String else {
                completion(false); return
            }
            insertSteps(routineId: routineId, steps: steps, bestMatch: bestMatch, completion: completion)
        }.resume()
    }

    private static func insertSteps(
        routineId: String, steps: [RoutineTemplateStep],
        bestMatch: @escaping (String) -> RoutineMatchedProduct?, completion: @escaping (Bool) -> Void
    ) {
        guard let token = currentAccessToken, let url = URL(string: "\(supabaseURL)/rest/v1/routine_steps") else {
            completion(false); return
        }
        let payload: [[String: Any]] = steps.enumerated().map { index, step in
            var row: [String: Any] = [
                "routine_id": routineId, "title": step.title, "icon": step.icon,
                "step_type": step.stepType, "step_order": index, "custom_note": step.fallbackNote
            ]
            if let product = bestMatch(step.category) {
                row["product_id"] = product.id
            }
            return row
        }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue(anonKey, forHTTPHeaderField: "apikey")
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try? JSONSerialization.data(withJSONObject: payload)

        URLSession.shared.dataTask(with: req) { _, response, _ in
            let ok = (response as? HTTPURLResponse).map { (200...299).contains($0.statusCode) } ?? false
            completion(ok)
        }.resume()
    }

    /// يجيب الروتينين (صباحي ومسائي) مع كل خطواتهم والمنتجات المرتبطة
    static func getMyRoutines(completion: @escaping ([RoutineData], [RoutineStepData]) -> Void) {
        ensureFreshToken {
        guard let userId = currentUserId, let token = currentAccessToken else {
            completion([], []); return
        }
        guard let routinesURL = URL(string: "\(supabaseURL)/rest/v1/routines?select=id,title,time_of_day&user_id=eq.\(userId)&is_active=eq.true") else {
            completion([], []); return
        }
        var routinesReq = URLRequest(url: routinesURL)
        routinesReq.setValue(anonKey, forHTTPHeaderField: "apikey")
        routinesReq.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")

        URLSession.shared.dataTask(with: routinesReq) { routinesData, _, _ in
            let routines = (try? JSONDecoder().decode([RoutineData].self, from: routinesData ?? Data())) ?? []
            guard !routines.isEmpty else {
                DispatchQueue.main.async { completion([], []) }
                return
            }
            let ids = routines.map { $0.id }.joined(separator: ",")
            guard let stepsURL = URL(string: "\(supabaseURL)/rest/v1/routine_steps?select=id,routine_id,title,icon,step_type,custom_note,step_order,reminder_time,products(id,name,brand,category,image_url)&routine_id=in.(\(ids))&order=step_order.asc") else {
                DispatchQueue.main.async { completion(routines, []) }
                return
            }
            var stepsReq = URLRequest(url: stepsURL)
            stepsReq.setValue(anonKey, forHTTPHeaderField: "apikey")
            stepsReq.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")

            URLSession.shared.dataTask(with: stepsReq) { stepsData, _, _ in
                let steps = (try? JSONDecoder().decode([RoutineStepData].self, from: stepsData ?? Data())) ?? []
                DispatchQueue.main.async { completion(routines, steps) }
            }.resume()
        }.resume()
        }
    }

    /// تبديل حالة إنجاز خطوة لهذا اليوم (إنجاز/إلغاء)
    static func toggleStepCompletion(stepId: String, isCompleting: Bool, completion: @escaping (Bool) -> Void) {
        ensureFreshToken {
        guard let userId = currentUserId, let token = currentAccessToken else { completion(false); return }
        let todayString: String = {
            let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; return f.string(from: Date())
        }()

        if isCompleting {
            guard let url = URL(string: "\(supabaseURL)/rest/v1/routine_completions") else { completion(false); return }
            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            req.setValue(anonKey, forHTTPHeaderField: "apikey")
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.setValue("resolution=ignore-duplicates", forHTTPHeaderField: "Prefer")
            req.httpBody = try? JSONSerialization.data(withJSONObject: [
                "user_id": userId, "routine_step_id": stepId, "completed_date": todayString
            ])
            URLSession.shared.dataTask(with: req) { _, response, _ in
                completion((response as? HTTPURLResponse).map { (200...299).contains($0.statusCode) } ?? false)
            }.resume()
        } else {
            guard let url = URL(string: "\(supabaseURL)/rest/v1/routine_completions?routine_step_id=eq.\(stepId)&completed_date=eq.\(todayString)&user_id=eq.\(userId)") else { completion(false); return }
            var req = URLRequest(url: url)
            req.httpMethod = "DELETE"
            req.setValue(anonKey, forHTTPHeaderField: "apikey")
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            URLSession.shared.dataTask(with: req) { _, response, _ in
                completion((response as? HTTPURLResponse).map { (200...299).contains($0.statusCode) } ?? false)
            }.resume()
        }
        }
    }

    /// أيام آخر 30 يوم اللي فيها إنجاز خطوات (لحساب السلسلة الحقيقية وتحديد خطوات اليوم المنجزة)
    /// يضيف خطوة مخصصة (يدوية) لروتين معيّن
    static func addCustomStep(
        routineId: String, title: String, icon: String, note: String,
        reminderTime: String?, order: Int, completion: @escaping (Bool) -> Void
    ) {
        ensureFreshToken {
        guard let token = currentAccessToken, let url = URL(string: "\(supabaseURL)/rest/v1/routine_steps") else {
            completion(false); return
        }
        var row: [String: Any] = [
            "routine_id": routineId, "title": title, "icon": icon,
            "step_type": "custom", "custom_note": note, "step_order": order
        ]
        if let reminderTime = reminderTime { row["reminder_time"] = reminderTime }

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue(anonKey, forHTTPHeaderField: "apikey")
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try? JSONSerialization.data(withJSONObject: row)

        URLSession.shared.dataTask(with: req) { _, response, _ in
            DispatchQueue.main.async {
                completion((response as? HTTPURLResponse).map { (200...299).contains($0.statusCode) } ?? false)
            }
        }.resume()
        }
    }

    /// يحدّث (أو يمسح) وقت تذكير خطوة موجودة أصلاً (مولّدة تلقائياً أو مخصّصة)
    static func updateStepReminder(stepId: String, reminderTime: String?, completion: @escaping (Bool) -> Void) {
        ensureFreshToken {
        guard let token = currentAccessToken, let url = URL(string: "\(supabaseURL)/rest/v1/routine_steps?id=eq.\(stepId)") else {
            completion(false); return
        }
        var req = URLRequest(url: url)
        req.httpMethod = "PATCH"
        req.setValue(anonKey, forHTTPHeaderField: "apikey")
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("return=minimal", forHTTPHeaderField: "Prefer")
        let value: Any = reminderTime ?? NSNull()
        req.httpBody = try? JSONSerialization.data(withJSONObject: ["reminder_time": value])

        URLSession.shared.dataTask(with: req) { _, response, _ in
            DispatchQueue.main.async {
                completion((response as? HTTPURLResponse).map { (200...299).contains($0.statusCode) } ?? false)
            }
        }.resume()
        }
    }

    /// يمسح خطوة من الروتين نهائياً
    static func deleteRoutineStep(stepId: String, completion: @escaping (Bool) -> Void) {
        ensureFreshToken {
        guard let token = currentAccessToken, let url = URL(string: "\(supabaseURL)/rest/v1/routine_steps?id=eq.\(stepId)") else {
            completion(false); return
        }
        var req = URLRequest(url: url)
        req.httpMethod = "DELETE"
        req.setValue(anonKey, forHTTPHeaderField: "apikey")
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        URLSession.shared.dataTask(with: req) { _, response, _ in
            DispatchQueue.main.async {
                completion((response as? HTTPURLResponse).map { (200...299).contains($0.statusCode) } ?? false)
            }
        }.resume()
        }
    }

    /// يحدّث ترتيب خطوة معيّنة (لأعلى/أسفل بالقائمة)
    static func updateStepOrder(stepId: String, newOrder: Int, completion: @escaping (Bool) -> Void) {
        ensureFreshToken {
        guard let token = currentAccessToken, let url = URL(string: "\(supabaseURL)/rest/v1/routine_steps?id=eq.\(stepId)") else {
            completion(false); return
        }
        var req = URLRequest(url: url)
        req.httpMethod = "PATCH"
        req.setValue(anonKey, forHTTPHeaderField: "apikey")
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("return=minimal", forHTTPHeaderField: "Prefer")
        req.httpBody = try? JSONSerialization.data(withJSONObject: ["step_order": newOrder])
        URLSession.shared.dataTask(with: req) { _, response, _ in
            DispatchQueue.main.async {
                completion((response as? HTTPURLResponse).map { (200...299).contains($0.statusCode) } ?? false)
            }
        }.resume()
        }
    }

    /// يبدّل ترتيب خطوتين مع بعض بطلب واحد مزامن (يستنى الاثنين يخلصوا قبل ما يرجع النتيجة)
    static func swapStepOrder(stepA: String, orderA: Int, stepB: String, orderB: Int, completion: @escaping (Bool) -> Void) {
        let group = DispatchGroup()
        var success = true
        group.enter()
        updateStepOrder(stepId: stepA, newOrder: orderB) { ok in success = success && ok; group.leave() }
        group.enter()
        updateStepOrder(stepId: stepB, newOrder: orderA) { ok in success = success && ok; group.leave() }
        group.notify(queue: .main) { completion(success) }
    }

    static func getCompletionHistory(completion: @escaping ([String: [String]]) -> Void) {
        ensureFreshToken {
        guard let userId = currentUserId, let token = currentAccessToken,
              let url = URL(string: "\(supabaseURL)/rest/v1/routine_completions?select=routine_step_id,completed_date&user_id=eq.\(userId)&completed_date=gte.\(thirtyDaysAgoString())") else {
            completion([:]); return
        }
        var req = URLRequest(url: url)
        req.setValue(anonKey, forHTTPHeaderField: "apikey")
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        URLSession.shared.dataTask(with: req) { data, _, _ in
            struct Row: Decodable { let routine_step_id: String; let completed_date: String }
            let rows = (try? JSONDecoder().decode([Row].self, from: data ?? Data())) ?? []
            var byDate: [String: [String]] = [:]
            for row in rows { byDate[row.completed_date, default: []].append(row.routine_step_id) }
            DispatchQueue.main.async { completion(byDate) }
        }.resume()
        }
    }

    private static func thirtyDaysAgoString() -> String {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"
        return f.string(from: Calendar.current.date(byAdding: .day, value: -30, to: Date()) ?? Date())
    }

    // MARK: - جلب سجل الفحوصات الكامل (لشاشة التقارير)
    // =====================================================

    struct ScanHistoryItem: Decodable, Identifiable {
        let id: String
        let created_at: String
        let image_url: String?
        let skin_health_score: Int?
        let estimated_age: Int?
        let moisture_level: Int?
        let acne_percentage: Int?
        let dark_circles_percentage: Int?
        let fine_lines_percentage: Int?
        let pores_condition: String?
        let pigmentation: String?
        let sensitivity: String?
        let summary_text: String?
        let concerns: [String]?
        let recommendations: [String]?
        let problems_and_solutions: [ProblemSolution]?
    }

    static func getScanHistory(limit: Int = 20, completion: @escaping ([ScanHistoryItem]) -> Void) {
        ensureFreshToken {
        guard let userId = currentUserId, let token = currentAccessToken else {
            completion([])
            return
        }
        guard let url = URL(string: "\(supabaseURL)/rest/v1/skin_scans?select=id,created_at,image_url,skin_health_score,estimated_age,moisture_level,acne_percentage,dark_circles_percentage,fine_lines_percentage,pores_condition,pigmentation,sensitivity,summary_text,concerns,recommendations,problems_and_solutions&user_id=eq.\(userId)&order=created_at.desc&limit=\(limit)") else {
            completion([])
            return
        }
        var request = URLRequest(url: url)
        request.setValue(anonKey, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")

        URLSession.shared.dataTask(with: request) { data, response, error in
            DispatchQueue.main.async {
                guard error == nil, let data = data,
                      let rows = try? JSONDecoder().decode([ScanHistoryItem].self, from: data) else {
                    completion([])
                    return
                }
                completion(rows)
            }
        }.resume()
        }
    }

    // =====================================================
    // MARK: - جلب آخر فحص حقيقي من قاعدة البيانات (للصفحة الرئيسية)
    // =====================================================

    struct LatestScan: Decodable {
        let skin_health_score: Int?
        let summary_text: String?
        let created_at: String?
    }

    static func getLatestScan(completion: @escaping (LatestScan?) -> Void) {
        ensureFreshToken {
        guard let userId = currentUserId, let token = currentAccessToken else {
            completion(nil)
            return
        }
        guard let url = URL(string: "\(supabaseURL)/rest/v1/skin_scans?select=skin_health_score,summary_text,created_at&user_id=eq.\(userId)&order=created_at.desc&limit=1") else {
            completion(nil)
            return
        }
        var request = URLRequest(url: url)
        request.setValue(anonKey, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")

        URLSession.shared.dataTask(with: request) { data, response, error in
            DispatchQueue.main.async {
                guard error == nil, let data = data,
                      let rows = try? JSONDecoder().decode([LatestScan].self, from: data),
                      let first = rows.first else {
                    completion(nil)
                    return
                }
                completion(first)
            }
        }.resume()
        }
    }

    // =====================================================
    // MARK: - ترجمة رسائل الخطأ (نفس أسلوب SignupView)
    // =====================================================

    static func translateAuthError(_ msg: String) -> String {
        if msg.contains("Invalid login credentials") {
            return L("auth_err_invalid_credentials")
        } else if msg.contains("Email not confirmed") {
            return L("auth_err_email_not_confirmed")
        } else if msg.contains("Token has expired") || msg.contains("expired") {
            return L("auth_err_code_expired")
        } else if msg.contains("Invalid token") || msg.contains("invalid") {
            return L("api_wrong_otp")
        } else if msg.contains("rate limit") {
            return L("auth_err_rate_limit")
        }
        return msg
    }
}

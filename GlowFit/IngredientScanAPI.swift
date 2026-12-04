//
//  IngredientScanAPI.swift
//  GlowFit
//
//  ماسح المكونات — الاتصال بدالة ingredient-scan على الخادم.
//  خطوتين: extract (الصورة ← أسماء المكونات) و analyze (الأسماء ← نسبة وشرح وتعارضات).
//

import Foundation

/// شو ممكن يصير غلط بالماسح (عشان كل حالة تطلع بشاشة مناسبة)
enum IngredientScanFailure: Error {
    case unreadable          // الصورة مش قائمة مكونات أو مش واضحة
    case adRequired          // المسحة المجانية خلصت، لازم إعلان
    case dailyCap            // وصلت الحد اليومي
    case message(String)     // أي خطأ تاني، مع رسالة جاهزة للعرض

    var text: String {
        switch self {
        case .unreadable: return L("ingscan_error_title")
        case .adRequired: return L("ingscan_free_used")
        case .dailyCap:   return L("ingscan_daily_cap")
        case .message(let m): return m
        }
    }
}

/// منين إجت قائمة المكونات
enum IngredientSource: String {
    case label      // من الصورة نفسها (الأدق)
    case database   // من قاعدة بيانات المنتجات حسب الاسم
    case estimate   // تقدير من اسم المنتج (تقريبي)
}

struct ExtractedIngredients {
    let names: [String]
    let source: IngredientSource
    let product: String
}

extension GlowFitAPI {

    private static var scanLang: String { AppLanguage.isArabic ? "ar" : "en" }

    /// الصورة (base64) ← قائمة أسماء المكونات
    static func ingredientExtract(imageBase64: String,
                                  completion: @escaping (Result<ExtractedIngredients, IngredientScanFailure>) -> Void) {
        callIngredientScan(["action": "extract", "image_base64": imageBase64, "lang": scanLang],
                           timeout: 60) { result in
            switch result {
            case .failure(let f): completion(.failure(f))
            case .success(let json):
                let list = (json["ingredients"] as? [String]) ?? []
                let source = IngredientSource(rawValue: json["source"] as? String ?? "") ?? .label
                let product = json["product"] as? String ?? ""
                AppAnalytics.log(list.isEmpty ? "ingredient_scan_unreadable" : "ingredient_scan_read", ["source": source.rawValue])
                completion(list.isEmpty ? .failure(.unreadable)
                           : .success(ExtractedIngredients(names: list, source: source, product: product)))
            }
        }
    }

    /// أسماء المكونات ← النتيجة. rewarded = true لما تكون شافت إعلان المكافأة
    static func ingredientAnalyze(names: [String], rewarded: Bool,
                                  completion: @escaping (Result<IngredientScanResult, IngredientScanFailure>) -> Void) {
        callIngredientScan(["action": "analyze", "ingredients": names, "rewarded": rewarded, "lang": scanLang],
                           timeout: 30) { result in
            switch result {
            case .failure(let f): completion(.failure(f))
            case .success(let json):
                guard let percent = json["percent"] as? Int else {
                    completion(.failure(.message(L("api_read_result_failed")))); return
                }
                let items = (json["ingredients"] as? [[String: Any]] ?? []).map { d in
                    ScannedIngredient(name: d["name"] as? String ?? "",
                                      explanation: d["explanation"] as? String ?? "",
                                      level: IngredientLevel(server: d["level"] as? String))
                }
                let conflicts = (json["conflicts"] as? [[String: Any]] ?? []).map { d in
                    IngredientConflict(first: d["first"] as? String ?? "",
                                       second: d["second"] as? String ?? "",
                                       note: d["note"] as? String ?? "")
                }
                AppAnalytics.log("ingredient_scan_completed", ["percent": percent, "rewarded": rewarded ? 1 : 0])
                completion(.success(IngredientScanResult(
                    percent: percent,
                    ingredients: items,
                    conflicts: conflicts,
                    unclassified: json["unclassified"] as? [String] ?? [],
                    skinTypeKnown: json["skin_type_known"] as? Bool ?? false,
                    freeScanUsed: json["free_scan_used"] as? Bool ?? false
                )))
            }
        }
    }

    /// طلب واحد للدالة، وبيرجّع الـ JSON أو خطأ مفهوم
    private static func callIngredientScan(_ body: [String: Any], timeout: TimeInterval,
                                           completion: @escaping (Result<[String: Any], IngredientScanFailure>) -> Void) {
        ensureFreshToken {
            func done(_ r: Result<[String: Any], IngredientScanFailure>) {
                DispatchQueue.main.async { completion(r) }
            }
            guard let token = currentAccessToken else { done(.failure(.message(L("api_must_login_first")))); return }
            guard let url = URL(string: "\(supabaseURL)/functions/v1/ingredient-scan") else {
                done(.failure(.message(L("api_invalid_url")))); return
            }
            var request = URLRequest(url: url)
            request.httpMethod = "POST"
            request.setValue(anonKey, forHTTPHeaderField: "apikey")
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.timeoutInterval = timeout
            request.httpBody = try? JSONSerialization.data(withJSONObject: body)

            send(request, retriesLeft: 2, done: done)
        }
    }

    /// جلسة خاصة بالماسح: ما بتعيد استخدام اتصالات قديمة نايمة (سبب خطأ "The network connection was lost")
    private static let scanSession: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 60
        config.waitsForConnectivity = true
        return URLSession(configuration: config)
    }()

    private static func send(_ request: URLRequest, retriesLeft: Int,
                             done: @escaping (Result<[String: Any], IngredientScanFailure>) -> Void) {
            scanSession.dataTask(with: request) { data, _, error in
                if let error = error {
                    let code = (error as? URLError)?.code
                    print("🧴 ingredient-scan error:", error)
                    // الاتصال انقطع بالنص: منجرّب كمان مرة بعد ثانية
                    if retriesLeft > 0, code == .networkConnectionLost || code == .timedOut || code == .cannotConnectToHost {
                        DispatchQueue.global().asyncAfter(deadline: .now() + 1) {
                            send(request, retriesLeft: retriesLeft - 1, done: done)
                        }
                        return
                    }
                    done(.failure(.message(String(format: L("api_network_error"), error.localizedDescription)))); return
                }
                guard let data = data,
                      let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                    done(.failure(.message(L("api_read_result_failed")))); return
                }
                if let code = json["error_code"] as? String {
                    switch code {
                    case "unreadable": done(.failure(.unreadable))
                    case "ad_required": done(.failure(.adRequired))
                    case "daily_cap": done(.failure(.dailyCap))
                    default: done(.failure(.message(L("ingscan_server_error"))))
                    }
                    return
                }
                done(.success(json))
            }.resume()
    }
}

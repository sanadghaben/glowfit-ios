//
//  GrowthFeatures.swift
//  GlowFit
//
//  خطة يناير (نفس الأندرويد بالضبط):
//  - بطاقة «درجة بشرتي» 1080×1920 للستوري، بدون صورة الوجه
//  - «تحدّي صاحبتك»: رابط دعوة
//  - طلب تقييم داخل التطبيق بعد الفحص الثاني الناجح (مرة وحدة، والدرجة 60 أو أكثر)
//  - أحداث Firebase: first_scan, scan_done, share_score, invite_sent, review_prompt_shown
//

import SwiftUI
import StoreKit
import UIKit

// MARK: - بيانات البطاقة

struct ScoreCardData {
    let score: Int
    let moisture: Int?
    let acne: Int?
    let darkCircles: Int?
    let fineLines: Int?
    let pores: String?

    init(result r: GlowFitAPI.SkinScanResult) {
        score = r.skin_health_score ?? 0
        moisture = r.moisture_level; acne = r.acne_percentage
        darkCircles = r.dark_circles_percentage; fineLines = r.fine_lines_percentage
        pores = r.pores_condition
    }

    init(history h: GlowFitAPI.ScanHistoryItem) {
        score = h.skin_health_score ?? 0
        moisture = h.moisture_level; acne = h.acne_percentage
        darkCircles = h.dark_circles_percentage; fineLines = h.fine_lines_percentage
        pores = h.pores_condition
    }
}

// MARK: - البطاقة نفسها (بتنرسم بالكود، مقاسها 1080×1920)

struct ScoreShareCardView: View {
    let data: ScoreCardData

    private var rows: [(String, String)] {
        var out: [(String, String)] = []
        if let v = data.moisture { out.append((L("metric_moisture"), "\(v)%")) }
        if let v = data.acne { out.append((L("metric_acne_percent"), "\(v)%")) }
        if let v = data.darkCircles { out.append((L("metric_dark_circles"), "\(v)%")) }
        if let v = data.fineLines { out.append((L("metric_fine_lines"), "\(v)%")) }
        if let p = DataLabels.scanValue(data.pores) { out.append((L("metric_pores"), p)) }
        return out
    }

    var body: some View {
        ZStack {
            Color(red: 10/255, green: 10/255, blue: 15/255)
            // توهّج بنفسجي/وردي
            Circle().fill(AuthColors.primaryPurple.opacity(0.45)).frame(width: 900).blur(radius: 220).offset(x: -260, y: -560)
            Circle().fill(AuthColors.primaryPink.opacity(0.35)).frame(width: 800).blur(radius: 220).offset(x: 300, y: 620)

            VStack(spacing: 0) {
                Image("GlowFitMark").resizable().scaledToFit().frame(width: 150, height: 150)
                    .padding(.top, 150)

                Text(L("share_card_title"))
                    .font(.custom("Tajawal-Bold", size: 76)).foregroundColor(.white)
                    .padding(.top, 50)

                ZStack {
                    Circle().stroke(Color.white.opacity(0.12), lineWidth: 34)
                    Circle().trim(from: 0, to: CGFloat(min(max(data.score, 0), 100)) / 100)
                        .stroke(LinearGradient(colors: [AuthColors.primaryPurple, AuthColors.primaryPink],
                                               startPoint: .topLeading, endPoint: .bottomTrailing),
                                style: StrokeStyle(lineWidth: 34, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    VStack(spacing: 0) {
                        Text("\(data.score)").font(.custom("Tajawal-Bold", size: 200)).foregroundColor(.white)
                        Text("/100").font(.custom("Tajawal-Medium", size: 56)).foregroundColor(.white.opacity(0.7))
                            .environment(\.layoutDirection, .leftToRight)
                    }
                }
                .frame(width: 480, height: 480)
                .padding(.top, 70)

                VStack(spacing: 26) {
                    ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                        HStack {
                            Text(row.0).font(.custom("Tajawal-Medium", size: 46)).foregroundColor(.white.opacity(0.8))
                            Spacer()
                            Text(row.1).font(.custom("Tajawal-Bold", size: 50)).foregroundColor(AuthColors.lilac)
                        }
                        .padding(.horizontal, 50).frame(height: 104)
                        .background(Color.white.opacity(0.07)).cornerRadius(30)
                    }
                }
                .padding(.horizontal, 100).padding(.top, 80)

                Spacer(minLength: 0)

                Text("GlowFit AI").font(.custom("Tajawal-Bold", size: 64)).foregroundColor(.white)
                Text(L("share_card_disclaimer"))
                    .font(.custom("Tajawal-Regular", size: 36)).foregroundColor(.white.opacity(0.6))
                    .padding(.top, 14)
                Text("glowfit-web-csus.vercel.app")
                    .font(.custom("Tajawal-Medium", size: 40)).foregroundColor(AuthColors.lilac)
                    .padding(.top, 18).padding(.bottom, 130)
            }
        }
        .frame(width: 1080, height: 1920)
        .environment(\.layoutDirection, AppLanguage.layoutDirection)
    }
}

// MARK: - المشاركة والدعوة

enum GrowthShare {
    static let baseLink = "https://glowfit-web-csus.vercel.app/api/get"

    /// بطاقة الدرجة كصورة PNG + نص ورابط. source: "result" أو "reports"
    @MainActor
    static func shareScore(_ data: ScoreCardData, source: String) {
        let renderer = ImageRenderer(content: ScoreShareCardView(data: data))
        renderer.scale = 1
        var items: [Any] = []
        if let img = renderer.uiImage, let png = img.pngData(), let pngImage = UIImage(data: png) { items.append(pngImage) }
        items.append(String(format: L("share_card_text"), data.score) + " \(baseLink)?utm_source=share")
        AppAnalytics.log("share_score", ["source": source])
        present(items)
    }

    /// «تحدّي صاحبتك». source: "result" أو "home"
    @MainActor
    static func sendInvite(source: String) {
        AppAnalytics.log("invite_sent", ["source": source])
        present([L("invite_text") + " \(baseLink)?utm_source=invite"])
    }

    @MainActor
    private static func present(_ items: [Any]) {
        guard let top = topViewController() else { return }
        let vc = UIActivityViewController(activityItems: items, applicationActivities: nil)
        vc.popoverPresentationController?.sourceView = top.view
        vc.popoverPresentationController?.sourceRect = CGRect(x: top.view.bounds.midX, y: top.view.bounds.midY, width: 0, height: 0)
        top.present(vc, animated: true)
    }

    static func topViewController() -> UIViewController? {
        let scene = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive } ?? UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        var top = scene?.windows.first { $0.isKeyWindow }?.rootViewController
        while let next = top?.presentedViewController { top = next }
        return top
    }
}

// MARK: - طلب التقييم + أحداث الفحص

enum ReviewPrompt {
    private static let countKey = "gf_successful_scans"
    private static let promptedKey = "gf_review_prompted"
    private static let firstScanKey = "gf_first_scan_logged"

    /// بعد كل فحص ناجح
    static func recordSuccessfulScan(score: Int?) {
        let d = UserDefaults.standard
        d.set(d.integer(forKey: countKey) + 1, forKey: countKey)
        if !d.bool(forKey: firstScanKey) {
            d.set(true, forKey: firstScanKey)
            AppAnalytics.log("first_scan")
        }
        var params: [String: Any] = [:]
        if let s = score { params["score"] = s }
        AppAnalytics.log("scan_done", params)
    }

    /// بعد ما تسكّر نتيجة الفحص. بيرجّع true إذا طلب التقييم (عشان ما نطلّع إعلان بنفس اللحظة)
    @MainActor
    @discardableResult
    static func maybeAsk(score: Int?) -> Bool {
        let d = UserDefaults.standard
        guard !d.bool(forKey: promptedKey), d.integer(forKey: countKey) >= 2,
              let s = score, s >= 60,
              let scene = UIApplication.shared.connectedScenes
                .compactMap({ $0 as? UIWindowScene })
                .first(where: { $0.activationState == .foregroundActive }) else { return false }
        d.set(true, forKey: promptedKey)
        AppAnalytics.log("review_prompt_shown")
        SKStoreReviewController.requestReview(in: scene)
        return true
    }
}

// MARK: - زرّين المشاركة (بنستعملهم بالنتيجة والتقارير)

struct ShareScoreButtons: View {
    let data: ScoreCardData?
    let shareSource: String
    var showInvite = true

    var body: some View {
        HStack(spacing: 10) {
            if let data, data.score > 0 {
                button(L("share_my_score"), "square.and.arrow.up") { GrowthShare.shareScore(data, source: shareSource) }
            }
            if showInvite {
                button(L("invite_friend"), "person.2.fill") { GrowthShare.sendInvite(source: shareSource) }
            }
        }
    }

    private func button(_ title: String, _ icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: icon).font(.system(size: 14, weight: .semibold))
                Text(title).font(.custom("Tajawal-Bold", size: 14)).lineLimit(1).minimumScaleFactor(0.8)
            }
            .foregroundColor(.white)
            .frame(maxWidth: .infinity, minHeight: 48)
            .background(LinearGradient(colors: [AuthColors.primaryPurple.opacity(0.35), AuthColors.primaryPink.opacity(0.25)],
                                       startPoint: .leading, endPoint: .trailing))
            .cornerRadius(14)
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(AuthColors.lilac.opacity(0.35), lineWidth: 1))
        }
    }
}

/// كرت صغير بالرئيسية: «تحدّي صاحبتك»
struct InviteFriendCard: View {
    var body: some View {
        Button(action: { GrowthShare.sendInvite(source: "home") }) {
            HStack(spacing: 12) {
                Text("👯‍♀️").font(.system(size: 28))
                VStack(alignment: .leading, spacing: 3) {
                    Text(L("invite_friend")).font(.custom("Tajawal-Bold", size: 15)).foregroundColor(.white)
                    Text(L("invite_card_sub")).font(.custom("Tajawal-Regular", size: 13)).foregroundColor(AuthColors.textSecondary)
                }
                Spacer()
                Image(systemName: "square.and.arrow.up").foregroundColor(AuthColors.lilac)
            }
            .padding(16)
            .background(Color.white.opacity(0.05)).cornerRadius(16)
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(AuthColors.lilac.opacity(0.25), lineWidth: 1))
        }
        .buttonStyle(.plain)
    }
}

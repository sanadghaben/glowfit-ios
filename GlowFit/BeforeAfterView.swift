import SwiftUI

struct BeforeAfterView: View {
    let scans: [GlowFitAPI.ScanHistoryItem] // مرتّبة من الأحدث للأقدم (نفس ترتيب سجل التقارير)

    @State private var sliderOffset: CGFloat = 0.5
    @State private var selectedIndex = 1 // index داخل scans (0 = الأحدث "بعد"، الباقي خيارات "قبل")
    @GestureState private var isDragging = false
    @Environment(\.dismiss) var dismiss

    @State private var afterImageURL: String? = nil
    @State private var beforeImageURL: String? = nil
    @State private var isLoadingImages = false

    private var afterScan: GlowFitAPI.ScanHistoryItem? { scans.first }
    private var beforeScan: GlowFitAPI.ScanHistoryItem? {
        guard selectedIndex < scans.count else { return nil }
        return scans[selectedIndex]
    }

    var body: some View {
        AccountSheet(title: L("before_after_title")) {
            if scans.count < 2 {
                VStack(spacing: 14) {
                    Text("📸").font(.system(size: 44))
                    Text(L("before_after_need_scans"))
                        .font(.custom("Tajawal-Bold", size: 16)).foregroundColor(.white)
                    Text(L("before_after_need_scans_cta"))
                        .font(.custom("Tajawal-Regular", size: 13)).foregroundColor(.white.opacity(0.5))
                        .multilineTextAlignment(.center).padding(.horizontal, 20)
                }
                .frame(maxWidth: .infinity).padding(.vertical, 30)
            } else {
                if let b = beforeScan?.skin_health_score, let a = afterScan?.skin_health_score {
                    scoreSummary(before: b, after: a)
                }

                // Scan picker (اختيار الفحص "القديم" للمقارنة)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(1..<scans.count, id: \.self) { i in
                            Button(action: { withAnimation { selectedIndex = i } }) {
                                Text(i == scans.count - 1 ? L("before_after_first_scan") : GlowFitAPI.humanRelativeDate(scans[i].created_at))
                                    .font(.custom("Tajawal-Medium", size: 13))
                                    .foregroundColor(selectedIndex == i ? .white : Color.white.opacity(0.7))
                                    .padding(.horizontal, 14).frame(minHeight: 44)
                                    .background(selectedIndex == i
                                        ? LinearGradient(colors: [AuthColors.primaryPurple, AuthColors.primaryPink], startPoint: .leading, endPoint: .trailing)
                                        : LinearGradient(colors: [Color.white.opacity(0.08)], startPoint: .leading, endPoint: .trailing))
                                    .cornerRadius(10)
                            }
                        }
                    }
                }

                // Face comparison slider
                GeometryReader { geo in
                    let w = geo.size.width
                    let h = w * 1.2
                    ZStack {
                        // BEFORE (يمين - الفحص الأقدم المختار)
                        ZStack {
                            LinearGradient(colors: [Color(red: 0.15, green: 0.1, blue: 0.2), Color(red: 0.2, green: 0.1, blue: 0.25)], startPoint: .topLeading, endPoint: .bottomTrailing)
                            if let urlString = beforeImageURL, let url = URL(string: urlString) {
                                AsyncImage(url: url) { phase in
                                    if let image = phase.image { image.resizable().scaledToFill() }
                                    else { Text("👩🏻").font(.system(size: 80)) }
                                }
                            } else {
                                Text("👩🏻").font(.system(size: 80))
                            }
                            VStack {
                                HStack {
                                    Spacer()
                                    Text(L("before_after_before"))
                                        .font(.custom("Tajawal-Bold", size: 14)).foregroundColor(.white)
                                        .padding(.horizontal, 12).padding(.vertical, 6)
                                        .background(Color.black.opacity(0.5)).cornerRadius(8)
                                        .padding(14)
                                }
                                Spacer()
                                HStack {
                                    Spacer()
                                    Text(beforeScan?.skin_health_score.map { String(format: L("score_out_of_100"), $0) } ?? "—")
                                        .font(.custom("Tajawal-Bold", size: 16))
                                        .foregroundColor(Color(red: 0.97, green: 0.44, blue: 0.44))
                                        .padding(.horizontal, 12).padding(.vertical, 6)
                                        .background(Color.black.opacity(0.5)).cornerRadius(8)
                                        .padding(14)
                                }
                            }
                        }
                        .frame(width: w, height: h)
                        .cornerRadius(20)
                        .clipped()

                        // AFTER (يسار - أحدث فحص)
                        ZStack {
                            LinearGradient(colors: [Color(red: 0.1, green: 0.08, blue: 0.18), Color(red: 0.15, green: 0.08, blue: 0.22)], startPoint: .topLeading, endPoint: .bottomTrailing)
                            if let urlString = afterImageURL, let url = URL(string: urlString) {
                                AsyncImage(url: url) { phase in
                                    if let image = phase.image { image.resizable().scaledToFill() }
                                    else { Text("👩🏻").font(.system(size: 80)) }
                                }
                            } else {
                                Text("👩🏻").font(.system(size: 80))
                            }
                            Circle().fill(AuthColors.primaryPurple.opacity(0.15)).frame(width: 160, height: 160).blur(radius: 30)
                            VStack {
                                HStack {
                                    Text(L("before_after_after"))
                                        .font(.custom("Tajawal-Bold", size: 14)).foregroundColor(.white)
                                        .padding(.horizontal, 12).padding(.vertical, 6)
                                        .background(Color.black.opacity(0.5)).cornerRadius(8)
                                        .padding(14)
                                    Spacer()
                                }
                                Spacer()
                                HStack {
                                    Text(afterScan?.skin_health_score.map { String(format: L("score_out_of_100"), $0) } ?? "—")
                                        .font(.custom("Tajawal-Bold", size: 16))
                                        .foregroundColor(Color(red: 0.29, green: 0.77, blue: 0.50))
                                        .padding(.horizontal, 12).padding(.vertical, 6)
                                        .background(Color.black.opacity(0.5)).cornerRadius(8)
                                        .padding(14)
                                    Spacer()
                                }
                            }
                        }
                        .frame(width: w * sliderOffset, height: h)
                        .clipped()
                        .frame(width: w, alignment: .leading)

                        Rectangle().fill(.white).frame(width: 2, height: h)
                            .offset(x: w * sliderOffset - w / 2)
                        ZStack {
                            Circle().fill(.white).frame(width: 48, height: 48)
                                .shadow(color: .black.opacity(0.3), radius: 6)
                            HStack(spacing: 3) {
                                Image(systemName: "chevron.left").font(.system(size: 11, weight: .bold)).foregroundColor(AuthColors.primaryPurple)
                                Image(systemName: "chevron.right").font(.system(size: 11, weight: .bold)).foregroundColor(AuthColors.primaryPurple)
                            }
                        }
                        .offset(x: w * sliderOffset - w / 2)
                        .gesture(
                            DragGesture()
                                .onChanged { val in
                                    let newX = (val.location.x) / w
                                    sliderOffset = min(max(newX, 0.05), 0.95)
                                }
                        )
                    }
                    .frame(width: w, height: h)
                    .cornerRadius(20)
                    .overlay(RoundedRectangle(cornerRadius: 20).stroke(Color.white.opacity(0.1), lineWidth: 1))
                }
                // الإطار لازم يكون بنفس طول الصورة (العرض × 1.2)، وإلا الصورة بتطلع برا وبتغطي اللي تحتها
                .aspectRatio(1 / 1.2, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 20))

                Text(L("before_after_drag_hint"))
                    .font(.custom("Tajawal-Regular", size: 12)).foregroundColor(Color.white.opacity(0.6))
                    .frame(maxWidth: .infinity).multilineTextAlignment(.center)

                // Metrics comparison (بيانات حقيقية)
                if let after = afterScan, let before = beforeScan {
                    VStack(alignment: .leading, spacing: 12) {
                        Text(L("before_after_metrics_compare")).font(.custom("Tajawal-Bold", size: 15)).foregroundColor(.white)
                        improvementRows(before: before, after: after)
                    }
                }
            }
        }
        .onAppear { loadImages() }
        .onChange(of: selectedIndex) { _ in loadImages() }
    }

    private func scoreSummary(before: Int, after: Int) -> some View {
        let d = after - before
        let color: Color = d > 0 ? Color(red: 0.29, green: 0.77, blue: 0.50) : d < 0 ? Color(red: 0.97, green: 0.44, blue: 0.44) : .white.opacity(0.7)
        let text = d > 0 ? String(format: L("before_after_summary_up"), d)
                 : d < 0 ? String(format: L("before_after_summary_down"), -d) : L("before_after_summary_same")
        return HStack(spacing: 10) {
            Text("\(before)").font(.custom("Tajawal-Bold", size: 22)).foregroundColor(.white.opacity(0.7))
            Image(systemName: AppLanguage.isArabic ? "arrow.left" : "arrow.right").foregroundColor(.white.opacity(0.6))
            Text("\(after)").font(.custom("Tajawal-Bold", size: 22)).foregroundColor(.white)
            Spacer()
            Text(text).font(.custom("Tajawal-Bold", size: 13)).foregroundColor(color)
                .padding(.horizontal, 10).padding(.vertical, 6).background(color.opacity(0.12)).cornerRadius(8)
        }
        .padding(14).background(Color.white.opacity(0.04)).cornerRadius(14)
    }

    @ViewBuilder
    private func improvementRows(before: GlowFitAPI.ScanHistoryItem, after: GlowFitAPI.ScanHistoryItem) -> some View {
        if let b = before.moisture_level, let a = after.moisture_level {
            ImprovementRow(icon: "💧", label: L("metric_key_moisture"), before: b, after: a, color: Color(red: 0.29, green: 0.77, blue: 0.50), higherIsBetter: true)
        }
        if let b = before.dark_circles_percentage, let a = after.dark_circles_percentage {
            ImprovementRow(icon: "👁", label: L("metric_dark_circles"), before: b, after: a, color: Color(red: 0.98, green: 0.75, blue: 0.14), higherIsBetter: false)
        }
        if let b = before.acne_percentage, let a = after.acne_percentage {
            ImprovementRow(icon: "🔴", label: L("metric_acne"), before: b, after: a, color: Color(red: 0.97, green: 0.44, blue: 0.44), higherIsBetter: false)
        }
        if let b = before.fine_lines_percentage, let a = after.fine_lines_percentage {
            ImprovementRow(icon: "〰️", label: L("metric_fine_lines"), before: b, after: a, color: Color(red: 0.38, green: 0.65, blue: 0.98), higherIsBetter: false)
        }
    }

    private func loadImages() {
        afterImageURL = nil
        beforeImageURL = nil
        if let path = afterScan?.image_url {
            GlowFitAPI.getSignedScanImageURL(path: path) { url in afterImageURL = url }
        }
        if let path = beforeScan?.image_url {
            GlowFitAPI.getSignedScanImageURL(path: path) { url in beforeImageURL = url }
        }
    }
}

struct ImprovementRow: View {
    let icon: String; let label: String; let before: Int; let after: Int; let color: Color
    let higherIsBetter: Bool
    var diff: Int { after - before }
    var isImproved: Bool { higherIsBetter ? diff > 0 : diff < 0 }

    var body: some View {
        VStack(spacing: 8) {
            HStack {
                Text(icon).font(.system(size: 16))
                Text(label).font(.custom("Tajawal-Medium", size: 14)).foregroundColor(.white)
                Spacer()
                if diff != 0 {
                    HStack(spacing: 4) {
                        Image(systemName: isImproved ? "arrow.up.right" : "arrow.down.right").font(.system(size: 11))
                        Text(isImproved ? String(format: L("before_after_improved"), abs(diff)) : String(format: L("before_after_increased"), abs(diff))).font(.custom("Tajawal-Bold", size: 12))
                    }
                    .foregroundColor(isImproved ? Color(red: 0.29, green: 0.77, blue: 0.50) : Color(red: 0.97, green: 0.44, blue: 0.44))
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .background((isImproved ? Color(red: 0.29, green: 0.77, blue: 0.50) : Color(red: 0.97, green: 0.44, blue: 0.44)).opacity(0.1)).cornerRadius(6)
                } else {
                    Text(L("before_after_no_change")).font(.custom("Tajawal-Medium", size: 12)).foregroundColor(.white.opacity(0.4))
                }
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 4).fill(Color.white.opacity(0.06)).frame(height: 6)
                    RoundedRectangle(cornerRadius: 4).fill(color)
                        .frame(width: geo.size.width * CGFloat(after) / 100, height: 6)
                    RoundedRectangle(cornerRadius: 2).fill(Color.white.opacity(0.3))
                        .frame(width: 2, height: 12)
                        .offset(x: geo.size.width * CGFloat(before) / 100 - 1)
                }
            }
            .frame(height: 12)
            HStack {
                Text(String(format: L("before_after_before_percent"), before)).font(.custom("Tajawal-Regular", size: 11)).foregroundColor(Color.white.opacity(0.35))
                Spacer()
                Text(String(format: L("before_after_after_percent"), after)).font(.custom("Tajawal-Bold", size: 11)).foregroundColor(color)
            }
        }
        .padding(14).background(Color.white.opacity(0.03)).cornerRadius(14)
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.white.opacity(0.06), lineWidth: 1))
    }
}

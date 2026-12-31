import SwiftUI
import PhotosUI

struct SkinScanView: View {
    @State private var isScanning = false
    @State private var scanLineOffset: CGFloat = -150
    @State private var showAnalyzing = false

    @State private var selectedPhotoItem: PhotosPickerItem? = nil
    @State private var errorMessage: String? = nil
    @State private var scanResult: GlowFitAPI.SkinScanResult? = nil
    @State private var showCamera = false
    @State private var cachedResultExists: Bool? = nil
    @State private var showHelpTips = false

    // إعلان المكافأة (Rewarded): بعد الفحص المجاني، الإعلان بيطلع أول وبعده الكاميرا
    @State private var isPremium: Bool? = nil
    @State private var showGalleryPicker = false
    @State private var adBypassOnce = false   // الإعلان ما اشتغل لسبب تقني: ما منعاقبها
    @State private var adUnlocked = false     // شافت الإعلان: فحص واحد، بس لهاي الفتحة من الكاميرا/المعرض
    @State private var didCapture = false     // صوّرت فعلاً ولا سكّرت الكاميرا؟
    @State private var quotaTick = 0          // بنغيّره عشان الشاشة تعيد حساب الملاحظة
    @State private var showAdPrompt = false   // رسالة "للحصول على فحص آخر شوفي إعلان مجاني"
    @State private var pendingOpen: (() -> Void)? = nil
    @State private var lastResultScore: Int? = nil   // درجة آخر فحص جديد (لطلب التقييم لما تسكّر النتيجة)

    /// لازم تشوف إعلان قبل الفحص الجاي؟
    private var needsAd: Bool {
        _ = quotaTick
        if isPremium == true || !RewardedAdManager.shared.isConfigured { return false }
        return !ScanQuota.hasFreeScan && !adUnlocked && !adBypassOnce
    }
    
    var body: some View {
        ZStack {
            // Camera Background
            Color.black.ignoresSafeArea()
            
            VStack {
                // Header
                HStack {
                    Color.clear.frame(width: 44, height: 44)

                    Spacer()

                    Text(L("scan_title"))
                        .font(.custom("Tajawal-Bold", size: 18))
                        .foregroundColor(.white)

                    Spacer()

                    Button(action: { showHelpTips = true }) {
                        Image(systemName: "questionmark")
                            .foregroundColor(.white)
                            .frame(width: 44, height: 44)
                            .background(Color.white.opacity(0.1))
                            .clipShape(Circle())
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 10)
                
                Spacer()
                
                // Scanner Area
                ZStack {
                    // Instruction Badge
                    Text(isScanning ? L("scan_scanning_guide") : L("scan_frame_face"))
                        .font(.custom("Tajawal-Medium", size: 14))
                        .foregroundColor(.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .background(isScanning ? AuthColors.primaryPink.opacity(0.2) : Color.black.opacity(0.6))
                        .cornerRadius(20)
                        .overlay(
                            RoundedRectangle(cornerRadius: 20)
                                .stroke(isScanning ? AuthColors.primaryPink.opacity(0.4) : Color.white.opacity(0.1), lineWidth: 1)
                        )
                        .offset(y: -180)
                    
                    // Face Guide
                    Ellipse()
                        .stroke(style: StrokeStyle(lineWidth: 2, dash: [10, 10]))
                        .foregroundColor(isScanning ? .green : Color.white.opacity(0.5))
                        .frame(width: 220, height: 300)
                        .shadow(color: isScanning ? Color.green.opacity(0.3) : .clear, radius: 10)
                    
                    if isScanning {
                        // Scan Line
                        Rectangle()
                            .fill(
                                LinearGradient(colors: [.clear, AuthColors.primaryPink, AuthColors.primaryPurple, .clear], startPoint: .leading, endPoint: .trailing)
                            )
                            .frame(height: 4)
                            .shadow(color: AuthColors.primaryPink.opacity(0.5), radius: 10, y: 0)
                            .offset(y: scanLineOffset)
                            .onAppear {
                                withAnimation(Animation.easeInOut(duration: 1.5).repeatForever(autoreverses: true)) {
                                    scanLineOffset = 150
                                }
                            }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: 400)
                .cornerRadius(40)
                .overlay(
                    RoundedRectangle(cornerRadius: 40)
                        .stroke(AuthColors.primaryPurple.opacity(0.3), lineWidth: 2)
                )
                .padding(.horizontal, 20)
                
                Spacer()
                
                // Bottom Controls
                VStack(spacing: 20) {
                    if let hasCached = cachedResultExists, hasCached {
                        Button(action: {
                            if let cached = GlowFitAPI.getLastCachedScanResult() {
                                scanResult = cached
                            }
                        }) {
                            HStack(spacing: 8) {
                                Image(systemName: "clock.arrow.circlepath")
                                Text(L("scan_view_last_result"))
                                    .font(.custom("Tajawal-Bold", size: 13))
                            }
                            .foregroundColor(AuthColors.primaryPink)
                            .padding(.horizontal, 18).padding(.vertical, 10)
                            .background(Color.white.opacity(0.08))
                            .cornerRadius(20)
                        }
                    }

                    if let errorMessage = errorMessage {
                        // لما يفشل: سبب واضح ونصايح وزر «جرّبي مرة ثانية»
                        VStack(alignment: .leading, spacing: 8) {
                            Label(errorMessage, systemImage: "exclamationmark.circle.fill")
                                .font(.custom("Tajawal-Bold", size: 14)).foregroundColor(AuthColors.danger)
                            Text(L("scan_error_tips"))
                                .font(.custom("Tajawal-Regular", size: 13)).foregroundColor(.white.opacity(0.75))
                            Button(L("scan_try_again")) {
                                self.errorMessage = nil
                                if CameraAvailability.isAvailable { openAfterAdIfNeeded { showCamera = true } }
                            }
                            .font(.custom("Tajawal-Bold", size: 14)).foregroundColor(AuthColors.lilac)
                            .frame(minHeight: 44)
                        }
                        .padding(14)
                        .background(AuthColors.danger.opacity(0.1)).cornerRadius(14)
                        .padding(.horizontal, 24)
                    } else {
                        Text(L("scan_lighting_tip"))
                            .font(.custom("Tajawal-Regular", size: 12))
                            .foregroundColor(Color.white.opacity(0.6))
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 40)
                    }

                    // ملاحظة: الفحص المجاني لليوم خلص، والفحص الجاي بعد إعلان قصير
                    if needsAd {
                        HStack(alignment: .top, spacing: 6) {
                            Image(systemName: "play.rectangle.fill")
                            Text(L("scanad_note_free_used"))
                                .fixedSize(horizontal: false, vertical: true) // النص كامل بدون قص
                        }
                        .font(.custom("Tajawal-Medium", size: 13))
                        .foregroundColor(Color(red: 251/255, green: 191/255, blue: 36/255))
                        .multilineTextAlignment(.center)
                        .padding(.vertical, 8).padding(.horizontal, 14)
                        .background(Color(red: 251/255, green: 191/255, blue: 36/255).opacity(0.12))
                        .cornerRadius(10)
                        .padding(.horizontal, 30)
                    }
                    
                    HStack(spacing: 40) {
                        Button(action: { openAfterAdIfNeeded { showGalleryPicker = true } }) {
                            Image(systemName: "photo.on.rectangle")
                                .font(.system(size: 22))
                                .foregroundColor(.white)
                                .frame(width: 50, height: 50)
                                .background(Color.white.opacity(0.1))
                                .clipShape(Circle())
                        }
                        .photosPicker(isPresented: $showGalleryPicker, selection: $selectedPhotoItem, matching: .images)
                        .onChange(of: showGalleryPicker) { isOpen in
                            // سكّرت المعرض بدون ما تختار صورة: الإعلان راح، والمرة الجاي إعلان جديد
                            guard !isOpen else { return }
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                                if selectedPhotoItem == nil && !showAnalyzing { resetAdUnlock() }
                            }
                        }
                        
                        // Capture Button
                        Button(action: {
                            if CameraAvailability.isAvailable {
                                openAfterAdIfNeeded { showCamera = true }
                            } else {
                                errorMessage = L("scan_camera_unavailable")
                            }
                        }) {
                            ZStack {
                                Circle()
                                    .stroke(Color.white.opacity(0.3), lineWidth: 4)
                                    .frame(width: 80, height: 80)
                                
                                Circle()
                                    .fill(
                                        isScanning ? LinearGradient(colors: [.red, .red], startPoint: .top, endPoint: .bottom) : LinearGradient(colors: [AuthColors.primaryPurple, AuthColors.primaryPink], startPoint: .topLeading, endPoint: .bottomTrailing)
                                    )
                                    .frame(width: isScanning ? 40 : 66, height: isScanning ? 40 : 66)
                                    .cornerRadius(isScanning ? 10 : 33)
                            }
                        }
                        
                    }
                }
                .padding(.bottom, 120) // Give space for Custom Tab Bar
            }
            
            // Analyzing Overlay
            if showAnalyzing {
                ZStack {
                    Color(red: 10/255, green: 10/255, blue: 15/255).opacity(0.95)
                        .ignoresSafeArea()
                    
                    VStack(spacing: 24) {
                        ZStack {
                            Circle()
                                .stroke(AuthColors.primaryPurple.opacity(0.3), lineWidth: 4)
                                .frame(width: 100, height: 100)
                            
                            Circle()
                                .trim(from: 0, to: 0.8)
                                .stroke(AuthColors.primaryPink, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                                .frame(width: 100, height: 100)
                                .rotationEffect(Angle(degrees: isScanning ? 360 : 0))
                                .animation(Animation.linear(duration: 1.5).repeatForever(autoreverses: false), value: isScanning)
                            
                            Image(systemName: "sparkles")
                                .font(.system(size: 36)).foregroundColor(AuthColors.lilac)
                        }
                        
                        Text(L("scan_analyzing"))
                            .font(.custom("Tajawal-Bold", size: 20))
                            .foregroundStyle(LinearGradient(colors: [AuthColors.primaryPurple, AuthColors.primaryPink], startPoint: .leading, endPoint: .trailing))
                        
                        Text(L("scan_analyzing_sub"))
                            .font(.custom("Tajawal-Regular", size: 14))
                            .foregroundColor(Color.white.opacity(0.5))
                    }
                }
            }
        }
        .autoLayoutDirection()
        .onAppear {
            cachedResultExists = GlowFitAPI.getLastCachedScanResult() != nil
            RewardedAdManager.shared.preload() // نجهّز الإعلان من هلأ عشان يطلع فوراً وقت الحاجة
            ScanQuota.refreshFromServer { quotaTick += 1 } // عدد فحوصات اليوم من السيرفر
            if isPremium == nil {
                GlowFitAPI.fetchMyProfile { result in
                    if case .success(let profile) = result {
                        isPremium = (profile.subscription_tier == "premium")
                    } else {
                        isPremium = false
                    }
                    // البانر ما عاد بالرئيسية، فمنبلّغ مدير الإعلان البيني بالاشتراك من هون
                    InterstitialAdManager.shared.updatePremiumStatus(isPremium ?? false)
                }
            }
        }
        // رسالة قبل الإعلان: للحصول على فحص آخر شوفي إعلان قصير مجاناً
        .alert(L("scanad_alert_title"), isPresented: $showAdPrompt) {
            Button(L("scanad_alert_watch")) {
                let open = pendingOpen
                pendingOpen = nil
                // نستنى الرسالة تختفي قبل ما نعرض الإعلان، وإلا iOS ما بيقبل يعرضه
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                    if let open { showRewardedAdThen(open) }
                }
            }
            Button(L("scanad_alert_cancel"), role: .cancel) { pendingOpen = nil }
        } message: {
            Text(L("scanad_alert_body"))
        }
        .onChange(of: selectedPhotoItem) { newItem in
            guard let newItem = newItem else { return }
            Task { await handleSelectedPhoto(newItem) }
        }
        .sheet(item: $scanResult, onDismiss: {
            let score = lastResultScore
            lastResultScore = nil
            // الإعلان بملء الشاشة بعد ما تسكّر النتيجة (مع حد 10 دقايق وبدون أول يوم)
            if SkinScanResultView.skipAdOnce { SkinScanResultView.skipAdOnce = false; return }
            // طلب التقييم (مرة وحدة بعد الفحص الثاني، والدرجة 60+): وقتها بلا إعلان
            if ReviewPrompt.maybeAsk(score: score) { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { InterstitialAdManager.shared.showIfAppropriate() }
        }) { result in
            SkinScanResultView(result: result, onDismiss: { scanResult = nil })
        }
        .fullScreenCover(isPresented: $showCamera, onDismiss: {
            // سكّرت الكاميرا بدون ما تصوّر: الإعلان راح، والمرة الجاي إعلان جديد
            if !didCapture { resetAdUnlock() }
            didCapture = false
        }) {
            CameraCapture(onImageCaptured: { image in
                didCapture = true
                Task { await handleCapturedImage(image) }
            })
            .ignoresSafeArea()
        }
        .alert(L("scan_help_title"), isPresented: $showHelpTips) {
            Button(L("scan_help_ok")) {}
        } message: {
            Text(L("scan_help_tips"))
        }
    }

    private func handleCapturedImage(_ uiImage: UIImage) async {
        errorMessage = nil
        let resizedBase64 = resizeAndEncode(uiImage, maxDimension: 800, quality: 0.7)
        await MainActor.run { startScan(resizedBase64) }
    }

    private func handleSelectedPhoto(_ item: PhotosPickerItem) async {
        errorMessage = nil
        do {
            guard let data = try await item.loadTransferable(type: Data.self),
                  let uiImage = UIImage(data: data) else {
                await MainActor.run {
                    errorMessage = L("scan_image_read_failed")
                    selectedPhotoItem = nil
                }
                return
            }
            let resizedBase64 = resizeAndEncode(uiImage, maxDimension: 800, quality: 0.7)
            await MainActor.run {
                selectedPhotoItem = nil
                startScan(resizedBase64)
            }
        } catch {
            await MainActor.run {
                errorMessage = L("scan_image_load_error")
                selectedPhotoItem = nil
            }
        }
    }

    // MARK: - قرار: فحص مجاني، فحص مفتوح بإعلان، ولا بوابة الإعلان

    private enum ScanKind { case unlimited, free }

    private func resetAdUnlock() {
        adUnlocked = false
        adBypassOnce = false
        quotaTick += 1
    }

    private func startScan(_ base64: String) {
        if isPremium == true || !RewardedAdManager.shared.isConfigured {
            runScan(base64, kind: .unlimited)
        } else if ScanQuota.hasFreeScan {
            runScan(base64, kind: .free)
        } else {
            // شافت الإعلان (أو الإعلان ما اشتغل): الفحص بيمشي، والفحص الجاي بدّه إعلان جديد
            resetAdUnlock()
            runScan(base64, kind: .unlimited)
        }
    }

    /// إذا لازم إعلان: منعرضه أول، ولما تكمّله منفتح الكاميرا/المعرض. وإلا منفتحهم فوراً.
    private func openAfterAdIfNeeded(_ open: @escaping () -> Void) {
        errorMessage = nil
        guard needsAd else { open(); return }
        RewardedAdManager.shared.preload()
        pendingOpen = open
        showAdPrompt = true
    }

    private func showRewardedAdThen(_ open: @escaping () -> Void) {
        let shown = RewardedAdManager.shared.present(
            onReward: {
                adUnlocked = true
                quotaTick += 1
            },
            onFinish: { outcome in
                switch outcome {
                case .earned:
                    // نستنى الإعلان يختفي عن الشاشة قبل ما نفتح الكاميرا
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { open() }
                case .closedEarly:
                    errorMessage = L("scanad_not_finished")
                case .failedToShow:
                    adBypassOnce = true
                    quotaTick += 1
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { open() }
                }
            }
        )
        if !shown {
            // الإعلان مش جاهز (نت ضعيف مثلاً): ما منوقفها
            adBypassOnce = true
            quotaTick += 1
            RewardedAdManager.shared.preload()
            open()
        }
    }

    private func runScan(_ base64: String, kind: ScanKind) {
        withAnimation {
            isScanning = true
            showAnalyzing = true
        }
        GlowFitAPI.analyzeSkin(imageBase64: base64) { result in
            withAnimation {
                isScanning = false
                showAnalyzing = false
            }
            switch result {
            case .success(let scan):
                // منحسب الفحص بس إذا نجح، عشان الفشل ما ياكل من رصيدها
                switch kind {
                case .free: ScanQuota.recordFreeScan()
                case .unlimited: break
                }
                ScanQuota.serverScansToday += 1
                quotaTick += 1
                lastResultScore = scan.skin_health_score
                scanResult = scan
                cachedResultExists = true
            case .failure(let message):
                errorMessage = message
            }
        }
    }

    private func resizeAndEncode(_ image: UIImage, maxDimension: CGFloat, quality: CGFloat) -> String {
        let size = image.size
        var newSize = size
        if size.width > size.height, size.width > maxDimension {
            newSize = CGSize(width: maxDimension, height: size.height * (maxDimension / size.width))
        } else if size.height > maxDimension {
            newSize = CGSize(width: size.width * (maxDimension / size.height), height: maxDimension)
        }

        let renderer = UIGraphicsImageRenderer(size: newSize)
        let resizedImage = renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: newSize))
        }

        let jpegData = resizedImage.jpegData(compressionQuality: quality) ?? Data()
        return jpegData.base64EncodedString()
    }

    private func toggleScan() {
        withAnimation {
            isScanning.toggle()
        }
        if isScanning {
            scanLineOffset = -150
        }
    }
}

// MARK: - نتيجة الفحص (التصميم النهائي)
struct SkinScanResultView: View {
    let result: GlowFitAPI.SkinScanResult
    let onDismiss: () -> Void
    @State private var suggestionAdded = false
    @State private var addingSuggestion = false

    private let good = AuthColors.success
    private let watch = AuthColors.warning

    /// «أهم إشي هلأ»: أول مشكلة واضحة وحلها، وإلا أول نصيحة
    private var topPriority: (title: String, body: String?)? {
        if let p = result.problems_and_solutions?.first, let problem = p.problem { return (problem, p.solution) }
        if let tip = result.recommendations?.first { return (tip, nil) }
        return nil
    }

    private var tags: [String] { result.concern_tags ?? result.concerns ?? [] }

    /// اقتراح خطوة للروتين حسب أهم مشكلة
    private var suggestion: (key: String, icon: String, evening: Bool)? {
        let map: [String: (String, String, Bool)] = [
            "dryness": ("step_preset_moisturizer", "🧴", false),
            "acne": ("step_preset_serum", "✨", true),
            "oiliness": ("step_preset_toner", "💧", false),
            "pores": ("step_preset_toner", "💧", true),
            "pigmentation": ("step_preset_sunscreen", "☀️", false),
            "dark_circles": ("step_preset_eye_cream", "👁️", true),
            "fine_lines": ("step_preset_eye_cream", "👁️", true),
            "sensitivity": ("step_preset_moisturizer", "🧴", true),
        ]
        for t in tags { if let m = map[t] { return (m.0, m.1, m.2) } }
        return nil
    }

    /// المتجر مخفي: بدل الأسعار منعرض المكونات اللي بتناسبها
    private var ingredients: [String] {
        var seen = Set<String>(); var out: [String] = []
        for p in result.recommended_products ?? [] {
            if let k = p.key_ingredient?.trimmingCharacters(in: .whitespaces), !k.isEmpty, seen.insert(k).inserted { out.append(k) }
        }
        return out
    }

    var body: some View {
        ZStack {
            AuthColors.background.ignoresSafeArea()
            ScrollView {
                VStack(spacing: 20) {
                    HStack {
                        Spacer()
                        Button(action: onDismiss) {
                            Image(systemName: "xmark").font(.system(size: 15, weight: .semibold)).foregroundColor(.white)
                                .frame(width: 44, height: 44).background(Color.white.opacity(0.06)).clipShape(Circle())
                        }
                        .accessibilityLabel(L("scan_done"))
                    }
                    .padding(.horizontal, 20).padding(.top, 12)

                    Text(L("scan_result_title"))
                        .font(.custom("Tajawal-Bold", size: 22)).foregroundColor(.white)

                    // النتيجة مخفية إذا ما في رقم (ما بنكتب 0 من 100)
                    if let score = result.skin_health_score {
                        ZStack {
                            Circle().stroke(Color.white.opacity(0.1), lineWidth: 10)
                            Circle().trim(from: 0, to: CGFloat(score) / 100)
                                .stroke(LinearGradient(colors: [AuthColors.primaryPurple, AuthColors.primaryPink], startPoint: .topLeading, endPoint: .bottomTrailing),
                                        style: StrokeStyle(lineWidth: 10, lineCap: .round))
                                .rotationEffect(.degrees(-90))
                            VStack(spacing: 2) {
                                Text("\(score)").font(.custom("Tajawal-Bold", size: 34)).foregroundColor(.white)
                                Text(L("scan_out_of_100")).font(.custom("Tajawal-Regular", size: 12)).foregroundColor(AuthColors.textSecondary)
                            }
                        }
                        .frame(width: 124, height: 124)

                        if let c = result.comparison, c.has_previous, let change = c.score_change, change != 0 {
                            Text(change > 0 ? String(format: L("scan_improved_points"), change) : String(format: L("scan_worse_points"), -change))
                                .font(.custom("Tajawal-Bold", size: 13))
                                .foregroundColor(change > 0 ? good : AuthColors.danger)
                                .padding(.horizontal, 12).padding(.vertical, 6)
                                .background((change > 0 ? good : AuthColors.danger).opacity(0.12)).cornerRadius(10)
                        }
                    }

                    HStack(spacing: 8) {
                        if let type = result.type_skin { pill(DataLabels.skinType(type)) }
                        if let age = result.estimated_age { pill(String(format: L("scan_approx_age"), age)) }
                    }

                    if let summary = result.summary_text {
                        Text(summary).font(.custom("Tajawal-Regular", size: 15)).foregroundColor(.white.opacity(0.85))
                            .multilineTextAlignment(.center).padding(.horizontal, 28)
                    }

                    if let top = topPriority {
                        card {
                            Label(L("scan_top_priority"), systemImage: "target")
                                .font(.custom("Tajawal-Bold", size: 15)).foregroundColor(AuthColors.lilac)
                            Text(top.title).font(.custom("Tajawal-Bold", size: 15)).foregroundColor(.white)
                            if let b = top.body {
                                Text(b).font(.custom("Tajawal-Regular", size: 14)).foregroundColor(AuthColors.textSecondary)
                            }
                            if let s = suggestion {
                                Button(action: { addSuggestion(s) }) {
                                    HStack(spacing: 8) {
                                        Image(systemName: suggestionAdded ? "checkmark.circle.fill" : "plus.circle.fill")
                                        Text(suggestionAdded ? L("scan_step_added")
                                             : String(format: L("scan_add_step_to_routine"), L(s.key), s.evening ? L("step_target_evening") : L("step_target_morning")))
                                            .font(.custom("Tajawal-Bold", size: 14))
                                            .multilineTextAlignment(.leading)
                                        Spacer()
                                        if addingSuggestion { ProgressView().tint(.white) }
                                    }
                                    .foregroundColor(suggestionAdded ? good : .white)
                                    .padding(.horizontal, 14).frame(minHeight: 48)
                                    .background(AuthColors.primaryPurple.opacity(0.25)).cornerRadius(12)
                                }
                                .disabled(suggestionAdded || addingSuggestion)
                            }
                        }
                    }

                    card {
                        metricRow("drop.fill", L("metric_moisture"), result.moisture_level.map { "\($0)%" }, good: result.moisture_level.map { $0 >= 50 })
                        metricRow("circle.dotted", L("metric_pores"), DataLabels.scanValue(result.pores_condition), good: nil)
                        metricRow("eye", L("metric_dark_circles"), result.dark_circles_percentage.map { "\($0)%" }, good: result.dark_circles_percentage.map { $0 <= 30 })
                        metricRow("circle.lefthalf.filled", L("metric_pigmentation"), DataLabels.scanValue(result.pigmentation), good: nil)
                        metricRow("sparkle", L("metric_sensitivity"), DataLabels.scanValue(result.sensitivity), good: nil)
                        metricRow("circle.fill", L("metric_acne_percent"), result.acne_percentage.map { "\($0)%" }, good: result.acne_percentage.map { $0 <= 30 })
                        metricRow("water.waves", L("metric_fine_lines"), result.fine_lines_percentage.map { "\($0)%" }, good: result.fine_lines_percentage.map { $0 <= 30 })
                    }

                    if let problems = result.problems_and_solutions, problems.count > 1 {
                        card {
                            Text(L("scan_problems_solutions")).font(.custom("Tajawal-Bold", size: 15)).foregroundColor(.white)
                            ForEach(Array(problems.dropFirst().enumerated()), id: \.offset) { _, item in
                                VStack(alignment: .leading, spacing: 5) {
                                    if let p = item.problem { Text(p).font(.custom("Tajawal-Bold", size: 14)).foregroundColor(.white) }
                                    if let s = item.solution { Text(s).font(.custom("Tajawal-Regular", size: 13)).foregroundColor(AuthColors.textSecondary) }
                                    if let source = item.source {
                                        if let link = item.link, let url = URL(string: link) {
                                            Link(destination: url) {
                                                Label(L("scan_source") + source, systemImage: "link").font(.custom("Tajawal-Regular", size: 12)).underline()
                                            }
                                            .foregroundColor(AuthColors.lilac)
                                        } else {
                                            Text(L("scan_source") + source).font(.custom("Tajawal-Regular", size: 12)).foregroundColor(AuthColors.textMuted)
                                        }
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                    }

                    if let tips = result.recommendations, tips.count > (topPriority?.body == nil ? 1 : 0) {
                        card {
                            Text(L("scan_recommendations")).font(.custom("Tajawal-Bold", size: 15)).foregroundColor(.white)
                            ForEach(tips.dropFirst(topPriority?.body == nil ? 1 : 0), id: \.self) { t in
                                HStack(alignment: .top, spacing: 8) {
                                    Image(systemName: "checkmark.circle").foregroundColor(AuthColors.lilac).font(.system(size: 14))
                                    Text(t).font(.custom("Tajawal-Regular", size: 14)).foregroundColor(.white.opacity(0.8))
                                }
                            }
                        }
                    }

                    if !ingredients.isEmpty {
                        card {
                            Text(L("scan_matching_ingredients")).font(.custom("Tajawal-Bold", size: 15)).foregroundColor(.white)
                            FlowChips(items: ingredients)
                        }
                    }

                    // شاركي درجتك + تحدّي صاحبتك
                    ShareScoreButtons(data: result.skin_health_score == nil ? nil : ScoreCardData(result: result), shareSource: "result")
                        .padding(.horizontal, 20)

                    Text(L("scan_disclaimer"))
                        .font(.custom("Tajawal-Regular", size: 12)).foregroundColor(AuthColors.textMuted)
                        .multilineTextAlignment(.center).padding(.horizontal, 30)

                    VStack(spacing: 10) {
                        SheetPrimaryButton(title: L("scan_see_routine")) { go(.routine) }
                        HStack(spacing: 10) {
                            secondaryButton(L("report_before_after")) { go(.reports, compare: true) }
                            secondaryButton(L("scan_full_report")) { go(.reports) }
                        }
                    }
                    .padding(.horizontal, 20).padding(.bottom, 30)
                }
            }
        }
        .autoLayoutDirection()
    }

    /// بدها تكمّل لشاشة ثانية: ما منقطع عليها بإعلان هالمرة
    static var skipAdOnce = false

    private func go(_ tab: Tab, compare: Bool = false) {
        Self.skipAdOnce = true
        ReportsView.openCompareOnAppear = compare
        onDismiss()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { NotificationRouter.shared.pendingTab = tab }
    }

    private func addSuggestion(_ s: (key: String, icon: String, evening: Bool)) {
        addingSuggestion = true
        GlowFitAPI.getMyRoutines { routines, steps in
            let tod = s.evening ? "evening" : "morning"
            guard let rid = routines.first(where: { $0.time_of_day == tod })?.id else { addingSuggestion = false; return }
            let order = (steps.filter { $0.routine_id == rid }.compactMap { $0.step_order }.max() ?? -1) + 1
            GlowFitAPI.addCustomStep(routineId: rid, title: L(s.key), icon: s.icon, note: "", reminderTime: nil, order: order) { ok in
                addingSuggestion = false
                suggestionAdded = ok
            }
        }
    }

    private func pill(_ text: String) -> some View {
        Text(text).font(.custom("Tajawal-Bold", size: 14)).foregroundColor(.white)
            .padding(.horizontal, 14).padding(.vertical, 7)
            .background(Color.white.opacity(0.08)).cornerRadius(16)
    }

    private func secondaryButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.custom("Tajawal-Bold", size: 14)).foregroundColor(.white)
                .frame(maxWidth: .infinity, minHeight: 48)
                .background(Color.white.opacity(0.07)).cornerRadius(14)
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.white.opacity(0.12), lineWidth: 1))
        }
    }

    @ViewBuilder
    private func card<C: View>(@ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 12) { content() }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(18).background(Color.white.opacity(0.04)).cornerRadius(20)
            .overlay(RoundedRectangle(cornerRadius: 20).stroke(Color.white.opacity(0.06), lineWidth: 1))
            .padding(.horizontal, 20)
    }

    @ViewBuilder
    private func metricRow(_ icon: String, _ label: String, _ value: String?, good isGood: Bool?) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon).font(.system(size: 13)).foregroundColor(AuthColors.lilac).frame(width: 20)
            Text(label).font(.custom("Tajawal-Medium", size: 14)).foregroundColor(.white.opacity(0.8))
            Spacer()
            if let isGood {
                Text(isGood ? L("metric_status_good") : L("metric_status_watch"))
                    .font(.custom("Tajawal-Bold", size: 12)).foregroundColor(isGood ? good : watch)
            }
            Text(value ?? "—").font(.custom("Tajawal-Bold", size: 14)).foregroundColor(.white)
        }
        .frame(minHeight: 28)
    }
}

/// شرائح بتلف لسطر جديد (للمكونات)
struct FlowChips: View {
    let items: [String]
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(stride(from: 0, to: items.count, by: 2)), id: \.self) { i in
                HStack(spacing: 8) {
                    ForEach(items[i..<min(i + 2, items.count)], id: \.self) { t in
                        Text(t).font(.custom("Tajawal-Medium", size: 13)).foregroundColor(.white)
                            .padding(.horizontal, 12).padding(.vertical, 7)
                            .background(AuthColors.primaryPurple.opacity(0.2)).cornerRadius(14)
                            .lineLimit(1)
                    }
                }
            }
        }
    }
}

#Preview {
    SkinScanView()
}

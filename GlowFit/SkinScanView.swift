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
                                Text("✨")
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
                        Text(errorMessage)
                            .font(.custom("Tajawal-Medium", size: 13))
                            .foregroundColor(Color(red: 248/255, green: 113/255, blue: 113/255))
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 30)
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
                            
                            Text("✨")
                                .font(.system(size: 40))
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
            // الإعلان بملء الشاشة بعد ما تسكّر النتيجة (مع حد 10 دقايق وبدون أول يوم)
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

// MARK: - نتيجة الفحص
struct SkinScanResultView: View {
    let result: GlowFitAPI.SkinScanResult
    let onDismiss: () -> Void

    var body: some View {
        ZStack {
            AuthColors.background.ignoresSafeArea()
            ScrollView {
                VStack(spacing: 24) {
                    Text("✨")
                        .font(.system(size: 50))
                        .padding(.top, 20)

                    Text(L("scan_result_title"))
                        .font(.custom("Tajawal-Bold", size: 22))
                        .foregroundColor(.white)

                    if let score = result.skin_health_score {
                        ZStack {
                            Circle()
                                .stroke(Color.white.opacity(0.1), lineWidth: 10)
                                .frame(width: 120, height: 120)
                            Circle()
                                .trim(from: 0, to: CGFloat(score) / 100)
                                .stroke(
                                    LinearGradient(colors: [AuthColors.primaryPurple, AuthColors.primaryPink], startPoint: .topLeading, endPoint: .bottomTrailing),
                                    style: StrokeStyle(lineWidth: 10, lineCap: .round)
                                )
                                .frame(width: 120, height: 120)
                                .rotationEffect(.degrees(-90))
                            VStack(spacing: 2) {
                                Text("\(score)")
                                    .font(.custom("Tajawal-Bold", size: 32))
                                    .foregroundColor(.white)
                                Text(L("scan_out_of_100"))
                                    .font(.custom("Tajawal-Regular", size: 11))
                                    .foregroundColor(.white.opacity(0.5))
                            }
                        }
                        Text(L("scan_health_score"))
                            .font(.custom("Tajawal-Medium", size: 13))
                            .foregroundColor(.white.opacity(0.6))

                        if let comparison = result.comparison {
                            if comparison.has_previous, let change = comparison.score_change {
                                HStack(spacing: 6) {
                                    Image(systemName: change > 0 ? "arrow.up.circle.fill" : (change < 0 ? "arrow.down.circle.fill" : "equal.circle.fill"))
                                        .foregroundColor(change > 0 ? Color(red: 0.29, green: 0.87, blue: 0.50) : (change < 0 ? Color(red: 0.97, green: 0.44, blue: 0.44) : .white.opacity(0.4)))
                                    Text(change > 0 ? String(format: L("scan_improved"), change) : (change < 0 ? String(format: L("scan_declined"), change) : L("scan_no_change")))
                                        .font(.custom("Tajawal-Medium", size: 12))
                                        .foregroundColor(.white.opacity(0.7))
                                }
                                .padding(.horizontal, 14).padding(.vertical, 7)
                                .background(Color.white.opacity(0.06))
                                .cornerRadius(14)
                            } else {
                                Text(L("scan_first_scan_note"))
                                    .font(.custom("Tajawal-Medium", size: 12))
                                    .foregroundColor(.white.opacity(0.5))
                                    .multilineTextAlignment(.center)
                                    .padding(.horizontal, 20)
                            }
                        }
                    }

                    if let type = result.type_skin {
                        Text(DataLabels.skinType(type))
                            .font(.custom("Tajawal-Bold", size: 18))
                            .foregroundColor(AuthColors.primaryPink)
                            .padding(.horizontal, 20).padding(.vertical, 8)
                            .background(Color.white.opacity(0.08))
                            .cornerRadius(20)
                    }

                    if let age = result.estimated_age {
                        Text(String(format: L("scan_approx_age"), age))
                            .font(.custom("Tajawal-Medium", size: 13))
                            .foregroundColor(.white.opacity(0.6))
                    }

                    if let summary = result.summary_text {
                        Text(summary)
                            .font(.custom("Tajawal-Regular", size: 14))
                            .foregroundColor(.white.opacity(0.8))
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 30)
                    }

                    VStack(spacing: 14) {
                        metricRow("💧 \(L("metric_moisture"))", result.moisture_level != nil ? "\(result.moisture_level!)%" : nil)
                        metricRow("🕳 \(L("metric_pores"))", DataLabels.scanValue(result.pores_condition))
                        metricRow("👁 \(L("metric_dark_circles"))", result.dark_circles_percentage != nil ? "\(result.dark_circles_percentage!)%" : nil)
                        metricRow("🟤 \(L("metric_pigmentation"))", DataLabels.scanValue(result.pigmentation))
                        metricRow("✨ \(L("metric_sensitivity"))", DataLabels.scanValue(result.sensitivity))
                        metricRow("🔴 \(L("metric_acne_percent"))", result.acne_percentage != nil ? "\(result.acne_percentage!)%" : nil)
                        metricRow("〰️ \(L("metric_fine_lines"))", result.fine_lines_percentage != nil ? "\(result.fine_lines_percentage!)%" : nil)
                    }
                    .padding(20)
                    .background(Color.white.opacity(0.04))
                    .cornerRadius(20)
                    .padding(.horizontal, 20)

                    if let problems = result.problems_and_solutions, !problems.isEmpty {
                        VStack(alignment: .trailing, spacing: 16) {
                            Text(L("scan_problems_solutions")).font(.custom("Tajawal-Bold", size: 15)).foregroundColor(.white)
                            ForEach(Array(problems.enumerated()), id: \.offset) { _, item in
                                VStack(alignment: .trailing, spacing: 6) {
                                    if let problem = item.problem {
                                        Text(problem)
                                            .font(.custom("Tajawal-Bold", size: 13))
                                            .foregroundColor(.white.opacity(0.9))
                                    }
                                    if let solution = item.solution {
                                        Text(solution)
                                            .font(.custom("Tajawal-Regular", size: 12))
                                            .foregroundColor(.white.opacity(0.6))
                                    }
                                    if let source = item.source {
                                        if let linkString = item.link, let url = URL(string: linkString) {
                                            Link(destination: url) {
                                                HStack(spacing: 4) {
                                                    Image(systemName: "link")
                                                        .font(.system(size: 10))
                                                    Text(L("scan_source") + source)
                                                        .font(.custom("Tajawal-Regular", size: 11))
                                                        .underline()
                                                }
                                            }
                                            .foregroundColor(AuthColors.primaryPink.opacity(0.8))
                                        } else {
                                            Text(L("scan_source") + source)
                                                .font(.custom("Tajawal-Regular", size: 11))
                                                .foregroundColor(.white.opacity(0.35))
                                        }
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .trailing)
                                .padding(.bottom, 6)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .trailing)
                        .padding(20).background(Color.white.opacity(0.04)).cornerRadius(20)
                        .padding(.horizontal, 20)
                    }

                    if let concerns = result.concerns, !concerns.isEmpty {
                        VStack(alignment: .trailing, spacing: 10) {
                            Text(L("scan_detected_problems")).font(.custom("Tajawal-Bold", size: 15)).foregroundColor(.white)
                            ForEach(concerns, id: \.self) { c in
                                Text("• " + c).font(.custom("Tajawal-Regular", size: 13)).foregroundColor(.white.opacity(0.7))
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .trailing)
                        .padding(20).background(Color.white.opacity(0.04)).cornerRadius(20)
                        .padding(.horizontal, 20)
                    }

                    if let tips = result.recommendations, !tips.isEmpty {
                        VStack(alignment: .trailing, spacing: 10) {
                            Text(L("scan_recommendations")).font(.custom("Tajawal-Bold", size: 15)).foregroundColor(.white)
                            ForEach(tips, id: \.self) { t in
                                Text("💡 " + t).font(.custom("Tajawal-Regular", size: 13)).foregroundColor(.white.opacity(0.7))
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .trailing)
                        .padding(20).background(Color.white.opacity(0.04)).cornerRadius(20)
                        .padding(.horizontal, 20)
                    }

                    if let products = result.recommended_products, !products.isEmpty {
                        VStack(alignment: .trailing, spacing: 14) {
                            Text(L("scan_suggested_products")).font(.custom("Tajawal-Bold", size: 15)).foregroundColor(.white)
                            ForEach(products) { product in
                                HStack(spacing: 12) {
                                    VStack(alignment: .trailing, spacing: 4) {
                                        Text(product.name ?? "").font(.custom("Tajawal-Bold", size: 13)).foregroundColor(.white)
                                        if let ingredient = product.key_ingredient {
                                            Text(ingredient).font(.custom("Tajawal-Regular", size: 11)).foregroundColor(.white.opacity(0.5))
                                        }
                                    }
                                    Spacer()
                                    if let price = product.price {
                                        Text(String(format: L("scan_price_format"), Int(price)))
                                            .font(.custom("Tajawal-Bold", size: 13))
                                            .foregroundColor(AuthColors.primaryPink)
                                    }
                                }
                                .padding(14)
                                .background(Color.white.opacity(0.05))
                                .cornerRadius(14)
                            }
                        }
                        .padding(20).background(Color.white.opacity(0.04)).cornerRadius(20)
                        .padding(.horizontal, 20)
                    }

                    Button(action: onDismiss) {
                        Text(L("scan_done"))
                            .font(.custom("Tajawal-Bold", size: 16))
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 16)
                            .background(LinearGradient(colors: [AuthColors.primaryPurple, AuthColors.primaryPink], startPoint: .leading, endPoint: .trailing))
                            .cornerRadius(16)
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 10)
                    .padding(.bottom, 30)
                }
            }
        }
        .autoLayoutDirection()
    }

    @ViewBuilder
    private func metricRow(_ label: String, _ value: String?) -> some View {
        HStack {
            Text(label).font(.custom("Tajawal-Medium", size: 13)).foregroundColor(.white.opacity(0.7))
            Spacer()
            Text(value ?? "—")
                .font(.custom("Tajawal-Bold", size: 14))
                .foregroundColor(.white)
        }
    }
}

#Preview {
    SkinScanView()
}

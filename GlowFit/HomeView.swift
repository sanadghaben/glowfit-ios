import SwiftUI
import Combine

struct HomeView: View {
    @State private var selectedTab: Tab
    @State private var showNotifications = false
    @State private var showStore = false
    /// التقارير صارت شاشة كاملة فوق التطبيق مع زر رجوع (مش تبويب)، زي فحص المنتج
    @State private var showReports = false
    @State private var showScanChooser = false
    @State private var showIngredientScanner = false
    @ObservedObject private var notificationRouter = NotificationRouter.shared

    init(initialTab: Tab = .home) {
        _selectedTab = State(initialValue: initialTab == .reports ? .home : initialTab)
        _showReports = State(initialValue: initialTab == .reports)
    }
    
    var body: some View {
        ZStack {
            AuthColors.background.ignoresSafeArea()
            
            // Background Orbs
            AuthBackgroundView()
            
            VStack(spacing: 0) {
                // Main Content
                // ملاحظة: نستخدم .opacity() لإخفاء التبويبات غير النشطة بدل ما نبنيها ونهدمها
                // من الصفر (switch) — هيك أي شاشة عندها عملية شغّالة (زي فحص البشرة) ما بتنقطع
                // أو تفقد حالتها لما تتنقلي لتبويب تاني ورجعتي.
                ZStack {
                    HomeContentView(selectedTab: $selectedTab, showNotifications: $showNotifications, showStore: $showStore)
                        .opacity(selectedTab == .home ? 1 : 0)
                        .allowsHitTesting(selectedTab == .home)

                    SkinScanView()
                        .opacity(selectedTab == .scan ? 1 : 0)
                        .allowsHitTesting(selectedTab == .scan)

                    CommunityView(isActive: selectedTab == .community)
                        .opacity(selectedTab == .community ? 1 : 0)
                        .allowsHitTesting(selectedTab == .community)

                    RoutineView()
                        .opacity(selectedTab == .routine ? 1 : 0)
                        .allowsHitTesting(selectedTab == .routine)

                    AccountView()
                        .opacity(selectedTab == .profile ? 1 : 0)
                        .allowsHitTesting(selectedTab == .profile)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                // البانر انشال من فوق شريط التبويبات (التصميم النهائي): صار بآخر التقارير ونتيجة فحص المنتج
                // Custom Tab Bar
                CustomTabBar(selectedTab: $selectedTab, onScanTap: { showScanChooser = true })
            }
            .ignoresSafeArea(.all, edges: .bottom)
        }
        .navigationBarHidden(true)
        .autoLayoutDirection()
        .sheet(isPresented: $showNotifications) { NotificationsView() }
        .sheet(isPresented: $showStore)         { StoreView() }
        .fullScreenCover(isPresented: $showReports) { ReportsScreen() }
        .fullScreenCover(isPresented: $showIngredientScanner) { IngredientScannerView() }
        .sheet(isPresented: $showScanChooser) {
            ScanChooserSheet(
                onSkin: {
                    showScanChooser = false
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) { selectedTab = .scan }
                },
                onIngredients: {
                    showScanChooser = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { showIngredientScanner = true }
                })
            .presentationDetents([.height(320)])
            .presentationDragIndicator(.visible)
        }
        .onAppear {
            RoutineReminders.requestPermission()
            GlowFitAPI.recordSignupDeviceIfNeeded()
            if let pending = notificationRouter.pendingTab {
                selectedTab = pending
                notificationRouter.pendingTab = nil
            }
        }
        .onChange(of: selectedTab) { oldTab, newTab in
            // أي طلب للتقارير (كرت الرئيسية أو إشعار) بيفتحها فوق، والتبويب اللي تحت بضل زي ما هو
            if newTab == .reports {
                selectedTab = oldTab == .reports ? .home : oldTab
                openReports()
                return
            }
            AppAnalytics.screen("tab_\(newTab)")
        }
        .onChange(of: notificationRouter.pendingTab) { newTab in
            if let newTab = newTab {
                notificationRouter.pendingTab = nil
                if newTab == .reports {
                    // ممكن تكون شاشة الإشعارات لسا عم تتسكّر، فمنستنى شوي قبل ما نفتح التقارير
                    openReports(delayed: true)
                    return
                }
                showReports = false
                withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) { selectedTab = newTab }
            }
        }
    }
}

extension HomeView {
    /// لو شاشة الإشعارات لسا مسكّرة، منستنى شوي عشان iOS ما بيفتح شاشتين مع بعض
    fileprivate func openReports(delayed: Bool = false) {
        if delayed || showNotifications || showStore {
            showNotifications = false
            showStore = false
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { showReports = true }
        } else {
            showReports = true
        }
    }
}

/// شاشة التقارير كاملة مع زر رجوع فوق
struct ReportsScreen: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack {
            AuthColors.background.ignoresSafeArea()
            VStack(spacing: 0) {
                HStack {
                    Button { dismiss() } label: {
                        Image(systemName: AppLanguage.isArabic ? "chevron.right" : "chevron.left")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundColor(.white)
                            .frame(width: 44, height: 44)
                            .background(AuthColors.inputBackground)
                            .cornerRadius(12)
                            .overlay(RoundedRectangle(cornerRadius: 12).stroke(AuthColors.inputBorder, lineWidth: 1))
                    }
                    .accessibilityLabel(L("ingscan_back"))
                    Spacer()
                }
                .padding(.horizontal, 16).padding(.top, 8)

                ReportsView()
            }
        }
        .autoLayoutDirection()
        .onAppear { AppAnalytics.screen("reports") }
    }
}

// MARK: - Helper Views

struct HomeContentView: View {
    @Binding var selectedTab: Tab
    @Binding var showNotifications: Bool
    @Binding var showStore: Bool
    @State private var hasScan: Bool? = nil

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 20) {
                // Header
                HomeHeaderView(selectedTab: $selectedTab, showNotifications: $showNotifications)
                
                // Main Score Card (المستخدمة الجديدة بتشوف زر واحد «ابدئي الفحص»)
                SkinScoreCard(selectedTab: $selectedTab, hasScan: $hasScan)

                if hasScan != false {
                    // الروتين بينعلّم من الرئيسية مباشرة
                    DailyRoutineView(selectedTab: $selectedTab)

                    // Quick Actions: ماسح المكونات صار جوا زر الفحص، فمكانه «نصيحة اليوم»
                    QuickActionsView(selectedTab: $selectedTab, showStore: $showStore)
                }
                
                // Bottom Padding for Tab Bar
                Color.clear.frame(height: 100)
            }
            .padding(.horizontal, 20)
            .padding(.top, 10)
        }
    }
}

struct HomeHeaderView: View {
    @Binding var selectedTab: Tab
    @Binding var showNotifications: Bool
    @State private var fullName: String = ""
    @State private var avatarURL: String? = nil

    var body: some View {
        HStack {
            Button(action: {
                withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) {
                    selectedTab = .profile
                }
            }) {
                HStack {
                    // Avatar
                    ZStack {
                        Circle()
                            .fill(AuthColors.cardBackground)
                            .frame(width: 45, height: 45)
                            .overlay(
                                Circle().stroke(AuthColors.primaryPurple.opacity(0.4), lineWidth: 2)
                            )
                        if let urlString = avatarURL, let url = URL(string: urlString) {
                            AsyncImage(url: url) { phase in
                                if let image = phase.image {
                                    image.resizable().scaledToFill()
                                } else {
                                    Image(systemName: "person.fill").foregroundColor(.white).font(.system(size: 22))
                                }
                            }
                            .frame(width: 41, height: 41)
                            .clipShape(Circle())
                        } else {
                            Image(systemName: "person.fill")
                                .foregroundColor(.white)
                                .font(.system(size: 22))
                        }
                    }
                    
                    // Greeting
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L("home_greeting"))
                            .font(.custom("Tajawal-Medium", size: 13))
                            .foregroundColor(AuthColors.textSecondary)
                        Text(fullName.isEmpty ? "..." : fullName)
                            .font(.custom("Tajawal-Bold", size: 18))
                            .foregroundColor(.white)
                    }
                    .padding(.horizontal, 10)
                }
            }
            
            Spacer()
            
            // Notification Bell — tappable
            Button(action: { showNotifications = true }) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12)
                        .fill(Color.white.opacity(0.04))
                        .frame(width: 40, height: 40)
                        .overlay(
                            RoundedRectangle(cornerRadius: 12)
                                .stroke(Color.white.opacity(0.08), lineWidth: 1)
                        )
                    Image(systemName: "bell.badge.fill")
                        .font(.system(size: 18))
                        .foregroundColor(.white)
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(AuthColors.primaryPink, .white)
                }
            }
        }
        .onAppear {
            GlowFitAPI.fetchMyProfile { result in
                if case .success(let profile) = result {
                    fullName = profile.full_name ?? L("account_no_name")
                    avatarURL = profile.avatar_url
                }
            }
        }
    }
}

struct SkinScoreCard: View {
    @Binding var selectedTab: Tab
    @Binding var hasScan: Bool?
    @State private var progressWidth: CGFloat = 0.0
    @State private var isLoading = true
    @State private var score: Int? = nil
    @State private var summary: String? = nil

    var body: some View {
        Group {
            if isLoading {
                cardContainer {
                    ProgressView().tint(.white).frame(maxWidth: .infinity, minHeight: 100)
                }
            } else if let score = score {
                // دائرة النتيجة بتفتح التقرير لما تنكبس
                Button(action: { selectedTab = .reports }) {
                    cardContainer {
                        HStack(spacing: 18) {
                            ZStack {
                                Circle().stroke(Color.white.opacity(0.08), lineWidth: 8)
                                Circle().trim(from: 0, to: progressWidth)
                                    .stroke(LinearGradient(colors: [AuthColors.primaryPurple, AuthColors.primaryPink], startPoint: .topLeading, endPoint: .bottomTrailing),
                                            style: StrokeStyle(lineWidth: 8, lineCap: .round))
                                    .rotationEffect(.degrees(-90))
                                VStack(spacing: 0) {
                                    Text("\(score)").font(.system(size: 30, weight: .black)).foregroundColor(.white)
                                    Text(L("score_of_100_short")).font(.custom("Tajawal-Medium", size: 12)).foregroundColor(AuthColors.textSecondary)
                                }
                            }
                            .frame(width: 96, height: 96)
                            VStack(alignment: .leading, spacing: 6) {
                                Text(L("home_skin_score_title"))
                                    .font(.custom("Tajawal-Bold", size: 15))
                                    .foregroundColor(.white)
                                Text(summary ?? L("home_routine_default_summary"))
                                    .font(.custom("Tajawal-Regular", size: 13))
                                    .foregroundColor(AuthColors.textSecondary)
                                    .multilineTextAlignment(.leading)
                                    .lineLimit(3)
                                HStack(spacing: 4) {
                                    Text(L("home_open_report")).font(.custom("Tajawal-Bold", size: 13))
                                    Image(systemName: AppLanguage.isArabic ? "chevron.left" : "chevron.right").font(.system(size: 11, weight: .bold))
                                }
                                .foregroundColor(AuthColors.lilac)
                            }
                            Spacer(minLength: 0)
                        }
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(String(format: L("score_out_of_100"), score))
                .onAppear {
                    withAnimation(.easeOut(duration: 1.0).delay(0.2)) {
                        progressWidth = CGFloat(score) / 100
                    }
                }
            } else {
                // مستخدمة جديدة: زر واحد «ابدئي الفحص» بدل بطاقات فاضية
                cardContainer {
                    VStack(spacing: 14) {
                        Image(systemName: "face.smiling")
                            .font(.system(size: 40)).foregroundColor(AuthColors.lilac)
                        Text(L("home_no_scan_yet"))
                            .font(.custom("Tajawal-Bold", size: 18)).foregroundColor(.white)
                            .multilineTextAlignment(.center)
                        Text(L("home_no_scan_cta"))
                            .font(.custom("Tajawal-Regular", size: 14)).foregroundColor(AuthColors.textSecondary)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                        Button(action: {
                            withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) { selectedTab = .scan }
                        }) {
                            Text(L("home_start_scan"))
                                .font(.custom("Tajawal-Bold", size: 17)).foregroundColor(.white)
                                .frame(maxWidth: .infinity, minHeight: 52)
                                .background(LinearGradient(colors: [AuthColors.primaryPurple, AuthColors.primaryPink], startPoint: .leading, endPoint: .trailing))
                                .cornerRadius(16)
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
        .onAppear(perform: loadLatestScan)
    }

    private func loadLatestScan() {
        GlowFitAPI.getLatestScan { latest in
            isLoading = false
            score = latest?.skin_health_score
            summary = latest?.summary_text
            hasScan = latest != nil
        }
    }

    @ViewBuilder
    private func cardContainer<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            content()
        }
        .padding(24)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            ZStack {
                LinearGradient(colors: [AuthColors.primaryPurple.opacity(0.2), AuthColors.primaryPink.opacity(0.15)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                Circle().fill(AuthColors.primaryPink.opacity(0.1)).frame(width: 120, height: 120).blur(radius: 30).offset(x: 80, y: -30)
            }
        )
        .cornerRadius(24)
        .overlay(RoundedRectangle(cornerRadius: 24).stroke(AuthColors.primaryPurple.opacity(0.2), lineWidth: 1))
    }
}

struct QuickActionsView: View {
    @Binding var selectedTab: Tab
    @Binding var showStore: Bool
    let columns = [
        GridItem(.flexible(), spacing: 12),
        GridItem(.flexible(), spacing: 12)
    ]
    
    var body: some View {
        VStack(spacing: 12) {
        LazyVGrid(columns: columns, spacing: 12) {
            ActionCardView(icon: "chart.bar.fill", title: L("home_action_report_title"), subtitle: L("home_action_report_subtitle_new"), action: { selectedTab = .reports })
            ActionCardView(icon: "calendar", title: L("home_action_routine_title"), subtitle: L("home_action_routine_subtitle_new"), action: { selectedTab = .routine })
        }
        TipOfTheDayCard()
        InviteFriendCard()
        }
    }
}

struct ActionCardView: View {
    let icon: String
    let title: String
    let subtitle: String
    var badge: String? = nil
    let action: () -> Void
    
    var body: some View {
        Button(action: action) {
            VStack(spacing: 10) {
                Image(systemName: icon)
                    .font(.system(size: 24))
                    .foregroundColor(AuthColors.lilac)
                
                VStack(spacing: 4) {
                    Text(title)
                        .font(.custom("Tajawal-Bold", size: 14))
                        .foregroundColor(.white)
                        .multilineTextAlignment(.center)
                    Text(subtitle)
                        .font(.custom("Tajawal-Regular", size: 12))
                        .foregroundColor(Color.white.opacity(0.6))
                }
            }
            .padding(.vertical, 20)
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity)
            .background(Color.white.opacity(0.03))
            .cornerRadius(18)
            .overlay(
                RoundedRectangle(cornerRadius: 18)
                    .stroke(Color.white.opacity(0.06), lineWidth: 1)
            )
            .overlay(alignment: .topTrailing) {
                if let badge {
                    Text(badge)
                        .font(.custom("Tajawal-Bold", size: 12))
                        .foregroundColor(.white)
                        .padding(.vertical, 2).padding(.horizontal, 7)
                        .background(AuthColors.primaryPink)
                        .cornerRadius(6)
                        .padding(8)
                }
            }
        }
    }
}

struct DailyRoutineView: View {
    @Binding var selectedTab: Tab
    @State private var steps: [GlowFitAPI.RoutineStepData] = []
    @State private var completedIds: Set<String> = []
    @State private var isLoading = true
    @State private var hasAnyRoutine = false

    private var isEveningNow: Bool {
        Calendar.current.component(.hour, from: Date()) >= 16 // بعد 4 العصر بيصير روتين مسائي
    }
    private var segmentTitle: String { isEveningNow ? L("home_routine_evening") : L("home_routine_morning") }
    /// أول 3 خطوات جاية بس، والمخلّص بيختفي
    private var upcoming: [GlowFitAPI.RoutineStepData] { Array(steps.filter { !completedIds.contains($0.id) }.prefix(3)) }
    private var doneCount: Int { steps.filter { completedIds.contains($0.id) }.count }
    private var hiddenCount: Int { max(0, steps.count - doneCount - upcoming.count) }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text(segmentTitle)
                    .font(.custom("Tajawal-Bold", size: 16))
                    .foregroundColor(.white)
                if !steps.isEmpty {
                    Text(String(format: L("routine_progress_of"), doneCount, steps.count))
                        .font(.custom("Tajawal-Bold", size: 13)).foregroundColor(AuthColors.lilac)
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(AuthColors.primaryPurple.opacity(0.18)).cornerRadius(8)
                }
                Spacer()
                Button(L("home_view_all")) {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) { selectedTab = .routine }
                }
                .font(.custom("Tajawal-Medium", size: 13))
                .foregroundColor(AuthColors.lilac)
                .frame(minHeight: 44)
            }

            if isLoading {
                ProgressView().tint(.white).frame(maxWidth: .infinity).padding(.vertical, 10)
            } else if !hasAnyRoutine {
                Button(action: {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) { selectedTab = .routine }
                }) {
                    HStack {
                        Text(L("home_no_routine_cta"))
                            .font(.custom("Tajawal-Medium", size: 13))
                            .foregroundColor(.white.opacity(0.7))
                        Spacer()
                        Image(systemName: "arrow.left").foregroundColor(AuthColors.primaryPink)
                    }
                    .padding(16)
                    .background(Color.white.opacity(0.04))
                    .cornerRadius(14)
                }
            } else if steps.isEmpty {
                Text(isEveningNow ? L("home_no_evening_routine") : L("home_no_morning_routine"))
                    .font(.custom("Tajawal-Regular", size: 13))
                    .foregroundColor(.white.opacity(0.6))
            } else {
                VStack(spacing: 10) {
                    if upcoming.isEmpty {
                        HStack(spacing: 10) {
                            Image(systemName: "checkmark.seal.fill").foregroundColor(AuthColors.success)
                            Text(L("routine_all_done_today")).font(.custom("Tajawal-Medium", size: 14)).foregroundColor(.white)
                            Spacer()
                        }
                        .padding(16).background(Color.white.opacity(0.04)).cornerRadius(14)
                    }
                    ForEach(upcoming) { step in
                        Button(action: { toggle(step.id) }) {
                            RoutineItemView(
                                icon: step.icon ?? "✨",
                                iconBgColor: AuthColors.primaryPurple.opacity(0.15),
                                title: step.displayTitle ?? L("routine_step_default_name"),
                                time: step.products?.name ?? (step.displayNote ?? ""),
                                isCompleted: completedIds.contains(step.id)
                            )
                        }
                        .buttonStyle(.plain)
                        .transition(.opacity)
                    }
                    if hiddenCount > 0 {
                        Button(action: {
                            withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) { selectedTab = .routine }
                        }) {
                            Text(String(format: L("home_more_steps"), hiddenCount))
                                .font(.custom("Tajawal-Bold", size: 14)).foregroundColor(AuthColors.lilac)
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .background(Color.white.opacity(0.04)).cornerRadius(12)
                        }
                    }
                }
            }
        }
        .padding(.bottom, 20)
        .onAppear(perform: loadRoutine)
    }

    private func loadRoutine() {
        GlowFitAPI.getMyRoutines { routines, allSteps in
            hasAnyRoutine = !routines.isEmpty
            let targetTime = isEveningNow ? "evening" : "morning"
            if let routineId = routines.first(where: { $0.time_of_day == targetTime })?.id {
                steps = allSteps.filter { $0.routine_id == routineId }.sorted { ($0.step_order ?? 0) < ($1.step_order ?? 0) }
            }
            GlowFitAPI.getCompletionHistory { history in
                let today = { let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; return f.string(from: Date()) }()
                completedIds = Set(history[today] ?? [])
                isLoading = false
            }
        }
    }

    private func toggle(_ stepId: String) {
        let isDone = completedIds.contains(stepId)
        withAnimation {
            if isDone { completedIds.remove(stepId) } else { completedIds.insert(stepId) }
        }
        GlowFitAPI.toggleStepCompletion(stepId: stepId, isCompleting: !isDone) { _ in }
    }
}

struct RoutineItemView: View {
    let icon: String
    let iconBgColor: Color
    let title: String
    let time: String
    let isCompleted: Bool
    
    var body: some View {
        HStack(spacing: 14) {
            // Icon
            ZStack {
                RoundedRectangle(cornerRadius: 12)
                    .fill(iconBgColor)
                    .frame(width: 42, height: 42)
                Text(icon)
                    .font(.system(size: 20))
            }
            
            // Info
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.custom("Tajawal-Bold", size: 14))
                    .foregroundColor(.white)
                Text(time)
                    .font(.custom("Tajawal-Regular", size: 12))
                    .foregroundColor(Color.white.opacity(0.6))
            }
            
            Spacer()
            
            // Checkbox
            ZStack {
                Circle()
                    .stroke(isCompleted ? Color.clear : Color.white.opacity(0.35), lineWidth: 2)
                    .frame(width: 24, height: 24)
                
                if isCompleted {
                    Circle()
                        .fill(
                            LinearGradient(
                                colors: [AuthColors.primaryPurple, AuthColors.primaryPink],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: 24, height: 24)
                    
                    Image(systemName: "checkmark")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(.white)
                }
            }
        }
        .padding(.vertical, 14)
        .padding(.horizontal, 16)
        .background(Color.white.opacity(0.03))
        .cornerRadius(16)
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .stroke(Color.white.opacity(0.06), lineWidth: 1)
        )
    }
}

// MARK: - Tab Bar Elements

enum Tab {
    case home
    case scan
    case reports    // ما إله زر بالتاب بار، بيتفتح من كرت "تقرير مفصّل" بالرئيسية والإشعارات
    case community
    case routine
    case profile
}

struct CustomTabBar: View {
    @Binding var selectedTab: Tab
    /// زر الفحص بالنص بيسأل: بشرة ولا مكونات
    var onScanTap: (() -> Void)? = nil
    
    var body: some View {
        ZStack(alignment: .bottom) {
            // Tab Bar Background
            ZStack {
                Rectangle().fill(.ultraThinMaterial)
                Color(red: 10/255, green: 10/255, blue: 15/255).opacity(0.95)
            }
            .frame(height: 75)
            .cornerRadius(24)
            .overlay(
                RoundedRectangle(cornerRadius: 24)
                    .stroke(Color.white.opacity(0.06), lineWidth: 1)
            )
            
            // Tab Bar Items
            HStack(spacing: 0) {
                TabBarItem(icon: "house.fill", title: L("tab_home"), tab: .home, selectedTab: $selectedTab)
                TabBarItem(icon: "person.2.fill", title: L("tab_community"), tab: .community, selectedTab: $selectedTab)
                
                // Prominent Center Scan Button
                VStack(spacing: 4) {
                    Button(action: {
                        if let onScanTap { onScanTap(); return }
                        withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) {
                            selectedTab = .scan
                        }
                    }) {
                        ZStack {
                            Circle()
                                .fill(
                                    LinearGradient(
                                        colors: [AuthColors.primaryPurple, AuthColors.primaryPink],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    )
                                )
                                .frame(width: 56, height: 56)
                                .shadow(color: AuthColors.primaryPurple.opacity(0.4), radius: 10, x: 0, y: 5)
                                .overlay(
                                    Circle().stroke(Color.white.opacity(0.2), lineWidth: 2)
                                )
                            
                            Image(systemName: "camera.viewfinder")
                                .font(.system(size: 24, weight: .bold))
                                .foregroundColor(.white)
                        }
                        .contentShape(Circle()) // نحصر منطقة اللمس بالدائرة بالضبط، بدون ما تتسرّب لمنطقة الأزرار المجاورة
                    }
                    .buttonStyle(.plain)
                    .frame(width: 56, height: 56) // حدود صريحة لمنطقة اللمس، منفصلة عن تأثير الرفع البصري
                    .offset(y: -20) // Floating effect without getting clipped
                    
                    Text(L("home_quick_scan"))
                        .font(.custom("Tajawal-Medium", size: 12))
                        .foregroundColor(selectedTab == .scan ? AuthColors.lilac : Color.white.opacity(0.65))
                        .offset(y: -12)
                }
                .frame(maxWidth: .infinity)
                
                TabBarItem(icon: "calendar", title: L("tab_routine"), tab: .routine, selectedTab: $selectedTab)
                TabBarItem(icon: "person.fill", title: L("tab_profile"), tab: .profile, selectedTab: $selectedTab)
            }
            .padding(.horizontal, 8)
            .padding(.bottom, 8)
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 20)
    }
}

struct TabBarItem: View {
    let icon: String
    let title: String
    let tab: Tab
    @Binding var selectedTab: Tab
    
    var isSelected: Bool {
        selectedTab == tab
    }
    
    var body: some View {
        Button(action: {
            withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) {
                selectedTab = tab
            }
        }) {
            VStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 20))
                Text(title)
                    .font(.custom("Tajawal-Medium", size: 12))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .background(
                RoundedRectangle(cornerRadius: 14)
                    .fill(isSelected ? AuthColors.primaryPurple.opacity(0.15) : Color.clear)
            )
            .foregroundColor(isSelected ? AuthColors.lilac : Color.white.opacity(0.65))
        }
    }
}

#Preview {
    HomeView()
}

// MARK: - زر الفحص بالنص: بشرة ولا مكونات
struct ScanChooserSheet: View {
    let onSkin: () -> Void
    let onIngredients: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(L("scan_chooser_title"))
                .font(.custom("Tajawal-Bold", size: 20)).foregroundColor(.white)
                .padding(.top, 24)
            option(icon: "face.smiling", title: L("scan_chooser_skin"), sub: L("scan_chooser_skin_sub"), action: onSkin)
            option(icon: "text.viewfinder", title: L("scan_chooser_ingredients"), sub: L("scan_chooser_ingredients_sub"), action: onIngredients)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(AuthColors.background.ignoresSafeArea())
        .autoLayoutDirection()
    }

    private func option(icon: String, title: String, sub: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: icon).font(.system(size: 22)).foregroundColor(AuthColors.lilac)
                    .frame(width: 48, height: 48)
                    .background(AuthColors.primaryPurple.opacity(0.18)).cornerRadius(14)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.custom("Tajawal-Bold", size: 16)).foregroundColor(.white)
                    Text(sub).font(.custom("Tajawal-Regular", size: 13)).foregroundColor(AuthColors.textSecondary)
                        .multilineTextAlignment(.leading)
                }
                Spacer()
                Image(systemName: AppLanguage.isArabic ? "chevron.left" : "chevron.right").foregroundColor(AuthColors.textMuted)
            }
            .padding(14)
            .background(Color.white.opacity(0.05)).cornerRadius(18)
            .overlay(RoundedRectangle(cornerRadius: 18).stroke(Color.white.opacity(0.08), lineWidth: 1))
        }
    }
}

// MARK: - نصيحة اليوم (مكان ماسح المكونات بالرئيسية)
struct TipOfTheDayCard: View {
    private var tip: String {
        let day = Calendar.current.ordinality(of: .day, in: .year, for: Date()) ?? 1
        return L("home_tip_\((day % 6) + 1)")
    }
    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: "lightbulb.fill").font(.system(size: 18)).foregroundColor(AuthColors.warning)
                .frame(width: 40, height: 40).background(AuthColors.warning.opacity(0.12)).clipShape(Circle())
            VStack(alignment: .leading, spacing: 4) {
                Text(L("routine_tip_of_day")).font(.custom("Tajawal-Bold", size: 14)).foregroundColor(.white)
                Text(tip).font(.custom("Tajawal-Regular", size: 13)).foregroundColor(AuthColors.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        .background(Color.white.opacity(0.03)).cornerRadius(18)
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(Color.white.opacity(0.06), lineWidth: 1))
    }
}

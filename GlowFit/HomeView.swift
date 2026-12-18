import SwiftUI
import Combine

struct HomeView: View {
    @State private var selectedTab: Tab
    @State private var showNotifications = false
    @State private var showStore = false
    /// التقارير صارت شاشة كاملة فوق التطبيق مع زر رجوع (مش تبويب)، زي فحص المنتج
    @State private var showReports = false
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

                // بانر إعلاني ثابت فوق شريط التبويبات — موجود بكل شاشات التطبيق الرئيسية
                // وبيختفي تلقائياً لو المستخدمة مشتركة Premium
                PremiumAwareBannerAd(adUnitID: PremiumAwareBannerAd.productionBannerAdUnitID)
                
                // Custom Tab Bar
                CustomTabBar(selectedTab: $selectedTab)
            }
            .ignoresSafeArea(.all, edges: .bottom)
        }
        .navigationBarHidden(true)
        .autoLayoutDirection()
        .sheet(isPresented: $showNotifications) { NotificationsView() }
        .sheet(isPresented: $showStore)         { StoreView() }
        .fullScreenCover(isPresented: $showReports) { ReportsScreen() }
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
            if newTab == .profile {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                    InterstitialAdManager.shared.showIfAppropriate()
                }
            }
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

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 20) {
                // Header
                HomeHeaderView(selectedTab: $selectedTab, showNotifications: $showNotifications)
                
                // Main Score Card
                SkinScoreCard(selectedTab: $selectedTab)
                
                // Quick Actions
                QuickActionsView(selectedTab: $selectedTab, showStore: $showStore)
                
                // Daily Routine
                DailyRoutineView(selectedTab: $selectedTab)
                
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
                cardContainer {
                    Text(L("home_skin_score_title"))
                        .font(.custom("Tajawal-Medium", size: 14))
                        .foregroundColor(Color.white.opacity(0.6))

                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text("\(score)")
                            .font(.system(size: 48, weight: .black))
                            .foregroundStyle(
                                LinearGradient(colors: [AuthColors.primaryPurple, AuthColors.primaryPink],
                                               startPoint: .topLeading, endPoint: .bottomTrailing)
                            )
                        Text("/ 100")
                            .font(.custom("Tajawal-Medium", size: 16))
                            .foregroundColor(Color.white.opacity(0.4))
                    }

                    GeometryReader { geometry in
                        ZStack(alignment: .leading) {
                            RoundedRectangle(cornerRadius: 4).fill(Color.white.opacity(0.08)).frame(height: 4)
                            RoundedRectangle(cornerRadius: 4)
                                .fill(LinearGradient(colors: [AuthColors.primaryPurple, AuthColors.primaryPink], startPoint: .leading, endPoint: .trailing))
                                .frame(width: geometry.size.width * progressWidth, height: 4)
                        }
                    }
                    .frame(height: 4)
                    .padding(.vertical, 4)

                    Text(summary ?? L("home_routine_default_summary"))
                        .font(.custom("Tajawal-Regular", size: 12))
                        .foregroundColor(Color.white.opacity(0.5))
                }
                .onAppear {
                    withAnimation(.easeOut(duration: 1.0).delay(0.2)) {
                        progressWidth = CGFloat(score) / 100
                    }
                }
            } else {
                // ما في فحص لسا — دعوة واضحة لعمل الفحص الأول
                Button(action: {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) {
                        selectedTab = .scan
                    }
                }) {
                    cardContainer {
                        HStack {
                            VStack(alignment: .leading, spacing: 6) {
                                Text(L("home_no_scan_yet"))
                                    .font(.custom("Tajawal-Bold", size: 16))
                                    .foregroundColor(.white)
                                Text(L("home_no_scan_cta"))
                                    .font(.custom("Tajawal-Regular", size: 12))
                                    .foregroundColor(Color.white.opacity(0.6))
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            Spacer()
                            Image(systemName: "arrow.left.circle.fill")
                                .font(.system(size: 26))
                                .foregroundColor(AuthColors.primaryPink)
                        }
                    }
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
    @State private var showIngredientScanner = false
    let columns = [
        GridItem(.flexible(), spacing: 12),
        GridItem(.flexible(), spacing: 12)
    ]
    
    var body: some View {
        LazyVGrid(columns: columns, spacing: 12) {
            // ماسح المكونات — أول بطاقة بالصف
            ActionCardView(icon: "🧴", title: L("ingscan_home_title"), subtitle: L("ingscan_home_subtitle"),
                           badge: L("ingscan_home_new"), action: { showIngredientScanner = true })
            // ⏸️ "استشارة خبير" و"منتجات مقترحة" مخفيين مؤقتاً — رح نفعّلهم بمرحلة ثانية
            // ActionCardView(icon: "👩‍⚕️", title: "استشارة خبير", subtitle: "تحدثي مع أخصائي", action: {})
            ActionCardView(icon: "📊", title: L("home_action_report_title"), subtitle: L("home_action_report_subtitle"), action: { selectedTab = .reports })
            // ActionCardView(icon: "🛍️", title: "منتجات مقترحة", subtitle: "مناسبة لبشرتك", action: { showStore = true })
            ActionCardView(icon: "📅", title: L("home_action_routine_title"), subtitle: L("home_action_routine_subtitle"), action: { selectedTab = .routine })
        }
        .fullScreenCover(isPresented: $showIngredientScanner) { IngredientScannerView() }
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
                Text(icon)
                    .font(.system(size: 28))
                
                VStack(spacing: 4) {
                    Text(title)
                        .font(.custom("Tajawal-Bold", size: 14))
                        .foregroundColor(.white)
                    Text(subtitle)
                        .font(.custom("Tajawal-Regular", size: 11))
                        .foregroundColor(Color.white.opacity(0.3))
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
                        .font(.custom("Tajawal-Bold", size: 10))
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

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text(segmentTitle)
                    .font(.custom("Tajawal-Bold", size: 16))
                    .foregroundColor(.white)
                Spacer()
                Button(L("home_view_all")) {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) { selectedTab = .routine }
                }
                .font(.custom("Tajawal-Medium", size: 13))
                .foregroundColor(AuthColors.primaryPurple)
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
                    .foregroundColor(.white.opacity(0.4))
            } else {
                VStack(spacing: 10) {
                    ForEach(steps) { step in
                        RoutineItemView(
                            icon: step.icon ?? "✨",
                            iconBgColor: AuthColors.primaryPurple.opacity(0.15),
                            title: step.displayTitle ?? L("routine_step_default_name"),
                            time: step.products?.name ?? (step.displayNote ?? ""),
                            isCompleted: completedIds.contains(step.id)
                        )
                        .onTapGesture { toggle(step.id) }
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
                    .foregroundColor(Color.white.opacity(0.3))
            }
            
            Spacer()
            
            // Checkbox
            ZStack {
                Circle()
                    .stroke(isCompleted ? Color.clear : Color.white.opacity(0.15), lineWidth: 2)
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
                        .font(.custom("Tajawal-Medium", size: 10))
                        .foregroundColor(selectedTab == .scan ? AuthColors.primaryPurple : Color.white.opacity(0.3))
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
                    .font(.custom("Tajawal-Medium", size: 10))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .background(
                RoundedRectangle(cornerRadius: 14)
                    .fill(isSelected ? AuthColors.primaryPurple.opacity(0.15) : Color.clear)
            )
            .foregroundColor(isSelected ? AuthColors.primaryPurple : Color.white.opacity(0.3))
        }
    }
}

#Preview {
    HomeView()
}

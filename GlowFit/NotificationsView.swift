import SwiftUI

// MARK: - Read-state tracking (محلي بس، بسيط وكافي)
enum NotificationReadStore {
    private static let key = "gf_read_notification_ids"

    static func isRead(_ id: String) -> Bool {
        readIds().contains(id)
    }
    static func markRead(_ id: String) {
        var ids = readIds()
        ids.insert(id)
        UserDefaults.standard.set(Array(ids), forKey: key)
    }
    static func markAllRead(_ ids: [String]) {
        var current = readIds()
        ids.forEach { current.insert($0) }
        UserDefaults.standard.set(Array(current), forKey: key)
    }
    private static func readIds() -> Set<String> {
        Set(UserDefaults.standard.stringArray(forKey: key) ?? [])
    }
}

// MARK: - Notifications View
struct NotificationsView: View {
    @Environment(\.dismiss) var dismiss
    @State private var notifications: [GlowFitAPI.AppNotification] = []
    @State private var isLoading = true
    @State private var selectedFilter = "all"
    @State private var readTick = 0

    // المتجر مخفي، فانشال فلتره وانضاف المجتمع
    let filters = ["all", "routine", "reports", "community"]

    static func kind(_ n: GlowFitAPI.AppNotification) -> String {
        if n.type == "routine" || n.route == "routine" { return "routine" }
        if n.type == "scan" || n.route == "reports" { return "reports" }
        if n.type == "community" || n.route == "community" || n.route == "support" { return "community" }
        return "general"
    }

    private func typeMatches(_ n: GlowFitAPI.AppNotification, _ filter: String) -> Bool {
        filter == "all" || Self.kind(n) == filter
    }

    /// تقسيم حسب اليوم: اليوم / أمس / قبل هيك
    struct DaySection { let title: String; let items: [GlowFitAPI.AppNotification] }
    private var sections: [DaySection] {
        _ = readTick
        let cal = Calendar.current
        var today: [GlowFitAPI.AppNotification] = [], yesterday: [GlowFitAPI.AppNotification] = [], older: [GlowFitAPI.AppNotification] = []
        for n in filtered {
            let d = GlowFitAPI.parseSupabaseDate(n.created_at) ?? .distantPast
            if cal.isDateInToday(d) { today.append(n) } else if cal.isDateInYesterday(d) { yesterday.append(n) } else { older.append(n) }
        }
        return [DaySection(title: L("notif_section_today"), items: today),
                DaySection(title: L("notif_section_yesterday"), items: yesterday),
                DaySection(title: L("notif_section_earlier"), items: older)]
            .filter { !$0.items.isEmpty }
    }

    var filtered: [GlowFitAPI.AppNotification] {
        selectedFilter == "all" ? notifications : notifications.filter { typeMatches($0, selectedFilter) }
    }
    var unreadCount: Int { _ = readTick; return filtered.filter { !NotificationReadStore.isRead($0.id) }.count }

    var body: some View {
        ZStack {
            AuthColors.background.ignoresSafeArea()
            AuthBackgroundView()

            VStack(spacing: 0) {
                // «قرأت الكل» بكبسة وحدة بدون رسالة تأكيد
                NotifHeaderView(unreadCount: unreadCount, dismiss: dismiss, onClear: {
                    NotificationReadStore.markAllRead(notifications.map { $0.id })
                    withAnimation { readTick += 1 }
                })
                    .padding(.horizontal, 20).padding(.top, 10).padding(.bottom, 16)

                NotifFilterBar(filters: filters, selected: $selectedFilter)
                    .padding(.bottom, 12)

                if isLoading {
                    Spacer(); ProgressView().tint(.white); Spacer()
                } else if filtered.isEmpty {
                    Spacer()
                    VStack(spacing: 14) {
                        Image(systemName: "bell").font(.system(size: 44)).foregroundColor(AuthColors.lilac)
                        Text(L("notif_empty_title")).font(.custom("Tajawal-Bold", size: 18)).foregroundColor(.white)
                        Text(L("notif_empty_sub"))
                            .font(.custom("Tajawal-Regular", size: 14)).foregroundColor(Color.white.opacity(0.6))
                    }
                    Spacer()
                } else {
                    ScrollView(showsIndicators: false) {
                        VStack(spacing: 0) {
                            ForEach(sections, id: \.title) { section in
                                NotifSectionHeader(title: section.title, count: nil)
                                ForEach(section.items) { notif in
                                    Button { handleTap(notif) } label: {
                                        NotifRow(notif: notif, isRead: NotificationReadStore.isRead(notif.id))
                                    }
                                    .buttonStyle(.plain)
                                }
                                .padding(.horizontal, 20)
                            }
                            Color.clear.frame(height: 100)
                        }
                    }
                }
            }
        }
        .navigationBarHidden(true)
        .autoLayoutDirection()
        .onAppear(perform: loadNotifications)
    }

    private func loadNotifications() {
        GlowFitAPI.getNotificationsFeed { fetched in
            notifications = fetched
            isLoading = false
        }
    }

    private func handleTap(_ notif: GlowFitAPI.AppNotification) {
        NotificationReadStore.markRead(notif.id)
        if let route = notif.route {
            let tab: Tab? = {
                switch route {
                case "reports": return .reports
                case "community", "support": return .community
                case "routine": return .routine
                case "store": return .home // المتجر بيتفتح كـ sheet من الرئيسية
                case "home": return .home
                default: return nil
                }
            }()
            if let tab = tab {
                NotificationRouter.shared.pendingTab = tab
                dismiss()
            }
        }
    }
}

// MARK: - Header
struct NotifHeaderView: View {
    let unreadCount: Int
    var dismiss: DismissAction
    let onClear: () -> Void

    var body: some View {
        HStack {
            Button(action: { dismiss() }) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12)
                        .fill(Color.white.opacity(0.04))
                        .frame(width: 40, height: 40)
                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.white.opacity(0.08), lineWidth: 1))
                    Image(systemName: AppLanguage.isArabic ? "chevron.right" : "chevron.left")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(.white)
                }
                .frame(width: 44, height: 44)
            }
            .accessibilityLabel(L("ingscan_back"))
            Spacer()
            VStack(spacing: 2) {
                Text(L("notif_title"))
                    .font(.custom("Tajawal-Bold", size: 20))
                    .foregroundColor(.white)
                if unreadCount > 0 {
                    Text(String(format: L("notif_unread_count"), unreadCount))
                        .font(.custom("Tajawal-Regular", size: 12))
                        .foregroundColor(AuthColors.primaryPink)
                }
            }
            Spacer()
            Button(action: onClear) {
                Text(L("notif_read_all"))
                    .font(.custom("Tajawal-Bold", size: 13))
                    .foregroundColor(unreadCount > 0 ? AuthColors.lilac : AuthColors.textMuted)
                    .frame(minWidth: 44, minHeight: 44)
            }
            .disabled(unreadCount == 0)
        }
    }
}

// MARK: - Filter Bar
struct NotifFilterBar: View {
    let filters: [String]
    @Binding var selected: String

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(filters, id: \.self) { f in
                    Button(action: { withAnimation { selected = f } }) {
                    Text(L("notif_filter_\(f)"))
                            .font(.custom("Tajawal-Bold", size: 13))
                            .foregroundColor(selected == f ? .white : Color.white.opacity(0.7))
                            .padding(.horizontal, 16)
                            .frame(minHeight: 44)
                            .background(
                                (selected == f ? AuthColors.primaryPurple.opacity(0.35) : Color.white.opacity(0.05)).cornerRadius(22)
                            )
                    }
                }
            }
            .padding(.horizontal, 20)
        }
    }
}

// MARK: - Section Header
struct NotifSectionHeader: View {
    let title: String
    let count: Int?
    var body: some View {
        HStack(spacing: 8) {
            Text(title)
                .font(.custom("Tajawal-Bold", size: 14))
                .foregroundColor(Color.white.opacity(0.5))
            if let count = count {
                ZStack {
                    Circle().fill(AuthColors.primaryPink).frame(width: 20, height: 20)
                    Text("\(count)").font(.system(size: 11, weight: .bold)).foregroundColor(.white)
                }
            }
            Spacer()
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
    }
}

// MARK: - Notification Row
struct NotifRow: View {
    let notif: GlowFitAPI.AppNotification
    let isRead: Bool

    private var kind: String { NotificationsView.kind(notif) }
    private var icon: String {
        switch kind {
        case "reports": return "chart.bar.fill"
        case "routine": return "sun.max.fill"
        case "community": return "person.2.fill"
        default: return "bell.fill"
        }
    }
    private var iconColor: Color {
        switch kind {
        case "reports": return AuthColors.lilac
        case "routine": return AuthColors.warning
        case "community": return AuthColors.primaryPink
        default: return AuthColors.lilac
        }
    }
    private var kindLabel: String {
        kind == "general" ? L("notif_kind_general") : L("notif_filter_\(kind)")
    }

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 14).fill(iconColor.opacity(0.15)).frame(width: 48, height: 48)
                Image(systemName: icon).font(.system(size: 19)).foregroundColor(iconColor)
            }
            VStack(alignment: .leading, spacing: 5) {
                HStack(alignment: .top) {
                    Text(notif.title)
                        .font(.custom("Tajawal-Bold", size: 14))
                        .foregroundColor(isRead ? Color.white.opacity(0.6) : .white)
                        .lineLimit(2)
                    Spacer()
                    if !isRead {
                        Circle().fill(AuthColors.primaryPink).frame(width: 8, height: 8).padding(.top, 4)
                    }
                }
                Text(notif.body)
                    .font(.custom("Tajawal-Regular", size: 12))
                    .foregroundColor(Color.white.opacity(isRead ? 0.55 : 0.7))
                    .lineSpacing(3)
                    .lineLimit(3)
                HStack(spacing: 6) {
                    Text(kindLabel).font(.custom("Tajawal-Bold", size: 12)).foregroundColor(iconColor)
                    Text("· " + GlowFitAPI.humanRelativeDate(notif.created_at))
                        .font(.custom("Tajawal-Regular", size: 12))
                        .foregroundColor(AuthColors.textMuted)
                }
                .padding(.top, 2)
            }
        }
        .padding(.vertical, 14)
        .padding(.horizontal, 16)
        .background(isRead ? Color.white.opacity(0.02) : AuthColors.primaryPurple.opacity(0.06))
        .cornerRadius(18)
        .overlay(
            RoundedRectangle(cornerRadius: 18)
                .stroke(isRead ? Color.white.opacity(0.04) : AuthColors.primaryPurple.opacity(0.15), lineWidth: 1)
        )
        .padding(.bottom, 8)
        .contentShape(Rectangle())
    }
}

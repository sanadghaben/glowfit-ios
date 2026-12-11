//
//  ExpertSelfViews.swift
//  GlowFit
//
//  للمختص الموثّق: ملفي المهني (الاسم والشارة مقفولين، والصورة الجديدة بتستنى موافقة الإدارة)
//  ومحادثة مع إدارة GlowFit. وبحسابي: المحفوظات والمحظورين.
//

import SwiftUI
import Combine
import PhotosUI

// MARK: - ملفي المهني

struct EditExpertProfileView: View {
    let openSupport: () -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var profile: CommunityAPI.MyExpertProfile?
    @State private var country = ""
    @State private var years = ""
    @State private var focus = ""
    @State private var bio = ""
    @State private var photoItem: PhotosPickerItem?
    @State private var newPhoto: Data?
    @State private var busy = false
    @State private var saved = false
    @State private var error: String?

    var body: some View {
        ZStack {
            AuthColors.background.ignoresSafeArea()
            VStack(spacing: 0) {
                HStack {
                    Button { dismiss() } label: {
                        Image(systemName: "xmark").font(.system(size: 18, weight: .semibold)).foregroundColor(CommunityColors.text)
                            .frame(width: 44, height: 44)
                    }
                    .accessibilityLabel(L("community_close"))
                    Text(L("community_my_profile")).font(.custom("Tajawal-Bold", size: 17)).foregroundColor(CommunityColors.text)
                    Spacer()
                }
                .padding(.horizontal, 8).padding(.top, 8)

                if let p = profile {
                    ScrollView { form(p).padding(20) }
                    CommunityGradientButton(title: saved ? L("community_saved_ok") : L("community_save_changes"), loading: busy, action: save)
                        .padding(.horizontal, 20).padding(.bottom, 20).padding(.top, 8)
                } else {
                    Spacer(); ProgressView().tint(.white); Spacer()
                }
            }
        }
        .autoLayoutDirection()
        .onAppear {
            CommunityAPI.fetchMyExpertProfile { p in
                profile = p
                if let p { country = p.country; years = p.years.map(String.init) ?? ""; focus = p.focus; bio = p.bio }
            }
        }
    }

    @ViewBuilder private func form(_ p: CommunityAPI.MyExpertProfile) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 14) {
                Group {
                    if let d = newPhoto, let img = UIImage(data: d) {
                        Image(uiImage: img).resizable().scaledToFill()
                    } else {
                        ExpertAvatar(url: p.avatarURL, initial: String(p.name.prefix(1)), type: p.type, size: 72)
                    }
                }
                .frame(width: 72, height: 72).clipShape(Circle())
                VStack(alignment: .leading, spacing: 4) {
                    PhotosPicker(selection: $photoItem, matching: .images) {
                        Text(L("community_change_photo")).font(.custom("Tajawal-Bold", size: 14)).foregroundColor(AuthColors.primaryPink)
                    }
                    Text(newPhoto != nil || p.pendingAvatarURL != nil ? L("community_photo_pending") : L("community_photo_needs_approval"))
                        .font(.custom("Tajawal-Regular", size: 12)).foregroundColor(CommunityColors.muted)
                }
            }
            .onChange(of: photoItem) { item in
                Task { newPhoto = try? await item?.loadTransferable(type: Data.self) }
            }

            locked(L("community_field_name"), p.name, note: L("community_name_locked"))
            Button(L("community_ask_admin_name"), action: openSupport)
                .font(.custom("Tajawal-Bold", size: 13)).foregroundColor(AuthColors.primaryPink)
            locked(L("community_field_badge"), p.type.badge, note: L("community_badge_locked"))

            labeled(L("community_apply_focus")) { TextField("", text: $focus).communityInput() }
            labeled(L("community_apply_years")) { TextField("", text: $years).keyboardType(.numberPad).communityInput() }
            labeled(L("community_apply_country")) {
                Menu {
                    ForEach(ExpertApplyView.countries, id: \.self) { c in
                        Button(L("community_country_\(c)")) { country = L("community_country_\(c)") }
                    }
                } label: {
                    HStack { Text(country).foregroundColor(CommunityColors.text); Spacer(); Image(systemName: "chevron.down").foregroundColor(CommunityColors.muted) }
                        .communityInput()
                }
            }
            labeled(L("community_apply_bio")) {
                TextEditor(text: $bio).scrollContentBackground(.hidden)
                    .font(.custom("Tajawal-Regular", size: 14)).foregroundColor(CommunityColors.text)
                    .frame(minHeight: 110).padding(8)
                    .background(CommunityColors.card).cornerRadius(12)
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(CommunityColors.border, lineWidth: 1))
            }

            Button(action: openSupport) {
                HStack {
                    Image(systemName: "bubble.left.and.bubble.right.fill").foregroundColor(AuthColors.primaryPink)
                    Text(L("community_admin_chat_long")).font(.custom("Tajawal-Bold", size: 14)).foregroundColor(CommunityColors.text)
                    Spacer()
                    Image(systemName: AppLanguage.isArabic ? "chevron.left" : "chevron.right").foregroundColor(CommunityColors.muted)
                }
                .padding(14).background(CommunityColors.card).cornerRadius(14)
            }
            .buttonStyle(.plain)

            if let error { Text(error).font(.custom("Tajawal-Regular", size: 13)).foregroundColor(AuthColors.primaryPink) }
        }
    }

    private func locked(_ label: String, _ value: String, note: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(.custom("Tajawal-Regular", size: 13)).foregroundColor(CommunityColors.body)
            HStack {
                Text(value).foregroundColor(CommunityColors.muted)
                Spacer()
                Image(systemName: "lock.fill").foregroundColor(CommunityColors.muted)
            }
            .font(.custom("Tajawal-Regular", size: 14)).padding(.horizontal, 14).frame(minHeight: 46)
            .background(CommunityColors.card.opacity(0.6)).cornerRadius(12)
            Text(note).font(.custom("Tajawal-Regular", size: 11)).foregroundColor(CommunityColors.muted)
        }
    }

    private func labeled<Content: View>(_ label: String, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(.custom("Tajawal-Regular", size: 13)).foregroundColor(CommunityColors.body)
            content()
        }
    }

    private func save() {
        busy = true; error = nil
        CommunityAPI.updateMyExpertProfile(country: country, years: Int(years), focus: focus, bio: bio, newPhoto: newPhoto) { ok in
            busy = false
            if ok { saved = true } else { error = L("community_action_failed") }
        }
    }
}

// MARK: - محادثة الإدارة

struct ExpertSupportChatView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var thread: String?
    @State private var messages: [SupportMessage] = []
    @State private var text = ""
    @State private var sending = false
    @State private var failed = false
    private let timer = Timer.publish(every: 6, on: .main, in: .common).autoconnect()

    var body: some View {
        ZStack {
            AuthColors.background.ignoresSafeArea()
            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    Button { dismiss() } label: {
                        Image(systemName: "xmark").font(.system(size: 18, weight: .semibold)).foregroundColor(CommunityColors.text)
                            .frame(width: 44, height: 44)
                    }
                    .accessibilityLabel(L("community_close"))
                    ZStack {
                        LinearGradient(colors: [AuthColors.primaryPurple, AuthColors.primaryPink], startPoint: .topLeading, endPoint: .bottomTrailing)
                        Text("G").font(.custom("Tajawal-ExtraBold", size: 16)).foregroundColor(.white)
                    }
                    .frame(width: 38, height: 38).clipShape(Circle())
                    VStack(alignment: .leading, spacing: 0) {
                        Text(L("community_admin_name")).font(.custom("Tajawal-Bold", size: 15)).foregroundColor(CommunityColors.text)
                        Text(L("community_admin_reply_time")).font(.custom("Tajawal-Regular", size: 11)).foregroundColor(CommunityColors.muted)
                    }
                    Spacer()
                }
                .padding(.horizontal, 8).padding(.vertical, 8)
                .background(CommunityColors.sheet)

                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 8) {
                            Text(L("community_admin_private_note"))
                                .font(.custom("Tajawal-Regular", size: 11)).foregroundColor(CommunityColors.muted)
                                .multilineTextAlignment(.center).padding(.vertical, 10)
                            ForEach(messages) { m in bubble(m).id(m.id) }
                        }
                        .padding(.horizontal, 14).padding(.bottom, 10)
                    }
                    .onChange(of: messages.count) { _ in
                        if let last = messages.last { withAnimation { proxy.scrollTo(last.id, anchor: .bottom) } }
                    }
                }

                if failed {
                    Text(L("community_action_failed")).font(.custom("Tajawal-Regular", size: 12)).foregroundColor(AuthColors.primaryPink)
                }
                HStack(spacing: 8) {
                    TextField(L("community_message_ph"), text: $text, axis: .vertical)
                        .lineLimit(1...4)
                        .font(.custom("Tajawal-Regular", size: 14)).foregroundColor(CommunityColors.text)
                        .padding(.horizontal, 14).padding(.vertical, 11)
                        .background(CommunityColors.card).cornerRadius(22)
                        .accessibilityLabel(L("community_message_label"))
                    Button(action: send) {
                        Image(systemName: "paperplane.fill").foregroundColor(.white)
                            .frame(width: 44, height: 44)
                            .background(LinearGradient(colors: [AuthColors.primaryPurple, AuthColors.primaryPink], startPoint: .topLeading, endPoint: .bottomTrailing))
                            .clipShape(Circle())
                    }
                    .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || sending || thread == nil)
                    .accessibilityLabel(L("community_send"))
                }
                .padding(.horizontal, 12).padding(.vertical, 10)
                .background(CommunityColors.sheet)
            }
        }
        .autoLayoutDirection()
        .onAppear {
            CommunityAPI.supportThread { id, _ in
                thread = id
                refresh()
            }
        }
        .onReceive(timer) { _ in refresh() }
    }

    private func bubble(_ m: SupportMessage) -> some View {
        HStack {
            if !m.fromAdmin { Spacer(minLength: 50) }
            VStack(alignment: .leading, spacing: 4) {
                Text(m.body).font(.custom("Tajawal-Regular", size: 14)).foregroundColor(.white)
                Text(GlowFitAPI.humanRelativeDate(m.createdAt)).font(.custom("Tajawal-Regular", size: 10)).foregroundColor(.white.opacity(0.6))
            }
            .padding(.horizontal, 12).padding(.vertical, 9)
            .background(m.fromAdmin ? AnyShapeStyle(CommunityColors.card)
                        : AnyShapeStyle(LinearGradient(colors: [AuthColors.primaryPurple, AuthColors.primaryPink], startPoint: .topLeading, endPoint: .bottomTrailing)))
            .cornerRadius(16)
            if m.fromAdmin { Spacer(minLength: 50) }
        }
    }

    private func refresh() {
        guard let thread else { return }
        CommunityAPI.supportMessages(thread: thread) { list in
            if list != messages { messages = list }
            CommunityAPI.markSupportRead(thread: thread)
        }
    }

    private func send() {
        guard let thread else { return }
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        sending = true; failed = false
        CommunityAPI.sendSupport(thread: thread, text: t) { ok in
            sending = false
            if ok { text = ""; refresh() } else { failed = true }
        }
    }
}

// MARK: - المحفوظات (حسابي ← المحفوظات)

struct SavedPostsView: View {
    @StateObject private var store = CommunityStore()
    @State private var posts: [CommunityPost] = []
    @State private var loading = true
    @State private var open: CommunityPost?

    var body: some View {
        ZStack {
            AuthColors.background.ignoresSafeArea()
            ScrollView {
                LazyVStack(spacing: 12) {
                    if loading { ProgressView().tint(.white).padding(.top, 40) }
                    else if posts.isEmpty { CommunityEmptyText(text: L("community_saved_empty")) }
                    ForEach(posts) { p in
                        CommunityPostCard(post: p, openPost: { open = p }, openAuthor: { open = p })
                    }
                }
                .padding(16)
            }
        }
        .navigationTitle(L("community_saved_title"))
        .navigationBarTitleDisplayMode(.inline)
        .autoLayoutDirection()
        .onAppear(perform: load)
        .fullScreenCover(item: $open, onDismiss: load) { p in
            CommunityNavStack(store: store) { CommunityPostView(post: p, store: store) }
        }
    }

    private func load() {
        CommunityAPI.fetchSaved { posts = $0; loading = false }
    }
}

// MARK: - المحظورين (حسابي ← المحظورين)

struct BlockedExpertsView: View {
    @State private var list: [BlockedExpert] = []
    @State private var loading = true

    var body: some View {
        ZStack {
            AuthColors.background.ignoresSafeArea()
            ScrollView {
                VStack(spacing: 10) {
                    if loading { ProgressView().tint(.white).padding(.top, 40) }
                    else if list.isEmpty { CommunityEmptyText(text: L("community_blocked_empty")) }
                    ForEach(list) { item in
                        HStack {
                            Text(item.name).font(.custom("Tajawal-Bold", size: 15)).foregroundColor(CommunityColors.text)
                            Spacer()
                            Button(L("community_unblock")) {
                                CommunityAPI.block(expertId: item.id, on: false) { ok in
                                    if ok { list.removeAll { $0.id == item.id } }
                                }
                            }
                            .font(.custom("Tajawal-Bold", size: 13)).foregroundColor(AuthColors.primaryPink).frame(minHeight: 44)
                        }
                        .padding(.horizontal, 14).background(CommunityColors.card).cornerRadius(14)
                    }
                }
                .padding(16)
            }
        }
        .navigationTitle(L("community_blocked_title"))
        .navigationBarTitleDisplayMode(.inline)
        .autoLayoutDirection()
        .onAppear {
            CommunityAPI.fetchBlocked { list = $0; loading = false }
        }
    }
}

// MARK: - صفوف المجتمع بإعدادات حسابي

struct CommunityAccountRows: View {
    @AppStorage("gf_hide_expert_card") private var hideExpertCard = false
    @State private var showSaved = false
    @State private var showBlocked = false

    var body: some View {
        VStack(spacing: 0) {
            SettingsRow(icon: "bookmark.fill", iconBg: AuthColors.primaryPink.opacity(0.15), iconColor: AuthColors.primaryPink,
                        title: L("community_saved_title"), subtitle: L("community_saved_subtitle")) {
                Image(systemName: AppLanguage.forwardChevron).font(.system(size: 14)).foregroundColor(Color.white.opacity(0.3))
            }
            .onTapGesture { showSaved = true }

            Divider().background(Color.white.opacity(0.04))

            SettingsRow(icon: "hand.raised.fill", iconBg: Color.red.opacity(0.12), iconColor: .red,
                        title: L("community_blocked_title"), subtitle: L("community_blocked_subtitle")) {
                Image(systemName: AppLanguage.forwardChevron).font(.system(size: 14)).foregroundColor(Color.white.opacity(0.3))
            }
            .onTapGesture { showBlocked = true }

            Divider().background(Color.white.opacity(0.04))

            SettingsRow(icon: "checkmark.seal.fill", iconBg: AuthColors.primaryPurple.opacity(0.15), iconColor: AuthColors.primaryPurple,
                        title: L("community_show_expert_card"), subtitle: L("community_show_expert_card_sub")) {
                Toggle("", isOn: Binding(get: { !hideExpertCard }, set: { show in
                    hideExpertCard = !show
                    CommunityAPI.setHideExpertCard(!show)
                }))
                .tint(AuthColors.primaryPurple).labelsHidden()
            }
        }
        .sheet(isPresented: $showSaved) { NavigationStack { SavedPostsView() }.autoLayoutDirection() }
        .sheet(isPresented: $showBlocked) { NavigationStack { BlockedExpertsView() }.autoLayoutDirection() }
    }
}

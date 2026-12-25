//
//  CommunityView.swift
//  GlowFit
//
//  تبويب "المجتمع": منشورات المختصين الموثّقين، مع الفلاتر، وكرت "هل أنت مختص؟"،
//  وكرت "طلبك قيد المراجعة"، وصندوق "منشور جديد" للمختص، ونافذة شروط المجتمع أول مرة.
//

import SwiftUI
import Combine

@MainActor
final class CommunityStore: ObservableObject {
    @Published var posts: [CommunityPost] = []
    @Published var me: CommunityMe?
    @Published var filter: CommunityFilter = .all
    @Published var loading = false
    @Published var error: String?
    /// للمختص: كم منشور انقبل من أول 3 (بتحدد إذا المنشور الجديد بيروح للمراجعة)
    @Published var approvedCount = communityReviewQuota
    @Published var loadingMore = false
    private(set) var hasMore = true
    /// رقم آخر طلب، عشان رد قديم (فلتر سابق) ما يخرب الصفحة الحالية
    private var feedRequest = 0

    func load() {
        loading = true
        error = nil
        CommunityAPI.fetchMe { [weak self] me in
            self?.me = me
            if me?.isExpert == true {
                CommunityAPI.fetchMyPosts { _, count in self?.approvedCount = count }
            }
        }
        feedRequest += 1
        let req = feedRequest
        loadingMore = false
        CommunityAPI.fetchFeed(filter: filter) { [weak self] result in
            guard let self, req == self.feedRequest else { return }
            self.loading = false
            switch result {
            case .success(let p):
                self.posts = p
                self.hasMore = p.count == CommunityAPI.feedPageSize
            case .failure(let e): self.error = e
            }
        }
    }

    /// الصفحة الجاية: بتنادى لما المستخدم يوصل قريب (3 منشورات) من آخر الفيد
    func loadMoreIfNeeded(current post: CommunityPost) {
        guard hasMore, !loading, !loadingMore, let last = posts.last,
              let i = posts.firstIndex(where: { $0.id == post.id }), i >= posts.count - 3 else { return }
        loadingMore = true
        let req = feedRequest
        CommunityAPI.fetchFeed(filter: filter, after: last) { [weak self] result in
            guard let self, req == self.feedRequest else { return }
            self.loadingMore = false
            guard case .success(let page) = result else { return }
            let seen = Set(self.posts.map(\.id))
            self.posts += page.filter { !seen.contains($0.id) }
            self.hasMore = page.count == CommunityAPI.feedPageSize
        }
    }

    func setFilter(_ f: CommunityFilter) {
        guard f != filter else { return }
        filter = f
        posts = []
        load()
    }

    /// تحديث منشور واحد بعد إعجاب أو حفظ (من أي شاشة)
    func replace(_ post: CommunityPost) {
        if let i = posts.firstIndex(where: { $0.id == post.id }) { posts[i] = post }
    }

    func remove(postId: String) { posts.removeAll { $0.id == postId } }
    func removeAuthor(_ authorId: String) { posts.removeAll { $0.authorId == authorId } }
}

struct CommunityView: View {
    /// التبويبات كلها بتنبني من أول ما يفتح التطبيق، فما منحمّل ولا منعرض الشروط إلا لما يكون تبويب المجتمع ظاهر
    var isActive: Bool = true
    @StateObject private var store = CommunityStore()
    @AppStorage("gf_hide_expert_card") private var hideExpertCardLocal = false
    @State private var showApply = false
    @State private var showStatus = false
    @State private var composeKind: PostKind?
    @State private var showSupport = false
    @State private var myPosts: MyPostsRoute?
    @State private var showEditProfile = false
    @State private var openPost: CommunityPost?
    @State private var openExpert: ExpertRef?
    @State private var justHidCard = false
    @State private var showCongrats = true

    private var showTerms: Bool {
        guard isActive, let me = store.me else { return false }
        return !me.termsAccepted
    }

    var body: some View {
        Group {
            ZStack {
                AuthColors.background.ignoresSafeArea()
                VStack(alignment: .leading, spacing: 0) {
                    header
                    filters
                    ScrollView {
                        LazyVStack(spacing: 12) {
                            topCard
                            if store.loading && store.posts.isEmpty {
                                ProgressView().tint(.white).padding(.top, 40)
                            } else if let e = store.error, store.posts.isEmpty {
                                CommunityEmptyText(text: e)
                            } else if store.posts.isEmpty {
                                CommunityEmptyText(text: store.filter == .following
                                                   ? L("community_empty_following")
                                                   : L("community_empty_feed"))
                            }
                            ForEach(store.posts) { post in
                                CommunityPostCard(post: post,
                                                  openPost: { openPost = post },
                                                  openAuthor: { openExpert = ExpertRef(id: post.authorId) })
                                    .onAppear { store.loadMoreIfNeeded(current: post) }
                            }
                            if store.loadingMore {
                                ProgressView().tint(CommunityColors.pinkText).padding(.vertical, 12)
                            }
                            Color.clear.frame(height: 110)
                        }
                        .padding(.horizontal, 16)
                    }
                    .refreshable { store.load() }
                }
            }
        }
        .fullScreenCover(item: $openPost) { post in
            CommunityNavStack(store: store) { CommunityPostView(post: post, store: store) }
        }
        .fullScreenCover(item: $openExpert) { ref in
            CommunityNavStack(store: store) { ExpertProfileView(expertId: ref.id, store: store) }
        }
        .autoLayoutDirection()
        .onAppear { if isActive && store.posts.isEmpty { store.load() } }
        .onChange(of: isActive) { active in if active && store.posts.isEmpty && !store.loading { store.load() } }
        .sheet(isPresented: Binding(get: { showTerms }, set: { _ in })) {
            CommunityTermsSheet { CommunityAPI.acceptTerms { _ in store.load() }
                store.me?.termsAccepted = true }
                .interactiveDismissDisabled()
                .presentationDetents([.medium, .large])
        }
        .fullScreenCover(isPresented: $showApply, onDismiss: { store.load() }) { ExpertApplyView() }
        .sheet(isPresented: $showStatus) { ExpertStatusView(me: store.me, reapply: { showStatus = false; after { showApply = true } }) }
        .fullScreenCover(item: $composeKind, onDismiss: { store.load() }) { kind in
            ComposePostView(kind: kind, inReview: store.approvedCount < communityReviewQuota,
                            onSent: { toReview in if toReview { after { myPosts = MyPostsRoute(toast: true) } } })
        }
        .fullScreenCover(item: $myPosts, onDismiss: { store.load() }) { route in MyPostsView(showSentToast: route.toast) }
        .sheet(isPresented: $showSupport) { ExpertSupportChatView() }
        .sheet(isPresented: $showEditProfile) { EditExpertProfileView(openSupport: { showEditProfile = false; after { showSupport = true } }) }
    }

    /// نفتح شاشة بعد ما تتسكّر اللي قبلها
    private func after(_ f: @escaping () -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: f)
    }

    // MARK: - الأجزاء

    private var header: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(L("community_title"))
                .font(.custom("Tajawal-ExtraBold", size: 26))
                .foregroundColor(CommunityColors.text)
            Text(L("community_subtitle"))
                .font(.custom("Tajawal-Regular", size: 13))
                .foregroundColor(CommunityColors.muted)
        }
        .padding(.horizontal, 20).padding(.top, 20).padding(.bottom, 12)
    }

    private var filterOptions: [CommunityFilter] {
        store.me?.isExpert == true ? [.all, .tip, .article, .video] : CommunityFilter.allCases
    }

    private var filters: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(filterOptions) { f in
                    let on = store.filter == f
                    Button { store.setFilter(f) } label: {
                        Text(f.label)
                            .font(.custom("Tajawal-Bold", size: 13))
                            .foregroundColor(on ? .white : CommunityColors.body)
                            .padding(.horizontal, 16).frame(minHeight: 44)
                            .background(on ? AuthColors.primaryPurple.opacity(0.35) : CommunityColors.card)
                            .clipShape(Capsule())
                            .overlay(Capsule().stroke(on ? AuthColors.primaryPurple.opacity(0.7) : CommunityColors.border, lineWidth: 1))
                    }
                }
            }
            .padding(.horizontal, 20)
        }
        .padding(.bottom, 12)
    }

    /// الكرت اللي بأول الصفحة حسب حالة المستخدمة
    @ViewBuilder private var topCard: some View {
        if let me = store.me {
            if me.isExpert {
                if showCongrats, let type = me.application?.type, !UserDefaults.standard.bool(forKey: "gf_expert_congrats_seen") {
                    CongratsBanner(type: type) {
                        showCongrats = false
                        UserDefaults.standard.set(true, forKey: "gf_expert_congrats_seen")
                    }
                }
                ExpertComposerBox(compose: { composeKind = $0 },
                                  openSupport: { showSupport = true },
                                  openMyPosts: { myPosts = MyPostsRoute(toast: false) },
                                  openProfile: { showEditProfile = true })
            } else if me.isPending {
                PendingApplicationCard(submittedAt: me.application?.submittedAt) { showStatus = true }
            } else if me.application?.status == .rejected {
                RejectedApplicationCard { showStatus = true }
            } else if me.application?.status == .suspended {
                CommunityInfoNote(text: L("community_suspended_note"))
            } else if !(me.hideExpertCard || hideExpertCardLocal) {
                JoinAsExpertCard(apply: { showApply = true }) {
                    hideExpertCardLocal = true
                    justHidCard = true
                    CommunityAPI.setHideExpertCard(true)
                }
            } else if justHidCard {
                CommunityInfoNote(text: L("community_card_hidden_note"))
            }
        }
    }
}

/// ستاك تنقّل للمنشور وملف المختص (منشور ← ملف المختص ← منشور تاني...)
struct CommunityNavStack<Content: View>: View {
    @ObservedObject var store: CommunityStore
    @ViewBuilder let content: () -> Content
    var body: some View {
        NavigationStack {
            content()
                .navigationDestination(for: CommunityPost.self) { CommunityPostView(post: $0, store: store) }
                .navigationDestination(for: ExpertRef.self) { ExpertProfileView(expertId: $0.id, store: store) }
        }
        .autoLayoutDirection()
    }
}

/// فتح "منشوراتي" (مع أو بدون رسالة "انبعت للمراجعة")
struct MyPostsRoute: Identifiable { let id = UUID(); let toast: Bool }

/// مرجع لمختص عشان نفتح ملفه
struct ExpertRef: Identifiable, Hashable { let id: String }

// MARK: - كرت المنشور

struct CommunityPostCard: View {
    let post: CommunityPost
    let openPost: () -> Void
    let openAuthor: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button(action: openAuthor) {
                HStack(spacing: 10) {
                    ExpertAvatar(url: post.authorAvatar, initial: post.authorInitial, type: post.authorType, size: 40)
                    VStack(alignment: .leading, spacing: 1) {
                        HStack(spacing: 4) {
                            Text(post.authorName).font(.custom("Tajawal-Bold", size: 14)).foregroundColor(CommunityColors.text)
                            VerifiedMark()
                        }
                        Text(post.authorType.badge).font(.custom("Tajawal-Regular", size: 12)).foregroundColor(post.authorType.color)
                    }
                    Spacer()
                    Text(post.kind.label)
                        .font(.custom("Tajawal-Medium", size: 12)).foregroundColor(CommunityColors.muted)
                        .padding(.horizontal, 10).padding(.vertical, 3)
                        .background(CommunityColors.chip).clipShape(Capsule())
                }
            }
            .buttonStyle(.plain)

            Button(action: openPost) {
                VStack(alignment: .leading, spacing: 6) {
                    if post.kind == .video {
                        VideoPlaceholder(url: post.videoURL)
                    } else if let img = post.imageURL, let url = URL(string: img) {
                        AsyncImage(url: url) { $0.resizable().scaledToFill() } placeholder: { CommunityColors.chip }
                            .frame(height: 160).frame(maxWidth: .infinity).clipped().cornerRadius(12)
                    }
                    Text(post.title).font(.custom("Tajawal-Bold", size: 16)).foregroundColor(CommunityColors.text)
                        .multilineTextAlignment(.leading)
                    Text(post.body).font(.custom("Tajawal-Regular", size: 15)).foregroundColor(CommunityColors.text.opacity(0.92))
                        .lineSpacing(5).lineLimit(3).multilineTextAlignment(.leading)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.plain)

            Divider().background(CommunityColors.border)
            HStack(spacing: 16) {
                Label("\(post.likes)", systemImage: post.liked ? "heart.fill" : "heart")
                Label(String(format: L("community_saves_format"), post.saves), systemImage: post.saved ? "bookmark.fill" : "bookmark")
                Spacer()
                Text(post.timeAgo)
            }
            .font(.custom("Tajawal-Regular", size: 12))
            .foregroundColor(CommunityColors.muted)
        }
        .padding(14)
        .background(CommunityColors.card)
        .cornerRadius(18)
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(CommunityColors.border, lineWidth: 1))
    }
}

// MARK: - عناصر صغيرة مشتركة

struct ExpertAvatar: View {
    let url: String?
    let initial: String
    let type: ExpertType
    var size: CGFloat = 40

    var body: some View {
        Group {
            if let url, let u = URL(string: url) {
                AsyncImage(url: u) { $0.resizable().scaledToFill() } placeholder: { fallback }
            } else { fallback }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
    }

    private var fallback: some View {
        ZStack {
            type.color
            Text(initial).font(.custom("Tajawal-Bold", size: size * 0.38)).foregroundColor(CommunityColors.card)
        }
    }
}

struct VerifiedMark: View {
    var body: some View {
        Image(systemName: "checkmark.seal.fill")
            .font(.system(size: 13))
            .foregroundColor(AuthColors.primaryPink)
            .accessibilityLabel(L("community_verified"))
    }
}

struct VideoPlaceholder: View {
    let url: String?
    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: "play.circle.fill").font(.system(size: 40)).foregroundColor(AuthColors.primaryPink)
            Text(VideoPlaceholder.source(url)).font(.custom("Tajawal-Regular", size: 12)).foregroundColor(CommunityColors.muted)
        }
        .frame(maxWidth: .infinity).frame(height: 150)
        .background(CommunityColors.chip).cornerRadius(12)
    }

    static func source(_ url: String?) -> String {
        (url ?? "").lowercased().contains("tiktok") ? L("community_video_tiktok") : L("community_video_youtube")
    }
}

struct CommunityEmptyText: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.custom("Tajawal-Regular", size: 14)).foregroundColor(CommunityColors.muted)
            .multilineTextAlignment(.center).lineSpacing(6)
            .padding(.vertical, 36).padding(.horizontal, 20)
            .frame(maxWidth: .infinity)
    }
}

struct CommunityInfoNote: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.custom("Tajawal-Regular", size: 12)).foregroundColor(CommunityColors.muted)
            .padding(.horizontal, 12).padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(CommunityColors.card).cornerRadius(12)
    }
}

struct CommunityGradientButton: View {
    let title: String
    var loading = false
    var disabled = false
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            ZStack {
                if loading { ProgressView().tint(.white) }
                else { Text(title).font(.custom("Tajawal-ExtraBold", size: 16)).foregroundColor(.white) }
            }
            .frame(maxWidth: .infinity).frame(minHeight: 50)
            .background(LinearGradient(colors: [AuthColors.primaryPurple, AuthColors.primaryPink], startPoint: .topLeading, endPoint: .bottomTrailing))
            .cornerRadius(14)
            .opacity(disabled ? 0.5 : 1)
        }
        .disabled(disabled || loading)
    }
}

// MARK: - الكروت بأول الصفحة

struct JoinAsExpertCard: View {
    let apply: () -> Void
    let hide: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(L("community_join_title")).font(.custom("Tajawal-Bold", size: 15)).foregroundColor(CommunityColors.text)
                .padding(.trailing, 36)
            Text(L("community_join_body")).font(.custom("Tajawal-Regular", size: 13)).foregroundColor(CommunityColors.body)
                .lineSpacing(4).padding(.trailing, 36)
            Button(action: apply) {
                HStack(spacing: 4) {
                    Text(L("community_join_cta")).font(.custom("Tajawal-Bold", size: 14))
                    Image(systemName: AppLanguage.isArabic ? "chevron.left" : "chevron.right").font(.system(size: 13, weight: .bold))
                }
                .foregroundColor(CommunityColors.pinkText).frame(minHeight: 44)
            }
        }
        .padding(.horizontal, 16).padding(.top, 16).padding(.bottom, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(LinearGradient(colors: [AuthColors.primaryPurple.opacity(0.22), AuthColors.primaryPink.opacity(0.16)], startPoint: .topLeading, endPoint: .bottomTrailing))
        .cornerRadius(18)
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(AuthColors.primaryPurple.opacity(0.3), lineWidth: 1))
        .overlay(alignment: .topTrailing) {
            Button(action: hide) {
                Image(systemName: "xmark").font(.system(size: 15, weight: .bold)).foregroundColor(.white.opacity(0.6))
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel(L("community_join_hide"))
        }
    }
}

struct PendingApplicationCard: View {
    let submittedAt: String?
    let details: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "hourglass").foregroundColor(Color(red: 251/255, green: 191/255, blue: 36/255))
                Text(L("community_pending_title")).font(.custom("Tajawal-Bold", size: 15)).foregroundColor(CommunityColors.text)
            }
            Text(L("community_pending_body")).font(.custom("Tajawal-Regular", size: 13)).foregroundColor(CommunityColors.body).lineSpacing(4)
            ApplicationSteps(step: 1)
            Button(action: details) {
                Text(L("community_pending_details")).font(.custom("Tajawal-Bold", size: 14)).foregroundColor(CommunityColors.pinkText)
                    .frame(minHeight: 40)
            }
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading)
        .background(CommunityColors.card).cornerRadius(18)
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(Color(red: 251/255, green: 191/255, blue: 36/255).opacity(0.35), lineWidth: 1))
    }
}

struct RejectedApplicationCard: View {
    let details: () -> Void
    var body: some View {
        Button(action: details) {
            HStack {
                Text(L("community_rejected_card")).font(.custom("Tajawal-Bold", size: 14)).foregroundColor(CommunityColors.text)
                Spacer()
                Image(systemName: AppLanguage.isArabic ? "chevron.left" : "chevron.right").foregroundColor(CommunityColors.muted)
            }
            .padding(16).background(CommunityColors.card).cornerRadius(18)
            .overlay(RoundedRectangle(cornerRadius: 18).stroke(CommunityColors.border, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }
}

/// خطوات الطلب: انبعت ← مراجعة الوثائق ← القرار
struct ApplicationSteps: View {
    let step: Int   // 0 انبعت، 1 مراجعة، 2 قرار
    var body: some View {
        HStack(spacing: 6) {
            ForEach(0..<3) { i in
                VStack(spacing: 4) {
                    Capsule().fill(i <= step ? AnyShapeStyle(LinearGradient(colors: [AuthColors.primaryPurple, AuthColors.primaryPink], startPoint: .leading, endPoint: .trailing)) : AnyShapeStyle(Color.white.opacity(0.1)))
                        .frame(height: 4)
                    Text(L("community_step_\(i)")).font(.custom("Tajawal-Regular", size: 12))
                        .foregroundColor(i <= step ? CommunityColors.text : CommunityColors.muted)
                }
            }
        }
    }
}

struct CongratsBanner: View {
    let type: ExpertType
    let close: () -> Void
    var body: some View {
        Text(String(format: L("community_congrats_banner"), type.badge))
            .font(.custom("Tajawal-Regular", size: 13)).foregroundColor(Color(red: 187/255, green: 247/255, blue: 208/255))
            .lineSpacing(4)
            .padding(.vertical, 10).padding(.leading, 12).padding(.trailing, 44)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(CommunityColors.success.opacity(0.1)).cornerRadius(14)
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(CommunityColors.success.opacity(0.35), lineWidth: 1))
            .overlay(alignment: .topTrailing) {
                Button(action: close) {
                    Image(systemName: "xmark").font(.system(size: 13, weight: .bold))
                        .foregroundColor(Color(red: 187/255, green: 247/255, blue: 208/255)).frame(width: 40, height: 40)
                }
                .accessibilityLabel(L("community_close"))
            }
    }
}

/// صندوق "منشور جديد" للمختص الموثّق
struct ExpertComposerBox: View {
    let compose: (PostKind) -> Void
    let openSupport: () -> Void
    let openMyPosts: () -> Void
    let openProfile: () -> Void

    var body: some View {
        VStack(spacing: 10) {
            VStack(spacing: 10) {
                Button { compose(.tip) } label: {
                    Text(L("community_compose_prompt"))
                        .font(.custom("Tajawal-Regular", size: 13)).foregroundColor(CommunityColors.muted)
                        .padding(.horizontal, 14).frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .background(Color.white.opacity(0.05)).clipShape(Capsule())
                        .overlay(Capsule().stroke(Color.white.opacity(0.08), lineWidth: 1))
                }
                HStack(spacing: 8) {
                    ForEach(PostKind.allCases) { k in
                        Button { compose(k) } label: {
                            HStack(spacing: 6) {
                                Image(systemName: k.icon).font(.system(size: 14, weight: .semibold))
                                Text(k.label).font(.custom("Tajawal-Bold", size: 13))
                            }
                            .foregroundColor(k.tint).frame(maxWidth: .infinity, minHeight: 40)
                            .background(Color.white.opacity(0.04)).cornerRadius(12)
                        }
                    }
                }
            }
            .padding(12).background(CommunityColors.card).cornerRadius(18)
            .overlay(RoundedRectangle(cornerRadius: 18).stroke(AuthColors.primaryPurple.opacity(0.35), lineWidth: 1))

            HStack {
                Button(action: openMyPosts) {
                    Label(L("community_my_posts"), systemImage: "list.bullet.rectangle")
                        .font(.custom("Tajawal-Bold", size: 12)).foregroundColor(AuthColors.primaryPink).frame(minHeight: 36)
                }
                Spacer()
                Button(action: openSupport) {
                    Label(L("community_admin_chat"), systemImage: "bubble.left.and.bubble.right")
                        .font(.custom("Tajawal-Bold", size: 12)).foregroundColor(AuthColors.primaryPink).frame(minHeight: 36)
                }
                Button(action: openProfile) {
                    Text(L("community_my_profile")).font(.custom("Tajawal-Bold", size: 12))
                        .foregroundColor(AuthColors.primaryPink).frame(minHeight: 36)
                }
                .padding(.leading, 12)
            }
        }
    }
}

// MARK: - نافذة شروط المجتمع (أول مرة، طلب Apple للمحتوى اللي بيكتبه المستخدمين)

struct CommunityTermsSheet: View {
    let accept: () -> Void
    @State private var agreed = true
    @State private var showTerms = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                ZStack {
                    LinearGradient(colors: [AuthColors.primaryPurple, AuthColors.primaryPink], startPoint: .topLeading, endPoint: .bottomTrailing)
                    Image(systemName: "person.2.fill").font(.system(size: 22)).foregroundColor(.white)
                }
                .frame(width: 52, height: 52).cornerRadius(16)
                Text(L("community_terms_title")).font(.custom("Tajawal-ExtraBold", size: 20)).foregroundColor(CommunityColors.text)
                Text(L("community_terms_intro")).font(.custom("Tajawal-Regular", size: 14)).foregroundColor(CommunityColors.body)
                ForEach(1...3, id: \.self) { i in
                    HStack(alignment: .top, spacing: 8) {
                        Text("•").foregroundColor(AuthColors.primaryPink)
                        Text(L("community_terms_rule\(i)")).font(.custom("Tajawal-Regular", size: 13)).foregroundColor(CommunityColors.text).lineSpacing(4)
                    }
                }
                Button { agreed.toggle() } label: {
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: agreed ? "checkmark.square.fill" : "square")
                            .font(.system(size: 20)).foregroundColor(AuthColors.primaryPink)
                        Text(L("community_terms_agree")).font(.custom("Tajawal-Regular", size: 13)).foregroundColor(CommunityColors.body)
                            .multilineTextAlignment(.leading)
                    }
                }
                .buttonStyle(.plain)
                Button(L("community_terms_read")) { showTerms = true }
                    .font(.custom("Tajawal-Bold", size: 13)).foregroundColor(AuthColors.primaryPink)
                CommunityGradientButton(title: L("community_terms_accept"), disabled: !agreed, action: accept)
            }
            .padding(20)
        }
        .background(CommunityColors.sheet.ignoresSafeArea())
        .autoLayoutDirection()
        .sheet(isPresented: $showTerms) { CommunityRulesView() }
    }
}

/// نص شروط المجتمع الكامل
struct CommunityRulesView: View {
    var body: some View {
        ScrollView {
            Text(L("community_rules_full"))
                .font(.custom("Tajawal-Regular", size: 14)).foregroundColor(CommunityColors.text)
                .lineSpacing(6).padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(CommunityColors.sheet.ignoresSafeArea())
        .autoLayoutDirection()
    }
}


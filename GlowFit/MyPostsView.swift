//
//  MyPostsView.swift
//  GlowFit
//
//  منشوراتي (للمختص): حالة كل منشور (منشور / قيد المراجعة / مرفوض مع ملاحظة الإدارة)،
//  وشريط "فترة المراجعة": أول 3 منشورات بتشوفها الإدارة قبل ما تنزل. المرفوض ما بينحسب.
//

import SwiftUI

struct MyPostsView: View {
    /// رسالة "انبعت منشورك للمراجعة" لما نيجي من شاشة النشر
    var showSentToast = false
    @Environment(\.dismiss) private var dismiss

    @State private var posts: [MyPost] = []
    @State private var approved = 0
    @State private var loading = true
    @State private var toast = false
    @State private var composeKind: PostKind?
    @State private var resending: MyPost?

    private var inReview: Bool { approved < communityReviewQuota }

    var body: some View {
        ZStack {
            AuthColors.background.ignoresSafeArea()
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    Button { dismiss() } label: {
                        Image(systemName: AppLanguage.isArabic ? "chevron.right" : "chevron.left")
                            .font(.system(size: 18, weight: .semibold)).foregroundColor(CommunityColors.text)
                            .frame(width: 44, height: 44)
                    }
                    .accessibilityLabel(L("community_back"))
                    Text(L("community_my_posts")).font(.custom("Tajawal-Bold", size: 17)).foregroundColor(CommunityColors.text)
                    Spacer()
                    Button { composeKind = .tip } label: {
                        Image(systemName: "plus").font(.system(size: 18, weight: .bold)).foregroundColor(.white)
                            .frame(width: 44, height: 44)
                            .background(LinearGradient(colors: [AuthColors.primaryPurple, AuthColors.primaryPink], startPoint: .topLeading, endPoint: .bottomTrailing))
                            .clipShape(Circle())
                    }
                    .accessibilityLabel(L("community_new_post"))
                }
                .padding(.horizontal, 12).padding(.top, 10).padding(.bottom, 6)

                ScrollView {
                    VStack(spacing: 12) {
                        if toast {
                            Text(L("community_sent_toast"))
                                .font(.custom("Tajawal-Regular", size: 13)).foregroundColor(Color(red: 187/255, green: 247/255, blue: 208/255))
                                .padding(.horizontal, 12).padding(.vertical, 10)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(CommunityColors.success.opacity(0.1)).cornerRadius(14)
                                .overlay(RoundedRectangle(cornerRadius: 14).stroke(CommunityColors.success.opacity(0.35), lineWidth: 1))
                        }
                        if inReview && !loading { reviewProgress }
                        if loading {
                            ProgressView().tint(.white).padding(.top, 30)
                        } else if posts.isEmpty {
                            CommunityEmptyText(text: L("community_my_posts_empty"))
                        }
                        ForEach(posts) { row(for: $0) }
                    }
                    .padding(.horizontal, 20).padding(.bottom, 20)
                }
                .refreshable { load() }
            }
        }
        .navigationBarHidden(true)
        .autoLayoutDirection()
        .onAppear {
            if showSentToast { toast = true }
            load()
        }
        .fullScreenCover(item: $composeKind, onDismiss: load) { kind in
            ComposePostView(kind: kind, inReview: inReview, onSent: { toReview in toast = toReview })
        }
        .fullScreenCover(item: $resending, onDismiss: load) { mp in
            ComposePostView(kind: mp.post.kind, editing: mp.post, resendRejected: true)
        }
    }

    /// "فترة المراجعة: 1 من 3 منشورات انقبلت"
    private var reviewProgress: some View {
        let pending = posts.filter { $0.status == .pending_review }.count
        let yellow = Color(red: 251/255, green: 191/255, blue: 36/255)
        return VStack(alignment: .leading, spacing: 8) {
            Text(String(format: L("community_review_progress"), approved, communityReviewQuota))
                .font(.custom("Tajawal-Bold", size: 14)).foregroundColor(CommunityColors.text)
            HStack(spacing: 6) {
                ForEach(0..<communityReviewQuota, id: \.self) { i in
                    Capsule()
                        .fill(i < approved ? CommunityColors.success : (i < approved + pending ? yellow : Color.white.opacity(0.12)))
                        .frame(height: 5)
                }
            }
            .accessibilityHidden(true)
            Text(L("community_review_progress_body"))
                .font(.custom("Tajawal-Regular", size: 12)).foregroundColor(CommunityColors.body).lineSpacing(3)
        }
        .padding(14).frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(red: 23/255, green: 19/255, blue: 10/255)).cornerRadius(18)
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(yellow.opacity(0.35), lineWidth: 1))
    }

    private func row(for mp: MyPost) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text("\(mp.post.kind.label) · \(mp.post.timeAgo)")
                    .font(.custom("Tajawal-Regular", size: 11)).foregroundColor(CommunityColors.muted)
                Spacer()
                Text(mp.status.label)
                    .font(.custom("Tajawal-Bold", size: 11)).foregroundColor(mp.status.color)
                    .padding(.horizontal, 10).padding(.vertical, 2)
                    .background(mp.status.color.opacity(0.13)).clipShape(Capsule())
            }
            Text(mp.post.title).font(.custom("Tajawal-Bold", size: 15)).foregroundColor(CommunityColors.text)
            Text(meta(mp)).font(.custom("Tajawal-Regular", size: 12)).foregroundColor(CommunityColors.muted)
            if mp.status == .rejected {
                if let note = mp.reviewNote, !note.isEmpty {
                    (Text(L("community_admin_note") + " ").bold() + Text(note))
                        .font(.custom("Tajawal-Regular", size: 12))
                        .foregroundColor(Color(red: 251/255, green: 207/255, blue: 232/255))
                        .lineSpacing(3)
                        .padding(.horizontal, 10).padding(.vertical, 8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color(red: 46/255, green: 21/255, blue: 32/255)).cornerRadius(10)
                }
                Button(L("community_edit_resend")) { resending = mp }
                    .font(.custom("Tajawal-Bold", size: 13)).foregroundColor(AuthColors.primaryPink)
                    .frame(minHeight: 40)
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
        .background(CommunityColors.card).cornerRadius(16)
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(mp.status == .live ? CommunityColors.border : mp.status.color.opacity(0.35), lineWidth: 1))
    }

    private func meta(_ mp: MyPost) -> String {
        switch mp.status {
        case .live: return String(format: L("community_live_meta"), mp.post.likes, mp.post.saves)
        case .pending_review: return L("community_review_meta")
        case .rejected: return L("community_rejected_meta")
        case .hidden, .auto_hidden: return L("community_hidden_meta")
        }
    }

    private func load() {
        CommunityAPI.fetchMyPosts { list, count in
            posts = list
            approved = count
            loading = false
        }
    }
}

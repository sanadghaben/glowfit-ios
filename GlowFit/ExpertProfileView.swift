//
//  ExpertProfileView.swift
//  GlowFit
//
//  ملف المختص: الصورة والشارة والنبذة، متابعة، ومنشوراته. وبلاغ أو حظر للحساب.
//

import SwiftUI

struct ExpertProfileView: View {
    let expertId: String
    @ObservedObject var store: CommunityStore
    @Environment(\.dismiss) private var dismiss

    @State private var expert: CommunityExpert?
    @State private var posts: [CommunityPost] = []
    @State private var loading = true
    @State private var confirmBlock = false
    @State private var showReport = false
    @State private var note: String?

    private var isMe: Bool { expertId == GlowFitAPI.currentUserId }

    var body: some View {
        ZStack {
            AuthColors.background.ignoresSafeArea()
            VStack(spacing: 0) {
                HStack {
                    Button { dismiss() } label: {
                        Image(systemName: AppLanguage.isArabic ? "chevron.right" : "chevron.left")
                            .font(.system(size: 18, weight: .semibold)).foregroundColor(CommunityColors.text)
                            .frame(width: 44, height: 44)
                    }
                    .accessibilityLabel(L("community_back"))
                    Spacer()
                }
                .padding(.horizontal, 8).padding(.top, 8)

                if loading {
                    Spacer(); ProgressView().tint(.white); Spacer()
                } else if let e = expert {
                    ScrollView { content(e).padding(20) }
                } else {
                    Spacer(); CommunityEmptyText(text: L("community_expert_unavailable")); Spacer()
                }
            }
        }
        .navigationBarHidden(true)
        .onAppear(perform: load)
        .confirmationDialog(L("community_report_account_title"), isPresented: $showReport, titleVisibility: .visible) {
            ForEach(ReportReason.allCases) { r in
                Button(r.label) {
                    CommunityAPI.reportExpert(expertId: expertId, reason: r) { ok in
                        note = ok ? L("community_report_done") : L("community_action_failed")
                    }
                }
            }
            Button(L("community_cancel"), role: .cancel) {}
        }
        .alert(String(format: L("community_block_title"), expert?.name ?? ""), isPresented: $confirmBlock) {
            Button(L("community_block"), role: .destructive) {
                CommunityAPI.block(expertId: expertId, on: true) { ok in
                    if ok { store.removeAuthor(expertId); dismiss() } else { note = L("community_action_failed") }
                }
            }
            Button(L("community_cancel"), role: .cancel) {}
        } message: { Text(L("community_block_body")) }
    }

    @ViewBuilder private func content(_ e: CommunityExpert) -> some View {
        VStack(spacing: 14) {
            ExpertAvatar(url: e.avatarURL, initial: e.initial, type: e.type, size: 88)
            HStack(spacing: 6) {
                Text(e.name).font(.custom("Tajawal-ExtraBold", size: 22)).foregroundColor(CommunityColors.text)
                VerifiedMark()
            }
            Text(e.type.badge).font(.custom("Tajawal-Bold", size: 13)).foregroundColor(e.type.color)
            Text(locationLine(e)).font(.custom("Tajawal-Regular", size: 12)).foregroundColor(CommunityColors.muted)

            HStack(spacing: 0) {
                stat("\(e.followers)", L("community_stat_followers"))
                stat("\(e.postsCount)", L("community_stat_posts"))
                stat("\(e.likesTotal)", L("community_stat_likes"))
            }
            .padding(.vertical, 12).background(CommunityColors.card).cornerRadius(16)

            if !isMe {
                Button(action: toggleFollow) {
                    Text(e.isFollowing ? L("community_following") : L("community_follow"))
                        .font(.custom("Tajawal-ExtraBold", size: 15))
                        .foregroundColor(e.isFollowing ? AuthColors.primaryPink : .white)
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .background(e.isFollowing ? CommunityColors.card : AuthColors.primaryPink)
                        .cornerRadius(14)
                        .overlay(RoundedRectangle(cornerRadius: 14).stroke(AuthColors.primaryPink, lineWidth: 1))
                }
            }

            if !e.bio.isEmpty || !e.focus.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text(L("community_about")).font(.custom("Tajawal-Bold", size: 15)).foregroundColor(CommunityColors.text)
                    if !e.focus.isEmpty {
                        Text(e.focus).font(.custom("Tajawal-Bold", size: 13)).foregroundColor(CommunityColors.pinkText)
                    }
                    Text(e.bio).font(.custom("Tajawal-Regular", size: 14)).foregroundColor(CommunityColors.body).lineSpacing(5)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            VStack(alignment: .leading, spacing: 10) {
                Text(L("community_posts")).font(.custom("Tajawal-Bold", size: 15)).foregroundColor(CommunityColors.text)
                if posts.isEmpty {
                    Text(L("community_no_posts_yet")).font(.custom("Tajawal-Regular", size: 13)).foregroundColor(CommunityColors.muted)
                }
                ForEach(posts) { p in
                    NavigationLink(value: p) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("\(p.kind.label) · \(p.timeAgo)").font(.custom("Tajawal-Regular", size: 11)).foregroundColor(CommunityColors.muted)
                            Text(p.title).font(.custom("Tajawal-Bold", size: 15)).foregroundColor(CommunityColors.text)
                                .multilineTextAlignment(.leading)
                        }
                        .padding(14).frame(maxWidth: .infinity, alignment: .leading)
                        .background(CommunityColors.card).cornerRadius(14)
                        .overlay(RoundedRectangle(cornerRadius: 14).stroke(CommunityColors.border, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if !isMe {
                HStack(spacing: 20) {
                    Button(L("community_report_account")) { showReport = true }
                    Button(L("community_block")) { confirmBlock = true }
                }
                .font(.custom("Tajawal-Bold", size: 13)).foregroundColor(CommunityColors.muted)
                .frame(minHeight: 44)
            }
            if let note {
                CommunityInfoNote(text: note)
            }
            Text(L("community_no_dm_note")).font(.custom("Tajawal-Regular", size: 11)).foregroundColor(CommunityColors.muted)
        }
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(spacing: 2) {
            Text(value).font(.custom("Tajawal-ExtraBold", size: 17)).foregroundColor(CommunityColors.text)
            Text(label).font(.custom("Tajawal-Regular", size: 11)).foregroundColor(CommunityColors.muted)
        }
        .frame(maxWidth: .infinity)
    }

    private func locationLine(_ e: CommunityExpert) -> String {
        guard let y = e.years, y > 0 else { return e.country }
        return "\(e.country) · " + String(format: L("community_years_format"), y)
    }

    private func load() {
        CommunityAPI.fetchExpert(id: expertId) { e in
            expert = e
            loading = false
        }
        CommunityAPI.fetchPosts(authorId: expertId) { posts = $0 }
    }

    private func toggleFollow() {
        guard var e = expert else { return }
        let before = e
        e.isFollowing.toggle()
        e.followers += e.isFollowing ? 1 : -1
        expert = e
        CommunityAPI.follow(expertId: expertId, on: e.isFollowing) { ok in
            if !ok { expert = before }
        }
    }
}

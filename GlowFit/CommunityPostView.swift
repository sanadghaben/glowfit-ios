//
//  CommunityPostView.swift
//  GlowFit
//
//  صفحة المنشور: النص كامل، إعجاب وحفظ، وقائمة (بلاغ وحظر للمستخدمة، تعديل وحذف لصاحبة المنشور).
//

import SwiftUI

struct CommunityPostView: View {
    @State var post: CommunityPost
    @ObservedObject var store: CommunityStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    @State private var showMenu = false
    @State private var showReport = false
    @State private var confirmBlock = false
    @State private var confirmDelete = false
    @State private var showEdit = false
    @State private var notice: String?
    @State private var busy = false

    var body: some View {
        ZStack {
            AuthColors.background.ignoresSafeArea()
            VStack(spacing: 0) {
                topBar
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        NavigationLink(value: ExpertRef(id: post.authorId)) {
                            HStack(spacing: 10) {
                                ExpertAvatar(url: post.authorAvatar, initial: post.authorInitial, type: post.authorType, size: 44)
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 4) {
                                        Text(post.authorName).font(.custom("Tajawal-Bold", size: 15)).foregroundColor(CommunityColors.text)
                                        VerifiedMark()
                                    }
                                    Text("\(post.authorType.badge) · \(post.timeAgo)")
                                        .font(.custom("Tajawal-Regular", size: 12)).foregroundColor(post.authorType.color)
                                }
                                Spacer()
                            }
                        }
                        .buttonStyle(.plain)

                        Text(post.kind.label)
                            .font(.custom("Tajawal-Medium", size: 11)).foregroundColor(CommunityColors.muted)
                            .padding(.horizontal, 10).padding(.vertical, 3)
                            .background(CommunityColors.chip).clipShape(Capsule())

                        Text(post.title).font(.custom("Tajawal-ExtraBold", size: 22)).foregroundColor(CommunityColors.text)

                        if post.kind == .video, let link = post.videoURL, let url = URL(string: link) {
                            Button { openURL(url) } label: { VideoPlaceholder(url: link) }
                                .accessibilityLabel(L("community_open_video"))
                        } else if let img = post.imageURL, let url = URL(string: img) {
                            AsyncImage(url: url) { $0.resizable().scaledToFit() } placeholder: { CommunityColors.chip.frame(height: 200) }
                                .cornerRadius(14)
                        }

                        Text(post.body)
                            .font(.custom("Tajawal-Regular", size: 15)).foregroundColor(CommunityColors.text)
                            .lineSpacing(7).textSelection(.enabled)

                        Text(L("community_disclaimer"))
                            .font(.custom("Tajawal-Regular", size: 12)).foregroundColor(CommunityColors.muted)
                            .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                            .background(CommunityColors.card).cornerRadius(12)

                        if let notice {
                            Text(notice)
                                .font(.custom("Tajawal-Regular", size: 13)).foregroundColor(CommunityColors.success)
                                .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                                .background(CommunityColors.success.opacity(0.1)).cornerRadius(12)
                        }
                    }
                    .padding(20)
                }
                actionBar
            }
        }
        .navigationBarHidden(true)
        .confirmationDialog(post.isMine ? L("community_menu_owner") : L("community_menu_viewer"),
                            isPresented: $showMenu, titleVisibility: .visible) {
            if post.isMine {
                Button(L("community_edit_post")) { showEdit = true }
                Button(L("community_delete_post"), role: .destructive) { confirmDelete = true }
            } else {
                Button(L("community_report_post")) { showReport = true }
                Button(String(format: L("community_block_format"), post.authorName), role: .destructive) { confirmBlock = true }
            }
            Button(L("community_cancel"), role: .cancel) {}
        }
        .confirmationDialog(L("community_report_title"), isPresented: $showReport, titleVisibility: .visible) {
            ForEach(ReportReason.allCases) { r in
                Button(r.label) { report(r) }
            }
            Button(L("community_cancel"), role: .cancel) {}
        }
        .alert(String(format: L("community_block_title"), post.authorName), isPresented: $confirmBlock) {
            Button(L("community_block"), role: .destructive) { block() }
            Button(L("community_cancel"), role: .cancel) {}
        } message: { Text(L("community_block_body")) }
        .alert(L("community_delete_title"), isPresented: $confirmDelete) {
            Button(L("community_delete_confirm"), role: .destructive) { delete() }
            Button(L("community_cancel"), role: .cancel) {}
        } message: { Text(L("community_delete_body")) }
        .fullScreenCover(isPresented: $showEdit) {
            ComposePostView(kind: post.kind, editing: post) { updated in
                post = updated
                store.replace(updated)
            }
        }
    }

    private var topBar: some View {
        HStack {
            Button { dismissOrPop() } label: {
                Image(systemName: AppLanguage.isArabic ? "chevron.right" : "chevron.left")
                    .font(.system(size: 18, weight: .semibold)).foregroundColor(CommunityColors.text)
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel(L("community_back"))
            Text(L("community_post")).font(.custom("Tajawal-Bold", size: 17)).foregroundColor(CommunityColors.text)
            Spacer()
            Button { showMenu = true } label: {
                Image(systemName: "ellipsis").font(.system(size: 18, weight: .bold)).foregroundColor(CommunityColors.text)
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel(L("community_more"))
        }
        .padding(.horizontal, 8).padding(.top, 8)
    }

    private var actionBar: some View {
        HStack(spacing: 10) {
            Button { toggleLike() } label: {
                Label(String(format: L("community_like_format"), post.likes), systemImage: post.liked ? "heart.fill" : "heart")
                    .font(.custom("Tajawal-Bold", size: 14))
                    .foregroundColor(post.liked ? .white : CommunityColors.text)
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .background(post.liked ? AuthColors.primaryPink : CommunityColors.card)
                    .cornerRadius(14)
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(post.liked ? AuthColors.primaryPink : CommunityColors.border, lineWidth: 1))
            }
            .accessibilityAddTraits(post.liked ? .isSelected : [])
            Button { toggleSave() } label: {
                Label(post.saved ? L("community_saved") : L("community_save"), systemImage: post.saved ? "bookmark.fill" : "bookmark")
                    .font(.custom("Tajawal-Bold", size: 14))
                    .foregroundColor(post.saved ? AuthColors.primaryPink : CommunityColors.text)
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .background(CommunityColors.card).cornerRadius(14)
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(post.saved ? AuthColors.primaryPink : CommunityColors.border, lineWidth: 1))
            }
            .accessibilityAddTraits(post.saved ? .isSelected : [])
        }
        .padding(.horizontal, 20).padding(.vertical, 12)
        .background(Color(red: 14/255, green: 13/255, blue: 22/255))
    }

    // MARK: - الأفعال (بنحدّث الشاشة فوراً، وإذا السيرفر رفض بنرجّعها)

    private func toggleLike() {
        let before = post
        post.liked.toggle()
        post.likes += post.liked ? 1 : -1
        store.replace(post)
        CommunityAPI.setLike(postId: post.id, on: post.liked) { ok in
            if !ok { post = before; store.replace(before) }
        }
    }

    private func toggleSave() {
        let before = post
        post.saved.toggle()
        post.saves += post.saved ? 1 : -1
        store.replace(post)
        CommunityAPI.setSave(postId: post.id, on: post.saved) { ok in
            if !ok { post = before; store.replace(before) }
        }
    }

    private func report(_ reason: ReportReason) {
        CommunityAPI.reportPost(postId: post.id, reason: reason) { ok in
            notice = ok ? L("community_report_done") : L("community_action_failed")
        }
    }

    private func block() {
        CommunityAPI.block(expertId: post.authorId, on: true) { ok in
            if ok {
                store.removeAuthor(post.authorId)
                dismissOrPop()
            } else { notice = L("community_action_failed") }
        }
    }

    private func delete() {
        CommunityAPI.deletePost(postId: post.id) { ok in
            if ok {
                store.remove(postId: post.id)
                dismissOrPop()
            } else { notice = L("community_action_failed") }
        }
    }

    private func dismissOrPop() { dismiss() }
}

//
//  ComposePostView.swift
//  GlowFit
//
//  إنشاء أو تعديل منشور (للمختص الموثّق): نصيحة، مقال، أو فيديو (رابط يوتيوب أو تيك توك بس).
//

import SwiftUI
import PhotosUI

struct ComposePostView: View {
    @State var kind: PostKind
    var editing: CommunityPost? = nil
    var onSaved: ((CommunityPost) -> Void)? = nil
    /// لسا بفترة المراجعة (أقل من 3 منشورات انقبلت): المنشور الجديد بيروح للإدارة أول
    var inReview: Bool = false
    /// تعديل منشور مرفوض وإعادة إرساله للمراجعة
    var resendRejected: Bool = false
    /// بعد النشر: true إذا راح للمراجعة
    var onSent: ((Bool) -> Void)? = nil
    @Environment(\.dismiss) private var dismiss

    @State private var title = ""
    @State private var bodyText = ""
    @State private var videoURL = ""
    @State private var photoItem: PhotosPickerItem?
    @State private var imageData: Data?
    @State private var agreed = true
    @State private var busy = false
    @State private var error: String?

    private var videoOK: Bool { kind != .video || CommunityAPI.isAllowedVideoURL(videoURL) }
    private var canPublish: Bool {
        title.trimmingCharacters(in: .whitespaces).count >= 3 &&
        bodyText.trimmingCharacters(in: .whitespacesAndNewlines).count >= (kind == .video ? 1 : 10) &&
        videoOK && agreed
    }

    var body: some View {
        ZStack {
            AuthColors.background.ignoresSafeArea()
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    Button { dismiss() } label: {
                        Image(systemName: "xmark").font(.system(size: 18, weight: .semibold)).foregroundColor(CommunityColors.text)
                            .frame(width: 44, height: 44)
                    }
                    .accessibilityLabel(L("community_close"))
                    Text(editing == nil ? L("community_new_post") : L("community_edit_post"))
                        .font(.custom("Tajawal-Bold", size: 17)).foregroundColor(CommunityColors.text)
                    Spacer()
                }
                .padding(.horizontal, 12).padding(.top, 10)

                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        Text(L("community_post_type")).font(.custom("Tajawal-Regular", size: 13)).foregroundColor(CommunityColors.body)
                        HStack(spacing: 8) {
                            ForEach(PostKind.allCases) { k in
                                let on = kind == k
                                Button { kind = k } label: {
                                    Text(k.label).font(.custom("Tajawal-Bold", size: 14))
                                        .foregroundColor(on ? AuthColors.primaryPink : CommunityColors.body)
                                        .frame(maxWidth: .infinity, minHeight: 44)
                                        .background(on ? CommunityColors.selectedChip : CommunityColors.card).cornerRadius(12)
                                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(on ? AuthColors.primaryPink : CommunityColors.border, lineWidth: 1))
                                }
                                .disabled(editing != nil)
                                .accessibilityAddTraits(on ? .isSelected : [])
                            }
                        }

                        field(L("community_field_title")) {
                            TextField(L("community_title_placeholder"), text: $title)
                                .communityInput()
                        }

                        if kind == .video {
                            field(L("community_field_video")) {
                                TextField("https://youtube.com/...", text: $videoURL)
                                    .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                                    .environment(\.layoutDirection, .leftToRight)
                                    .communityInput()
                                Text(videoURL.isEmpty || videoOK ? L("community_video_hint") : L("community_video_invalid"))
                                    .font(.custom("Tajawal-Regular", size: 12))
                                    .foregroundColor(videoURL.isEmpty || videoOK ? CommunityColors.muted : AuthColors.primaryPink)
                            }
                        }

                        field(kind == .video ? L("community_field_desc") : L("community_field_body")) {
                            TextEditor(text: $bodyText)
                                .scrollContentBackground(.hidden)
                                .font(.custom("Tajawal-Regular", size: 14)).foregroundColor(CommunityColors.text)
                                .frame(minHeight: 170).padding(10)
                                .background(CommunityColors.card).cornerRadius(12)
                                .overlay(RoundedRectangle(cornerRadius: 12).stroke(CommunityColors.border, lineWidth: 1))
                        }

                        if kind != .video && editing == nil {
                            PhotosPicker(selection: $photoItem, matching: .images) {
                                HStack(spacing: 8) {
                                    Image(systemName: imageData == nil ? "photo" : "checkmark.circle.fill")
                                    Text(imageData == nil ? L("community_add_image") : L("community_image_added"))
                                }
                                .font(.custom("Tajawal-Regular", size: 14)).foregroundColor(CommunityColors.body)
                                .frame(maxWidth: .infinity, minHeight: 46)
                                .overlay(RoundedRectangle(cornerRadius: 12).stroke(style: StrokeStyle(lineWidth: 1, dash: [5])).foregroundColor(CommunityColors.border))
                            }
                            .onChange(of: photoItem) { item in
                                Task { imageData = try? await item?.loadTransferable(type: Data.self) }
                            }
                        }

                        Button { agreed.toggle() } label: {
                            HStack(alignment: .top, spacing: 10) {
                                Image(systemName: agreed ? "checkmark.square.fill" : "square")
                                    .font(.system(size: 20)).foregroundColor(AuthColors.primaryPink)
                                Text(L("community_post_agree")).font(.custom("Tajawal-Regular", size: 12))
                                    .foregroundColor(CommunityColors.body).multilineTextAlignment(.leading).lineSpacing(3)
                            }
                        }
                        .buttonStyle(.plain)

                        if let error {
                            Text(error).font(.custom("Tajawal-Regular", size: 13)).foregroundColor(AuthColors.primaryPink)
                        }
                    }
                    .padding(20)
                }

                VStack(spacing: 8) {
                    if (inReview && editing == nil) || resendRejected {
                        Text(L("community_review_note"))
                            .font(.custom("Tajawal-Regular", size: 12))
                            .foregroundColor(Color(red: 252/255, green: 211/255, blue: 77/255))
                            .multilineTextAlignment(.center)
                    }
                    CommunityGradientButton(title: buttonTitle, loading: busy, disabled: !canPublish, action: publish)
                }
                .padding(.horizontal, 20).padding(.top, 10).padding(.bottom, 20)
                .background(Color(red: 14/255, green: 13/255, blue: 22/255))
            }
        }
        .autoLayoutDirection()
        .onAppear {
            if let p = editing {
                title = p.title; bodyText = p.body; videoURL = p.videoURL ?? ""
            }
        }
    }

    private var buttonTitle: String {
        if resendRejected { return L("community_resend_review") }
        if editing != nil { return L("community_save_changes") }
        return inReview ? L("community_send_review") : L("community_publish")
    }

    private func field<Content: View>(_ label: String, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(.custom("Tajawal-Regular", size: 13)).foregroundColor(CommunityColors.body)
            content()
        }
    }

    private func publish() {
        busy = true
        error = nil
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let b = bodyText.trimmingCharacters(in: .whitespacesAndNewlines)
        let v = kind == .video ? videoURL.trimmingCharacters(in: .whitespaces) : nil
        if let p = editing {
            CommunityAPI.updatePost(id: p.id, title: t, body: b, videoURL: v, resend: resendRejected) { ok in
                busy = false
                if ok {
                    var u = p; u.title = t; u.body = b; u.videoURL = v
                    onSaved?(u); dismiss()
                } else { error = L("community_action_failed") }
            }
        } else {
            CommunityAPI.createPost(kind: kind, title: t, body: b, videoURL: v, imageData: imageData) { result in
                busy = false
                switch result {
                case .success(let toReview):
                    AppAnalytics.log("community_post_created", ["kind": kind.rawValue, "review": toReview ? 1 : 0])
                    onSent?(toReview)
                    dismiss()
                case .failure(let e): error = e
                }
            }
        }
    }
}

extension View {
    /// حقل إدخال بستايل المجتمع
    func communityInput() -> some View {
        self.font(.custom("Tajawal-Regular", size: 14)).foregroundColor(CommunityColors.text)
            .padding(.horizontal, 14).frame(minHeight: 46)
            .background(CommunityColors.card).cornerRadius(12)
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(CommunityColors.border, lineWidth: 1))
    }
}

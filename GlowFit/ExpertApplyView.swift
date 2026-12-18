//
//  ExpertApplyView.swift
//  GlowFit
//
//  طلب التوثيق كمختص + شاشة حالة الطلب (قيد المراجعة / مقبول / مرفوض).
//  الوثائق بتنرفع لمخزن خاص، ما حدا بيشوفها غير فريق المراجعة، وبتنحذف بعد القرار.
//

import SwiftUI
import PhotosUI
import UniformTypeIdentifiers

struct ExpertApplyView: View {
    @Environment(\.dismiss) private var dismiss

    @State private var photoItem: PhotosPickerItem?
    @State private var photoData: Data?
    @State private var name = ""
    @State private var type: ExpertType = .derm
    @State private var country = ""
    @State private var years = ""
    @State private var focus = ""
    @State private var bio = ""
    @State private var certificate: PickedDocument?
    @State private var license: PickedDocument?
    @State private var agreed = false
    @State private var busy = false
    @State private var error: String?
    @State private var done = false

    static let countries = ["jo", "sa", "ae", "kw", "qa", "bh", "om", "ps", "eg", "other"]

    /// الأشياء الناقصة بالطلب (بتطلع للمستخدم لما يضغط إرسال)
    private var missing: [String] {
        var m: [String] = []
        if photoData == nil { m.append(L("community_missing_photo")) }
        if name.trimmingCharacters(in: .whitespaces).count < 3 { m.append(L("community_missing_name")) }
        if country.isEmpty { m.append(L("community_missing_country")) }
        if focus.trimmingCharacters(in: .whitespaces).isEmpty { m.append(L("community_missing_focus")) }
        if bio.trimmingCharacters(in: .whitespacesAndNewlines).count < 10 { m.append(L("community_missing_bio")) }
        if certificate == nil { m.append(L("community_missing_cert")) }
        if license == nil { m.append(L("community_missing_license")) }
        if !agreed { m.append(L("community_missing_agree")) }
        return m
    }
    @State private var showMissing = false
    @State private var scrollProxy: ScrollViewProxy?

    private var canSend: Bool {
        photoData != nil && name.trimmingCharacters(in: .whitespaces).count >= 3 && !country.isEmpty &&
        !focus.trimmingCharacters(in: .whitespaces).isEmpty && bio.trimmingCharacters(in: .whitespacesAndNewlines).count >= 10 &&
        certificate != nil && license != nil && agreed
    }

    var body: some View {
        ZStack {
            AuthColors.background.ignoresSafeArea()
            if done {
                sentView
            } else {
                form
            }
        }
        .autoLayoutDirection()
    }

    private var form: some View {
        VStack(spacing: 0) {
            HStack {
                Button { dismiss() } label: {
                    Image(systemName: "xmark").font(.system(size: 18, weight: .semibold)).foregroundColor(CommunityColors.text)
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel(L("community_close"))
                Spacer()
            }
            .padding(.horizontal, 8).padding(.top, 8)

            ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text(L("community_apply_title")).font(.custom("Tajawal-ExtraBold", size: 24)).foregroundColor(CommunityColors.text)
                    Text(L("community_apply_intro")).font(.custom("Tajawal-Regular", size: 13)).foregroundColor(CommunityColors.muted)

                    PhotosPicker(selection: $photoItem, matching: .images) {
                        HStack(spacing: 12) {
                            Group {
                                if let d = photoData, let img = UIImage(data: d) {
                                    Image(uiImage: img).resizable().scaledToFill()
                                } else {
                                    ZStack { CommunityColors.card; Image(systemName: "camera.fill").foregroundColor(CommunityColors.muted) }
                                }
                            }
                            .frame(width: 64, height: 64).clipShape(Circle())
                            .overlay(Circle().stroke(CommunityColors.border, lineWidth: 1))
                            Text(L("community_apply_photo")).font(.custom("Tajawal-Bold", size: 14)).foregroundColor(AuthColors.primaryPink)
                        }
                    }
                    .onChange(of: photoItem) { item in
                        Task { photoData = try? await item?.loadTransferable(type: Data.self) }
                    }

                    labeled(L("community_apply_name")) { TextField("", text: $name).communityInput() }

                    VStack(alignment: .leading, spacing: 8) {
                        Text(L("community_apply_type")).font(.custom("Tajawal-Regular", size: 13)).foregroundColor(CommunityColors.body)
                        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                            ForEach(ExpertType.allCases) { k in
                                let on = type == k
                                Button { type = k } label: {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(k.applyLabel).font(.custom("Tajawal-Bold", size: 13)).foregroundColor(CommunityColors.text)
                                        Text(k.applyNote).font(.custom("Tajawal-Regular", size: 12)).foregroundColor(k.color)
                                    }
                                    .padding(12).frame(maxWidth: .infinity, minHeight: 58, alignment: .leading)
                                    .background(on ? CommunityColors.selectedChip : CommunityColors.card).cornerRadius(12)
                                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(on ? AuthColors.primaryPink : CommunityColors.border, lineWidth: 1))
                                }
                                .accessibilityAddTraits(on ? .isSelected : [])
                            }
                        }
                    }

                    labeled(L("community_apply_country")) {
                        Menu {
                            ForEach(Self.countries, id: \.self) { c in
                                Button(L("community_country_\(c)")) { country = L("community_country_\(c)") }
                            }
                        } label: {
                            HStack {
                                Text(country.isEmpty ? L("community_apply_choose") : country)
                                    .foregroundColor(country.isEmpty ? CommunityColors.muted : CommunityColors.text)
                                Spacer()
                                Image(systemName: "chevron.down").foregroundColor(CommunityColors.muted)
                            }
                            .communityInput()
                        }
                    }

                    labeled(L("community_apply_years")) {
                        TextField("", text: $years).keyboardType(.numberPad).communityInput()
                    }
                    labeled(L("community_apply_focus")) {
                        TextField(L("community_apply_focus_ph"), text: $focus).communityInput()
                    }
                    labeled(L("community_apply_bio")) {
                        TextEditor(text: $bio).scrollContentBackground(.hidden)
                            .font(.custom("Tajawal-Regular", size: 14)).foregroundColor(CommunityColors.text)
                            .frame(minHeight: 100).padding(8)
                            .background(CommunityColors.card).cornerRadius(12)
                            .overlay(RoundedRectangle(cornerRadius: 12).stroke(CommunityColors.border, lineWidth: 1))
                    }

                    Text(L("community_apply_docs")).font(.custom("Tajawal-Bold", size: 15)).foregroundColor(CommunityColors.text)
                    DocumentPickerRow(title: L("community_apply_cert"), doc: $certificate)
                    DocumentPickerRow(title: L("community_apply_license"), doc: $license)
                    Text(L("community_apply_docs_note")).font(.custom("Tajawal-Regular", size: 12)).foregroundColor(CommunityColors.muted)

                    Button { agreed.toggle() } label: {
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: agreed ? "checkmark.square.fill" : "square")
                                .font(.system(size: 20)).foregroundColor(AuthColors.primaryPink)
                            Text(L("community_apply_agree")).font(.custom("Tajawal-Regular", size: 12))
                                .foregroundColor(CommunityColors.body).multilineTextAlignment(.leading)
                        }
                    }
                    .buttonStyle(.plain)

                    if showMissing && !missing.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(L("community_missing_title")).font(.custom("Tajawal-Bold", size: 14))
                                .foregroundColor(Color(red: 251/255, green: 207/255, blue: 232/255))
                            ForEach(missing, id: \.self) { item in
                                HStack(alignment: .top, spacing: 6) {
                                    Image(systemName: "exclamationmark.circle.fill").foregroundColor(AuthColors.primaryPink)
                                    Text(item).font(.custom("Tajawal-Regular", size: 13)).foregroundColor(CommunityColors.text)
                                }
                            }
                        }
                        .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color(red: 46/255, green: 21/255, blue: 32/255)).cornerRadius(12)
                        .id("missing")
                    }
                    if let error {
                        Text(error).font(.custom("Tajawal-Regular", size: 13)).foregroundColor(AuthColors.primaryPink)
                    }
                }
                .padding(20)
            }
            .onAppear { scrollProxy = proxy }
            }

            CommunityGradientButton(title: L("community_apply_send"), loading: busy, disabled: false) {
                if canSend { send() } else {
                    showMissing = true
                    withAnimation { scrollProxy?.scrollTo("missing", anchor: .center) }
                }
            }
                .padding(.horizontal, 20).padding(.top, 12).padding(.bottom, 20)
        }
    }

    private var sentView: some View {
        VStack(spacing: 16) {
            Spacer()
            Image(systemName: "hourglass").font(.system(size: 44)).foregroundColor(Color(red: 251/255, green: 191/255, blue: 36/255))
            Text(L("community_status_pending_title")).font(.custom("Tajawal-ExtraBold", size: 22)).foregroundColor(CommunityColors.text)
            Text(L("community_status_pending_body")).font(.custom("Tajawal-Regular", size: 14)).foregroundColor(CommunityColors.body)
                .multilineTextAlignment(.center).lineSpacing(5)
            ApplicationSteps(step: 1).padding(.horizontal, 20)
            Spacer()
            CommunityGradientButton(title: L("community_done"), action: { dismiss() })
        }
        .padding(24)
    }

    private func labeled<Content: View>(_ label: String, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(.custom("Tajawal-Regular", size: 13)).foregroundColor(CommunityColors.body)
            content()
        }
    }

    private func send() {
        guard let photo = photoData, let cert = certificate, let lic = license else { return }
        busy = true
        error = nil
        CommunityAPI.submitApplication(
            name: name.trimmingCharacters(in: .whitespaces), type: type, country: country,
            years: Int(years.trimmingCharacters(in: .whitespaces)), focus: focus.trimmingCharacters(in: .whitespaces),
            bio: bio.trimmingCharacters(in: .whitespacesAndNewlines),
            photo: photo, certificate: cert, license: lic
        ) { result in
            busy = false
            switch result {
            case .success:
                AppAnalytics.log("expert_application_sent", ["type": type.rawValue])
                done = true
            case .failure(let e): error = e
            }
        }
    }
}

/// ملف مختار (صورة أو PDF) للوثائق
struct PickedDocument: Equatable {
    let data: Data
    let ext: String       // jpg أو pdf
    let mime: String
}

struct DocumentPickerRow: View {
    let title: String
    @Binding var doc: PickedDocument?
    @State private var photoItem: PhotosPickerItem?
    @State private var showPhotos = false
    @State private var showFiles = false

    var body: some View {
        Menu {
            Button(L("community_doc_photo")) { showPhotos = true }
            Button(L("community_doc_file")) { showFiles = true }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: doc == nil ? "plus" : "checkmark.circle.fill")
                Text(doc == nil ? title : "\(title) ✓")
                Spacer()
            }
            .font(.custom("Tajawal-Bold", size: 14))
            .foregroundColor(doc == nil ? CommunityColors.body : CommunityColors.success)
            .padding(.horizontal, 14).frame(minHeight: 50)
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(style: StrokeStyle(lineWidth: 1, dash: [5])).foregroundColor(CommunityColors.border))
        }
        .photosPicker(isPresented: $showPhotos, selection: $photoItem, matching: .images)
        .onChange(of: photoItem) { item in
            Task {
                // صورة الموبايل الأصلية ممكن تكون 5 ميجا: منصغّرها (أطول ضلع 2000 بكسل، بتضل مقروءة) عشان الرفع يكون سريع
                guard let data = try? await item?.loadTransferable(type: Data.self),
                      let jpg = CommunityAPI.compressedJPEG(data, maxSide: 2000) else { return }
                doc = PickedDocument(data: jpg, ext: "jpg", mime: "image/jpeg")
            }
        }
        .fileImporter(isPresented: $showFiles, allowedContentTypes: [.pdf]) { result in
            guard case .success(let url) = result else { return }
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            if let data = try? Data(contentsOf: url), data.count < 10_000_000 {
                doc = PickedDocument(data: data, ext: "pdf", mime: "application/pdf")
            }
        }
    }
}

// MARK: - حالة الطلب

struct ExpertStatusView: View {
    let me: CommunityMe?
    let reapply: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack {
            AuthColors.background.ignoresSafeArea()
            VStack(spacing: 16) {
                HStack {
                    Button { dismiss() } label: {
                        Image(systemName: "xmark").font(.system(size: 18, weight: .semibold)).foregroundColor(CommunityColors.text)
                            .frame(width: 44, height: 44)
                    }
                    .accessibilityLabel(L("community_close"))
                    Text(L("community_status_title")).font(.custom("Tajawal-Bold", size: 17)).foregroundColor(CommunityColors.text)
                    Spacer()
                }
                Spacer()
                switch me?.application?.status {
                case .rejected:
                    Image(systemName: "xmark.octagon").font(.system(size: 44)).foregroundColor(AuthColors.primaryPink)
                    Text(L("community_status_rejected_title")).font(.custom("Tajawal-ExtraBold", size: 22)).foregroundColor(CommunityColors.text)
                    if let r = me?.application?.rejectReason, !r.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(L("community_status_reason")).font(.custom("Tajawal-Bold", size: 13)).foregroundColor(CommunityColors.muted)
                            Text(r).font(.custom("Tajawal-Regular", size: 14)).foregroundColor(CommunityColors.text)
                        }
                        .padding(14).frame(maxWidth: .infinity, alignment: .leading)
                        .background(CommunityColors.card).cornerRadius(14)
                    }
                    Text(L("community_status_rejected_body")).font(.custom("Tajawal-Regular", size: 14)).foregroundColor(CommunityColors.body)
                    Spacer()
                    CommunityGradientButton(title: L("community_reapply"), action: reapply)
                case .approved:
                    Image(systemName: "checkmark.seal.fill").font(.system(size: 44)).foregroundColor(CommunityColors.success)
                    Text(L("community_status_approved_title")).font(.custom("Tajawal-ExtraBold", size: 22)).foregroundColor(CommunityColors.text)
                    Text(L("community_status_approved_body")).font(.custom("Tajawal-Regular", size: 14)).foregroundColor(CommunityColors.body)
                        .multilineTextAlignment(.center)
                    Spacer()
                default:
                    Image(systemName: "hourglass").font(.system(size: 44)).foregroundColor(Color(red: 251/255, green: 191/255, blue: 36/255))
                    Text(L("community_status_pending_title")).font(.custom("Tajawal-ExtraBold", size: 22)).foregroundColor(CommunityColors.text)
                    Text(L("community_status_pending_body")).font(.custom("Tajawal-Regular", size: 14)).foregroundColor(CommunityColors.body)
                        .multilineTextAlignment(.center).lineSpacing(5)
                    ApplicationSteps(step: 1)
                    Spacer()
                }
            }
            .padding(20)
        }
        .autoLayoutDirection()
    }
}

//
//  CommunityAPI.swift
//  GlowFit
//
//  الاتصال بجداول المجتمع على Supabase (نفس الجداول اللي بتستعملها لوحة التحكم):
//  community_feed (عرض المنشورات)، community_experts (المختصين)، community_posts،
//  post_likes، post_saves، expert_follows، user_blocks، post_reports، expert_applications،
//  support_threads/support_messages. والوثائق بمخزن expert-docs الخاص.
//

import UIKit

enum CommunityAPI {

    private static var base: String { GlowFitAPI.supabaseURL }
    private static var me: String? { GlowFitAPI.currentUserId }

    // MARK: - طلب عام

    /// طلب REST واحد. بيرجّع البيانات ورقم الحالة على الـ main thread
    private static func rest(_ method: String, _ path: String, body: Any? = nil, prefer: String? = nil,
                             completion: @escaping (Data?, Int) -> Void) {
        GlowFitAPI.ensureFreshToken {
            guard let token = GlowFitAPI.currentAccessToken, let url = URL(string: "\(base)/rest/v1/\(path)") else {
                DispatchQueue.main.async { completion(nil, 0) }; return
            }
            var req = URLRequest(url: url)
            req.httpMethod = method
            req.setValue(GlowFitAPI.anonKey, forHTTPHeaderField: "apikey")
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            if let prefer { req.setValue(prefer, forHTTPHeaderField: "Prefer") }
            if let body { req.httpBody = try? JSONSerialization.data(withJSONObject: body) }
            URLSession.shared.dataTask(with: req) { data, resp, _ in
                let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
                if !(200...299).contains(code) {
                    print("👥 community \(method) \(path.prefix(60)) → \(code):", String(data: data ?? Data(), encoding: .utf8)?.prefix(300) ?? "")
                }
                DispatchQueue.main.async { completion(data, code) }
            }.resume()
        }
    }

    private static func ok(_ code: Int) -> Bool { (200...299).contains(code) }

    private static func rows(_ data: Data?) -> [[String: Any]] {
        (try? JSONSerialization.jsonObject(with: data ?? Data())) as? [[String: Any]] ?? []
    }

    /// رسالة خطأ مفهومة من رد السيرفر
    private static func message(_ data: Data?) -> String {
        let raw = String(data: data ?? Data(), encoding: .utf8) ?? ""
        if raw.contains("already_expert") { return L("community_err_already_expert") }
        if raw.contains("expert_applications_one_pending") { return L("community_err_pending_exists") }
        if raw.contains("video_url") { return L("community_video_invalid") }
        return L("community_action_failed")
    }

    // MARK: - رفع الملفات

    /// بيرفع ملف لمخزن Supabase وبيرجّع مساره داخل المخزن
    private static func upload(bucket: String, path: String, data: Data, mime: String,
                               completion: @escaping (Bool) -> Void) {
        GlowFitAPI.ensureFreshToken {
            guard let token = GlowFitAPI.currentAccessToken,
                  let url = URL(string: "\(base)/storage/v1/object/\(bucket)/\(path)") else {
                DispatchQueue.main.async { completion(false) }; return
            }
            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            req.setValue(GlowFitAPI.anonKey, forHTTPHeaderField: "apikey")
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            req.setValue(mime, forHTTPHeaderField: "Content-Type")
            req.httpBody = data
            req.timeoutInterval = 60
            URLSession.shared.dataTask(with: req) { _, resp, _ in
                let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
                DispatchQueue.main.async { completion((200...299).contains(code)) }
            }.resume()
        }
    }

    private static func publicURL(_ bucket: String, _ path: String) -> String {
        "\(base)/storage/v1/object/public/\(bucket)/\(path)"
    }

    /// تصغير الصورة قبل الرفع (أطول ضلع 1600 بكسل)
    static func compressedJPEG(_ data: Data, maxSide: CGFloat = 1600) -> Data? {
        guard let img = UIImage(data: data) else { return nil }
        let scale = min(1, maxSide / max(img.size.width, img.size.height))
        let size = CGSize(width: img.size.width * scale, height: img.size.height * scale)
        let format = UIGraphicsImageRendererFormat(); format.scale = 1
        let out = UIGraphicsImageRenderer(size: size, format: format).image { _ in img.draw(in: CGRect(origin: .zero, size: size)) }
        return out.jpegData(compressionQuality: 0.75)
    }

    private static var stamp: Int { Int(Date().timeIntervalSince1970) }

    // MARK: - تحويل الصفوف

    private static func post(from d: [String: Any]) -> CommunityPost? {
        guard let id = d["id"] as? String, let author = d["author_id"] as? String else { return nil }
        return CommunityPost(
            id: id, authorId: author,
            authorName: d["author_name"] as? String ?? "",
            authorType: ExpertType(server: d["author_type"] as? String),
            authorAvatar: d["author_avatar"] as? String,
            kind: PostKind(server: d["kind"] as? String),
            title: d["title"] as? String ?? "",
            body: d["body"] as? String ?? "",
            videoURL: d["video_url"] as? String,
            imageURL: d["image_url"] as? String,
            likes: d["likes_count"] as? Int ?? 0,
            saves: d["saves_count"] as? Int ?? 0,
            liked: d["liked"] as? Bool ?? false,
            saved: d["saved"] as? Bool ?? false,
            followingAuthor: d["following"] as? Bool ?? false,
            createdAt: d["created_at"] as? String ?? "")
    }

    // MARK: - حالتي بالمجتمع

    static func fetchMe(completion: @escaping (CommunityMe?) -> Void) {
        guard let uid = me else { completion(nil); return }
        rest("GET", "profiles?id=eq.\(uid)&select=expert_type,expert_status,community_terms_accepted_at,hide_expert_card") { data, code in
            guard ok(code), let p = rows(data).first else { completion(nil); return }
            rest("GET", "expert_applications?user_id=eq.\(uid)&select=status,specialty,reject_reason,created_at&order=created_at.desc&limit=1") { aData, _ in
                let a = rows(aData).first
                var app: ExpertApplication?
                let expertType = p["expert_type"] as? String
                switch (expertType, p["expert_status"] as? String) {
                case (.some(let t), "active"):
                    app = ExpertApplication(status: .approved, type: ExpertType(server: t), rejectReason: nil, submittedAt: a?["created_at"] as? String)
                case (.some(let t), "suspended"):
                    app = ExpertApplication(status: .suspended, type: ExpertType(server: t), rejectReason: nil, submittedAt: nil)
                default:
                    if let a, let s = a["status"] as? String, s != "approved" {
                        app = ExpertApplication(status: ApplicationStatus(rawValue: s) ?? .notApplied,
                                                type: ExpertType(server: a["specialty"] as? String),
                                                rejectReason: a["reject_reason"] as? String,
                                                submittedAt: a["created_at"] as? String)
                    }
                }
                completion(CommunityMe(application: app,
                                       termsAccepted: p["community_terms_accepted_at"] as? String != nil,
                                       hideExpertCard: p["hide_expert_card"] as? Bool ?? false))
            }
        }
    }

    static func acceptTerms(completion: @escaping (Bool) -> Void) {
        guard let uid = me else { completion(false); return }
        let now = ISO8601DateFormatter().string(from: Date())
        rest("PATCH", "profiles?id=eq.\(uid)", body: ["community_terms_accepted_at": now], prefer: "return=minimal") { _, c in
            if ok(c) { AppAnalytics.log("community_terms_accepted") }
            completion(ok(c))
        }
    }

    static func setHideExpertCard(_ hide: Bool) {
        guard let uid = me else { return }
        rest("PATCH", "profiles?id=eq.\(uid)", body: ["hide_expert_card": hide], prefer: "return=minimal") { _, _ in }
    }

    // MARK: - المنشورات

    private static let feedSelect = "id,author_id,kind,title,body,image_url,video_url,likes_count,saves_count,created_at,author_name,author_type,author_avatar,liked,saved,following"

    static let feedPageSize = 20

    /// صفحة من الفيد (20 منشور). للصفحة الجاية منبعث آخر منشور ظاهر (keyset paging، نفس أندرويد)
    static func fetchFeed(filter: CommunityFilter, after last: CommunityPost? = nil,
                          completion: @escaping (Result<[CommunityPost], String>) -> Void) {
        var q = "community_feed?select=\(feedSelect)&order=created_at.desc,id.desc&limit=\(feedPageSize)"
        if let last {
            var allowed = CharacterSet.alphanumerics
            allowed.insert(charactersIn: "-._:")
            let t = last.createdAt.addingPercentEncoding(withAllowedCharacters: allowed) ?? last.createdAt
            q += "&or=(created_at.lt.\(t),and(created_at.eq.\(t),id.lt.\(last.id)))"
        }
        switch filter {
        case .all: break
        case .following: q += "&following=eq.true"
        case .tip, .article, .video: q += "&kind=eq.\(filter.rawValue)"
        }
        rest("GET", q) { data, code in
            ok(code) ? completion(.success(rows(data).compactMap(post(from:))))
                     : completion(.failure(L("community_load_failed")))
        }
    }

    static func fetchPosts(authorId: String, completion: @escaping ([CommunityPost]) -> Void) {
        rest("GET", "community_feed?select=\(feedSelect)&author_id=eq.\(authorId)&order=created_at.desc&limit=100") { data, _ in
            completion(rows(data).compactMap(post(from:)))
        }
    }

    static func fetchSaved(completion: @escaping ([CommunityPost]) -> Void) {
        rest("GET", "community_feed?select=\(feedSelect)&saved=eq.true&order=created_at.desc&limit=100") { data, _ in
            completion(rows(data).compactMap(post(from:)))
        }
    }

    static func isAllowedVideoURL(_ s: String) -> Bool {
        let t = s.trimmingCharacters(in: .whitespaces)
        return t.range(of: #"^https://(www\.|m\.)?(youtube\.com|youtu\.be|tiktok\.com|vm\.tiktok\.com)/\S+"#,
                       options: [.regularExpression, .caseInsensitive]) != nil
    }

    /// النتيجة: true إذا المنشور راح للمراجعة، false إذا نزل مباشرة
    static func createPost(kind: PostKind, title: String, body: String, videoURL: String?, imageData: Data?,
                           completion: @escaping (Result<Bool, String>) -> Void) {
        guard let uid = me else { completion(.failure(L("api_must_login_first"))); return }
        func insert(imageURL: String?) {
            var row: [String: Any] = ["author_id": uid, "kind": kind.rawValue, "title": title, "body": body]
            if let videoURL { row["video_url"] = videoURL }
            if let imageURL { row["image_url"] = imageURL }
            rest("POST", "community_posts?select=status", body: row, prefer: "return=representation") { data, code in
                guard ok(code) else { completion(.failure(message(data))); return }
                completion(.success((rows(data).first?["status"] as? String) == "pending_review"))
            }
        }
        if let imageData, let jpg = compressedJPEG(imageData) {
            let path = "\(uid)/posts/\(UUID().uuidString.lowercased()).jpg"
            upload(bucket: "community-media", path: path, data: jpg, mime: "image/jpeg") { done in
                done ? insert(imageURL: publicURL("community-media", path)) : completion(.failure(L("api_upload_image_failed2")))
            }
        } else {
            insert(imageURL: nil)
        }
    }

    /// منشوراتي مع حالتها (منشور / قيد المراجعة / مرفوض)، وكم واحد انقبل من أول 3
    static func fetchMyPosts(completion: @escaping ([MyPost], Int) -> Void) {
        guard let uid = me else { completion([], 0); return }
        rest("GET", "community_posts?author_id=eq.\(uid)&status=neq.deleted&select=id,author_id,kind,title,body,video_url,image_url,status,review_note,approved_at,likes_count,saves_count,created_at&order=created_at.desc") { data, _ in
            let list: [MyPost] = rows(data).compactMap { d in
                guard var p = post(from: d) else { return nil }
                p.authorName = ""
                return MyPost(post: p, status: MyPostStatus(server: d["status"] as? String),
                              reviewNote: d["review_note"] as? String,
                              approved: d["approved_at"] as? String != nil)
            }
            completion(list, list.filter(\.approved).count)
        }
    }

    static func updatePost(id: String, title: String, body: String, videoURL: String?, resend: Bool = false,
                           completion: @escaping (Bool) -> Void) {
        var row: [String: Any] = ["title": title, "body": body]
        if resend { row["status"] = "pending_review" }   // منشور مرفوض انعدّل وانبعت للمراجعة من جديد
        row["video_url"] = videoURL.map { $0 as Any } ?? NSNull()
        rest("PATCH", "community_posts?id=eq.\(id)", body: row, prefer: "return=minimal") { _, c in completion(ok(c)) }
    }

    /// الحذف عند صاحبة المنشور = حالة "deleted" (بيضل للإدارة بس)
    static func deletePost(postId: String, completion: @escaping (Bool) -> Void) {
        rest("PATCH", "community_posts?id=eq.\(postId)", body: ["status": "deleted"], prefer: "return=minimal") { _, c in completion(ok(c)) }
    }

    // MARK: - إعجاب، حفظ، متابعة، حظر

    private static func toggle(_ table: String, key: String, id: String, on: Bool, completion: @escaping (Bool) -> Void) {
        guard let uid = me else { completion(false); return }
        if on {
            rest("POST", table, body: [key: id, "user_id": uid], prefer: "return=minimal,resolution=ignore-duplicates") { _, c in
                completion(ok(c) || c == 409)
            }
        } else {
            rest("DELETE", "\(table)?\(key)=eq.\(id)&user_id=eq.\(uid)", prefer: "return=minimal") { _, c in completion(ok(c)) }
        }
    }

    static func setLike(postId: String, on: Bool, completion: @escaping (Bool) -> Void) {
        toggle("post_likes", key: "post_id", id: postId, on: on, completion: completion)
    }
    static func setSave(postId: String, on: Bool, completion: @escaping (Bool) -> Void) {
        toggle("post_saves", key: "post_id", id: postId, on: on, completion: completion)
    }
    static func follow(expertId: String, on: Bool, completion: @escaping (Bool) -> Void) {
        toggle("expert_follows", key: "expert_id", id: expertId, on: on) { done in
            if done && on { AppAnalytics.log("community_follow") }
            completion(done)
        }
    }
    static func block(expertId: String, on: Bool, completion: @escaping (Bool) -> Void) {
        toggle("user_blocks", key: "blocked_id", id: expertId, on: on) { done in
            // الحظر بيلغي المتابعة كمان
            if done && on { toggle("expert_follows", key: "expert_id", id: expertId, on: false) { _ in } }
            completion(done)
        }
    }

    /// المحظورين عندي (للشاشة بحسابي)
    static func fetchBlocked(completion: @escaping ([BlockedExpert]) -> Void) {
        guard let uid = me else { completion([]); return }
        rest("GET", "user_blocks?user_id=eq.\(uid)&select=blocked_id&order=created_at.desc") { data, _ in
            let ids = rows(data).compactMap { $0["blocked_id"] as? String }
            guard !ids.isEmpty else { completion([]); return }
            rest("GET", "community_experts?select=id,full_name&id=in.(\(ids.joined(separator: ",")))") { nData, _ in
                var names: [String: String] = [:]
                for r in rows(nData) { if let i = r["id"] as? String { names[i] = r["full_name"] as? String } }
                completion(ids.map { BlockedExpert(id: $0, name: names[$0] ?? L("community_unavailable_account")) })
            }
        }
    }

    // MARK: - البلاغات

    static func reportPost(postId: String, reason: ReportReason, completion: @escaping (Bool) -> Void) {
        guard let uid = me else { completion(false); return }
        rest("POST", "post_reports", body: ["post_id": postId, "reporter_id": uid, "reason": reason.rawValue], prefer: "return=minimal") { _, c in
            completion(ok(c) || c == 409)   // 409 = بلّغتي عنه قبل
        }
    }

    static func reportExpert(expertId: String, reason: ReportReason, completion: @escaping (Bool) -> Void) {
        guard let uid = me else { completion(false); return }
        rest("POST", "post_reports", body: ["expert_id": expertId, "reporter_id": uid, "reason": reason.rawValue], prefer: "return=minimal") { _, c in
            completion(ok(c) || c == 409)
        }
    }

    // MARK: - المختص

    static func fetchExpert(id: String, completion: @escaping (CommunityExpert?) -> Void) {
        guard let uid = me else { completion(nil); return }
        rest("GET", "community_experts?id=eq.\(id)&select=*") { data, _ in
            guard let d = rows(data).first else { completion(nil); return }
            rest("GET", "expert_follows?expert_id=eq.\(id)&user_id=eq.\(uid)&select=expert_id") { fData, _ in
                rest("GET", "community_feed?author_id=eq.\(id)&select=likes_count") { pData, _ in
                    let posts = rows(pData)
                    completion(CommunityExpert(
                        id: id,
                        name: d["full_name"] as? String ?? "",
                        type: ExpertType(server: d["expert_type"] as? String),
                        avatarURL: d["avatar_url"] as? String,
                        country: d["expert_country"] as? String ?? "",
                        years: d["expert_years"] as? Int,
                        focus: d["expert_focus"] as? String ?? "",
                        bio: d["expert_bio"] as? String ?? "",
                        followers: d["followers_count"] as? Int ?? 0,
                        postsCount: posts.count,
                        likesTotal: posts.reduce(0) { $0 + ($1["likes_count"] as? Int ?? 0) },
                        isFollowing: !rows(fData).isEmpty))
                }
            }
        }
    }

    // MARK: - طلب التوثيق

    static func submitApplication(name: String, type: ExpertType, country: String, years: Int?, focus: String, bio: String,
                                  photo: Data, certificate: PickedDocument, license: PickedDocument,
                                  completion: @escaping (Result<Void, String>) -> Void) {
        guard let uid = me else { completion(.failure(L("api_must_login_first"))); return }
        guard let jpg = compressedJPEG(photo, maxSide: 800) else { completion(.failure(L("api_upload_image_failed2"))); return }
        let t = stamp
        let photoPath = "\(uid)/avatar-\(t).jpg"
        let certPath = "\(uid)/certificate-\(t).\(certificate.ext)"
        let licPath = "\(uid)/license-\(t).\(license.ext)"
        upload(bucket: "community-media", path: photoPath, data: jpg, mime: "image/jpeg") { a in
            guard a else { completion(.failure(L("api_upload_image_failed2"))); return }
            upload(bucket: "expert-docs", path: certPath, data: certificate.data, mime: certificate.mime) { b in
                guard b else { completion(.failure(L("community_err_doc_upload"))); return }
                upload(bucket: "expert-docs", path: licPath, data: license.data, mime: license.mime) { c in
                    guard c else { completion(.failure(L("community_err_doc_upload"))); return }
                    let args: [String: Any] = [
                        "p_full_name": name, "p_specialty": type.rawValue, "p_country": country,
                        "p_years": years.map { $0 as Any } ?? NSNull(), "p_focus": focus, "p_bio": bio,
                        "p_photo_url": publicURL("community-media", photoPath),
                        "p_certificate_path": certPath, "p_license_path": licPath]
                    rest("POST", "rpc/submit_expert_application", body: args) { data, code in
                        ok(code) ? completion(.success(())) : completion(.failure(message(data)))
                    }
                }
            }
        }
    }

    // MARK: - ملفي المهني

    struct MyExpertProfile {
        var name: String
        var type: ExpertType
        var avatarURL: String?
        var pendingAvatarURL: String?
        var country: String
        var years: Int?
        var focus: String
        var bio: String
    }

    static func fetchMyExpertProfile(completion: @escaping (MyExpertProfile?) -> Void) {
        guard let uid = me else { completion(nil); return }
        rest("GET", "profiles?id=eq.\(uid)&select=full_name,avatar_url,pending_avatar_url,expert_type,expert_country,expert_years,expert_focus,expert_bio") { data, _ in
            guard let d = rows(data).first else { completion(nil); return }
            completion(MyExpertProfile(name: d["full_name"] as? String ?? "",
                                       type: ExpertType(server: d["expert_type"] as? String),
                                       avatarURL: d["avatar_url"] as? String,
                                       pendingAvatarURL: d["pending_avatar_url"] as? String,
                                       country: d["expert_country"] as? String ?? "",
                                       years: d["expert_years"] as? Int,
                                       focus: d["expert_focus"] as? String ?? "",
                                       bio: d["expert_bio"] as? String ?? ""))
        }
    }

    static func updateMyExpertProfile(country: String, years: Int?, focus: String, bio: String, newPhoto: Data?,
                                      completion: @escaping (Bool) -> Void) {
        guard let uid = me else { completion(false); return }
        func save(_ avatar: String?) {
            let args: [String: Any] = ["p_bio": bio, "p_focus": focus, "p_country": country,
                                       "p_years": years.map { $0 as Any } ?? NSNull(),
                                       "p_new_avatar_url": avatar.map { $0 as Any } ?? NSNull()]
            rest("POST", "rpc/update_expert_profile", body: args) { _, c in completion(ok(c)) }
        }
        if let newPhoto, let jpg = compressedJPEG(newPhoto, maxSide: 800) {
            let path = "\(uid)/avatar-\(stamp).jpg"
            upload(bucket: "community-media", path: path, data: jpg, mime: "image/jpeg") { done in
                done ? save(publicURL("community-media", path)) : completion(false)
            }
        } else { save(nil) }
    }

    // MARK: - محادثة الإدارة

    /// بيجيب محادثتي (وبيعملها إذا ما في)
    static func supportThread(completion: @escaping (String?, Int) -> Void) {
        guard let uid = me else { completion(nil, 0); return }
        rest("GET", "support_threads?user_id=eq.\(uid)&select=id,unread_user") { data, _ in
            if let t = rows(data).first, let id = t["id"] as? String {
                completion(id, t["unread_user"] as? Int ?? 0); return
            }
            rest("POST", "support_threads", body: ["user_id": uid], prefer: "return=representation") { cData, _ in
                completion(rows(cData).first?["id"] as? String, 0)
            }
        }
    }

    static func supportMessages(thread: String, completion: @escaping ([SupportMessage]) -> Void) {
        rest("GET", "support_messages?thread_id=eq.\(thread)&select=id,from_admin,body,created_at&order=created_at.asc&limit=300") { data, _ in
            completion(rows(data).compactMap { d in
                guard let id = d["id"] as? String else { return nil }
                return SupportMessage(id: id, fromAdmin: d["from_admin"] as? Bool ?? false,
                                      body: d["body"] as? String ?? "", createdAt: d["created_at"] as? String ?? "")
            })
        }
    }

    static func sendSupport(thread: String, text: String, completion: @escaping (Bool) -> Void) {
        guard let uid = me else { completion(false); return }
        rest("POST", "support_messages", body: ["thread_id": thread, "sender_id": uid, "body": text], prefer: "return=minimal") { _, c in
            completion(ok(c))
        }
    }

    static func markSupportRead(thread: String) {
        rest("POST", "rpc/support_mark_read", body: ["p_thread": thread]) { _, _ in }
    }
}

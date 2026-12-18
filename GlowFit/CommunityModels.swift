//
//  CommunityModels.swift
//  GlowFit
//
//  ميزة المجتمع: المختصين الموثّقين بينشروا نصائح ومقالات وفيديوهات،
//  والمستخدمات بيعجبوا ويحفظوا ويتابعوا ويبلّغوا ويحظروا.
//

import SwiftUI

// MARK: - ألوان المجتمع (من التصميم)

enum CommunityColors {
    static let card = Color(red: 26/255, green: 20/255, blue: 40/255)        // #1A1428
    static let border = Color(red: 44/255, green: 35/255, blue: 66/255)      // #2C2342
    static let chip = Color(red: 38/255, green: 29/255, blue: 56/255)        // #261D38
    static let selectedChip = Color(red: 42/255, green: 22/255, blue: 48/255) // #2A1630
    static let text = Color(red: 245/255, green: 240/255, blue: 250/255)     // #F5F0FA
    static let muted = Color(red: 185/255, green: 170/255, blue: 205/255)    // #B9AACD
    static let body = Color(red: 207/255, green: 195/255, blue: 222/255)     // #CFC3DE
    static let sheet = Color(red: 22/255, green: 18/255, blue: 31/255)       // #16121F
    static let pinkText = Color(red: 244/255, green: 114/255, blue: 182/255) // #F472B6
    static let success = Color(red: 134/255, green: 239/255, blue: 172/255)  // #86EFAC
}

// MARK: - نوع المختص (بيحدد الشارة)

enum ExpertType: String, CaseIterable, Identifiable {
    case derm, beauty, pharm, other
    var id: String { rawValue }

    init(server: String?) { self = ExpertType(rawValue: server ?? "") ?? .other }

    /// "طبيبة جلدية موثّقة"
    var badge: String { L("community_badge_\(rawValue)") }
    /// للاختيار بطلب التوثيق
    var applyLabel: String { L("community_kind_\(rawValue)") }
    var applyNote: String { L("community_kind_\(rawValue)_note") }

    var color: Color {
        switch self {
        case .derm: return Color(red: 147/255, green: 197/255, blue: 253/255)   // أزرق
        case .beauty: return Color(red: 249/255, green: 168/255, blue: 212/255) // وردي
        case .pharm: return CommunityColors.success                              // أخضر
        case .other: return CommunityColors.muted
        }
    }
}

// MARK: - نوع المنشور

enum PostKind: String, CaseIterable, Identifiable {
    case tip, article, video
    var id: String { rawValue }
    init(server: String?) { self = PostKind(rawValue: server ?? "") ?? .tip }
    var label: String { L("community_kind_post_\(rawValue)") }
    var filterLabel: String { L("community_filter_\(rawValue)") }
    var icon: String {
        switch self {
        case .tip: return "lightbulb"
        case .article: return "doc.text"
        case .video: return "play.circle"
        }
    }
    var tint: Color {
        switch self {
        case .tip: return Color(red: 251/255, green: 191/255, blue: 36/255)
        case .article: return ExpertType.derm.color
        case .video: return ExpertType.beauty.color
        }
    }
}

// MARK: - المختص

struct CommunityExpert: Identifiable, Equatable {
    let id: String
    var name: String
    var type: ExpertType
    var avatarURL: String?
    var country: String
    var years: Int?
    var focus: String
    var bio: String
    var followers: Int
    var postsCount: Int
    var likesTotal: Int
    var isFollowing: Bool

    var initial: String { String(name.replacingOccurrences(of: "د. ", with: "").prefix(1)) }
}

// MARK: - المنشور

struct CommunityPost: Identifiable, Hashable {
    let id: String
    let authorId: String
    var authorName: String
    var authorType: ExpertType
    var authorAvatar: String?
    var kind: PostKind
    var title: String
    var body: String
    var videoURL: String?
    var imageURL: String?
    var likes: Int
    var saves: Int
    var liked: Bool
    var saved: Bool
    var followingAuthor: Bool
    let createdAt: String

    var isMine: Bool { authorId == GlowFitAPI.currentUserId }
    var authorInitial: String { String(authorName.replacingOccurrences(of: "د. ", with: "").prefix(1)) }
    var timeAgo: String { GlowFitAPI.humanRelativeDate(createdAt) }
}

// MARK: - منشوراتي (للمختص): حالة كل منشور

enum MyPostStatus: String {
    case live, pending_review, rejected, hidden, auto_hidden
    init(server: String?) { self = MyPostStatus(rawValue: server ?? "") ?? .live }
    var label: String {
        switch self {
        case .live: return L("community_status_live")
        case .pending_review: return L("community_status_review")
        case .rejected: return L("community_status_rejected")
        case .hidden, .auto_hidden: return L("community_status_hidden")
        }
    }
    var color: Color {
        switch self {
        case .live: return CommunityColors.success
        case .pending_review: return Color(red: 251/255, green: 191/255, blue: 36/255)
        case .rejected, .hidden, .auto_hidden: return Color(red: 253/255, green: 164/255, blue: 175/255)
        }
    }
}

struct MyPost: Identifiable, Equatable {
    var post: CommunityPost
    var status: MyPostStatus
    var reviewNote: String?
    var approved: Bool
    var id: String { post.id }
}

/// كم منشور لازم ينقبل قبل ما تصير المنشورات تنزل مباشرة
let communityReviewQuota = 3

// MARK: - طلب التوثيق

enum ApplicationStatus: String {
    case notApplied, pending, approved, rejected, suspended
}

struct ExpertApplication: Equatable {
    var status: ApplicationStatus
    var type: ExpertType
    var rejectReason: String?
    var submittedAt: String?
}

/// حالة المستخدمة بالمجتمع (بتحدد شو بيطلع بأول صفحة المجتمع)
struct CommunityMe: Equatable {
    var application: ExpertApplication?
    var termsAccepted: Bool
    var hideExpertCard: Bool

    var isExpert: Bool { application?.status == .approved }
    var isPending: Bool { application?.status == .pending }
}

struct BlockedExpert: Identifiable, Equatable {
    let id: String
    let name: String
}

// MARK: - البلاغ

enum ReportReason: String, CaseIterable, Identifiable {
    case wrong_medical, selling, offensive, other
    var id: String { rawValue }
    var label: String { L("community_report_\(rawValue)") }
}

// MARK: - محادثة الإدارة

struct SupportMessage: Identifiable, Equatable {
    let id: String
    let fromAdmin: Bool
    let body: String
    let createdAt: String
}

// MARK: - فلتر صفحة المجتمع

enum CommunityFilter: String, CaseIterable, Identifiable {
    case all, following, tip, article, video
    var id: String { rawValue }
    var label: String { L("community_filter_\(rawValue)") }
}

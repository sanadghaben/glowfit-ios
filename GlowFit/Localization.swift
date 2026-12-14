import SwiftUI

/// نظام ترجمة — افتراضياً بيحدد اللغة تلقائياً حسب لغة الجهاز،
/// بس بيدعم كمان اختيار يدوي صريح من شاشة إعدادات اللغة (بيتفوّق على الكشف التلقائي).
enum AppLanguage {
    /// "auto" = اتبعي لغة الجهاز، "ar"/"en" = فرض لغة معيّنة يدوياً
    static var manualOverride: String {
        get { UserDefaults.standard.string(forKey: "gf_language_override") ?? "auto" }
        set { UserDefaults.standard.set(newValue, forKey: "gf_language_override") }
    }

    static var isArabic: Bool {
        switch manualOverride {
        case "ar": return true
        case "en": return false
        default:
            let code = Locale.preferredLanguages.first ?? "en"
            return code.hasPrefix("ar")
        }
    }

    static var layoutDirection: LayoutDirection {
        isArabic ? .rightToLeft : .leftToRight
    }

    static var locale: Locale {
        isArabic ? Locale(identifier: "ar") : Locale(identifier: "en")
    }

    /// سهم "الانتقال للأمام" (زي أسهم صفوف الإعدادات) — يسار بالعربي (RTL)، يمين بالإنجليزي (LTR)
    static var forwardChevron: String {
        isArabic ? "chevron.left" : "chevron.right"
    }
}

/// دالة الترجمة الأساسية — L("مفتاح") بترجع النص المناسب حسب لغة الجهاز
func L(_ key: String) -> String {
    let dict = AppLanguage.isArabic ? AppStrings.ar : AppStrings.en
    if let v = dict[key] { return v }
    return (AppLanguage.isArabic ? CommunityStrings.ar : CommunityStrings.en)[key] ?? key
}

/// امتداد بسيط عشان أي شاشة تطبّق الاتجاه الصحيح تلقائياً بسطر واحد بدل ما تثبّته يدوياً
extension View {
    func autoLayoutDirection() -> some View {
        self.environment(\.layoutDirection, AppLanguage.layoutDirection)
    }
}

/// قيم جاية من قاعدة البيانات بالعربي (فئة المنتج، نوع البشرة). ما منغيّر القيمة نفسها، بس منترجمها للعرض.
enum DataLabels {
    static func category(_ raw: String) -> String {
        switch raw {
        case "غسول": return L("category_cleanser")
        case "سيروم": return L("category_serum")
        case "مرطب": return L("category_moisturizer")
        case "واقي شمس": return L("category_sunscreen")
        case "قناع": return L("category_mask")
        default: return raw
        }
    }

    static func skinType(_ raw: String) -> String {
        let v = raw.trimmingCharacters(in: .whitespaces).lowercased()
        if v.contains("دهن") || v.contains("oily") { return L("skin_type_oily") }
        if v.contains("جاف") || v.contains("dry") { return L("skin_type_dry") }
        if v.contains("مختلط") || v.contains("combination") { return L("skin_type_combination") }
        if v.contains("عادي") || v.contains("normal") { return L("skin_type_normal") }
        if v.contains("حساس") || v.contains("sensitive") { return L("skin_type_sensitive") }
        return raw
    }

    /// قيم الفحص الثابتة (المسام، الحساسية، التصبغات) بتيجي من السيرفر بالعربي أو الإنجليزي.
    /// منعرضها بلغة التطبيق؛ أي وصف حر بضل زي ما هو.
    static func scanValue(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let v = raw.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ".،")))
        let key: String?
        switch v.lowercased() {
        case "غير ظاهرة", "غير ظاهر", "not visible", "minimal": key = "scan_value_not_visible"
        case "متوسطة", "متوسط", "medium", "moderate": key = "scan_value_medium"
        case "واسعة", "large", "enlarged": key = "scan_value_large"
        case "مرتفعة", "عالية", "high": key = "scan_value_high"
        case "خفيفة", "منخفضة", "mild", "low": key = "scan_value_mild"
        case "لا توجد", "لا يوجد", "none": key = "scan_value_none"
        case "لا توجد تصبغات بارزة", "لا توجد تصبغات", "no noticeable pigmentation", "no pigmentation": key = "scan_value_no_pigmentation"
        default: key = v.hasPrefix("لا توجد تصبغ") ? "scan_value_no_pigmentation" : nil
        }
        return key.map { L($0) } ?? raw
    }
}

/// نصوص قوالب الروتين بتنحفظ بالداتابيز باللغة اللي كانت شغالة وقت إنشاء الروتين.
/// هون منرجّع أي نص بيطابق قالب (عربي أو إنجليزي) للغة الحالية، والنص اللي كتبه المستخدم بضل زي ما هو.
enum RoutineTemplateText {
    private static let keys = [
        "routine_tpl_cleanse_title", "routine_tpl_cleanse_note_morning", "routine_tpl_cleanse_note_evening",
        "routine_tpl_treatment_title", "routine_tpl_treatment_note",
        "routine_tpl_moisturize_title", "routine_tpl_moisturize_note",
        "routine_tpl_moisturize_night_title", "routine_tpl_moisturize_night_note",
        "routine_tpl_sunscreen_title", "routine_tpl_sunscreen_note",
        "routine_morning_name", "routine_evening_name",
    ]

    private static let lookup: [String: String] = {
        var m: [String: String] = [:]
        for k in keys {
            if let a = AppStrings.ar[k] { m[a.trimmingCharacters(in: .whitespacesAndNewlines)] = k }
            if let e = AppStrings.en[k] { m[e.trimmingCharacters(in: .whitespacesAndNewlines)] = k }
        }
        return m
    }()

    static func localized(_ text: String?) -> String? {
        guard let text else { return nil }
        guard let key = lookup[text.trimmingCharacters(in: .whitespacesAndNewlines)] else { return text }
        return L(key)
    }
}

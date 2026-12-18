//
//  IngredientScannerModels.swift
//  GlowFit
//
//  ماسح المكونات — النماذج (النتيجة بتيجي من دالة ingredient-scan).
//

import SwiftUI

enum IngredientLevel {
    case good, neutral, caution, bad

    /// القيمة اللي بيرجعها الخادم: good / neutral / caution / bad
    init(server: String?) {
        switch server {
        case "good": self = .good
        case "caution": self = .caution
        case "bad": self = .bad
        default: self = .neutral
        }
    }

    var color: Color {
        switch self {
        case .good: return Color(red: 74/255, green: 222/255, blue: 128/255)
        case .neutral: return Color.white.opacity(0.5)
        case .caution: return Color(red: 251/255, green: 191/255, blue: 36/255)
        case .bad: return Color(red: 248/255, green: 113/255, blue: 113/255)
        }
    }
}

struct ScannedIngredient: Identifiable {
    let id = UUID()
    let name: String
    let explanation: String   // شرح بسيط للمكوّن (من الخادم، بلغة التطبيق)
    let level: IngredientLevel
}

struct IngredientConflict: Identifiable {
    let id = UUID()
    let first: String
    let second: String
    let note: String
}

enum ScanVerdict {
    case suitable, careful, unsuitable

    static func from(percent: Int) -> ScanVerdict {
        percent >= 80 ? .suitable : (percent >= 50 ? .careful : .unsuitable)
    }
    var titleKey: String {
        switch self {
        case .suitable: return "ingscan_verdict_suitable"
        case .careful: return "ingscan_verdict_careful"
        case .unsuitable: return "ingscan_verdict_unsuitable"
        }
    }
    var color: Color {
        switch self {
        case .suitable: return IngredientLevel.good.color
        case .careful: return IngredientLevel.caution.color
        case .unsuitable: return IngredientLevel.bad.color
        }
    }
}

struct IngredientScanResult {
    let percent: Int
    let ingredients: [ScannedIngredient]
    let conflicts: [IngredientConflict]
    let unclassified: [String]   // مكونات مش موجودة بجدولنا (ما دخلت بالنسبة)
    let skinTypeKnown: Bool      // إذا لا، النتيجة محسوبة على بشرة عادية
    let freeScanUsed: Bool       // هاي المسحة كانت المجانية لليوم
    var verdict: ScanVerdict { .from(percent: percent) }
}

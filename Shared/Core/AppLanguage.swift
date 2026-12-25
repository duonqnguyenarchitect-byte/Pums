import Foundation

/// Bảy ngôn ngữ của app, cũng dùng cho nói thành chữ, quét ảnh và dịch.
enum AppLanguage: String, CaseIterable, Identifiable {
    case vi, en, ko, ja, zh = "zh-Hans", es, th
    var id: String { rawValue }

    /// Tên viết bằng chính ngôn ngữ đó.
    var name: String {
        switch self {
        case .vi: "Tiếng Việt"
        case .en: "English"
        case .ko: "한국어"
        case .ja: "日本語"
        case .zh: "简体中文"
        case .es: "Español"
        case .th: "ไทย"
        }
    }

    /// Tên trong chỉ dẫn cho AI.
    var english: String {
        switch self {
        case .vi: "Vietnamese"
        case .en: "English"
        case .ko: "Korean"
        case .ja: "Japanese"
        case .zh: "Simplified Chinese"
        case .es: "Spanish"
        case .th: "Thai"
        }
    }

    var speechLocale: Locale {
        let id = switch self {
        case .vi: "vi-VN"
        case .en: "en-US"
        case .ko: "ko-KR"
        case .ja: "ja-JP"
        case .zh: "zh-CN"
        case .es: "es-ES"
        case .th: "th-TH"
        }
        return Locale(identifier: id)
    }

    /// Ngôn ngữ app đang hiển thị.
    static var current: AppLanguage {
        let code = Bundle.main.preferredLocalizations.first ?? "en"
        return allCases.first { code.hasPrefix($0.rawValue) } ?? (code.hasPrefix("zh") ? .zh : .en)
    }
}

import Foundation

/// LightTrace 只提供简体中文和英语。系统首选语言是中文时使用中文，其余语言统一回退到英语。
enum AppLanguage: String, Sendable {
    case chinese = "zh-Hans"
    case english = "en"

    static let preferenceKey = "lighttrace.language.preference"

    static var current: AppLanguage {
        if let rawValue = UserDefaults.standard.string(forKey: preferenceKey),
           let preference = AppLanguagePreference(rawValue: rawValue),
           preference != .system {
            return preference == .chinese ? .chinese : .english
        }
        return system
    }

    static var system: AppLanguage {
        let preferred = Locale.preferredLanguages.first?.lowercased() ?? "en"
        return preferred.hasPrefix("zh") ? .chinese : .english
    }

    var locale: Locale {
        Locale(identifier: self == .chinese ? "zh_Hans_CN" : "en_US")
    }

    /// 提示词里要求模型输出的语言名。不绑定具体服务商。
    var modelOutputName: String { self == .chinese ? "Simplified Chinese" : "English" }
}

/// 用户可覆盖 App 语言；“跟随系统”仍遵循中文系统用中文、其他系统用英语的规则。
enum AppLanguagePreference: String, CaseIterable, Identifiable {
    case system
    case chinese
    case english

    var id: String { rawValue }

    var resolvedLanguage: AppLanguage {
        switch self {
        case .system: AppLanguage.system
        case .chinese: .chinese
        case .english: .english
        }
    }

    var localizedName: String {
        switch self {
        case .system: L10n.text("跟随系统")
        case .chinese: "简体中文"
        case .english: "English"
        }
    }
}

/// 供错误信息、状态文字等非 LocalizedStringKey 场景使用。
enum L10n {
    private static let chineseBundle = localizedBundle(named: AppLanguage.chinese.rawValue)
    private static let englishBundle = localizedBundle(named: AppLanguage.english.rawValue)

    static func text(_ key: String) -> String {
        let bundle = AppLanguage.current == .chinese ? chineseBundle : englishBundle
        return bundle.localizedString(forKey: key, value: key, table: nil)
    }

    static func format(_ key: String, _ arguments: CVarArg...) -> String {
        String(format: text(key), locale: AppLanguage.current.locale, arguments: arguments)
    }

    private static func localizedBundle(named name: String) -> Bundle {
        guard let path = Bundle.main.path(forResource: name, ofType: "lproj"),
              let bundle = Bundle(path: path) else { return .main }
        return bundle
    }
}

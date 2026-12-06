import Foundation

enum AppLanguage: String, CaseIterable, Identifiable {
    case system
    case english = "en"
    case chinese = "zh-Hans"
    case traditionalChinese = "zh-Hant"
    case french = "fr"
    case russian = "ru"
    case spanish = "es"
    case japanese = "ja"
    case korean = "ko"

    var id: String { rawValue }
    private static let supported = allCases.filter { $0 != .system }

    func name(of option: AppLanguage) -> String {
        switch option {
        case .system: text("language.system")
        case .english: "English"
        case .chinese: "简体中文"
        case .traditionalChinese: "繁體中文"
        case .french: "Français"
        case .russian: "Русский"
        case .spanish: "Español"
        case .japanese: "日本語"
        case .korean: "한국어"
        }
    }

    var locale: Locale { Locale(identifier: resolved.rawValue) }

    private var resolved: AppLanguage {
        guard self == .system else { return self }
        return Self.preferred(for: Locale.preferredLanguages)
    }

    static func preferred(for preferences: [String]) -> AppLanguage {
        let preferred = Bundle.preferredLocalizations(
            from: supported.map(\.rawValue),
            forPreferences: preferences
        )
        return preferred.first.flatMap(Self.init(rawValue:)) ?? .english
    }

    func text(_ key: String, _ arguments: String...) -> String {
        resolve(InterfaceMessage(key, arguments: arguments))
    }

    func resolve(_ message: InterfaceMessage) -> String {
        let fallback = Self.bundles[.english]?.localizedString(forKey: message.key, value: nil, table: nil)
            ?? message.key
        let format = Self.bundles[resolved]?.localizedString(forKey: message.key, value: fallback, table: nil)
            ?? fallback
        guard !message.arguments.isEmpty else { return format }
        return String(format: format, locale: locale, arguments: message.arguments)
    }

    private static let bundles: [AppLanguage: Bundle] = Dictionary(uniqueKeysWithValues:
        supported.compactMap { language in
            let url = Bundle.main.url(forResource: language.rawValue, withExtension: "lproj")
                ?? Bundle.module.url(forResource: language.rawValue, withExtension: "lproj")
            guard let url, let bundle = Bundle(url: url) else { return nil }
            return (language, bundle)
        }
    )
}

struct InterfaceMessage: Equatable, ExpressibleByStringLiteral {
    let key: String
    let arguments: [String]

    init(_ key: String, arguments: [String]) {
        self.key = key
        self.arguments = arguments
    }

    init(stringLiteral value: String) {
        self.init(value, arguments: [])
    }
}

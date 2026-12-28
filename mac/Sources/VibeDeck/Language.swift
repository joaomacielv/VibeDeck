import Foundation

/// Interface language: US English by default, or the system language when the person chooses it.
/// Translations live in i18n/<code>.json, the same for Mac and Android.
enum AppLanguage: String, CaseIterable {
    case english = "en", system

    private static let key = "language"
    /// nil until the first choice.
    nonisolated static var choice: AppLanguage? { UserDefaults.standard.string(forKey: key).flatMap(AppLanguage.init) }

    nonisolated static let folder = Bundle.main.resourceURL?.appending(path: "i18n")
    nonisolated static func available(in dir: URL?) -> Set<String> {
        guard let dir, let f = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) else { return [] }
        return Set(f.filter { $0.pathExtension == "json" }.map { $0.deletingPathExtension().lastPathComponent })
    }
    nonisolated static func load(_ code: String, from dir: URL?) -> [String: String]? {
        dir.flatMap { try? Data(contentsOf: $0.appending(path: code + ".json")) }.flatMap { try? JSONDecoder().decode([String: String].self, from: $0) }
    }

    /// Language in use ("en" when there is no translation) and its texts.
    struct Current: Sendable { var code = "en", table: [String: String] = [:] }
    nonisolated(unsafe) private(set) static var current = resolve(choice ?? .english)

    /// Western digits in every language, as in the meters.
    nonisolated static var locale: Locale { Locale(identifier: current.code == "en" ? "en_US" : current.code == "pt" ? "pt_BR" : current.code + "@numbers=latn") }
    nonisolated static var rightToLeft: Bool { Locale.Language(identifier: current.code).characterDirection == .rightToLeft }

    /// Read from outside the app's preferences, which may be pinned to English. The -AppleLanguages argument is for testing.
    nonisolated static var systemTag: String {
        let arg = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)["AppleLanguages"] as? [String]
        let all = CFPreferencesCopyValue("AppleLanguages" as CFString, kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesAnyHost) as? [String]
        return arg?.first ?? all?.first ?? "en"
    }
    /// Translation that serves a system language: "pt-PT" → "pt", "zh-HK" → "zh-Hant". English when there is none.
    nonisolated static func match(_ tag: String, _ available: Set<String>) -> String {
        let l = Locale.Language(identifier: tag), base = l.languageCode?.identifier ?? "en"
        let script = Locale.Language(identifier: l.maximalIdentifier).script?.identifier ?? ""
        return available.contains("\(base)-\(script)") ? "\(base)-\(script)" : available.contains(base) ? base : "en"
    }
    /// The name of the system language, written in itself, and whether it is translated.
    nonisolated static var systemInfo: (name: String, translated: Bool) {
        let tag = systemTag
        return (Locale(identifier: tag).localizedString(forIdentifier: tag)?.localizedCapitalized ?? tag, tag.hasPrefix("en") || match(tag, available(in: folder)) != "en")
    }
    nonisolated static func resolve(_ l: AppLanguage) -> Current {
        guard l == .system else { return Current() }
        let code = match(systemTag, available(in: folder))
        return load(code, from: folder).map { Current(code: code, table: $0) } ?? Current()
    }

    static func choose(_ l: AppLanguage) {
        UserDefaults.standard.set(l.rawValue, forKey: key)
        current = resolve(l)
        applyToSystemMenus()
    }

    /// macOS's own menus and windows follow the choice from the next launch.
    static func applyToSystemMenus() {
        if choice == .system { UserDefaults.standard.removeObject(forKey: "AppleLanguages") } else { UserDefaults.standard.set(["en-US"], forKey: "AppleLanguages") }
    }

    /// For tests.
    static func preview(_ code: String, from dir: URL?) { current = Current(code: code, table: load(code, from: dir) ?? [:]) }
}

/// Interface text. English is the key; without a translation, the English itself is shown. {0}, {1}… take the values.
nonisolated func L(_ en: String, _ args: Any...) -> String {
    let s = AppLanguage.current.table[en] ?? en
    guard !args.isEmpty else { return s }
    var out = "", rest = Substring(s)
    while let a = rest.firstIndex(of: "{"), let b = rest[a...].firstIndex(of: "}") {
        out += rest[..<a]
        if let i = Int(rest[rest.index(after: a)..<b]), args.indices.contains(i) { out += "\(args[i])" } else { out += rest[a...b] }
        rest = rest[rest.index(after: b)...]
    }
    return out + rest
}

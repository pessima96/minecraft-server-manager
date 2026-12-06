import Foundation
import Observation

/// Язык интерфейса. Переключается на лету без перезапуска.
enum AppLanguage: String, CaseIterable, Identifiable {
    case system, ru, en
    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: return tr("Автоматически", "Automatic")
        case .ru: return "Русский"
        case .en: return "English"
        }
    }
}

@Observable
final class Localizer {
    static let shared = Localizer()

    private(set) var language: AppLanguage

    private init() {
        language = AppLanguage(rawValue: UserDefaults.standard.string(forKey: "appLanguage") ?? "") ?? .system
    }

    func setLanguage(_ lang: AppLanguage) {
        language = lang
        UserDefaults.standard.set(lang.rawValue, forKey: "appLanguage")
    }

    var isRussian: Bool {
        switch language {
        case .ru: return true
        case .en: return false
        case .system:
            // Русский — основной язык приложения; английский включается, только если система на английском.
            let first = Locale.preferredLanguages.first ?? "ru"
            return !first.hasPrefix("en")
        }
    }
}

/// Возвращает строку на текущем языке интерфейса.
@inline(__always)
func tr(_ ru: String, _ en: String) -> String {
    Localizer.shared.isRussian ? ru : en
}

/// Склонение для русских числительных: 1 игрок, 2 игрока, 5 игроков.
func plural(_ n: Int, _ one: String, _ few: String, _ many: String, en: String, enPlural: String) -> String {
    if !Localizer.shared.isRussian { return n == 1 ? en : enPlural }
    let mod10 = n % 10, mod100 = n % 100
    if mod10 == 1 && mod100 != 11 { return one }
    if (2...4).contains(mod10) && !(12...14).contains(mod100) { return few }
    return many
}

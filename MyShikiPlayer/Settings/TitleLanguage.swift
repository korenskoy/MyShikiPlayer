//
//  TitleLanguage.swift
//  MyShikiPlayer
//
//  Shared preference for anime display titles: Russian localization or the
//  original romanized title. Models keep both strings; views resolve them
//  through this helper so switching the preference never needs new data.
//

import Foundation

enum TitleLanguage: String, CaseIterable, Identifiable, Codable, Sendable {
    case russian
    case romaji

    var id: String { rawValue }

    var title: String {
        switch self {
        case .russian: return "Русские названия"
        case .romaji: return "Ромадзи"
        }
    }

    func resolve(russian: String?, romaji: String?) -> String {
        let russian = russian?.trimmedTitle
        let romaji = romaji?.trimmedTitle
        switch self {
        case .russian:
            return russian ?? romaji ?? ""
        case .romaji:
            return romaji ?? russian ?? ""
        }
    }

    func alternate(russian: String?, romaji: String?, primary: String) -> String? {
        let candidate = self == .russian ? romaji?.trimmedTitle : russian?.trimmedTitle
        guard let candidate,
              candidate.caseInsensitiveCompare(primary) != .orderedSame else { return nil }
        return candidate
    }

    static func matches(_ query: String, russian: String?, romaji: String?) -> Bool {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !needle.isEmpty else { return true }
        return [russian, romaji].contains { candidate in
            guard let candidate else { return false }
            let normalized = candidate.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            return normalized.contains(needle)
        }
    }
}

/// Model-side title pair used by cards, rows, history and calendar without
/// coupling those models to any global mutable preference.
protocol BilingualTitleModel {
    var titleRussian: String? { get }
    var titleRomaji: String? { get }
}

extension BilingualTitleModel {
    func displayTitle(for language: TitleLanguage) -> String {
        language.resolve(russian: titleRussian, romaji: titleRomaji)
    }

    func alternateTitle(for language: TitleLanguage) -> String? {
        let primary = displayTitle(for: language)
        return language.alternate(russian: titleRussian, romaji: titleRomaji, primary: primary)
    }

    func matchesTitle(_ query: String) -> Bool {
        TitleLanguage.matches(query, russian: titleRussian, romaji: titleRomaji)
    }
}

private extension String {
    var trimmedTitle: String? {
        let value = trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? nil : value
    }
}

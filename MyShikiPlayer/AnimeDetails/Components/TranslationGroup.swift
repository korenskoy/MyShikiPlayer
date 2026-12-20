import Foundation

extension Locale {
  // SwiftUI reports English for this app's Base localization even on a Russian Mac.
  static var translationMenu: Locale { Locale(identifier: Locale.preferredLanguages.first ?? "ru") }

  func translationLanguageName(_ language: String) -> String {
    switch language {
    case "unknown": return "Язык не указан"
    case "original": return "Язык оригинала"
    default: return localizedString(forLanguageCode: language) ?? language
    }
  }
}

struct TranslationGroup<Entry>: Identifiable {
  let id: String
  let title: String
  let entries: [Entry]

  static func grouped(
    _ entries: [Entry],
    by languageCode: (Entry) -> String,
    locale: Locale,
    sortedBy precedes: (Entry, Entry) -> Bool
  ) -> [Self] {
    let language = locale.language.languageCode?.identifier
    let groups = Dictionary(grouping: entries, by: languageCode).map { code, items in
      let name = locale.translationLanguageName(code)
      let title = name.prefix(1).uppercased(with: locale) + name.dropFirst()
      return Self(id: code, title: title, entries: items.sorted(by: precedes))
    }

    return groups.sorted { lhs, rhs in
      if lhs.id == rhs.id { return false }
      if lhs.id == language || rhs.id == "unknown" { return true }
      if rhs.id == language || lhs.id == "unknown" { return false }
      return lhs.title.compare(rhs.title, options: .caseInsensitive, locale: locale) == .orderedAscending
    }
  }
}

extension TranslationGroup where Entry == TranslationOption {
  static func grouped(
    _ options: [TranslationOption], provider: SourceProvider, locale: Locale, studio: String = "", kind: String = ""
  ) -> [Self] {
    let query = studio.trimmingCharacters(in: .whitespacesAndNewlines)
    let matches = options.filter {
      $0.provider == provider && (kind.isEmpty || $0.kind == kind)
        && (query.isEmpty || $0.title.localizedStandardContains(query))
    }

    return grouped(matches, by: \.language, locale: locale) { lhs, rhs in
      if (lhs.author == nil) != (rhs.author == nil) { return lhs.author != nil }

      let order = lhs.title.compare(rhs.title, options: [.caseInsensitive, .numeric], locale: locale)
      if order != .orderedSame { return order == .orderedAscending }
      if lhs.kind != rhs.kind { return lhs.kind < rhs.kind }
      if lhs.edition != rhs.edition { return (lhs.edition ?? "") < (rhs.edition ?? "") }
      return lhs.studioId < rhs.studioId
    }
  }
}

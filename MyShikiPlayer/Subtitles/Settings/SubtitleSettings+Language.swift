import Foundation

extension SubtitleSettings {
  // MARK: - Language resolution

  /// Returns the typed language for the current preferredLanguage, resolved against the system locale.
  /// Returns nil when the user has disabled automatic subtitle selection.
  var resolvedLanguage: SubtitleLanguage? {
    resolvedLanguage(locale: Locale.current)
  }

  /// Overload that accepts an explicit locale for testing.
  func resolvedLanguage(locale: Locale) -> SubtitleLanguage? {
    switch preferredLanguage {
    case .off:
      return nil
    case .subRu:
      return .ru
    case .subEn:
      return .en
    case .auto:
      let lang = locale.language.languageCode?.identifier ?? ""
      return lang == "ru" ? .ru : .en
    }
  }

  /// String API-token form, kept for callers that still need it.
  var resolvedAPILanguageFilter: String? {
    resolvedAPILanguageFilter(locale: Locale.current)
  }

  /// Overload that accepts an explicit locale for testing.
  func resolvedAPILanguageFilter(locale: Locale) -> String? {
    resolvedLanguage(locale: locale)?.apiToken
  }
}

import SwiftUI

// MARK: - Enums

enum SubtitlePreferredLanguage: String, CaseIterable, Codable, Sendable {
  case auto
  case subRu
  case subEn
  case off
}

enum SubtitleFontWeight: String, CaseIterable, Codable, Sendable {
  case regular
  case medium
  case semibold
  case bold
  case heavy

  var swiftUIWeight: Font.Weight {
    switch self {
    case .regular:  return .regular
    case .medium:   return .medium
    case .semibold: return .semibold
    case .bold:     return .bold
    case .heavy:    return .heavy
    }
  }
}

enum SubtitleBackgroundStyle: String, CaseIterable, Codable, Sendable {
  case none
  case shadow
  case box
}

extension SubtitleSettings {
  nonisolated static let availableFontFamilies: [String] = [
    "SF Pro Display",
    "SF Pro Text",
    "SF Pro Rounded",
    "SF Mono",
    "Helvetica Neue",
    "Avenir Next",
    "Menlo"
  ]
}

// MARK: - Defaults

enum SubtitleDefaults {
  static let preferredLanguage = SubtitlePreferredLanguage.auto
  static let useStudioStyle = true
  static let fontFamily = "SF Pro Display"
  static let fontSize: Double = 28
  static let fontWeight = SubtitleFontWeight.semibold
  static let textColorHex = "#FFFFFF"
  static let outlineColorHex = "#000000"
  static let outlineWidth: Double = 2.0
  static let shadowEnabled = true
  static let backgroundStyle = SubtitleBackgroundStyle.shadow
  static let backgroundOpacity: Double = 0.35
  static let verticalPosition: Double = 0.92
  static let maxLines = 3
}

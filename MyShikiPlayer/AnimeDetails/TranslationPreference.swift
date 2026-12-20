import Foundation

struct TranslationPreference: Equatable, Codable, Sendable {
  private static let prefix = "playback.translation."
  let provider: SourceProvider
  let studioId: Int?
  private let author: String?
  private let language: String?
  private let kind: String?
  private let edition: String?
  private let episodeType: String?

  init(_ option: TranslationOption) {
    provider = option.provider
    // Anime365 IDs identify a single episode's release, not a studio.
    studioId = provider == .kodik ? option.studioId : nil
    author = provider == .anime365 ? option.author : nil
    language = provider == .anime365 ? option.language : nil
    kind = provider == .anime365 ? option.kind : nil
    episodeType = option.episodeType
    edition = provider == .anime365 ? option.edition : nil
  }

  func match(in options: [TranslationOption]) -> TranslationOption? {
    if provider == .kodik {
      return options.first { $0.provider == .kodik && $0.studioId == studioId }
    }

    guard provider == .anime365, let author else { return nil }
    let matches = options.filter {
      $0.provider == .anime365 && $0.author == author && $0.language == language && $0.kind == kind
        && (episodeType == nil || $0.episodeType == episodeType)
        && (edition == nil || $0.edition == edition)
    }

    return matches.count == 1 ? matches.first : nil
  }

  func save(userId: Int?, animeId: Int, defaults: UserDefaults = .standard) {
    guard let userId, let data = try? JSONEncoder().encode(self) else { return }
    defaults.set(data, forKey: Self.key(userId, animeId))
  }

  static func load(userId: Int?, animeId: Int, defaults: UserDefaults = .standard) -> Self? {
    guard let userId, let data = defaults.data(forKey: key(userId, animeId)) else { return nil }
    return try? JSONDecoder().decode(Self.self, from: data)
  }

  static func clear(defaults: UserDefaults = .standard) {
    for key in defaults.dictionaryRepresentation().keys where key.hasPrefix(prefix) {
      defaults.removeObject(forKey: key)
    }
  }

  private static func key(_ userId: Int, _ animeId: Int) -> String {
    "\(prefix)\(userId).\(animeId)"
  }
}

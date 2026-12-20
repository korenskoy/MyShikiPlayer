import Foundation

/// Archive record IDs change between episodes. Keep just the preferred translation and host.
struct ShikicinemaPreference: Codable, Equatable {
  private static let prefix = "shikicinema.preference."
  let kind: String
  let language: String
  let author: String?
  let host: String

  init(_ entry: ShikicinemaEntry) {
    kind = entry.kind
    language = entry.language
    author = entry.author
    host = entry.host
  }

  func matches(_ entry: ShikicinemaEntry) -> Bool {
    self == Self(entry)
  }

  static func load(userId: Int?, animeId: Int, defaults: UserDefaults = .standard) -> Self? {
    guard let userId, let data = defaults.data(forKey: key(userId, animeId)) else { return nil }
    return try? JSONDecoder().decode(Self.self, from: data)
  }

  static func open(
    _ entry: ShikicinemaEntry,
    userId: Int?,
    animeId: Int,
    defaults: UserDefaults = .standard,
    using openURL: (URL) -> Bool
  ) -> Bool {
    guard let url = ShikicinemaEntry.supportedURL(entry.url.absoluteString), openURL(url) else { return false }

    Self(entry).save(userId: userId, animeId: animeId, defaults: defaults)
    return true
  }

  func save(userId: Int?, animeId: Int, defaults: UserDefaults = .standard) {
    guard let userId, let data = try? JSONEncoder().encode(self) else { return }
    defaults.set(data, forKey: Self.key(userId, animeId))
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

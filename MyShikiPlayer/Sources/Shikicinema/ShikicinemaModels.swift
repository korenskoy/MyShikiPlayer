import Foundation

struct ShikicinemaPage: Sendable {
  let entries: [ShikicinemaEntry]
  let nextOffset: Int?
  let unsupportedCount: Int
}

struct ShikicinemaEntry: Identifiable, Hashable, Sendable {
  let id: Int
  let url: URL
  let kind: String
  let language: String
  let author: String?
  var edition: String?
  var episodeType: String?
  var host: String { url.host ?? "" }
  var anime365TranslationId: Int? { Self.translationId(in: url.absoluteString) }

  // Old archive records use HTTP. Only the numeric ID goes to the official HTTPS API.
  static func translationId(in raw: String) -> Int? {
    guard let match = raw.wholeMatch(of: #/https?://smotret-anime\.org/translations/embed/([1-9][0-9]{0,18})/#) else { return nil }
    return Int(match.1)
  }

  // The archive accepts user submissions. Match entire embed URLs, including permitted query parameters.
  private static let playerURLs: [Regex<Substring>] = [
    #/https://www\.anilibria\.tv/public/iframe\.php\?id=[1-9][0-9]*&e=[1-9][0-9]*/#,
    #/https://video\.sibnet\.ru/shell\.php\?videoid=[0-9]+/#,
    #/https://ok\.ru/videoembed/[0-9]+(?:\?nochat=[01])?/#,
    #/https://vk\.com/video_ext\.php\?oid=-?[0-9]+&id=[0-9]+&hash=[a-fA-F0-9]{16}(?:&hd=[0-9])?/#,
    #/https://ebd\.cda\.pl/620x395/[0-9]+[a-f0-9]*/#,
    #/https://my\.mail\.ru/video/embed/[0-9]+/#,
    #/https://smotret-anime\.org/translations/embed/[0-9]+/#,
    #/https://sovetromantica\.com/embed/episode_[0-9]+_[0-9]+-(?:subtitles|dubbed)/#,
    #/https://dzen\.ru/embed/[a-zA-Z0-9_-]+(?:\?from_block=[a-zA-Z0-9_-]+&from=[a-zA-Z0-9_-]+&mute=[01]&autoplay=[01]&tv=[01])?/#,
  ]

  static func supportedURL(_ raw: String, episode: Int? = nil) -> URL? {
    guard raw.utf8.count <= 1024, playerURLs.contains(where: { raw.wholeMatch(of: $0) != nil }) else { return nil }
    if let episode, raw.hasPrefix("https://www.anilibria.tv/"), !raw.hasSuffix("&e=\(episode)") { return nil }

    return URL(string: raw)
  }
}

struct ShikicinemaRow: Decodable {
  struct Fields: Decodable {
    let id: Int
    let animeId: Int
    let episode: Int
    let url: String
    let kind: String
    let language: String?
    let author: String?
    let quality: String?

    var entry: ShikicinemaEntry? {
      let nativeId = ShikicinemaEntry.translationId(in: url)
      guard let url = nativeId == nil ? ShikicinemaEntry.supportedURL(url, episode: episode) : URL(string: url) else { return nil }

      let author = author?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
      let kind = kind.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
      guard ["озвучка", "субтитры", "оригинал"].contains(kind) else { return nil }

      let code = language?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
      let aliases = ["russian": "ru", "english": "en", "ua": "uk", "": "unknown"]
      let edition = quality?.uppercased().trimmingCharacters(in: .whitespacesAndNewlines)

      return ShikicinemaEntry(
        id: id,
        url: url,
        kind: kind,
        language: aliases[code] ?? code,
        author: author.isEmpty ? nil : author,
        edition: edition.flatMap { ["TV", "WEB", "BD", "DVD", "VHS"].contains($0) ? $0 : nil }
      )
    }
  }

  let fields: Fields?

  // A malformed row must not discard the rest of the page.
  init(from decoder: Decoder) {
    fields = try? Fields(from: decoder)
  }
}

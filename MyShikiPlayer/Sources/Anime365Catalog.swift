import Foundation

struct Anime365Catalog {
  struct Series: Sendable {
    let id: Int
    let episodes: [Int: Anime365EpisodeSummary]
    let numbers: Set<Int>
    let count: Int

    init(id: Int, episodes: [Anime365EpisodeSummary]) {
      var index: [Int: Anime365EpisodeSummary] = [:]
      var ambiguous = Set<Int>()
      for item in episodes where item.isPlayable {
        guard let number = item.episodeInt.flatMap(Int.init(exactly:)), (1...10_000).contains(number) else { continue }

        if let previous = index[number] {
          if previous.isSpecial == item.isSpecial {
            if previous.id != item.id { ambiguous.insert(number) }
            continue
          }
          if item.isSpecial { continue }
          ambiguous.remove(number)
        }

        index[number] = item
      }
      for number in ambiguous { index[number] = nil }

      self.id = id
      self.episodes = index
      numbers = Set(index.keys)
      count = numbers.max() ?? 0
    }
  }

  struct Episode: Sendable {
    let count: Int
    let entries: [ShikicinemaEntry]
    var numbers: Set<Int>?
    var seriesId: Int?
    var episodeType: String?
    var translations: [Anime365Translation] = []
  }

  static let host = "https://smotret-anime.org"
  private static let publicSession = Anime365PlaybackClient.privateSession()
  let session: URLSession?

  func episodes(animeId: Int) async throws -> Series? {
    let series: [Anime365Series] = try await metadata("series/?myAnimeListId=\(animeId)&fields=id,myAnimeListId,episodes")
    guard let match = series.first(where: { $0.myAnimeListId == animeId && $0.id > 0 }) else { return nil }
    guard let episodes = match.episodes else { throw URLError(.cannotParseResponse) }

    return Series(id: match.id, episodes: episodes)
  }

  func episode(_ number: Int, in series: Series) async throws -> Episode {
    guard let summary = series.episodes[number] else {
      return Episode(count: series.count, entries: [], numbers: series.numbers)
    }

    let id = summary.id
    let detail: Anime365EpisodeDetail = try await metadata("episodes/\(id)?fields=id,translations")
    guard detail.id == id else { throw URLError(.cannotParseResponse) }

    let entries = detail.translations.compactMap { translation -> ShikicinemaEntry? in
      guard var entry = translation.videoEntry else { return nil }

      entry.episodeType = summary.episodeType
      return entry
    }

    return Episode(
      count: series.count, entries: entries, numbers: series.numbers,
      seriesId: series.id, episodeType: summary.episodeType, translations: detail.translations
    )
  }

  func metadata<Value: Decodable>(_ path: String) async throws -> Value {
    try Task.checkCancellation()
    guard let url = URL(string: "\(Self.host)/api/\(path)") else { throw PlayerError.noStreamFound }
    let request = URLRequest(url: url, timeoutInterval: 10)
    let transport = session ?? Self.publicSession
    let (data, response) = try await transport.boundedData(for: request, limit: 2 * 1024 * 1024)
    try Task.checkCancellation()
    guard let http = response as? HTTPURLResponse, http.url == url, http.statusCode == 200 else {
      throw PlayerError.sourceUnavailable("Anime365")
    }

    return try JSONDecoder().decode(Anime365DataEnvelope<Value>.self, from: data).value
  }
}

extension Anime365EpisodeSummary {
  var isSpecial: Bool { episodeType == "special" || episodeType == "tv_special" }

  var isPlayable: Bool {
    id > 0 && isActive == 1 && ["tv", "movie", "ova", "ona", "special", "tv_special"].contains(episodeType)
  }
}

extension Anime365Translation {
  var author: String { authorsSummary?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "" }

  var videoEntry: ShikicinemaEntry? {
    guard isActive == 1, id > 0,
          let url = URL(string: "\(Anime365Catalog.host)/translations/embed/\(id)") else { return nil }

    let kind: String
    switch typeKind.lowercased() {
    case "voice", "voiceoth": kind = "озвучка"
    case "sub", "suboth": kind = "субтитры"
    case "raw": kind = "оригинал"
    default: return nil
    }

    let language = typeLang?.lowercased() ?? ""
    return ShikicinemaEntry(
      id: id, url: url, kind: kind, language: ["", "er"].contains(language) ? "unknown" : language,
      author: author.isEmpty ? nil : author, edition: qualityType?.uppercased()
    )
  }
}

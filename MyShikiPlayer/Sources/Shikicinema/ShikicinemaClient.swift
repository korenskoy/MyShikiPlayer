import Foundation

enum ShikicinemaError: Error, Equatable {
  case httpStatus(Int)
}

/// One client per title view. Only successful responses live for the lifetime of the view.
actor ShikicinemaClient {
  private struct Episode: Hashable {
    let animeId: Int
    let episode: Int?
  }

  private static let archive = Anime365PlaybackClient.privateSession()

  private let session: URLSession
  private var lengths: [Int: Int] = [:]
  private var pages: [URL: ShikicinemaPage] = [:]
  private var seen: [Episode: Set<Int>] = [:]
  private var viewers: [UUID: Episode] = [:]
  var viewerCount: Int { viewers.count }
  private var videoSeries: [Int: Task<Anime365Catalog.Series?, Error>] = [:]
  private var videoEpisodes: [Episode: Task<Anime365Catalog.Episode, Error>] = [:]

  init(session: URLSession? = nil) {
    self.session = session ?? Self.archive
  }

  /// Fetch only the series index while Shikimori determines the next unwatched episode.
  func preloadSeries(animeId: Int) async {
    guard animeId > 0 else { return }
    _ = try? await sharedVideo(for: Episode(animeId: animeId, episode: nil))
  }

  func anime365(animeId: Int, episode: Int) async throws -> Anime365Catalog.Episode? {
    guard animeId > 0, episode > 0 else { throw URLError(.badURL) }

    return try await sharedVideo(for: Episode(animeId: animeId, episode: episode))
  }

  private func sharedVideo(for key: Episode) async throws -> Anime365Catalog.Episode? {
    try Task.checkCancellation()
    let viewer = UUID()
    viewers[viewer] = key
    defer { viewers[viewer] = nil }

    return try await withTaskCancellationHandler {
      do {
        let result = try await video(for: key)
        try Task.checkCancellation()
        return result
      } catch {
        try Task.checkCancellation()
        throw error
      }
    } onCancel: {
      Task { await self.cancel(viewer) }
    }
  }

  private func cancel(_ viewer: UUID) {
    guard let key = viewers.removeValue(forKey: viewer) else { return }

    if !viewers.values.contains(key) {
      videoEpisodes.removeValue(forKey: key)?.cancel()
    }
    if !viewers.values.contains(where: { $0.animeId == key.animeId }) {
      videoSeries.removeValue(forKey: key.animeId)?.cancel()
    }
  }

  private func video(for key: Episode) async throws -> Anime365Catalog.Episode? {
    let animeId = key.animeId
    let catalog = Anime365Catalog(session: session)
    if videoSeries[animeId] == nil {
      videoSeries[animeId] = Task {
        do {
          return try await catalog.episodes(animeId: animeId)
        } catch {
          if !Task.isCancelled { videoSeries[animeId] = nil }
          throw error
        }
      }
    }

    let series = try await videoSeries[animeId]?.value
    try Task.checkCancellation()
    guard let series, let episode = key.episode else { return nil }

    if videoEpisodes[key] == nil {
      videoEpisodes[key] = Task {
        do {
          return try await catalog.episode(episode, in: series)
        } catch {
          if !Task.isCancelled { videoEpisodes[key] = nil }
          throw error
        }
      }
    }

    return try await videoEpisodes[key]?.value
  }

  func length(animeId: Int) async throws -> Int {
    struct Count: Decodable { let length: Int }

    guard animeId > 0 else { throw URLError(.badURL) }
    if let length = lengths[animeId] { return length }

    let url = try endpoint("\(animeId)/length")
    let result: Count = try await request(url)
    guard result.length >= 0 else { throw URLError(.cannotParseResponse) }

    lengths[animeId] = result.length
    return result.length
  }

  func page(animeId: Int, episode: Int, offset: Int) async throws -> ShikicinemaPage {
    let limit = 100
    guard animeId > 0, episode > 0, offset >= 0, offset <= Int.max - limit else { throw URLError(.badURL) }

    let url = try endpoint("\(animeId)?episode=\(episode)&limit=\(limit)&offset=\(offset)")
    if let page = pages[url] { return page }

    let rows: [ShikicinemaRow] = try await request(url)
    if let page = pages[url] { return page }

    let fields = rows.compactMap(\.fields).filter {
      $0.id > 0 && $0.animeId == animeId && $0.episode == episode && !$0.url.isEmpty
    }
    guard rows.isEmpty || !fields.isEmpty else { throw URLError(.cannotParseResponse) }

    let key = Episode(animeId: animeId, episode: episode)
    let fresh = fields.filter { seen[key, default: []].insert($0.id).inserted }
    let entries = fresh.compactMap(\.entry)
    let result = ShikicinemaPage(
      entries: entries,
      nextOffset: rows.count == limit && !fresh.isEmpty ? offset + limit : nil,
      unsupportedCount: fresh.count - entries.count
    )
    pages[url] = result
    return result
  }

  private func endpoint(_ suffix: String) throws -> URL {
    guard let url = URL(string: "https://smarthard.net/api/shikivideos/\(suffix)") else { throw URLError(.badURL) }
    return url
  }

  private func request<Value: Decodable>(_ url: URL) async throws -> Value {
    try Task.checkCancellation()
    var request = URLRequest(url: url, timeoutInterval: 12)
    request.setValue("application/json", forHTTPHeaderField: "Accept")
    let (data, response) = try await session.boundedData(for: request, limit: 1024 * 1024)
    try Task.checkCancellation()

    guard let http = response as? HTTPURLResponse, http.url == url else { throw URLError(.badServerResponse) }
    guard http.statusCode == 200 else { throw ShikicinemaError.httpStatus(http.statusCode) }

    let decoder = JSONDecoder()
    decoder.keyDecodingStrategy = .convertFromSnakeCase
    return try decoder.decode(Value.self, from: data)
  }
}

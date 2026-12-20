import Foundation
import Testing
@testable import MyShikiPlayer

struct ShikicinemaClientTests {
  private func response(_ request: URLRequest, _ data: Data, status: Int = 200) throws -> (HTTPURLResponse, Data) {
    let url = try #require(request.url)
    let http = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)
    return (try #require(http), data)
  }

  @Test func lengthAndTranslationsArePublicAndCached() async throws {
    let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
      .appendingPathComponent("Fixtures/shikicinema_page.json")
    let data = try Data(contentsOf: file)
    var requests: [URLRequest] = []
    let session = MockURLSession.make { request in
      requests.append(request)
      let isLength = request.url?.lastPathComponent == "length"
      return try response(request, isLength ? Data(#"{"length":26}"#.utf8) : data)
    }
    let client = ShikicinemaClient(session: session)

    for _ in 1...2 {
      let count = try await client.length(animeId: 42)
      #expect(count == 26)

      let page = try await client.page(animeId: 42, episode: 7, offset: 0)
      #expect(page.nextOffset == nil)
      #expect(page.unsupportedCount == 2)
      #expect(page.entries.map(\.id) == [1, 2])
      #expect(page.entries.map(\.author) == ["Дубляж", nil])
      #expect(page.entries.map(\.edition) == ["BD", nil])
      #expect(page.entries.map(\.kind) == ["озвучка", "субтитры"])
      #expect(page.entries.map(\.language) == ["ru", "ru"])
    }

    #expect(requests.compactMap { $0.url?.absoluteString } == [
      "https://smarthard.net/api/shikivideos/42/length",
      "https://smarthard.net/api/shikivideos/42?episode=7&limit=100&offset=0",
    ])

    for request in requests {
      #expect(request.httpMethod == "GET")
      #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
      #expect(request.value(forHTTPHeaderField: "Cookie") == nil)
    }
  }

  @Test func anime365FindsActiveTranslationsWithoutArchiveOrLogin() async throws {
    var paths: [String] = []
    let session = MockURLSession.make { request in
      let url = try #require(request.url)
      paths.append(url.path)
      #expect(url.host == "smotret-anime.org")
      #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
      #expect(url.query?.contains("access_token") != true)
      let body: String
      if url.path == "/api/series" {
        #expect(url.query?.contains("myAnimeListId=42") == true)
        body = """
          {"data":[{"id":8,"myAnimeListId":42,"episodes":[
            {"id":9,"episodeType":"special","episodeInt":1,"isActive":1},
            {"id":10,"episodeType":"preview","episodeInt":1,"isActive":1},
            {"id":11,"episodeType":"tv","episodeInt":"1","isActive":1},
            {"id":12,"episodeType":"tv","episodeInt":2,"isActive":0},
            {"id":14,"episodeType":"tv","episodeInt":0,"isActive":1},
            {"id":15,"episodeType":"tv","episodeInt":3.5,"isActive":1},
            {"id":16,"episodeType":"preview","episodeInt":4,"isActive":1},
            {"id":13,"episodeType":"tv","episodeInt":3,"isActive":1}
          ]}]}
          """
      } else {
        body = """
          {"data":{"id":11,"translations":[
            {"id":1,"type":"voiceRu","typeKind":"voice","typeLang":"ru","isActive":1,"authorsSummary":" Studio ","qualityType":"bd"},
            {"id":2,"type":"subEn","typeKind":"sub","typeLang":"en","isActive":1},
            {"id":3,"type":"raw","typeKind":"raw","typeLang":"ja","isActive":1},
            {"id":4,"type":"raw","typeKind":"raw","typeLang":"ja","isActive":0}
          ]}}
          """
      }

      return try response(request, Data(body.utf8))
    }

    let client = ShikicinemaClient(session: session)
    let first = try await client.anime365(animeId: 42, episode: 1)
    let second = try await client.anime365(animeId: 42, episode: 2)
    #expect(first?.count == 3)
    #expect(first?.numbers == [1, 3])
    #expect(second?.numbers == [1, 3])
    #expect(first?.entries.map(\.anime365TranslationId) == [1, 2, 3])
    #expect(first?.entries.map(\.kind) == ["озвучка", "субтитры", "оригинал"])
    #expect(first?.entries.first?.edition == "BD")
    #expect(first?.entries.first?.author == "Studio")
    #expect(second?.entries.isEmpty == true)
    #expect(paths == ["/api/series", "/api/episodes/11"])
  }

  @Test func anime365IgnoresMismatchedTitle() async throws {
    let session = MockURLSession.make { request in
      try response(request, Data(#"{"data":[{"id":8,"myAnimeListId":43,"episodes":[]}]}"#.utf8))
    }
    let result = try await ShikicinemaClient(session: session).anime365(animeId: 42, episode: 1)
    #expect(result == nil)
  }

  @Test func rawRowCountAdvancesOffsetAndRepeatedPageStops() async throws {
    let row = #"{"id":1,"anime_id":42,"episode":1,"kind":"оригинал","url":"https://ok.ru/videoembed/7"}"#
    let rows = Array(repeating: row, count: 100).joined(separator: ",")
    let session = MockURLSession.make { try response($0, Data("[\(rows)]".utf8)) }
    let client = ShikicinemaClient(session: session)
    let first = try await client.page(animeId: 42, episode: 1, offset: 0)
    #expect(first.entries.map(\.id) == [1])
    #expect(first.nextOffset == 100)

    let repeated = try await client.page(animeId: 42, episode: 1, offset: 100)
    #expect(repeated.entries.isEmpty)
    #expect(repeated.nextOffset == nil)
  }

  @Test func unsupportedLinksStillAllowAnotherPage() async throws {
    let row = #"{"id":1,"anime_id":42,"episode":1,"kind":"оригинал","url":"https://unknown.example/7"}"#
    let rows = Array(repeating: row, count: 100).joined(separator: ",")
    let session = MockURLSession.make { try response($0, Data("[\(rows)]".utf8)) }
    let client = ShikicinemaClient(session: session)

    let first = try await client.page(animeId: 42, episode: 1, offset: 0)
    #expect(first.entries.isEmpty)
    #expect(first.unsupportedCount == 1)
    #expect(first.nextOffset == 100)

    let repeated = try await client.page(animeId: 42, episode: 1, offset: 100)
    #expect(repeated.nextOffset == nil)
  }

  @Test func errorsAreNotCachedAsEmptyResults() async throws {
    let session = MockURLSession.make()
    let client = ShikicinemaClient(session: session)

    session.mshpMockHandler = { try response($0, Data(), status: 429) }
    await #expect(throws: ShikicinemaError.httpStatus(429)) {
      try await client.page(animeId: 42, episode: 1, offset: 0)
    }

    session.mshpMockHandler = { try response($0, Data("[{},null]".utf8)) }
    await #expect(throws: URLError(.cannotParseResponse)) {
      try await client.page(animeId: 42, episode: 1, offset: 0)
    }

    session.mshpMockHandler = { _ in throw URLError(.timedOut) }
    await #expect {
      try await client.page(animeId: 42, episode: 1, offset: 0)
    } throws: { error in
      (error as? URLError)?.code == .timedOut
    }

    session.mshpMockHandler = { try response($0, Data("[]".utf8)) }
    let empty = try await client.page(animeId: 42, episode: 1, offset: 0)
    #expect(empty.entries.isEmpty)
    #expect(empty.nextOffset == nil)
    #expect(empty.unsupportedCount == 0)
  }

  @Test func rejectsOversizeBodyAndChangedResponseURL() async {
    let session = MockURLSession.make { try response($0, Data(count: 1024 * 1024 + 1)) }
    let client = ShikicinemaClient(session: session)
    await #expect(throws: BoundedResponseError.self) {
      try await client.length(animeId: 42)
    }

    session.mshpMockHandler = { _ in
      let other = try #require(URL(string: "https://other.invalid/"))
      return try response(URLRequest(url: other), Data(#"{"length":12}"#.utf8))
    }
    await #expect(throws: URLError(.badServerResponse)) {
      try await client.length(animeId: 42)
    }
  }

  @Test func cancelledRequestNeverStarts() async {
    let session = MockURLSession.make { _ in
      Issue.record("Cancelled task reached the transport")
      throw URLError(.cancelled)
    }
    let client = ShikicinemaClient(session: session)
    let task = Task {
      withUnsafeCurrentTask { $0?.cancel() }
      return try await client.page(animeId: 42, episode: 1, offset: 0)
    }

    await #expect(throws: CancellationError.self) { try await task.value }
  }

  @Test func oldAnime365RecordOnlySuppliesNumericID() async throws {
    let raw = "http://smotret-anime.org/translations/embed/45"
    let row = #"{"id":123,"anime_id":42,"episode":1,"kind":"субтитры","url":"\#(raw)"}"#
    let session = MockURLSession.make { try response($0, Data("[\(row)]".utf8)) }
    let page = try await ShikicinemaClient(session: session).page(animeId: 42, episode: 1, offset: 0)
    let entry = try #require(page.entries.first)
    #expect(entry.anime365TranslationId == 45)
    #expect(ShikicinemaEntry.supportedURL(raw) == nil)
    #expect(ShikicinemaEntry.translationId(in: raw + "?x=42") == nil)
    #expect(ShikicinemaEntry.translationId(in: "https://smotret-anime.org.example.org/translations/embed/45") == nil)
  }

  @Test func allowsOnlyExpectedPlayerURLs() {
    for value in [
      "https://www.anilibria.tv/public/iframe.php?id=92&e=7",
      "https://video.sibnet.ru/shell.php?videoid=100",
      "https://vk.com/video_ext.php?oid=-42&id=512&hash=0123456789abcdef",
      "https://my.mail.ru/video/embed/7",
      "https://ebd.cda.pl/620x395/123456ab",
      "https://ok.ru/videoembed/7",
      "https://smotret-anime.org/translations/embed/7",
      "https://dzen.ru/embed/abc_123",
      "https://sovetromantica.com/embed/episode_12_7-subtitles",
    ] {
      #expect(ShikicinemaEntry.supportedURL(value, episode: 7)?.absoluteString == value)
    }

    for value in [
      "https://www.anilibria.tv/public/iframe.php?id=92&e=9",
      "https://www.anilibria.tv/public/iframe.php?id=0&e=7",
      "https://www.anilibria.tv/public/iframe.php?id=92&e=7&e=7",
      "http://ok.ru/videoembed/7",
      "https://ok.ru.invalid/videoembed/7",
      "https://name@ok.ru/videoembed/7",
      "https://ok.ru:8443/videoembed/7",
      "https://ok.ru/other/7",
      "https://ok.ru/videoembed/7?next=https://other.invalid",
      "https://ok.ru/videoembed/7%2F8",
      "https://vk.com/video_ext.php?oid=7&id=4&hash=abcd&token=value",
      "file:///example",
    ] {
      #expect(ShikicinemaEntry.supportedURL(value, episode: 7) == nil)
    }
  }
}

extension ShikicinemaClientTests {
  private var videoSeries: Data {
    Data("""
      {"data":[{"id":8,"myAnimeListId":42,"episodes":[
        {"id":11,"episodeType":"tv","episodeInt":1,"isActive":1},
        {"id":12,"episodeType":"tv","episodeInt":2,"isActive":1}
      ]}]}
      """.utf8)
  }

  @Test func anime365SharesCatalogAndEpisodeRequests() async throws {
    let lock = NSLock()
    var paths: [String] = []
    let session = MockURLSession.make { request in
      let url = try #require(request.url)
      lock.withLock { paths.append(url.path) }
      if url.path == "/api/series" { return try response(request, videoSeries) }

      let id = try #require(Int(url.lastPathComponent))
      return try response(request, Data(#"{"data":{"id":\#(id),"translations":[]}}"#.utf8))
    }

    let client = ShikicinemaClient(session: session)
    await client.preloadSeries(animeId: 42)
    #expect(paths == ["/api/series"])
    try await withThrowingTaskGroup(of: Anime365Catalog.Episode?.self) { group in
      for episode in [1, 2, 1, 2] {
        group.addTask { try await client.anime365(animeId: 42, episode: episode) }
      }

      for try await result in group {
        #expect(result?.numbers == [1, 2])
      }
    }

    _ = try await client.anime365(animeId: 42, episode: 1)
    #expect(paths.sorted() == ["/api/episodes/11", "/api/episodes/12", "/api/series"])
  }

  @Test func anime365RetriesOnlyTheFailedRequest() async throws {
    var paths: [String] = []
    let session = MockURLSession.make { request in
      let path = try #require(request.url?.path)
      paths.append(path)
      if paths.count == 1 || paths.count == 3 { throw URLError(.timedOut) }
      if path == "/api/series" { return try response(request, videoSeries) }

      return try response(request, Data(#"{"data":{"id":11,"translations":[]}}"#.utf8))
    }

    let client = ShikicinemaClient(session: session)
    for _ in 0..<2 {
      await #expect(throws: URLError.self) { try await client.anime365(animeId: 42, episode: 1) }
    }

    let result = try await client.anime365(animeId: 42, episode: 1)
    #expect(result?.count == 2)
    #expect(paths == ["/api/series", "/api/series", "/api/episodes/11", "/api/episodes/11"])
  }

  @Test func cancelledViewerDoesNotCancelSharedEpisode() async throws {
    let (started, signal) = AsyncStream<Void>.makeStream()
    let gate = DispatchSemaphore(value: 0)
    var requests = 0
    let session = MockURLSession.make { request in
      if request.url?.path == "/api/series" { return try response(request, videoSeries) }

      requests += 1
      signal.finish()
      guard gate.wait(timeout: .now() + 3) == .success else { throw URLError(.timedOut) }
      return try response(request, Data(#"{"data":{"id":11,"translations":[]}}"#.utf8))
    }

    let client = ShikicinemaClient(session: session)
    let first = Task {
      defer { signal.finish() }
      return try await client.anime365(animeId: 42, episode: 1)
    }
    var iterator = started.makeAsyncIterator()
    _ = await iterator.next()
    let second = Task { try await client.anime365(animeId: 42, episode: 1) }
    // A scheduled task does not become a viewer until it enters the actor.
    let deadline = ContinuousClock.now + .seconds(2)
    while await client.viewerCount < 2, ContinuousClock.now < deadline { await Task.yield() }
    #expect(await client.viewerCount == 2)
    first.cancel()
    gate.signal()

    await #expect(throws: CancellationError.self) { try await first.value }
    let remaining = try await second.value
    #expect(remaining?.count == 2)
    #expect(requests == 1)
  }
}

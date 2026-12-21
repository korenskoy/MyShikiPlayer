//
//  SearchEntityTests.swift
//  MyShikiPlayerTests
//

import XCTest
@testable import MyShikiPlayer

@MainActor
final class SearchEntityTests: XCTestCase {
  private let configuration = ShikimoriConfiguration.testing(
    apiBaseURL: URL(string: "https://api.test")!
  )

  func testRESTClientSearchEndpointsUseURLQueryItems() async throws {
    let log = SearchRequestLog()
    let session = MockURLSession.make { request in
      log.record(request)
      let payload = Data("""
      [{"id":501,"name":"Jet Black","russian":"Джет Блэк"}]
      """.utf8)
      return (searchResponse(request), payload)
    }
    let client = ShikimoriRESTClient(configuration: configuration, session: session)

    let characters = try await client.searchCharacters(query: "Jet Black")
    let people = try await client.searchPeople(query: "Ishizuka")

    XCTAssertEqual(characters.map(\.id), [501])
    XCTAssertEqual(characters.first?.russian, "Джет Блэк")
    XCTAssertEqual(people.map(\.id), [501])
    let requests = log.entries()
    XCTAssertEqual(requests.map(\.path), ["/api/characters/search", "/api/people/search"])
    XCTAssertEqual(requests.map(\.search), ["Jet Black", "Ishizuka"])
    XCTAssertTrue(requests.allSatisfy { $0.method == "GET" })
  }

  func testRESTClientMangaAndRanobeSearchEndpointsUseQueryItemsAndDecode() async throws {
    let log = SearchRequestLog()
    let session = MockURLSession.make { request in
      log.record(request)
      switch request.url?.path {
      case "/api/mangas":
        return (searchResponse(request), Data("""
        [{"id":2,"name":"Berserk","russian":"Берсерк",
          "url":"https://evil.example/mangas/2-berserk",
          "kind":"manga","volumes":41,"chapters":364}]
        """.utf8))
      case "/api/ranobe":
        return (searchResponse(request), Data("""
        [{"id":21479,"name":"Sword Art Online","russian":"Мастера меча онлайн",
          "url":"https://evil.example/ranobe/z21479-sword-art-online",
          "kind":"light_novel","volumes":0,"chapters":50}]
        """.utf8))
      default:
        return (searchResponse(request, status: 404), Data("[]".utf8))
      }
    }
    let client = ShikimoriRESTClient(configuration: configuration, session: session)

    let manga = try await client.searchManga(query: "Berserk")
    let ranobe = try await client.searchRanobe(query: "Sword Art Online")

    XCTAssertEqual(manga.map(\.id), [2])
    XCTAssertEqual(manga.first?.displayTitle(for: .russian), "Берсерк")
    XCTAssertEqual(manga.first?.kind, "manga")
    XCTAssertEqual(manga.first?.volumes, 41)
    XCTAssertEqual(manga.first?.chapters, 364)
    XCTAssertEqual(ranobe.map(\.id), [21479])
    XCTAssertEqual(ranobe.first?.kind, "light_novel")
    XCTAssertEqual(ranobe.first?.chapters, 50)
    XCTAssertEqual(ranobe.first?.volumes, 0)
    let requests = log.entries()
    XCTAssertEqual(requests.map(\.path), ["/api/mangas", "/api/ranobe"])
    XCTAssertEqual(requests.map(\.search), ["Berserk", "Sword Art Online"])
    XCTAssertEqual(requests.map(\.limit), ["50", "50"])
    XCTAssertEqual(requests.map(\.censored), ["true", "true"])
    XCTAssertTrue(requests.allSatisfy { $0.method == "GET" })
  }

  func testCanonicalRanobePathKeepsOnlyMatchingIdentifier() {
    for source in ["/ranobe/z21479-sword-art-online", "/ranobe/z21479"] {
      XCTAssertEqual(ShikimoriMangaKind.path(kind: "novel", id: 21479, source: source), "/ranobe/z21479")
    }

    for source in ["/ranobe/z214790", "//another.host/ranobe/z21479", "/ranobe/z21479/other", "/mangas/z21479"] {
      XCTAssertEqual(ShikimoriMangaKind.path(kind: "novel", id: 21479, source: source), "/ranobe/21479")
    }
  }

  func testMangaAndRanobeMetadataAndSafePublicURLs() {
    let mirror = ShikimoriConfiguration.testing(
      oauthBaseURL: URL(string: "https://shikimori.one")!
    )
    let manga = MangaREST(
      id: 2, name: "Berserk", russian: "Берсерк", image: nil,
      url: "https://evil.example/mangas/2-berserk", kind: "manga", volumes: 41, chapters: 364
    )
    XCTAssertEqual(manga.displayTitle(for: .russian), "Берсерк")
    XCTAssertEqual(manga.displayTitle(for: .romaji), "Berserk")
    XCTAssertEqual(manga.typeLabel(fallback: "Манга"), "Манга")
    XCTAssertEqual(manga.metaText(fallbackType: "Манга"), "Манга · Глав: 364 · Томов: 41")
    XCTAssertEqual(
      manga.publicURL(configuration: mirror)?.absoluteString,
      "https://shikimori.one/mangas/2"
    )

    let ranobe = MangaREST(
      id: 21479, name: "Sword Art Online", russian: "Мастера меча онлайн", image: nil,
      url: "https://evil.example/ranobe/z21479", kind: "light_novel", volumes: 0, chapters: 50
    )
    XCTAssertEqual(ranobe.typeLabel(fallback: "Манга"), "Ранобэ")
    XCTAssertEqual(ranobe.metaText(fallbackType: "Манга"), "Ранобэ · Глав: 50")
    XCTAssertEqual(
      ranobe.publicURL(configuration: mirror)?.absoluteString,
      "https://shikimori.one/ranobe/21479"
    )

    let novel = MangaREST(
      id: 10, name: "Novel", russian: nil, image: nil,
      url: nil, kind: "novel", volumes: 0, chapters: 0
    )
    XCTAssertNil(novel.countsLabel)
    XCTAssertEqual(novel.metaText(fallbackType: "Манга"), "Ранобэ")
    XCTAssertEqual(
      novel.publicURL(configuration: mirror)?.absoluteString,
      "https://shikimori.one/ranobe/10"
    )

    let invalidID = MangaREST(
      id: 0, name: "Invalid", russian: nil, image: nil,
      url: nil, kind: "manga", volumes: nil, chapters: nil
    )
    XCTAssertNil(invalidID.publicURL(configuration: mirror))

    let untrusted = ShikimoriConfiguration.testing(
      oauthBaseURL: URL(string: "https://evil.example")!
    )
    XCTAssertNil(manga.publicURL(configuration: untrusted))
  }
}

// MARK: - Search state

extension SearchEntityTests {
  func testSearchViewModelDoesNotRequestEmptyQueryAndDebounces() async {
    let gate = SearchDebounceGate()
    var calls: [(mode: SearchMode, query: String)] = []
    let person = SearchEntityItem.person(AnimeRolePersonREST(
      id: 501, name: "Jet Black", russian: "Джет Блэк", image: nil, url: nil
    ))
    let model = SearchEntityViewModel(
      debounce: .milliseconds(300),
      sleep: { _ in await gate.wait() },
      fetcher: { mode, query, _ in
        calls.append((mode, query))
        return [person, person]
      }
    )

    await model.search(mode: .characters, query: "   ", configuration: configuration)
    XCTAssertTrue(calls.isEmpty)
    XCTAssertEqual(model.state, .idle)

    await model.search(mode: .anime, query: "Naruto", configuration: configuration)
    XCTAssertTrue(calls.isEmpty)

    let task = Task {
      await model.search(mode: .characters, query: " Jet Black ", configuration: configuration)
    }
    await gate.waitUntilEntered()
    XCTAssertTrue(calls.isEmpty)
    XCTAssertEqual(model.state, .loading)

    gate.open()
    await task.value
    XCTAssertEqual(calls.count, 1)
    XCTAssertEqual(calls.first?.mode, .characters)
    XCTAssertEqual(calls.first?.query, "Jet Black")
    XCTAssertEqual(model.state, .loaded)
    XCTAssertEqual(model.items.map(\.id), [501])
    XCTAssertEqual(model.items.count, 1)
  }

  func testSearchViewModelIgnoresStaleModeAndQueryResponsesAndCancellation() async {
    let firstStarted = expectation(description: "Character search started")
    let secondStarted = expectation(description: "People search started")
    let canceledStarted = expectation(description: "Canceled search started")
    var pending: [String: CheckedContinuation<[SearchEntityItem], Error>] = [:]
    let jet = SearchEntityItem.person(AnimeRolePersonREST(
      id: 501, name: "Jet Black", russian: nil, image: nil, url: nil
    ))
    let ishizuka = SearchEntityItem.person(AnimeRolePersonREST(
      id: 357, name: "Ishizuka", russian: nil, image: nil, url: nil
    ))
    let model = SearchEntityViewModel(
      debounce: .zero,
      fetcher: { mode, query, _ in
        if mode == .characters, query == "Jet" { firstStarted.fulfill() }
        if mode == .people, query == "Ishizuka" { secondStarted.fulfill() }
        if mode == .characters, query == "Cancel" { canceledStarted.fulfill() }
        return try await withCheckedThrowingContinuation { continuation in
          pending["\(mode.rawValue):\(query)"] = continuation
        }
      }
    )

    let first = Task {
      await model.search(mode: .characters, query: "Jet", configuration: configuration)
    }
    await fulfillment(of: [firstStarted], timeout: 2)
    let second = Task {
      await model.search(mode: .people, query: "Ishizuka", configuration: configuration)
    }
    await fulfillment(of: [secondStarted], timeout: 2)

    pending["people:Ishizuka"]?.resume(returning: [ishizuka])
    await second.value
    XCTAssertEqual(model.state, .loaded)
    XCTAssertEqual(model.items.map(\.id), [357])

    pending["characters:Jet"]?.resume(returning: [jet])
    await first.value
    XCTAssertEqual(model.state, .loaded)
    XCTAssertEqual(model.items.map(\.id), [357])

    let canceled = Task {
      await model.search(mode: .characters, query: "Cancel", configuration: configuration)
    }
    await fulfillment(of: [canceledStarted], timeout: 2)
    canceled.cancel()
    pending["characters:Cancel"]?.resume(returning: [jet])
    await canceled.value
    XCTAssertEqual(model.state, .idle)
    XCTAssertTrue(model.items.isEmpty)
  }

  func testSearchViewModelReportsErrorEmptyAndRetries() async {
    var callCount = 0
    let person = SearchEntityItem.person(AnimeRolePersonREST(
      id: 501, name: "Jet Black", russian: "Джет Блэк", image: nil, url: nil
    ))
    let model = SearchEntityViewModel(
      debounce: .zero,
      fetcher: { mode, query, _ in
        callCount += 1
        if callCount == 1 { throw URLError(.notConnectedToInternet) }
        if mode == .people, query == "Nobody" { return [] }
        return [person]
      }
    )

    await model.search(mode: .characters, query: "Jet", configuration: configuration)
    guard case .failed = model.state else {
      return XCTFail("Expected failed search state")
    }
    XCTAssertTrue(model.items.isEmpty)

    await model.search(mode: .characters, query: "Jet", configuration: configuration)
    XCTAssertEqual(model.state, .loaded)
    XCTAssertEqual(model.items.map(\.id), [501])

    await model.search(mode: .people, query: "Nobody", configuration: configuration)
    XCTAssertEqual(model.state, .loaded)
    XCTAssertTrue(model.items.isEmpty)
    XCTAssertEqual(callCount, 3)
  }

  func testSearchViewModelSupportsMangaAndRanobeModes() async {
    var calls: [(mode: SearchMode, query: String)] = []
    let manga = MangaREST(
      id: 2, name: "Berserk", russian: "Берсерк", image: nil,
      url: nil, kind: "manga", volumes: 41, chapters: 364
    )
    let ranobe = MangaREST(
      id: 21479, name: "Sword Art Online", russian: "Мастера меча онлайн", image: nil,
      url: nil, kind: "light_novel", volumes: 0, chapters: 50
    )
    let model = SearchEntityViewModel(
      debounce: .zero,
      fetcher: { mode, query, _ in
        calls.append((mode, query))
        switch mode {
        case .manga: return [.manga(manga)]
        case .ranobe: return [.manga(ranobe)]
        default: return []
        }
      }
    )

    await model.search(mode: .manga, query: "Berserk", configuration: configuration)
    XCTAssertEqual(model.state, .loaded)
    XCTAssertEqual(model.items.map(\.id), [2])

    await model.search(mode: .ranobe, query: "Sword Art Online", configuration: configuration)
    XCTAssertEqual(model.state, .loaded)
    XCTAssertEqual(model.items.map(\.id), [21479])
    XCTAssertEqual(calls.map(\.mode), [.manga, .ranobe])
    XCTAssertEqual(calls.map(\.query), ["Berserk", "Sword Art Online"])
  }
}

private func searchResponse(_ request: URLRequest, status: Int = 200) -> HTTPURLResponse {
  HTTPURLResponse(
    url: request.url!, statusCode: status, httpVersion: nil,
    headerFields: ["Content-Type": "application/json"]
  )!
}

private final class SearchRequestLog: @unchecked Sendable {
  private let lock = NSLock()
  struct Entry {
    let method: String
    let path: String
    let search: String
    let limit: String
    let censored: String
  }

  private var recorded: [Entry] = []

  func record(_ request: URLRequest) {
    guard let url = request.url else { return }
    let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
    func value(_ name: String) -> String {
      items.first { $0.name == name }?.value ?? ""
    }
    lock.lock()
    recorded.append(Entry(
      method: request.httpMethod ?? "",
      path: url.path,
      search: value("search"),
      limit: value("limit"),
      censored: value("censored")
    ))
    lock.unlock()
  }

  func entries() -> [Entry] {
    lock.lock()
    defer { lock.unlock() }
    return recorded
  }
}

@MainActor
private final class SearchDebounceGate {
  private var waiters: [CheckedContinuation<Void, Never>] = []
  private var observers: [CheckedContinuation<Void, Never>] = []
  private var isOpen = false

  func wait() async {
    if isOpen { return }
    await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
      waiters.append(continuation)
      observers.forEach { $0.resume() }
      observers.removeAll()
    }
  }

  func waitUntilEntered() async {
    if !waiters.isEmpty { return }
    await withCheckedContinuation { observers.append($0) }
  }

  func open() {
    isOpen = true
    waiters.forEach { $0.resume() }
    waiters.removeAll()
  }
}

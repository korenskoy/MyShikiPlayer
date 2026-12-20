import XCTest
@testable import MyShikiPlayer

@MainActor
final class ShikicinemaSheetTests: XCTestCase {
  func testLatePageCannotReplaceNewEpisode() async {
    let requestStarted = expectation(description: "Episode 2 loading")
    var pending: CheckedContinuation<ShikicinemaPage, Never>?
    let client = ArchiveMock { episode, _ in
      if episode == 2 {
        return await withCheckedContinuation {
          pending = $0
          requestStarted.fulfill()
        }
      }

      return Self.page([Self.entry(episode)])
    }
    let model = ShikicinemaSelection(animeId: 7, initialEpisode: 2, episodeCount: 5, client: client)

    let earlier = Task { await model.load() }
    await fulfillment(of: [requestStarted], timeout: 2)
    model.selectEpisode(3)
    await model.load()
    pending?.resume(returning: Self.page([Self.entry(2)]))
    await earlier.value

    XCTAssertEqual(model.entries.map(\.id), [3])
    XCTAssertEqual(model.phase, .ready)
    XCTAssertEqual(client.lengthCalls, 0)
  }

  func testFailedPaginationKeepsResultsAndRetriesSameOffset() async {
    var offsets: [Int] = []
    let client = ArchiveMock { episode, offset in
      offsets.append(offset)
      if offsets.count == 2 { throw URLError(.timedOut) }
      return Self.page([Self.entry(episode + offset)], next: offset == 0 ? 100 : nil)
    }
    let model = ShikicinemaSelection(animeId: 7, initialEpisode: 1, episodeCount: 3, client: client)
    await model.load()
    model.loadMoreOrRetry()
    await model.load()

    XCTAssertEqual(model.phase, .failed)
    XCTAssertEqual(model.entries.map(\.id), [1])
    model.loadMoreOrRetry()
    await model.load()
    XCTAssertEqual(model.entries.map(\.id), [1, 101])
    XCTAssertNil(model.nextOffset)

    model.selectEpisode(2)
    XCTAssertTrue(model.entries.isEmpty)
    await model.load()
    XCTAssertEqual(offsets, [0, 100, 100, 0])
    XCTAssertEqual(model.entries.map(\.id), [2])
  }

  func testCompletedMovieDefaultsToEpisodeOne() async {
    let client = ArchiveMock { episode, _ in Self.page([Self.entry(episode)]) }
    let model = ShikicinemaSelection(animeId: 7, initialEpisode: 2, episodeCount: 1, client: client)
    await model.load()

    XCTAssertEqual(model.entries.map(\.id), [1])
    XCTAssertEqual(client.lengthCalls, 0)
  }

  func testMissingLengthDoesNotDelayEveryEpisode() async {
    let client = ArchiveMock { episode, _ in Self.page([Self.entry(episode)]) }
    client.lengthError = URLError(.timedOut)
    let model = ShikicinemaSelection(animeId: 7, initialEpisode: 1, episodeCount: nil, client: client)
    await model.load()
    model.selectEpisode(2)
    await model.load()

    XCTAssertEqual(model.entries.map(\.id), [2])
    XCTAssertEqual(client.lengthCalls, 1)
  }

  func testArchiveLimitDoesNotSilentlySelectAnotherEpisode() async {
    let client = ArchiveMock { episode, _ in
      XCTAssertEqual(episode, 2)
      return Self.page([Self.entry(episode)])
    }
    let model = ShikicinemaSelection(animeId: 7, initialEpisode: 9, episodeCount: nil, client: client)
    await model.load()

    XCTAssertEqual(model.episode, 9)
    XCTAssertEqual(model.episodeCount, 3)
    XCTAssertTrue(model.entries.isEmpty)
    model.selectEpisode(2)
    await model.load()
    XCTAssertEqual(model.entries.map(\.id), [2])
    XCTAssertEqual(client.lengthCalls, 1)
  }

  func testUnsupportedPageCanLoadMoreAndEmptyStatesDiffer() async {
    let client = ArchiveMock { episode, offset in
      if episode == 2 { return Self.page([]) }
      if offset == 0 { return ShikicinemaPage(entries: [], nextOffset: 100, unsupportedCount: 100) }
      return Self.page([Self.entry(1)])
    }
    let model = ShikicinemaSelection(animeId: 7, initialEpisode: 1, episodeCount: 3, client: client)
    await model.load()
    XCTAssertEqual(model.emptyMessage, "Нет поддерживаемых ссылок")
    model.loadMoreOrRetry()
    await model.load()

    model.kind = "субтитры"
    XCTAssertTrue(model.groups.isEmpty)
    XCTAssertEqual(model.emptyMessage, "Нет переводов выбранного вида")
    model.selectEpisode(2)
    await model.load()
    XCTAssertEqual(model.emptyMessage, "Нет переводов этой серии")
  }

  func testGroupingPrioritizesPreferredHostAndKeepsAnonymousEntriesSeparate() async {
    let preferred = Self.entry(4, host: "ok.ru")
    let client = ArchiveMock { _, _ in
      Self.page([
        Self.entry(1, author: nil), Self.entry(2), Self.entry(3, author: nil), preferred,
        Self.entry(5, language: "en"), Self.entry(6, kind: "субтитры")
      ])
    }
    let model = ShikicinemaSelection(
      animeId: 7, initialEpisode: 1, episodeCount: 5, client: client, preferred: ShikicinemaPreference(preferred)
    )
    await model.load()

    XCTAssertEqual(model.groups.map { $0.value.map(\.id) }, [[4, 2], [1], [3], [5], [6]])
    model.kind = "субтитры"
    XCTAssertEqual(model.groups.first?.value.map(\.id), [6])
  }

  func testOnlySuccessfulOpenChangesPreferredTranslationAcrossEpisodes() async {
    let client = ArchiveMock { episode, _ in
      Self.page([Self.entry(episode * 10), Self.entry(episode * 10 + 1, host: "ok.ru")])
    }
    let model = ShikicinemaSelection(animeId: 7, initialEpisode: 1, episodeCount: 5, client: client)
    await model.load()
    XCTAssertTrue(model.open(model.entries[1]) { _ in true })
    model.selectEpisode(2)
    await model.load()

    XCTAssertEqual(model.groups.first?.value.first?.id, 21)
    XCTAssertFalse(model.open(model.entries[0]) { _ in false })
    model.selectEpisode(1)
    await model.load()
    XCTAssertEqual(model.groups.first?.value.first?.id, 11)
  }

  func testCatalogWorksWhenArchiveIsEmptyOrFails() async {
    let client = ArchiveMock { _, _ in throw URLError(.timedOut) }
    client.video = { number in Anime365Catalog.Episode(count: 5, entries: [Self.video(number)]) }
    let model = ShikicinemaSelection(animeId: 7, initialEpisode: 1, episodeCount: nil, client: client)
    await model.loadVideo()
    await model.load()
    XCTAssertEqual(model.phase, .failed)
    XCTAssertEqual(model.videoOptions.map(\.id), [1])
    XCTAssertEqual(model.episodeCount, 5)

    model.selectEpisode(5)
    await model.load()
    await model.loadVideo()
    XCTAssertEqual(model.phase, .ready)
    XCTAssertEqual(model.videoOptions.map(\.id), [5])
  }

  func testTitleStaysVisibleWhenEpisodeIsMissingAndArchiveIsEmpty() async {
    let client = ArchiveMock { _, _ in
      XCTFail("No pages in the archive")
      return Self.page([])
    }
    client.lengthValue = 0
    client.video = { number in Anime365Catalog.Episode(count: 2, entries: number == 1 ? [Self.video(1)] : []) }
    let model = ShikicinemaSelection(animeId: 7, initialEpisode: 2, episodeCount: nil, client: client)
    await model.load()
    await model.loadVideo()

    XCTAssertTrue(model.hasAnime365)
    XCTAssertTrue(model.videoEpisodeMissing)
    XCTAssertEqual(model.episodeCount, 2)
    model.selectEpisode(1)
    await model.loadVideo()
    XCTAssertFalse(model.videoEpisodeMissing)
    XCTAssertEqual(model.videoOptions.map(\.id), [1])
  }

  func testCatalogRetryMergesLegacyAndPagedTranslationsByVideoId() async {
    let client = ArchiveMock { _, offset in
      if offset == 0 { return Self.page([Self.video(4, legacy: true), Self.entry(4)], next: 100) }
      return Self.page([Self.video(5), Self.video(6)])
    }
    client.video = { _ in throw URLError(.timedOut) }
    let model = ShikicinemaSelection(animeId: 7, initialEpisode: 1, episodeCount: 1, client: client)
    await model.load()
    await model.loadVideo()
    XCTAssertEqual(model.videoPhase, .failed)
    XCTAssertEqual(model.videoOptions.first?.url.scheme, "http")

    client.video = { _ in Anime365Catalog.Episode(count: 1, entries: [Self.video(4), Self.video(5)]) }
    model.retryVideo()
    await model.loadVideo()
    model.loadMoreOrRetry()
    await model.load()
    XCTAssertEqual(model.videoOptions.map(\.anime365TranslationId), [4, 5, 6])
    XCTAssertEqual(model.videoOptions.first?.url.scheme, "https")
    XCTAssertEqual(model.groups.flatMap(\.value), [Self.entry(4)])

    model.kind = "озвучка"
    XCTAssertTrue(model.hasAnime365)
    XCTAssertFalse(model.videoEpisodeMissing)
    XCTAssertTrue(model.videoOptions.isEmpty)
    XCTAssertEqual(model.groups.count, 1)
  }

  func testLateCatalogResponseCannotChangeTheSelectedEpisode() async {
    let started = expectation(description: "First episode")
    var pending: CheckedContinuation<Anime365Catalog.Episode?, Never>?
    let client = ArchiveMock { _, _ in Self.page([]) }
    client.video = { number in
      if number == 1 {
        return await withCheckedContinuation {
          pending = $0
          started.fulfill()
        }
      }

      return Anime365Catalog.Episode(count: 2, entries: [Self.video(number)])
    }
    let model = ShikicinemaSelection(animeId: 7, initialEpisode: 1, episodeCount: 2, client: client)
    let first = Task { await model.loadVideo() }
    await fulfillment(of: [started], timeout: 2)
    model.selectEpisode(2)
    await model.loadVideo()
    pending?.resume(returning: Anime365Catalog.Episode(count: 3, entries: [Self.video(1)]))
    await first.value

    XCTAssertEqual(model.episodeCount, 2)
    XCTAssertEqual(model.videoOptions.map(\.id), [2])
  }

  private static func video(_ id: Int, legacy: Bool = false) -> ShikicinemaEntry {
    let url = URL(string: "\(legacy ? "http" : "https")://smotret-anime.org/translations/embed/\(id)")!
    return ShikicinemaEntry(id: legacy ? 99 : id, url: url, kind: "субтитры", language: "ru", author: "A")
  }

  private static func page(_ entries: [ShikicinemaEntry], next: Int? = nil) -> ShikicinemaPage {
    ShikicinemaPage(entries: entries, nextOffset: next, unsupportedCount: 0)
  }

  private static func entry(
    _ id: Int,
    host: String = "example.org",
    author: String? = "A",
    language: String = "ru",
    kind: String = "озвучка"
  ) -> ShikicinemaEntry {
    let url = URL(string: "https://\(host)/videoembed/\(id)")!
    return ShikicinemaEntry(id: id, url: url, kind: kind, language: language, author: author)
  }
}

extension ShikicinemaSheetTests {
  func testVideoLanguageGroupsKeepInterfaceLanguageFirstAndSortStudios() {
    let rows = [
      Self.entry(1, author: "Zulu", language: "en"),
      Self.entry(2, author: nil),
      Self.entry(3, author: "Студия 10"),
      Self.entry(4, language: "unknown"),
      Self.entry(5, language: "ja"),
      Self.entry(6, author: "студия 2"),
      Self.entry(7, author: "alpha", language: "en"),
      Self.entry(8, author: "Альфа"),
    ]

    let russian = ShikicinemaSelection.videoGroups(rows, locale: Locale(identifier: "ru_RU"))
    XCTAssertEqual(russian.map(\.id), ["ru", "en", "ja", "unknown"])
    XCTAssertEqual(russian.map(\.title), ["Русский", "Английский", "Японский", "Язык не указан"])
    XCTAssertEqual(russian.map { $0.entries.map(\.id) }, [[8, 6, 3, 2], [7, 1], [5], [4]])

    let english = ShikicinemaSelection.videoGroups(rows, locale: Locale(identifier: "en_GB"))
    XCTAssertEqual(english.map(\.id), ["en", "ja", "ru", "unknown"])
  }

  func testPreferredTranslationDoesNotMoveItsLanguageOrStudio() {
    let saved = Self.entry(1, author: "Zulu", language: "en")
    let rows = [saved, Self.entry(2, language: "en"), Self.entry(3)]
    let locale = Locale(identifier: "ru")
    let model = ShikicinemaSelection(
      animeId: 7, initialEpisode: 1, episodeCount: 1,
      client: ArchiveMock { _, _ in Self.page([]) }, preferred: ShikicinemaPreference(saved)
    )

    let groups = ShikicinemaSelection.videoGroups(rows, locale: locale)
    XCTAssertEqual(groups.flatMap(\.entries).map(\.id), [3, 2, 1])
    XCTAssertEqual(model.defaultVideo(in: rows, locale: locale), saved)
    XCTAssertEqual(model.defaultVideo(in: Array(rows.dropFirst()), locale: locale)?.id, 3)
  }
}

final class ArchiveMock: ShikicinemaServing {
  var video: @MainActor (Int) async throws -> Anime365Catalog.Episode? = { _ in nil }
  private let handler: @MainActor (Int, Int) async throws -> ShikicinemaPage
  private(set) var lengthCalls = 0
  var lengthValue = 3
  var lengthError: Error?

  init(_ handler: @escaping @MainActor (Int, Int) async throws -> ShikicinemaPage) {
    self.handler = handler
  }

  func length(animeId: Int) async throws -> Int {
    lengthCalls += 1
    if let lengthError { throw lengthError }
    return lengthValue
  }

  func page(animeId: Int, episode: Int, offset: Int) async throws -> ShikicinemaPage {
    try await handler(episode, offset)
  }

  func anime365(animeId: Int, episode: Int) async throws -> Anime365Catalog.Episode? {
    try await video(episode)
  }
}

extension ShikicinemaSheetTests {
  private func makeHostDefaults() -> (defaults: UserDefaults, suiteName: String) {
    let suiteName = "shikicinema-hosts-\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suiteName)!
    defaults.removePersistentDomain(forName: suiteName)
    return (defaults, suiteName)
  }

  func testHiddenHostsPersistBetweenTitlesAndCanBeRestored() async {
    let settings = makeHostDefaults()
    defer { settings.defaults.removePersistentDomain(forName: settings.suiteName) }
    let firstClient = ArchiveMock { _, _ in
      Self.page([Self.entry(1, host: "ok.ru"), Self.entry(2, host: "example.org")])
    }
    let first = ShikicinemaSelection(
      animeId: 1, initialEpisode: 1, episodeCount: 1, client: firstClient, defaults: settings.defaults
    )
    await first.load()
    XCTAssertEqual(first.hostOptions, ["example.org", "ok.ru"])
    first.setHostHidden("OK.RU", true)
    XCTAssertTrue(first.isHostHidden("ok.ru"))
    XCTAssertEqual(first.groups.first?.value.map(\.id), [2])

    let secondClient = ArchiveMock { _, _ in
      Self.page([Self.entry(3, host: "ok.ru"), Self.entry(4, host: "example.org")])
    }
    let second = ShikicinemaSelection(
      animeId: 2, initialEpisode: 1, episodeCount: 1, client: secondClient, defaults: settings.defaults
    )
    await second.load()
    XCTAssertTrue(second.isHostHidden("ok.ru"))
    XCTAssertEqual(second.groups.first?.value.map(\.id), [4])
    XCTAssertEqual(second.hostOptions, ["example.org", "ok.ru"])

    second.showAllHosts()
    XCTAssertFalse(second.isHostHidden("ok.ru"))
    XCTAssertEqual(second.groups.first?.value.map(\.id), [3, 4])
    let thirdClient = ArchiveMock { _, _ in
      Self.page([Self.entry(5, host: "ok.ru"), Self.entry(6, host: "example.org")])
    }
    let third = ShikicinemaSelection(
      animeId: 3, initialEpisode: 1, episodeCount: 1, client: thirdClient, defaults: settings.defaults
    )
    await third.load()
    XCTAssertFalse(third.isHostHidden("ok.ru"))
    XCTAssertEqual(third.groups.first?.value.map(\.id), [5, 6])
  }

  func testHiddenPreferredHostNeverAppearsOrOpensUntilRestored() async {
    let settings = makeHostDefaults()
    defer { settings.defaults.removePersistentDomain(forName: settings.suiteName) }
    let preferred = Self.entry(1, host: "ok.ru")
    let client = ArchiveMock { episode, _ in
      Self.page([
        Self.entry(episode * 10, host: "ok.ru"),
        Self.entry(episode * 10 + 1, host: "example.org"),
      ])
    }
    let model = ShikicinemaSelection(
      animeId: 7, initialEpisode: 1, episodeCount: 2, client: client,
      preferred: ShikicinemaPreference(preferred), defaults: settings.defaults
    )
    model.setHostHidden("ok.ru", true)
    await model.load()
    XCTAssertEqual(model.groups.first?.value.map(\.id), [11])

    var opened: [ShikicinemaEntry] = []
    let hidden = Self.entry(10, host: "ok.ru")
    XCTAssertFalse(model.open(hidden) { opened.append($0); return true })
    XCTAssertTrue(opened.isEmpty)
    let visible = Self.entry(11, host: "example.org")
    XCTAssertTrue(model.open(visible) { opened.append($0); return true })
    XCTAssertEqual(opened.map(\.id), [11])

    model.selectEpisode(2)
    await model.load()
    XCTAssertEqual(model.groups.first?.value.map(\.id), [21])
    XCTAssertFalse(model.open(Self.entry(20, host: "ok.ru")) { _ in true })
    model.showAllHosts()
    XCTAssertEqual(Set(model.groups.first?.value.map(\.id) ?? []), Set([20, 21]))
  }

  func testHiddenFilterExplainsEmptyEpisodeWithoutConfusingMissingOrAnime365() async {
    let settings = makeHostDefaults()
    defer { settings.defaults.removePersistentDomain(forName: settings.suiteName) }
    let client = ArchiveMock { episode, _ in
      if episode == 2 { return Self.page([]) }
      return Self.page([Self.entry(1, host: "ok.ru")])
    }
    client.video = { _ in Anime365Catalog.Episode(count: 2, entries: [Self.video(7)]) }
    let model = ShikicinemaSelection(
      animeId: 7, initialEpisode: 1, episodeCount: 2, client: client, defaults: settings.defaults
    )
    await model.loadVideo()
    await model.load()
    model.setHostHidden("ok.ru", true)
    XCTAssertTrue(model.hiddenByHostFilter)
    XCTAssertTrue(model.groups.isEmpty)
    XCTAssertEqual(model.emptyMessage, "Все подходящие ссылки на хостинги скрыты.")
    XCTAssertTrue(model.hasAnime365)
    XCTAssertEqual(model.videoOptions.map(\.anime365TranslationId), [7])
    XCTAssertEqual(
      model.defaultVideo(in: model.videoOptions, locale: Locale(identifier: "ru_RU"))?.anime365TranslationId,
      7
    )

    model.showAllHosts()
    XCTAssertFalse(model.hiddenByHostFilter)
    XCTAssertEqual(model.groups.first?.value.map(\.id), [1])
    model.kind = "субтитры"
    XCTAssertFalse(model.hiddenByHostFilter)
    XCTAssertEqual(model.emptyMessage, "Нет переводов выбранного вида")
    model.setHostHidden("ok.ru", true)
    XCTAssertFalse(model.hiddenByHostFilter)
    XCTAssertEqual(model.emptyMessage, "Нет переводов выбранного вида")

    model.kind = ""
    model.showAllHosts()
    model.selectEpisode(2)
    await model.load()
    XCTAssertFalse(model.hiddenByHostFilter)
    XCTAssertEqual(model.emptyMessage, "Нет переводов этой серии")
  }
}

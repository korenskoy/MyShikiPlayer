import XCTest
@testable import MyShikiPlayer

@MainActor
final class TranslationCatalogTests: XCTestCase {
  private let kodik = KodikCatalogEntry(
    translation: KodikTranslation(id: 7, title: "Studio", kind: .voice),
    episodes: [1: "one", 3: "three"], fallbackLink: nil
  )

  private func subscribedCatalog(_ client: ArchiveMock) -> TranslationCatalog {
    let subscription = Anime365Subscription(access: .init(load: { nil }))
    subscription.record(true)
    return TranslationCatalog(animeId: 1, userId: nil, client: client, subscription: subscription)
  }

  private func video(_ id: Int, author: String = "Studio") -> ShikicinemaEntry {
    ShikicinemaEntry(
      id: id, url: URL(string: "https://smotret-anime.org/translations/embed/\(id)")!,
      kind: "озвучка", language: "ru", author: author
    )
  }

  private func makeClient() -> ArchiveMock {
    ArchiveMock { _, _ in
      XCTFail("Opening the title must not load the archive")
      throw URLError(.unsupportedURL)
    }
  }

  func testStudioIsRestoredAcrossTitlesOnlyInSelectedDefaults() throws {
    let first = "StudioTest.\(UUID())"
    let second = "StudioTest.\(UUID())"
    let defaults = try XCTUnwrap(UserDefaults(suiteName: first))
    let other = try XCTUnwrap(UserDefaults(suiteName: second))
    defer {
      defaults.removePersistentDomain(forName: first)
      other.removePersistentDomain(forName: second)
    }

    func catalog(_ id: Int, _ settings: UserDefaults) -> TranslationCatalog {
      let catalog = TranslationCatalog(animeId: id, userId: 1, client: makeClient(), defaults: settings)
      let alternative = KodikCatalogEntry(
        translation: KodikTranslation(id: 10 + id, title: "Alternative", kind: .voice),
        episodes: [1: "first"], fallbackLink: nil
      )
      catalog.update(title: "Test", kodik: [kodik, alternative], fallbackCount: 1)
      return catalog
    }

    let original = catalog(1, defaults)
    original.remember(try XCTUnwrap(original.options(for: 1).last))
    XCTAssertEqual(catalog(2, defaults).selected(for: 1)?.studioId, 12)
    XCTAssertEqual(catalog(2, other).selected(for: 1)?.studioId, 7)
  }

  func testCatalogFailureAndRetryDoNotReplaceKodikSelection() async throws {
    let client = makeClient()
    let catalog = subscribedCatalog(client)
    catalog.update(title: "Test", kodik: [kodik], fallbackCount: 1_000)
    var calls = 0
    client.video = { number in
      calls += 1
      XCTAssertEqual(number, 1)
      if calls == 1 { throw URLError(.timedOut) }

      return Anime365Catalog.Episode(count: 1_000, entries: [self.video(7)])
    }

    let picked = try XCTUnwrap(catalog.selected(for: 1))
    catalog.choose(picked)
    await catalog.load(1)
    XCTAssertTrue(catalog.failed.contains(1))
    XCTAssertEqual(catalog.selected(for: 1), picked)
    await catalog.load(1)
    await catalog.load(1)

    XCTAssertEqual(calls, 2)
    XCTAssertEqual(client.lengthCalls, 0)
    XCTAssertEqual(catalog.episodeCount, 1_000)
    XCTAssertTrue(catalog.failed.isEmpty)
    XCTAssertEqual(catalog.options(for: 1).map(\.provider), [.kodik, .anime365])
    XCTAssertEqual(catalog.selected(for: 1), picked)
    let available = catalog.availability
    XCTAssertEqual(available.episodes, [1, 3])
    XCTAssertTrue(available.hasAlternative(2))
  }

  func testAvailabilityChecksOnlySelectedEpisodeAndAsksWhenMissing() async throws {
    let client = makeClient()
    client.video = { number in
      let entry = self.video(6 + number, author: number == 3 ? "Other" : "Studio")
      return Anime365Catalog.Episode(count: 5, entries: [entry], numbers: [1, 2, 3, 5])
    }
    let catalog = subscribedCatalog(client)
    catalog.update(title: "Test", kodik: [], fallbackCount: 8)
    await catalog.load(1)
    catalog.choose(try XCTUnwrap(catalog.selected(for: 1)))

    let initial = catalog.availability
    XCTAssertEqual(initial.episodes, [1])
    XCTAssertEqual(initial.unchecked, [2, 3, 5])
    XCTAssertFalse(initial.canPlay(4))
    await catalog.load(2)
    XCTAssertEqual(catalog.selected(for: 2)?.studioId, 8)

    let playback = PlaybackTranslations(catalog: catalog, session: PlaybackSession(), inPlayer: false)
    playback.watch(3, availability: initial)
    let request = try XCTUnwrap(playback.request)
    await playback.run(request) { XCTFail("Must not play another studio") }

    guard case .alternatives(3) = playback.prompt else { return XCTFail("Expected alternatives") }
    XCTAssertNil(catalog.selected(for: 3))
    XCTAssertEqual(catalog.availability.alternatives, [3])
  }

  func testUncheckedEpisodeDoesNotSilentlySwitchToKodik() async throws {
    let client = makeClient()
    client.video = { episode in
      let entry = self.video(episode, author: episode == 1 ? "Studio" : "Other")
      return Anime365Catalog.Episode(count: 2, entries: [entry])
    }
    let catalog = subscribedCatalog(client)
    let secondOnly = KodikCatalogEntry(translation: kodik.translation, episodes: [2: "two"], fallbackLink: nil)
    catalog.update(title: "Test", kodik: [secondOnly], fallbackCount: 2)
    await catalog.load(1)

    let playback = PlaybackTranslations(catalog: catalog, session: PlaybackSession(), inPlayer: false)
    let availability = catalog.availability
    XCTAssertEqual(availability.selection?.provider, .anime365)
    playback.watch(2, availability: availability)
    let request = try XCTUnwrap(playback.request)
    XCTAssertNil(request.option)
    await playback.run(request) { XCTFail("Must ask before switching providers") }
    guard case .alternatives(2) = playback.prompt else { return XCTFail("Expected alternatives") }
    XCTAssertEqual(catalog.options(for: 2).count, 2)
  }

  func testExpiredPlayerRequestCannotRestartAfterLogin() {
    let catalog = subscribedCatalog(makeClient())
    let playback = PlaybackTranslations(catalog: catalog, session: PlaybackSession(), inPlayer: true)
    playback.handleEpisodeFailure(2, .providerAuthFailed("Anime365"))
    guard case .access(let pending) = playback.prompt else { return XCTFail("Expected access settings") }

    playback.session.closePlayback()
    playback.connected(pending)
    XCTAssertNil(playback.request)
  }

  func testClosingPlayerBeforeRetryTaskStartsInvalidatesAccess() async throws {
    let source = DeniedSourceMock()
    let session = PlaybackSession(sourceRegistry: SourceRegistry(adapters: [.anime365: source]))
    let catalog = subscribedCatalog(makeClient())
    let playback = PlaybackTranslations(catalog: catalog, session: session, inPlayer: false)
    playback.choose(try XCTUnwrap(TranslationOption(video(7))), episode: 1)
    let request = try XCTUnwrap(playback.request)
    await playback.run(request) { XCTFail("No access") }
    guard case .access(let pending) = playback.prompt else { return XCTFail("Expected access settings") }

    playback.connected(pending)
    let retry = try XCTUnwrap(playback.request)
    session.closePlayback()
    await playback.run(retry) { XCTFail("Player was closed") }

    let ids = await source.attempts
    XCTAssertEqual(ids, [7])
    XCTAssertNil(playback.request)
    XCTAssertNil(playback.error)
  }

  func testNetworkErrorRetriesSameEpisode() throws {
    let catalog = subscribedCatalog(makeClient())
    let playback = PlaybackTranslations(catalog: catalog, session: PlaybackSession(), inPlayer: true)
    playback.handleEpisodeFailure(4, .sourceUnavailable("Anime365"))
    XCTAssertNotNil(playback.error)
    XCTAssertNil(playback.prompt)
    playback.retryPlayback()
    XCTAssertEqual(playback.request?.episode, 4)
    XCTAssertNil(playback.retryRequest)
  }

  func testAccessRetriesOnlyRequestedTranslationOnce() async throws {
    let client = makeClient()
    client.video = { _ in Anime365Catalog.Episode(count: 1, entries: [self.video(7)]) }
    let catalog = subscribedCatalog(client)
    catalog.update(title: "Film", kodik: [kodik], fallbackCount: 1)
    await catalog.load(1)
    let option = try XCTUnwrap(catalog.options(for: 1).last)
    catalog.choose(option)

    let source = DeniedSourceMock()
    let session = PlaybackSession(sourceRegistry: SourceRegistry(adapters: [.anime365: source]))
    let playback = PlaybackTranslations(catalog: catalog, session: session, inPlayer: false)
    playback.watch(1, availability: catalog.availability)
    let request = try XCTUnwrap(playback.request)
    await playback.run(request) { XCTFail("Access denied") }

    guard case .access(let pending) = playback.prompt else { return XCTFail("Expected access settings") }
    catalog.choose(TranslationOption(kodik))
    playback.connected(pending)
    let retry = try XCTUnwrap(playback.request)
    XCTAssertEqual(retry.option, option)
    await playback.run(retry) { XCTFail("Access still denied") }
    playback.connected(pending)
    XCTAssertNil(playback.prompt)
    XCTAssertNil(playback.request)
    XCTAssertNotNil(playback.error)
    let ids = await source.attempts
    XCTAssertEqual(ids, [7, 7])
  }

  func testCancelledAccessCannotStartPlayback() {
    let catalog = subscribedCatalog(makeClient())
    let playback = PlaybackTranslations(catalog: catalog, session: PlaybackSession(), inPlayer: true)
    playback.handleEpisodeFailure(2, .providerAuthFailed("Anime365"))
    guard case .access(let pending) = playback.prompt else { return XCTFail("Expected access settings") }

    playback.cancel()
    playback.connected(pending)
    XCTAssertNil(playback.request)
  }
}

private actor DeniedSourceMock: SourceAdapter {
  nonisolated let provider: SourceProvider = .anime365
  private(set) var attempts: [Int] = []

  func resolve(request: SourceResolutionRequest) async throws -> SourceResolutionResult {
    attempts.append(request.preferredTranslationId ?? -1)
    throw PlayerError.providerAuthFailed("Anime365")
  }
}

extension TranslationCatalogTests {
  func testUnavailableSubscriptionCheckLeavesKodikUsableAndCanRetry() async {
    var checks = 0
    let subscription = Anime365Subscription(access: .init(load: { "saved" }, hasSubscription: { _ in
      checks += 1
      if checks == 1 { throw URLError(.timedOut) }
      return true
    }))
    let catalog = TranslationCatalog(animeId: 1, userId: nil, client: makeClient(), subscription: subscription)
    catalog.update(title: "Test", kodik: [kodik], fallbackCount: 3)
    await subscription.refresh()
    XCTAssertFalse(catalog.includesAnime365)
    XCTAssertEqual(catalog.selected(for: 1)?.provider, .kodik)

    await subscription.refresh()
    await subscription.refresh()
    XCTAssertTrue(catalog.includesAnime365)
    XCTAssertEqual(checks, 2)
  }

  func testInactiveSubscriptionDoesNotLoadVideoOrExposeExtraEpisodes() async {
    let client = makeClient()
    client.video = { _ in
      XCTFail("No video lookup without a subscription")
      return nil
    }
    let subscription = Anime365Subscription(access: .init(load: { "expired" }, hasSubscription: { _ in false }))
    let catalog = TranslationCatalog(animeId: 1, userId: nil, client: client, subscription: subscription)
    catalog.update(title: "Test", kodik: [kodik], fallbackCount: 3)
    await subscription.refresh()
    await catalog.load(1)

    XCTAssertEqual(catalog.options(for: 1).map(\.provider), [.kodik])
    XCTAssertEqual(catalog.availableEpisodes, [1, 3])
    XCTAssertFalse(catalog.availability.canPlay(2))
    XCTAssertTrue(catalog.failed.isEmpty)
  }

  func testDisconnectRestoresKodikAndLeavesArchiveAvailable() async throws {
    let client = makeClient()
    client.video = { _ in Anime365Catalog.Episode(count: 4, entries: [self.video(7)]) }
    let subscription = Anime365Subscription(access: .init(load: { "saved" }, hasSubscription: { _ in true }))
    let catalog = TranslationCatalog(animeId: 1, userId: nil, client: client, subscription: subscription)
    catalog.update(title: "Test", kodik: [kodik], fallbackCount: 3)
    await subscription.refresh()
    await catalog.load(1)
    let option = try XCTUnwrap(catalog.options(for: 1).first { $0.provider == .anime365 })
    catalog.choose(option)
    XCTAssertEqual(catalog.availableEpisodes, [1, 2, 3, 4])
    let player = PlaybackTranslations(catalog: catalog, session: PlaybackSession(), inPlayer: true)

    subscription.record(false)
    XCTAssertEqual(player.options.map(\.provider), [.kodik])
    XCTAssertEqual(catalog.selected(for: 1)?.provider, .kodik)
    XCTAssertEqual(catalog.availableEpisodes, [1, 3])
    XCTAssertTrue(catalog.availability.alternatives.isEmpty)
    let archive = try await client.anime365(animeId: 1, episode: 1)
    XCTAssertEqual(archive?.entries.count, 1)
  }

  func testLateCheckCannotRestoreDisconnectedSubscription() async {
    let checking = expectation(description: "Checking saved account")
    var pending: CheckedContinuation<Bool, Never>?
    let subscription = Anime365Subscription(access: .init(load: { "saved" }, hasSubscription: { _ in
      await withCheckedContinuation {
        pending = $0
        checking.fulfill()
      }
    }))

    let refresh = Task { await subscription.refresh() }
    await fulfillment(of: [checking], timeout: 2)
    subscription.record(false)
    pending?.resume(returning: true)
    await refresh.value
    XCTAssertFalse(subscription.isActive)
  }
}

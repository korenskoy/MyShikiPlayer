import XCTest
@testable import MyShikiPlayer

@MainActor
final class KodikCatalogRetryTests: XCTestCase {
  private let kodik = KodikCatalogEntry(
    translation: KodikTranslation(id: 7, title: "Studio", kind: .voice),
    episodes: [1: "one", 3: "three"], fallbackLink: nil
  )

  private let replacement = KodikCatalogEntry(
    translation: KodikTranslation(id: 9, title: "Other", kind: .voice),
    episodes: [1: "new"], fallbackLink: nil
  )

  private func video(_ id: Int) -> ShikicinemaEntry {
    ShikicinemaEntry(
      id: id, url: URL(string: "https://smotret-anime.org/translations/embed/\(id)")!,
      kind: "озвучка", language: "ru", author: "Studio"
    )
  }

  private func detail(episodes: Int = 3) throws -> AnimeDetail {
    let json = #"{"id":1,"name":"Offline","russian":"Тест","status":"released","episodes":\#(episodes)}"#
    return try JSONDecoder().decode(AnimeDetail.self, from: Data(json.utf8))
  }

  private func noClient() -> ArchiveMock {
    ArchiveMock { _, _ in
      XCTFail("Anime365 must not be queried")
      throw URLError(.unsupportedURL)
    }
  }

  private func retry(_ repo: KodikRepoMock, token: String? = "fixture") async -> KodikCatalogResult {
    let details = AnimeDetailRepo(diskFilename: UUID().uuidString, kodikRepo: repo, kodikToken: { token })
    return await details.reloadKodikCatalog(id: 5, kodikClient: KodikClient())
  }

  // MARK: - Failure vs honest empty

  func testFailedKodikLoadWithoutCacheIsFailure() async {
    let repo = KodikRepoMock()
    repo.result = .failure(URLError(.timedOut))

    let result = await retry(repo)

    XCTAssertTrue(result.failed)
    XCTAssertTrue(result.entries.isEmpty)
  }

  func testFailedKodikLoadKeepsStaleCatalog() async {
    let repo = KodikRepoMock()
    repo.cached = [kodik]
    repo.result = .failure(URLError(.timedOut))

    let result = await retry(repo)

    XCTAssertTrue(result.failed)
    XCTAssertEqual(result.entries, [kodik])
  }

  func testMissingTokenIsKodikFailure() async {
    let repo = KodikRepoMock()
    repo.cached = [kodik]

    let result = await retry(repo, token: nil)

    XCTAssertTrue(result.failed)
    XCTAssertEqual(result.entries, [kodik])
    XCTAssertTrue(repo.forceRefreshCalls.isEmpty)
  }

  func testSuccessfulEmptyKodikLoadIsHonestEmpty() async {
    let repo = KodikRepoMock()
    repo.result = .success([])

    let result = await retry(repo)

    XCTAssertFalse(result.failed)
    XCTAssertTrue(result.entries.isEmpty)
  }

  func testSuccessfulKodikLoadReturnsEntries() async {
    let repo = KodikRepoMock()
    repo.result = .success([kodik])

    let result = await retry(repo)

    XCTAssertFalse(result.failed)
    XCTAssertEqual(result.entries, [kodik])
    XCTAssertEqual(repo.forceRefreshCalls, [true])
  }

  // MARK: - Snapshot compatibility

  func testRetryRepairsStoredCatalogWithoutRefreshingExpiredDetails() async throws {
    let filename = "kodik-retry-\(UUID().uuidString).json"
    defer { DiskBackup.remove(filename: filename) }
    let cache = TTLCache<Int, AnimeDetailRepo.Snapshot>(ttl: 1800)
    let snapshot = AnimeDetailRepo.Snapshot(
      detail: try detail(), stats: nil, kodikCatalog: [kodik], screenshots: [], videos: [],
      related: [], franchiseItems: [], kodikFailed: true
    )
    cache.restore(key: 1, value: snapshot, storedAt: Date(timeIntervalSinceNow: -3600))
    DiskBackup.save(cache: cache, filename: filename)
    DiskBackup.flushPending()

    let repo = KodikRepoMock()
    let details = AnimeDetailRepo(diskFilename: filename, kodikRepo: repo, kodikToken: { "fixture" })
    repo.result = .failure(URLError(.timedOut))
    let failed = await details.reloadKodikCatalog(id: 1, kodikClient: KodikClient())
    XCTAssertTrue(failed.failed)
    XCTAssertEqual(failed.entries, [kodik])

    repo.result = .success([replacement])
    _ = await details.reloadKodikCatalog(id: 1, kodikClient: KodikClient())
    DiskBackup.flushPending()

    let reopened = AnimeDetailRepo(diskFilename: filename, kodikRepo: repo)
    XCTAssertNil(reopened.cachedSnapshot(id: 1))
    let stored = try XCTUnwrap(reopened.cachedSnapshot(id: 1, allowStale: true))
    XCTAssertEqual(stored.kodikCatalog, [replacement])
    XCTAssertFalse(stored.kodikFailed)
    XCTAssertEqual(stored.detail.id, snapshot.detail.id)
  }

  func testOldSnapshotWithoutKodikFailedDecodesAsSuccess() throws {
    let snapshot = AnimeDetailRepo.Snapshot(
      detail: try detail(), stats: nil, kodikCatalog: [kodik], screenshots: [], videos: [],
      related: [], franchiseItems: [], kodikFailed: true
    )
    let encoded = try JSONEncoder().encode(snapshot)
    var object = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
    XCTAssertEqual(object["kodikFailed"] as? Bool, true)

    let decodedFailed = try JSONDecoder().decode(AnimeDetailRepo.Snapshot.self, from: encoded)
    XCTAssertTrue(decodedFailed.kodikFailed)

    object.removeValue(forKey: "kodikFailed")
    let legacy = try JSONSerialization.data(withJSONObject: object)
    let decodedLegacy = try JSONDecoder().decode(AnimeDetailRepo.Snapshot.self, from: legacy)
    XCTAssertFalse(decodedLegacy.kodikFailed)
    XCTAssertEqual(decodedLegacy.kodikCatalog, [kodik])
  }

  // MARK: - Catalog retry independence

  func testKodikRetryPreservesAnime365SelectionAndDoesNotReloadAnime365() async throws {
    let client = ArchiveMock { _, _ in throw URLError(.unsupportedURL) }
    var anime365Calls = 0
    client.video = { _ in
      anime365Calls += 1
      return Anime365Catalog.Episode(count: 3, entries: [self.video(7)])
    }
    let subscription = Anime365Subscription(access: .init(load: { nil }))
    subscription.record(true)
    let catalog = TranslationCatalog(animeId: 1, userId: nil, client: client, subscription: subscription)
    catalog.update(title: "Test", kodik: [kodik], fallbackCount: 3)
    await catalog.load(1)
    let anime365 = try XCTUnwrap(catalog.options(for: 1).first { $0.provider == .anime365 })
    catalog.choose(anime365)

    catalog.update(title: "Test", kodik: [], fallbackCount: 3, kodikFailed: true)
    XCTAssertEqual(catalog.kodik, [kodik])
    XCTAssertTrue(catalog.kodikFailed)
    XCTAssertEqual(catalog.selected(for: 1), anime365)

    var retryCalls = 0
    catalog.setKodikReloader {
      retryCalls += 1
      return KodikCatalogResult(entries: [self.replacement], failed: false)
    }
    await catalog.retryKodik()

    XCTAssertEqual(retryCalls, 1)
    XCTAssertEqual(catalog.kodik, [replacement])
    XCTAssertFalse(catalog.kodikFailed)
    XCTAssertFalse(catalog.kodikLoading)
    XCTAssertEqual(anime365Calls, 1)
    XCTAssertEqual(catalog.selected(for: 1), anime365)
    XCTAssertTrue(catalog.options(for: 1).contains { $0.provider == .anime365 })
  }

  func testKodikFailureWithoutOptionsOrAnime365CanRetry() async {
    let client = noClient()
    let subscription = Anime365Subscription(access: .init(load: { nil }))
    let catalog = TranslationCatalog(animeId: 1, userId: nil, client: client, subscription: subscription)
    catalog.update(title: "Test", kodik: [], fallbackCount: 1, kodikFailed: true)

    XCTAssertTrue(catalog.kodikFailed)
    XCTAssertTrue(catalog.options(for: 1).isEmpty)
    XCTAssertFalse(catalog.includesAnime365)

    var retryCalls = 0
    catalog.setKodikReloader {
      retryCalls += 1
      return KodikCatalogResult(entries: [self.kodik], failed: false)
    }
    await catalog.retryKodik()

    XCTAssertEqual(retryCalls, 1)
    XCTAssertFalse(catalog.kodikFailed)
    XCTAssertEqual(catalog.options(for: 1).map(\.provider), [.kodik])
  }

  func testFailedRetryKeepsPreviousKodikEntriesAndFailure() async {
    let catalog = TranslationCatalog(animeId: 1, userId: nil, client: noClient())
    catalog.update(title: "Test", kodik: [kodik], fallbackCount: 3)
    catalog.update(title: "Test", kodik: [], fallbackCount: 3, kodikFailed: true)
    catalog.setKodikReloader {
      KodikCatalogResult(entries: [], failed: true)
    }

    await catalog.retryKodik()

    XCTAssertEqual(catalog.kodik, [kodik])
    XCTAssertTrue(catalog.kodikFailed)
    XCTAssertFalse(catalog.kodikLoading)
  }

  func testDoubleRetryClickStartsOnlyOneRequest() async {
    let started = expectation(description: "Kodik retry started")
    var pending: CheckedContinuation<KodikCatalogResult, Never>?
    var calls = 0
    let catalog = TranslationCatalog(animeId: 1, userId: nil, client: noClient())
    catalog.update(title: "Test", kodik: [], fallbackCount: 1, kodikFailed: true)
    catalog.setKodikReloader {
      calls += 1
      return await withCheckedContinuation {
        pending = $0
        started.fulfill()
      }
    }

    let first = Task { await catalog.retryKodik() }
    await fulfillment(of: [started], timeout: 2)
    XCTAssertTrue(catalog.kodikLoading)
    await catalog.retryKodik()
    XCTAssertEqual(calls, 1)

    pending?.resume(returning: KodikCatalogResult(entries: [kodik], failed: false))
    await first.value
    XCTAssertEqual(catalog.kodik, [kodik])
    XCTAssertFalse(catalog.kodikLoading)
  }

  func testLateRetryResultCannotReplaceNewerCatalogState() async {
    let started = expectation(description: "Kodik retry started")
    var pending: CheckedContinuation<KodikCatalogResult, Never>?
    let catalog = TranslationCatalog(animeId: 1, userId: nil, client: noClient())
    catalog.update(title: "Test", kodik: [], fallbackCount: 1, kodikFailed: true)
    catalog.setKodikReloader {
      await withCheckedContinuation {
        pending = $0
        started.fulfill()
      }
    }

    let retry = Task { await catalog.retryKodik() }
    await fulfillment(of: [started], timeout: 2)
    let newer = KodikCatalogEntry(
      translation: KodikTranslation(id: 11, title: "Newer", kind: .voice),
      episodes: [1: "newer"], fallbackLink: nil
    )
    catalog.update(title: "Test", kodik: [newer], fallbackCount: 1)
    pending?.resume(returning: KodikCatalogResult(entries: [kodik], failed: false))
    await retry.value

    XCTAssertEqual(catalog.kodik, [newer])
    XCTAssertFalse(catalog.kodikFailed)
    XCTAssertFalse(catalog.kodikLoading)
  }

  func testKodikAndAnime365FailuresRetryIndependently() async {
    let client = ArchiveMock { _, _ in throw URLError(.unsupportedURL) }
    var attempts = 0
    client.video = { _ in
      attempts += 1
      if attempts == 1 { throw URLError(.timedOut) }
      return Anime365Catalog.Episode(count: 3, entries: [self.video(7)])
    }
    let subscription = Anime365Subscription(access: .init(load: { nil }))
    subscription.record(true)
    let catalog = TranslationCatalog(animeId: 1, userId: nil, client: client, subscription: subscription)
    catalog.update(title: "Test", kodik: [kodik], fallbackCount: 3)
    await catalog.load(1)
    XCTAssertEqual(catalog.failed, [1])

    catalog.update(title: "Test", kodik: [], fallbackCount: 3, kodikFailed: true)
    catalog.setKodikReloader { KodikCatalogResult(entries: [self.replacement], failed: false) }
    await catalog.retryKodik()

    XCTAssertFalse(catalog.kodikFailed)
    XCTAssertEqual(catalog.kodik, [replacement])
    XCTAssertEqual(catalog.failed, [1])

    await catalog.load(1)
    XCTAssertEqual(attempts, 2)
    XCTAssertTrue(catalog.failed.isEmpty)
    XCTAssertTrue(catalog.options(for: 1).contains { $0.provider == .anime365 })
  }
}

@MainActor
private final class KodikRepoMock: KodikCatalogRepository {
  var cached: [KodikCatalogEntry]?
  var result: Result<[KodikCatalogEntry], Error> = .success([])
  private(set) var forceRefreshCalls: [Bool] = []

  func cachedCatalog(shikimoriId: Int, allowStale: Bool) -> [KodikCatalogEntry]? {
    cached
  }

  func catalog(
    shikimoriId: Int,
    token: String,
    client: KodikClient?,
    forceRefresh: Bool
  ) async throws -> [KodikCatalogEntry] {
    forceRefreshCalls.append(forceRefresh)
    return try result.get()
  }
}

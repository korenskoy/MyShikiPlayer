import XCTest
@testable import MyShikiPlayer

@MainActor
final class KodikCatalogViewModelRetryTests: XCTestCase {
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

  func testViewModelRetryLoadsOnlyKodikAndKeepsSelection() async throws {
    let subscription = Anime365Subscription(access: .init(load: { nil }))
    subscription.record(true)

    let client = ArchiveMock { _, _ in throw URLError(.unsupportedURL) }
    var anime365Calls = 0
    client.video = { _ in
      anime365Calls += 1
      return Anime365Catalog.Episode(count: 3, entries: [self.video(7)])
    }
    let repo = StubAnimeDetailsRepository()
    let detail = try detail()
    repo.snapshotResult = .success(
      AnimeDetailRepo.Snapshot(
        detail: detail, stats: nil, kodikCatalog: [kodik], screenshots: [], videos: [],
        related: [], franchiseItems: []
      )
    )
    let viewModel = AnimeDetailsViewModel(
      shikimoriId: 1, configuration: .testing(), currentUserId: nil, session: PlaybackSession(),
      translationClient: client, subscription: subscription, repository: repo
    )
    await viewModel.load()
    await viewModel.translations.load(1)
    let anime365 = try XCTUnwrap(
      viewModel.translations.options(for: 1).first { $0.provider == .anime365 }
    )
    viewModel.translations.choose(anime365)

    repo.snapshotResult = .success(
      AnimeDetailRepo.Snapshot(
        detail: detail, stats: nil, kodikCatalog: [], screenshots: [], videos: [],
        related: [], franchiseItems: [], kodikFailed: true
      )
    )
    await viewModel.load(forceRefresh: true)
    XCTAssertTrue(viewModel.translations.kodikFailed)
    XCTAssertEqual(viewModel.translations.kodik, [kodik])

    repo.reloadKodikResult = KodikCatalogResult(entries: [replacement], failed: false)
    let snapshotCalls = repo.snapshotCallCount
    let anime365Before = anime365Calls
    await viewModel.translations.retryKodik()

    XCTAssertEqual(repo.reloadKodikCallCount, 1)
    XCTAssertEqual(repo.snapshotCallCount, snapshotCalls)
    XCTAssertEqual(anime365Calls, anime365Before)
    XCTAssertEqual(viewModel.translations.kodik, [replacement])
    XCTAssertFalse(viewModel.translations.kodikFailed)
    XCTAssertEqual(viewModel.translations.selected(for: 1), anime365)
    XCTAssertTrue(viewModel.hasTranslationPicker)
  }

  func testViewModelExposesPickerOnKodikFailureWithoutOptionsOrAnime365() async throws {
    let repo = StubAnimeDetailsRepository()
    let detail = try detail()
    repo.snapshotResult = .success(
      AnimeDetailRepo.Snapshot(
        detail: detail, stats: nil, kodikCatalog: [], screenshots: [], videos: [],
        related: [], franchiseItems: [], kodikFailed: true
      )
    )
    let viewModel = AnimeDetailsViewModel(
      shikimoriId: 1, configuration: .testing(), currentUserId: nil, session: PlaybackSession(),
      translationClient: noClient(), subscription: Anime365Subscription(access: .init(load: { nil })), repository: repo
    )

    await viewModel.load()

    XCTAssertFalse(viewModel.canWatch)
    XCTAssertTrue(viewModel.translations.options(for: 1).isEmpty)
    XCTAssertTrue(viewModel.translations.kodikFailed)
    XCTAssertTrue(viewModel.hasTranslationPicker)
  }
}

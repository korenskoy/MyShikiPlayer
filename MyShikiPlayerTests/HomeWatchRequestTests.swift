//
//  HomeWatchRequestTests.swift
//  MyShikiPlayerTests
//

import XCTest
@testable import MyShikiPlayer

@MainActor
final class HomeWatchRequestTests: XCTestCase {
    func testAutoWatchRequiresMatchingAccountTitleAndPlayableStatus() async throws {
        let animeId = Int.random(in: 1_000_000_000...2_000_000_000)
        let watching = try await loadedViewModel(
            animeId: animeId,
            detail: makeDetail(id: animeId, userRate: ("watching", 2)),
            currentUserId: 42
        )
        let matching = HomeWatchRequest(shikimoriId: animeId, userId: 42)
        XCTAssertTrue(watching.vm.canAutoWatch(matching, activeUserId: 42))
        XCTAssertFalse(watching.vm.canAutoWatch(matching, activeUserId: 43))
        XCTAssertFalse(watching.vm.canAutoWatch(
            HomeWatchRequest(shikimoriId: animeId, userId: 43), activeUserId: 43
        ))
        XCTAssertFalse(watching.vm.canAutoWatch(
            HomeWatchRequest(shikimoriId: animeId + 1, userId: 42), activeUserId: 42
        ))

        let completed = try await loadedViewModel(
            animeId: animeId,
            detail: makeDetail(id: animeId, userRate: ("completed", 12)),
            currentUserId: 42
        )
        XCTAssertFalse(completed.vm.canAutoWatch(matching, activeUserId: 42))

        let anons = try await loadedViewModel(
            animeId: animeId,
            detail: makeDetail(id: animeId, status: "anons"),
            currentUserId: 42
        )
        XCTAssertFalse(anons.vm.canAutoWatch(matching, activeUserId: 42))
    }

    func testAutoWatchRejectedBeforeDetailsLoad() {
        let animeId = Int.random(in: 1_000_000_000...2_000_000_000)
        let vm = makeViewModel(animeId: animeId, currentUserId: 42)
        XCTAssertFalse(vm.canAutoWatch(
            HomeWatchRequest(shikimoriId: animeId, userId: 42), activeUserId: 42
        ))
    }

    func testHomeWatchResumesSavedEpisodeAndKeepsItsTranslation() async throws {
        let animeId = Int.random(in: 1_000_000_000...2_000_000_000)
        let store = WatchProgressStore(defaults: nil)
        store.save(shikimoriId: animeId, episode: 3, seconds: 125.5)
        let loaded = try await loadedViewModel(
            animeId: animeId,
            detail: makeDetail(id: animeId, userRate: ("watching", 2)),
            catalog: [makeCatalogEntry(translationId: 7, episodes: [1, 2, 3])],
            progressStore: store
        )

        XCTAssertEqual(loaded.vm.homeWatchEpisode, 3)
        XCTAssertEqual(loaded.vm.prepareHomeWatchEpisode(), 3)
        XCTAssertTrue(loaded.vm.episodeAvailability.canPlay(3))
        XCTAssertEqual(store.resumeSeconds(shikimoriId: animeId, episode: 3), 125.5)

        loaded.vm.playback.watch(3, availability: loaded.vm.episodeAvailability)
        let request = try XCTUnwrap(loaded.vm.playback.request)
        XCTAssertEqual(request.episode, 3)
        XCTAssertEqual(request.option?.provider, .kodik)
        XCTAssertEqual(request.option?.studioId, 7)
    }

    func testHomeWatchUsesNextEpisodeWithoutProgressAndIgnoresOutOfRangeProgress() async throws {
        let animeId = Int.random(in: 1_000_000_000...2_000_000_000)
        let store = WatchProgressStore(defaults: nil)
        let loaded = try await loadedViewModel(
            animeId: animeId,
            detail: makeDetail(id: animeId, episodes: 12, userRate: ("watching", 2)),
            catalog: [makeCatalogEntry(translationId: 7, episodes: [1, 2, 3, 4])],
            progressStore: store
        )

        XCTAssertEqual(loaded.vm.homeWatchEpisode, 3)

        store.save(shikimoriId: animeId, episode: 99, seconds: 120)
        XCTAssertEqual(loaded.vm.homeWatchEpisode, 3)
    }

    func testHomeWatchFallsBackWhenSavedEpisodeIsUnavailable() async throws {
        let animeId = Int.random(in: 1_000_000_000...2_000_000_000)
        let store = WatchProgressStore(defaults: nil)
        store.save(shikimoriId: animeId, episode: 2, seconds: 120)
        let loaded = try await loadedViewModel(
            animeId: animeId,
            detail: makeDetail(id: animeId, episodes: 3, userRate: ("watching", 1)),
            catalog: [makeCatalogEntry(translationId: 7, episodes: [1, 3])],
            progressStore: store
        )

        XCTAssertEqual(loaded.vm.homeWatchEpisode, 2)
        XCTAssertEqual(loaded.vm.prepareHomeWatchEpisode(), 3)
    }

    func testHomeWatchShowsAlternativesWhenSavedTranslationLacksEpisode() async throws {
        let animeId = Int.random(in: 1_000_000_000...2_000_000_000)
        let loaded = try await loadedViewModel(
            animeId: animeId,
            detail: makeDetail(id: animeId, episodes: 3, userRate: ("watching", 1)),
            catalog: [
                makeCatalogEntry(translationId: 7, episodes: [1]),
                makeCatalogEntry(translationId: 8, episodes: [1, 3])
            ]
        )
        let firstEpisode = try XCTUnwrap(loaded.vm.translations.options(for: 1).first { $0.studioId == 7 })
        loaded.vm.translations.choose(firstEpisode)

        XCTAssertEqual(loaded.vm.prepareHomeWatchEpisode(), 3)
        loaded.vm.playback.watch(3, availability: loaded.vm.episodeAvailability)

        XCTAssertNil(loaded.vm.playback.request)
        guard case .alternatives(let episode) = loaded.vm.playback.prompt else {
            return XCTFail("Expected the same alternatives prompt as the details card")
        }
        XCTAssertEqual(episode, 3)
    }

    func testAutoWatchDoesNotReturnToAlreadyWatchedOrUnairedEpisodes() async throws {
        let store = WatchProgressStore(defaults: nil)
        store.save(shikimoriId: 7, episode: 1, seconds: 100)
        let loaded = try await loadedViewModel(
            animeId: 7,
            detail: makeDetail(id: 7, episodes: 12, userRate: ("watching", 2)),
            catalog: [makeCatalogEntry(translationId: 7, episodes: [1, 2])],
            progressStore: store
        )
        XCTAssertEqual(loaded.vm.homeWatchEpisode, 3)
        XCTAssertNil(loaded.vm.prepareHomeWatchEpisode())

        let caughtUp = try await loadedViewModel(
            animeId: 7,
            detail: makeDetail(id: 7, episodes: 3, status: "ongoing", userRate: ("watching", 3))
        )
        XCTAssertFalse(caughtUp.vm.canAutoWatch(HomeWatchRequest(shikimoriId: 7, userId: 42), activeUserId: 42))
    }

    // MARK: - Helpers

    private func loadedViewModel(
        animeId: Int,
        detail: AnimeDetail,
        catalog: [KodikCatalogEntry] = [],
        currentUserId: Int? = 42,
        progressStore: WatchProgressStore? = nil
    ) async throws -> (vm: AnimeDetailsViewModel, repository: HomeWatchDetailsRepository) {
        let repository = HomeWatchDetailsRepository(detail: detail, catalog: catalog)
        let vm = makeViewModel(
            animeId: animeId,
            currentUserId: currentUserId,
            repository: repository,
            progressStore: progressStore
        )
        await vm.load()
        return (vm, repository)
    }

    private func makeViewModel(
        animeId: Int,
        currentUserId: Int?,
        repository: AnimeDetailsRepository? = nil,
        progressStore: WatchProgressStore? = nil
    ) -> AnimeDetailsViewModel {
        let session = PlaybackSession(
            sourceRegistry: SourceRegistry(adapters: [:]),
            progressStore: progressStore ?? WatchProgressStore(defaults: nil)
        )
        return AnimeDetailsViewModel(
            shikimoriId: animeId,
            configuration: .testing(),
            currentUserId: currentUserId,
            session: session,
            repository: repository ?? HomeWatchDetailsRepository(detail: nil),
            mutations: HomeWatchMutationStub()
        )
    }

    private func makeDetail(
        id: Int,
        episodes: Int = 12,
        status: String = "released",
        userRate: (status: String, episodes: Int)? = nil
    ) throws -> AnimeDetail {
        let rate = userRate.map {
            #", "userRate":{"id":1,"score":7,"status":"\#($0.status)","episodes":\#($0.episodes),"rewatches":0}"#
        } ?? ""
        let json = """
        {"id":\(id),"name":"Offline","russian":"Тест","status":"\(status)","episodes":\(episodes),"episodesAired":\(episodes)\(rate)}
        """
        return try JSONDecoder().decode(AnimeDetail.self, from: Data(json.utf8))
    }

    private func makeCatalogEntry(translationId: Int, episodes: [Int]) -> KodikCatalogEntry {
        let map = Dictionary(uniqueKeysWithValues: episodes.map { ($0, "https://kodik/\(translationId)/\($0)") })
        return KodikCatalogEntry(
            translation: KodikTranslation(id: translationId, title: "Studio \(translationId)", kind: .voice),
            episodes: map,
            fallbackLink: nil
        )
    }
}

@MainActor
private final class HomeWatchDetailsRepository: AnimeDetailsRepository {
    private let detail: AnimeDetail?
    private let catalog: [KodikCatalogEntry]

    init(detail: AnimeDetail?, catalog: [KodikCatalogEntry] = []) {
        self.detail = detail
        self.catalog = catalog
    }

    func cachedSnapshot(id: Int, allowStale: Bool) -> AnimeDetailRepo.Snapshot? { nil }

    func snapshot(
        id: Int,
        configuration: ShikimoriConfiguration,
        kodikClient: KodikClient,
        forceRefresh: Bool
    ) async throws -> AnimeDetailRepo.Snapshot {
        guard let detail else { throw URLError(.notConnectedToInternet) }
        return AnimeDetailRepo.Snapshot(
            detail: detail, stats: nil, kodikCatalog: catalog, screenshots: [], videos: [],
            related: [], franchiseItems: []
        )
    }

    func reloadKodikCatalog(id: Int, kodikClient: KodikClient) async -> KodikCatalogResult {
        KodikCatalogResult(entries: catalog, failed: false)
    }
}

@MainActor
private final class HomeWatchMutationStub: UserRateMutating {
    func updateUserRate(
        configuration: ShikimoriConfiguration, animeId: Int, userId: Int, rateId: Int, changes: UserRatePatch
    ) async throws -> UserRateMutationResult {
        throw URLError(.unsupportedURL)
    }

    func fetchUserRate(configuration: ShikimoriConfiguration, rateId: Int) async throws -> UserRateV2 {
        throw URLError(.unsupportedURL)
    }

    func createUserRate(
        configuration: ShikimoriConfiguration, animeId: Int, userId: Int, status: String,
        score: Int?, episodesWatched: Int?
    ) async throws -> UserRateMutationResult {
        throw URLError(.unsupportedURL)
    }

    func deleteUserRate(
        configuration: ShikimoriConfiguration, animeId: Int, userId: Int, rateId: Int
    ) async throws {
        throw URLError(.unsupportedURL)
    }

    func toggleFavorite(
        configuration: ShikimoriConfiguration, animeId: Int, userId: Int, currentlyFavorite: Bool
    ) async throws -> Bool {
        throw URLError(.unsupportedURL)
    }
}

//
//  AnimeDetailsViewModelTests.swift
//  MyShikiPlayerTests
//

import XCTest
@testable import MyShikiPlayer

/// Covers the public surface of `AnimeDetailsViewModel`:
/// - snapshot → published state mapping (`load()`)
/// - SWR fallback when refresh fails after a cached render
/// - derived UI properties (title, episode count, posters, trailers).
///
/// Network mutation paths (`setStatus`, `toggleFavorite`, `markEpisodeWatched`)
/// are exercised by `ShikimoriAPITests` against `ShikimoriRESTClient` directly;
/// duplicating that here would only retest URLProtocol plumbing.
@MainActor
final class AnimeDetailsViewModelTests: XCTestCase {

    // MARK: - load()

    func testLoadAppliesSnapshotToPublishedState() async {
        let repo = StubAnimeDetailsRepository()
        let snapshot = makeSnapshot(
            detail: makeDetail(id: 42, name: "Cowboy Bebop", russian: "Ковбой Бибоп"),
            catalog: [makeCatalogEntry(translationId: 7, episodes: [1, 2, 3])],
            related: [makeListItem(id: 100, name: "Lain")]
        )
        repo.snapshotResult = .success(snapshot)
        let viewModel = makeViewModel(repository: repo, shikimoriId: 42)

        await viewModel.load()

        XCTAssertEqual(viewModel.detail?.id, 42)
        XCTAssertEqual(viewModel.detail?.russian, "Ковбой Бибоп")
        XCTAssertEqual(viewModel.catalogEntries.count, 1)
        XCTAssertEqual(viewModel.related.first?.id, 100)
        XCTAssertEqual(viewModel.selectedTranslationId, 7)
        guard case .content = viewModel.state else {
            return XCTFail("Expected .content after successful load, got \(viewModel.state)")
        }
    }

    func testLoadAppliesUserRateFromDetail() async {
        let repo = StubAnimeDetailsRepository()
        repo.snapshotResult = .success(
            makeSnapshot(
                detail: makeDetail(
                    favoured: true,
                    userRate: UserRateREST(id: 99, score: 8, status: "watching", episodes: 5, rewatches: 0)
                )
            )
        )
        let viewModel = makeViewModel(repository: repo)

        await viewModel.load()

        XCTAssertEqual(viewModel.userRateId, 99)
        XCTAssertEqual(viewModel.userScore, 8)
        XCTAssertEqual(viewModel.userStatus, "watching")
        XCTAssertEqual(viewModel.userEpisodesWatched, 5)
        XCTAssertTrue(viewModel.isFavorite)
    }

    func testLoadClearsUserRateWhenAbsent() async {
        let repo = StubAnimeDetailsRepository()
        repo.snapshotResult = .success(makeSnapshot(detail: makeDetail(userRate: nil)))
        let viewModel = makeViewModel(repository: repo)

        await viewModel.load()

        XCTAssertNil(viewModel.userRateId)
        XCTAssertNil(viewModel.userStatus)
        XCTAssertNil(viewModel.userScore)
        XCTAssertEqual(viewModel.userEpisodesWatched, 0)
    }

    func testLoadDoesNotRollBackUserEpisodesWatched() async {
        // Regression — episode counters via the monotonic `max()` defense
        // applied even without a tracked local mutation. Exercises the
        // belt-and-suspenders path in `apply(snapshot:)`.
        let repo = StubAnimeDetailsRepository()
        repo.snapshotResult = .success(
            makeSnapshot(
                detail: makeDetail(
                    userRate: UserRateREST(id: 1, score: nil, status: "watching", episodes: 9, rewatches: 0)
                )
            )
        )
        let viewModel = makeViewModel(repository: repo)
        await viewModel.load()
        XCTAssertEqual(viewModel.userEpisodesWatched, 9)

        repo.snapshotResult = .success(
            makeSnapshot(
                detail: makeDetail(
                    userRate: UserRateREST(id: 1, score: nil, status: "watching", episodes: 8, rewatches: 0)
                )
            )
        )
        await viewModel.load(forceRefresh: true)

        XCTAssertEqual(viewModel.userEpisodesWatched, 9)
    }

    func testLoadPreservesUserRateAfterRecentMutation() async {
        // Regression — after a local user_rate mutation a concurrent
        // `load(forceRefresh:)` may apply a snapshot whose user_rate was
        // GET-ed before the PATCH landed server-side. Within the guard
        // window the snapshot's user_rate must be ignored entirely so
        // status / score / episodes don't visibly revert.
        let mutations = StubUserRateMutating()
        mutations.nextUpdateResult = UserRateMutationResult(
            rateId: 1,
            status: "completed",
            score: 7,
            episodesWatched: 12
        )
        let repo = StubAnimeDetailsRepository()
        // First load: seeds VM with pre-mutation state.
        repo.snapshotResult = .success(
            makeSnapshot(
                detail: makeDetail(
                    episodes: 12,
                    episodesAired: 12,
                    userRate: UserRateREST(id: 1, score: 7, status: "watching", episodes: 11, rewatches: 0)
                )
            )
        )
        let viewModel = makeViewModel(repository: repo, currentUserId: 42, mutations: mutations)
        await viewModel.load()
        XCTAssertEqual(viewModel.userStatus, "watching")
        XCTAssertEqual(viewModel.userEpisodesWatched, 11)

        // Drive the mutation: marks the final episode → server auto-flips
        // status to "completed", score is unchanged.
        await viewModel.markEpisodeWatched(12) { 42 }
        XCTAssertEqual(viewModel.userStatus, "completed")
        XCTAssertEqual(viewModel.userScore, 7)
        XCTAssertEqual(viewModel.userEpisodesWatched, 12)

        // Stale snapshot — GET issued before the PATCH applied.
        repo.snapshotResult = .success(
            makeSnapshot(
                detail: makeDetail(
                    episodes: 12,
                    episodesAired: 12,
                    userRate: UserRateREST(id: 1, score: 5, status: "watching", episodes: 11, rewatches: 0)
                )
            )
        )
        await viewModel.load(forceRefresh: true)

        XCTAssertEqual(viewModel.userStatus, "completed")
        XCTAssertEqual(viewModel.userScore, 7)
        XCTAssertEqual(viewModel.userEpisodesWatched, 12)
    }

    func testLoadKeepsStaleSnapshotWhenRefreshFails() async {
        let repo = StubAnimeDetailsRepository()
        repo.cached = makeSnapshot(detail: makeDetail(id: 7, russian: "Кэш"))
        repo.snapshotResult = .failure(DetailsStubError.unreachable)
        let viewModel = makeViewModel(repository: repo, shikimoriId: 7)

        await viewModel.load()

        // Stale data wins over the refresh error — UI shouldn't blank out.
        XCTAssertEqual(viewModel.detail?.id, 7)
        guard case .content = viewModel.state else {
            return XCTFail("Expected .content while a stale snapshot is visible, got \(viewModel.state)")
        }
    }

    func testLoadShowsErrorWhenNoCachedSnapshotAndRefreshFails() async {
        let repo = StubAnimeDetailsRepository()
        repo.snapshotResult = .failure(DetailsStubError.unreachable)
        let viewModel = makeViewModel(repository: repo)

        await viewModel.load()

        guard case .error = viewModel.state else {
            return XCTFail("Expected .error when nothing is loadable, got \(viewModel.state)")
        }
        XCTAssertNil(viewModel.detail)
    }

    // MARK: - Derived state

    func testTitlePrefersRussianWhenPresent() async {
        let viewModel = await loaded(detail: makeDetail(name: "Bleach", russian: "Блич"))
        XCTAssertEqual(viewModel.title, "Блич")
    }

    func testTitleFallsBackToNameWhenRussianBlank() async {
        let viewModel = await loaded(detail: makeDetail(name: "Bleach", russian: ""))
        XCTAssertEqual(viewModel.title, "Bleach")
    }

    func testTitleFallsBackToDashWhenDetailMissing() {
        let viewModel = makeViewModel(repository: StubAnimeDetailsRepository())
        XCTAssertEqual(viewModel.title, "—")
    }

    func testEpisodeCountUsesKodikCatalogWhenAvailable() async {
        let viewModel = await loaded(
            detail: makeDetail(episodes: 12, episodesAired: 12),
            catalog: [makeCatalogEntry(translationId: 1, episodes: [1, 2, 3, 4, 5, 6, 7, 8])]
        )
        XCTAssertEqual(viewModel.episodeCount, 8)
    }

    func testEpisodeCountFallsBackToDetailWhenNoKodik() async {
        let viewModel = await loaded(detail: makeDetail(episodes: 24, episodesAired: 24))
        XCTAssertEqual(viewModel.episodeCount, 24)
    }

    func testNextEpisodeToWatchClampsAboveOneAndBelowEpisodeCount() async {
        // userRate.episodes = 99, total = 12 → next is clamped to 12.
        let viewModel = await loaded(
            detail: makeDetail(
                episodes: 12,
                episodesAired: 12,
                userRate: UserRateREST(id: 1, score: nil, status: "watching", episodes: 99, rewatches: 0)
            )
        )
        XCTAssertEqual(viewModel.nextEpisodeToWatch, 12)
    }

    func testNextEpisodeToWatchIsAtLeastOne() async {
        // No user rate, no episodes → fallback path returns at least 1.
        let viewModel = await loaded(detail: makeDetail(episodes: 0, episodesAired: 0))
        XCTAssertGreaterThanOrEqual(viewModel.nextEpisodeToWatch, 1)
    }

    func testIsAnonsTrueWhenAnonsFlagSet() async {
        let viewModel = await loaded(detail: makeDetail(status: "anons", anons: true))
        XCTAssertTrue(viewModel.isAnons)
    }

    func testIsAnonsFalseWhenStatusReleased() async {
        let viewModel = await loaded(detail: makeDetail(status: "released"))
        XCTAssertFalse(viewModel.isAnons)
    }

    // MARK: - Posters & previews

    func testPosterURLIgnoresMissingPlaceholder() async {
        // The fixture/`anime_detail.json` populates every image slot with
        // `missing_*.jpg` — VM must not return any of those.
        let viewModel = await loaded(
            detail: makeDetail(image: AnimeImageURLs(
                original: "/assets/globals/missing_original.jpg",
                preview: "/assets/globals/missing_preview.jpg",
                x96: "/assets/globals/missing_x96.jpg",
                x48: "/assets/globals/missing_x48.jpg"
            ))
        )
        XCTAssertNil(viewModel.posterURL)
    }

    func testPosterURLResolvesAbsoluteRESTImage() async {
        let viewModel = await loaded(
            detail: makeDetail(image: AnimeImageURLs(
                original: "https://cdn.example/anime/42.jpg",
                preview: nil,
                x96: nil,
                x48: nil
            ))
        )
        XCTAssertEqual(viewModel.posterURL?.absoluteString, "https://cdn.example/anime/42.jpg")
    }

    func testEpisodePreviewsExtractFromVideos() async {
        let videos = [
            AnimeVideoREST(id: 1, url: nil, imageUrl: "http://img/01.jpg",
                           playerUrl: nil, name: "01", kind: "episode_preview", hosting: nil),
            AnimeVideoREST(id: 2, url: nil, imageUrl: "https://img/03.jpg",
                           playerUrl: nil, name: "03", kind: "episode_preview", hosting: nil),
            AnimeVideoREST(id: 3, url: nil, imageUrl: "https://img/op.jpg",
                           playerUrl: nil, name: "Opening", kind: "op", hosting: nil)
        ]
        let viewModel = await loaded(detail: makeDetail(videos: videos))

        XCTAssertEqual(viewModel.episodePreviews.count, 2)
        // http URL is upgraded to https for ATS compliance.
        XCTAssertEqual(viewModel.episodePreviews[1]?.scheme, "https")
        XCTAssertEqual(viewModel.episodePreviews[3]?.absoluteString, "https://img/03.jpg")
    }

    func testTrailerVideosExcludeEpisodePreviews() async {
        let videos = [
            AnimeVideoREST(id: 1, url: "https://yt/op", imageUrl: nil,
                           playerUrl: nil, name: "OP", kind: "op", hosting: nil),
            AnimeVideoREST(id: 2, url: "https://yt/ep1", imageUrl: nil,
                           playerUrl: nil, name: "01", kind: "episode_preview", hosting: nil),
            AnimeVideoREST(id: 3, url: "https://yt/pv", imageUrl: nil,
                           playerUrl: nil, name: "PV", kind: "pv", hosting: nil)
        ]
        let viewModel = await loaded(detail: makeDetail(videos: videos))

        XCTAssertEqual(viewModel.trailerVideos.map(\.id), [1, 3])
    }
}

extension AnimeDetailsViewModelTests {
    func testDetailsRomajiTitleFlowsThroughCatalogPlaybackAndHistory() async throws {
        let filename = "details-title-romaji-\(UUID().uuidString).json"
        let history = WatchHistoryStore(filename: filename)
        addTeardownBlock {
            let file = URL.cachesDirectory.appending(path: "MyShikiPlayer").appending(path: filename)
            try? FileManager.default.removeItem(at: file)
        }
        let session = PlaybackSession(
            sourceRegistry: SourceRegistry(adapters: [.kodik: DetailsTitleSourceMock()]),
            progressStore: WatchProgressStore(defaults: nil),
            historyStore: history
        )
        defer { session.closePlayback() }
        let repo = StubAnimeDetailsRepository()
        repo.snapshotResult = .success(
            makeSnapshot(
                detail: makeDetail(id: 42, name: "Cowboy Bebop", russian: "Ковбой Бибоп"),
                catalog: [makeCatalogEntry(translationId: 7, episodes: [1])]
            )
        )
        let viewModel = AnimeDetailsViewModel(
            shikimoriId: 42,
            configuration: .testing(),
            currentUserId: nil,
            session: session,
            repository: repo,
            mutations: StubUserRateMutating(),
            settingsDefaults: UserDefaults(suiteName: "DetailsTitleRomaji.\(UUID().uuidString)")!
        )

        await viewModel.load()

        XCTAssertEqual(viewModel.title, "Ковбой Бибоп")
        XCTAssertEqual(viewModel.romajiTitle, "Cowboy Bebop")
        XCTAssertEqual(viewModel.translations.title, "Ковбой Бибоп")
        XCTAssertEqual(viewModel.translations.titleRomaji, "Cowboy Bebop")

        let option = TranslationOption(
            provider: .kodik, studioId: 7, author: "Studio", language: "ru", kind: "озвучка"
        )
        try await viewModel.playback.start(episode: 1, option: option)

        XCTAssertEqual(history.events.last?.action, .started)
        XCTAssertEqual(history.events.last?.title, "Ковбой Бибоп")
        XCTAssertEqual(history.events.last?.titleRomaji, "Cowboy Bebop")

        session.persistProgressIfDue(position: 100, duration: 1_000)
        let progress = history.events.last { $0.action == .progress }
        XCTAssertEqual(progress?.title, "Ковбой Бибоп")
        XCTAssertEqual(progress?.titleRomaji, "Cowboy Bebop")

        session.reportWatchedIfSufficient(episode: 1, position: 900, duration: 1_000)
        let completed = history.events.last { $0.action == .completed }
        XCTAssertEqual(completed?.title, "Ковбой Бибоп")
        XCTAssertEqual(completed?.titleRomaji, "Cowboy Bebop")
    }
}

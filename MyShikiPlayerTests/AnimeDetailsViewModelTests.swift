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
        repo.snapshotResult = .failure(StubError.unreachable)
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
        repo.snapshotResult = .failure(StubError.unreachable)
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

    // MARK: - Helpers

    private func makeViewModel(
        repository: AnimeDetailsRepository,
        shikimoriId: Int = 1,
        currentUserId: Int? = nil,
        mutations: UserRateMutating? = nil,
        settingsDefaults: UserDefaults? = nil
    ) -> AnimeDetailsViewModel {
        // Default param expressions are evaluated in nonisolated context, so
        // a @MainActor `NoopUserRateMutating()` can't be the literal default —
        // resolve here where we have main-actor isolation.
        let resolvedDefaults = settingsDefaults
            ?? UserDefaults(suiteName: "AnimeDetailsViewModelTests.\(UUID().uuidString)")!
        return AnimeDetailsViewModel(
            shikimoriId: shikimoriId,
            configuration: .testing(),
            currentUserId: currentUserId,
            session: PlaybackSession(),
            kodikClient: KodikClient(),
            repository: repository,
            mutations: mutations ?? NoopUserRateMutating(),
            settingsDefaults: resolvedDefaults
        )
    }

    private func loaded(
        detail: AnimeDetail,
        catalog: [KodikCatalogEntry] = [],
        related: [AnimeListItem] = []
    ) async -> AnimeDetailsViewModel {
        let repo = StubAnimeDetailsRepository()
        repo.snapshotResult = .success(
            makeSnapshot(detail: detail, catalog: catalog, related: related)
        )
        let viewModel = makeViewModel(repository: repo, shikimoriId: detail.id)
        await viewModel.load()
        return viewModel
    }

    private func makeSnapshot(
        detail: AnimeDetail,
        catalog: [KodikCatalogEntry] = [],
        related: [AnimeListItem] = []
    ) -> AnimeDetailRepo.Snapshot {
        AnimeDetailRepo.Snapshot(
            detail: detail,
            stats: nil,
            kodikCatalog: catalog,
            screenshots: [],
            videos: detail.videos ?? [],
            related: related,
            franchiseItems: []
        )
    }

    private func makeCatalogEntry(translationId: Int, episodes: [Int]) -> KodikCatalogEntry {
        let map = Dictionary(uniqueKeysWithValues: episodes.map { ($0, "https://kodik/\($0)") })
        return KodikCatalogEntry(
            translation: KodikTranslation(id: translationId, title: "Studio \(translationId)", kind: .voice),
            episodes: map,
            fallbackLink: nil
        )
    }

    private func makeListItem(id: Int, name: String) -> AnimeListItem {
        AnimeListItem(
            id: id,
            name: name,
            russian: nil,
            image: nil,
            url: nil,
            kind: "tv",
            score: nil,
            status: "released",
            episodes: 12,
            episodesAired: 12,
            airedOn: nil,
            releasedOn: nil
        )
    }

    func makeDetail(
        id: Int = 1,
        name: String = "Anime",
        russian: String? = "Аниме",
        status: String? = "released",
        anons: Bool? = nil,
        ongoing: Bool? = nil,
        episodes: Int? = 12,
        episodesAired: Int? = 12,
        image: AnimeImageURLs? = nil,
        videos: [AnimeVideoREST]? = nil,
        favoured: Bool? = nil,
        userRate: UserRateREST? = nil
    ) -> AnimeDetail {
        AnimeDetail(
            id: id,
            name: name,
            russian: russian,
            image: image,
            url: nil,
            kind: "tv",
            score: "7.5",
            status: status,
            episodes: episodes,
            episodesAired: episodesAired,
            airedOn: nil,
            releasedOn: nil,
            rating: nil,
            english: nil,
            japanese: nil,
            synonyms: nil,
            licenseNameRu: nil,
            duration: 24,
            description: nil,
            descriptionHtml: nil,
            descriptionSource: nil,
            franchise: nil,
            favoured: favoured,
            anons: anons,
            ongoing: ongoing,
            threadId: nil,
            topicId: nil,
            myanimelistId: nil,
            updatedAt: nil,
            nextEpisodeAt: nil,
            fansubbers: nil,
            fandubbers: nil,
            licensors: nil,
            genres: nil,
            studios: nil,
            videos: videos,
            screenshots: nil,
            userRate: userRate
        )
    }
}

extension AnimeDetailsViewModelTests {
    func testCanWatchFalseWhenCatalogLoadedWithoutSources() async {
        let viewModel = await loaded(detail: makeDetail(episodes: 12, episodesAired: 12))

        XCTAssertTrue(viewModel.isCatalogKnown)
        XCTAssertFalse(viewModel.canWatch)
        XCTAssertFalse(viewModel.canPlay(episode: 1))
    }

    func testCanWatchTrueWhileCatalogNotLoaded() {
        let viewModel = makeViewModel(repository: StubAnimeDetailsRepository(), shikimoriId: 1)

        XCTAssertFalse(viewModel.isCatalogKnown)
        XCTAssertTrue(viewModel.canWatch)
        XCTAssertTrue(viewModel.canPlay(episode: 1))
    }

    func testNextEpisodeToWatchSkipsToEpisodeWithSource() async {
        let viewModel = await loaded(
            detail: makeDetail(
                episodes: 12,
                episodesAired: 12,
                userRate: UserRateREST(id: 1, score: nil, status: "watching", episodes: 2, rewatches: 0)
            ),
            catalog: [makeCatalogEntry(translationId: 1, episodes: [5, 6])]
        )

        XCTAssertEqual(viewModel.nextEpisodeToWatch, 5)
    }

    func testMarkEpisodeWatchedUsesKnownTotalForCompletion() async {
        let cases: [(total: Int?, status: String?)] = [(12, nil), (nil, nil), (0, nil), (8, "completed"), (7, nil)]

        for (total, status) in cases {
            let mutations = StubUserRateMutating()
            mutations.nextUpdateResult = UserRateMutationResult(
                rateId: 1,
                status: status ?? "watching",
                score: nil,
                episodesWatched: 8
            )
            let repo = StubAnimeDetailsRepository()
            repo.snapshotResult = .success(makeSnapshot(detail: makeDetail(
                status: "ongoing",
                ongoing: true,
                episodes: total,
                episodesAired: 8,
                userRate: UserRateREST(id: 1, score: nil, status: "watching", episodes: 7, rewatches: 0)
            )))
            let viewModel = makeViewModel(repository: repo, currentUserId: 42, mutations: mutations)
            await viewModel.load()

            await viewModel.markEpisodeWatched(8) { 42 }

            XCTAssertEqual(mutations.updatedEpisodesWatched, 8)
            XCTAssertEqual(mutations.updatedStatus, status, "Total episodes: \(String(describing: total))")
            XCTAssertNil(mutations.updatedChanges?.text)
            XCTAssertNil(mutations.updatedChanges?.rewatches)
        }
    }
}

extension AnimeDetailsViewModelTests {
    func testEditorUsesCurrentRateAndUpdatesScoreStatusAndProgress() async {
        let repo = StubAnimeDetailsRepository()
        repo.snapshotResult = .success(makeSnapshot(detail: makeDetail(
            userRate: UserRateREST(
                id: 1, score: 7, status: "watching", episodes: 3, rewatches: 1
            )
        )))
        let viewModel = makeViewModel(repository: repo, currentUserId: 42)
        await viewModel.load()

        let editor = viewModel.makeRateEditor()
        XCTAssertEqual(editor?.userId, 42)
        XCTAssertEqual(editor?.rateId, 1)
        XCTAssertEqual(editor?.animeId, viewModel.shikimoriId)

        viewModel.apply(mutationResult: UserRateMutationResult(
            rateId: 1, status: "completed", score: 9, episodesWatched: 4,
            rewatches: 3, text: ""
        ))

        XCTAssertEqual(viewModel.userStatus, "completed")
        XCTAssertEqual(viewModel.userScore, 9)
        XCTAssertEqual(viewModel.userEpisodesWatched, 4)
    }
}

extension AnimeDetailsViewModelTests {
    func loadedForMarking(
        _ mutations: StubUserRateMutating,
        userId: Int? = 42,
        detail: AnimeDetail? = nil,
        settingsDefaults: UserDefaults? = nil
    ) async -> AnimeDetailsViewModel {
        let repo = StubAnimeDetailsRepository()
        let rate = UserRateREST(id: 1, score: 7, status: "watching", episodes: 1, rewatches: 2)
        repo.snapshotResult = .success(makeSnapshot(detail: detail ?? makeDetail(episodes: 3, episodesAired: 3, userRate: rate)))
        let viewModel = makeViewModel(
            repository: repo,
            currentUserId: userId,
            mutations: mutations,
            settingsDefaults: settingsDefaults
        )
        await viewModel.load()
        return viewModel
    }

    func testManualMarkRespectsAiredLimitAndAccount() async {
        let mutations = StubUserRateMutating()
        let ongoing = await loadedForMarking(mutations, detail: makeDetail(status: "ongoing", episodesAired: 5))
        XCTAssertTrue(ongoing.canMarkWatched(upTo: 5))
        XCTAssertFalse(ongoing.canMarkWatched(upTo: 6))

        for detail in [
            makeDetail(status: "ongoing", episodesAired: 0),
            makeDetail(status: "anons"),
            makeDetail(episodes: nil, episodesAired: nil)
        ] {
            let viewModel = await loadedForMarking(mutations, detail: detail)
            XCTAssertFalse(viewModel.canMarkWatched(upTo: 1))
        }

        let noAccount = await loadedForMarking(mutations, userId: nil)
        XCTAssertFalse(noAccount.canMarkWatched(upTo: 2))
        await noAccount.markEpisodesWatched(upTo: 2, from: 1, expectedUserId: nil)
        XCTAssertEqual(mutations.updateCallCount, 0)
    }

    func testMarkEpisodesWatchedUpToSendsOneRequestAndCompletes() async {
        let mutations = StubUserRateMutating()
        mutations.nextUpdateResult = UserRateMutationResult(
            rateId: 1, status: "completed", score: 7, episodesWatched: 3
        )
        let viewModel = await loadedForMarking(mutations)

        await viewModel.markEpisodesWatched(upTo: 3, from: 1, expectedUserId: 99)
        await viewModel.markEpisodesWatched(upTo: 3, from: 0, expectedUserId: 42)
        await viewModel.markEpisodesWatched(upTo: 4, from: 1, expectedUserId: 42)
        XCTAssertEqual(mutations.updateCallCount, 0)

        await viewModel.markEpisodesWatched(upTo: 3, from: 1, expectedUserId: 42)

        XCTAssertEqual(mutations.updateCallCount, 1)
        XCTAssertEqual(mutations.updatedChanges, UserRatePatch(status: "completed", episodesWatched: 3))
        XCTAssertEqual(viewModel.userEpisodesWatched, 3)
        XCTAssertEqual(viewModel.userStatus, "completed")
        XCTAssertEqual(viewModel.userScore, 7)
        XCTAssertFalse(viewModel.episodeMarkFailed)

        await viewModel.markEpisodesWatched(upTo: 3, from: 3, expectedUserId: 42)
        await viewModel.markEpisodesWatched(upTo: 2, from: 3, expectedUserId: 42)
        XCTAssertEqual(mutations.updateCallCount, 1)
    }

    func testMarkEpisodesWatchedCreatesRateWhenAbsent() async {
        let mutations = StubUserRateMutating()
        mutations.nextCreateResult = UserRateMutationResult(
            rateId: 9, status: "watching", score: 0, episodesWatched: 2
        )
        let viewModel = await loadedForMarking(mutations, detail: makeDetail(episodes: 3, episodesAired: 3))

        await viewModel.markEpisodesWatched(upTo: 2, from: 0, expectedUserId: 42)

        XCTAssertEqual(mutations.createCallCount, 1)
        XCTAssertEqual(mutations.createdStatus, "watching")
        XCTAssertEqual(mutations.createdEpisodesWatched, 2)
        XCTAssertEqual(viewModel.userRateId, 9)
        XCTAssertEqual(viewModel.userEpisodesWatched, 2)
    }

    func testMarkEpisodesWatchedFailureShowsErrorWithoutProgressAndRetryWorks() async {
        let mutations = StubUserRateMutating()
        mutations.onUpdate = { _ in throw URLError(.notConnectedToInternet) }
        let viewModel = await loadedForMarking(mutations)

        await viewModel.markEpisodesWatched(upTo: 2, from: 1, expectedUserId: 42)

        XCTAssertEqual(mutations.updateCallCount, 1)
        XCTAssertEqual(viewModel.userEpisodesWatched, 1)
        XCTAssertEqual(viewModel.userStatus, "watching")
        XCTAssertEqual(viewModel.userScore, 7)
        XCTAssertTrue(viewModel.episodeMarkFailed)
        XCTAssertFalse(viewModel.isUpdatingList)

        mutations.onUpdate = { changes in
            UserRateMutationResult(
                rateId: 1, status: "watching", score: 7,
                episodesWatched: changes.episodesWatched ?? 0
            )
        }
        await viewModel.markEpisodesWatched(upTo: 2, from: 1, expectedUserId: 42)

        XCTAssertEqual(mutations.updateCallCount, 2)
        XCTAssertEqual(viewModel.userEpisodesWatched, 2)
        XCTAssertFalse(viewModel.episodeMarkFailed)
    }

    func testManualMarkRejectsConcurrentEditsAndKeepsLaterPlaybackProgress() async {
        let started = expectation(description: "started")
        let mutations = StubUserRateMutating()
        var continuation: CheckedContinuation<UserRateMutationResult, Error>?
        mutations.onUpdate = { _ in
            try await withCheckedThrowingContinuation { pending in
                continuation = pending
                started.fulfill()
            }
        }
        let viewModel = await loadedForMarking(mutations)

        let first = Task {
            await viewModel.markEpisodesWatched(upTo: 2, from: 1, expectedUserId: 42)
        }
        await fulfillment(of: [started], timeout: 2)
        XCTAssertTrue(viewModel.isUpdatingList)
        XCTAssertFalse(viewModel.canMarkWatched(upTo: 3))
        await viewModel.markEpisodesWatched(upTo: 3, from: 1, expectedUserId: 42)
        XCTAssertEqual(mutations.updateCallCount, 1)

        let reported = expectation(description: "player reported episode 3")
        let playback = Task {
            reported.fulfill()
            await viewModel.markEpisodeWatched(3) { 42 }
        }
        await fulfillment(of: [reported], timeout: 2)
        XCTAssertEqual(mutations.updateCallCount, 1)
        mutations.onUpdate = nil
        mutations.nextUpdateResult = UserRateMutationResult(rateId: 1, status: "completed", score: 7, episodesWatched: 3)
        continuation?.resume(returning: UserRateMutationResult(
            rateId: 1, status: "watching", score: 7, episodesWatched: 2
        ))
        await first.value
        await playback.value

        XCTAssertFalse(viewModel.isUpdatingList)
        XCTAssertEqual(viewModel.userEpisodesWatched, 3)
        XCTAssertEqual(mutations.updateCallCount, 2)
    }
}

// MARK: - Test doubles

private actor DetailsTitleSourceMock: SourceAdapter {
    nonisolated let provider: SourceProvider = .kodik

    func resolve(request: SourceResolutionRequest) async throws -> SourceResolutionResult {
        SourceResolutionResult(streams: [
            SourceStream(
                qualityLabel: "720p",
                studioLabel: "Studio",
                studioId: request.preferredTranslationId ?? 7,
                url: URL(fileURLWithPath: "/sample/\(request.episode)"),
                openingRangeSeconds: nil,
                endingRangeSeconds: nil
            ),
        ])
    }
}

@MainActor
final class StubAnimeDetailsRepository: AnimeDetailsRepository {
    var cached: AnimeDetailRepo.Snapshot?
    var snapshotResult: Result<AnimeDetailRepo.Snapshot, Error> = .failure(StubError.notSet)
    var reloadKodikResult = KodikCatalogResult(entries: [], failed: true)
    private(set) var snapshotCallCount = 0
    private(set) var reloadKodikCallCount = 0

    func cachedSnapshot(id: Int, allowStale: Bool) -> AnimeDetailRepo.Snapshot? {
        cached
    }

    func snapshot(
        id: Int,
        configuration: ShikimoriConfiguration,
        kodikClient: KodikClient,
        forceRefresh: Bool
    ) async throws -> AnimeDetailRepo.Snapshot {
        snapshotCallCount += 1
        return try snapshotResult.get()
    }

    func reloadKodikCatalog(id: Int, kodikClient: KodikClient) async -> KodikCatalogResult {
        reloadKodikCallCount += 1
        return reloadKodikResult
    }
}

private enum StubError: Error {
    case unreachable
    case notSet
}

/// Default mutation stub used by VM tests that don't exercise mutation paths.
/// Each method traps if invoked — tests that need mutation behaviour should
/// provide their own conforming double.
@MainActor
private final class NoopUserRateMutating: UserRateMutating {
    func updateUserRate(
        configuration: ShikimoriConfiguration,
        animeId: Int,
        userId: Int,
        rateId: Int,
        changes: UserRatePatch
    ) async throws -> UserRateMutationResult {
        XCTFail("Unexpected updateUserRate call in non-mutation test")
        throw StubError.unreachable
    }

    func fetchUserRate(
        configuration: ShikimoriConfiguration,
        rateId: Int
    ) async throws -> UserRateV2 {
        XCTFail("Unexpected fetchUserRate call in non-mutation test")
        throw StubError.unreachable
    }

    func createUserRate(
        configuration: ShikimoriConfiguration,
        animeId: Int,
        userId: Int,
        status: String,
        score: Int?,
        episodesWatched: Int?
    ) async throws -> UserRateMutationResult {
        XCTFail("Unexpected createUserRate call in non-mutation test")
        throw StubError.unreachable
    }

    func deleteUserRate(
        configuration: ShikimoriConfiguration,
        animeId: Int,
        userId: Int,
        rateId: Int
    ) async throws {
        XCTFail("Unexpected deleteUserRate call in non-mutation test")
        throw StubError.unreachable
    }

    func toggleFavorite(
        configuration: ShikimoriConfiguration,
        animeId: Int,
        userId: Int,
        currentlyFavorite: Bool
    ) async throws -> Bool {
        XCTFail("Unexpected toggleFavorite call in non-mutation test")
        throw StubError.unreachable
    }
}

/// Records calls and returns canned `UserRateMutationResult`s — used by
/// tests that need to drive a user_rate mutation without going to the network.
@MainActor
final class StubUserRateMutating: UserRateMutating {
    var nextUpdateResult: UserRateMutationResult?
    var nextCreateResult: UserRateMutationResult?
    var onUpdate: ((UserRatePatch) async throws -> UserRateMutationResult)?
    private(set) var updateCallCount = 0
    private(set) var createCallCount = 0
    private(set) var updatedStatus: String?
    private(set) var updatedEpisodesWatched: Int?
    private(set) var updatedChanges: UserRatePatch?
    private(set) var createdStatus: String?
    private(set) var createdEpisodesWatched: Int?

    func updateUserRate(
        configuration: ShikimoriConfiguration,
        animeId: Int,
        userId: Int,
        rateId: Int,
        changes: UserRatePatch
    ) async throws -> UserRateMutationResult {
        updateCallCount += 1
        if let onUpdate { return try await onUpdate(changes) }
        guard let result = nextUpdateResult else {
            XCTFail("updateUserRate called without nextUpdateResult set")
            throw StubError.notSet
        }
        updatedStatus = changes.status
        updatedEpisodesWatched = changes.episodesWatched
        updatedChanges = changes
        return result
    }

    func fetchUserRate(
        configuration: ShikimoriConfiguration,
        rateId: Int
    ) async throws -> UserRateV2 {
        XCTFail("Unexpected fetchUserRate call in stub")
        throw StubError.unreachable
    }

    func createUserRate(
        configuration: ShikimoriConfiguration,
        animeId: Int,
        userId: Int,
        status: String,
        score: Int?,
        episodesWatched: Int?
    ) async throws -> UserRateMutationResult {
        createCallCount += 1
        createdStatus = status
        createdEpisodesWatched = episodesWatched
        guard let result = nextCreateResult else {
            XCTFail("createUserRate called without nextCreateResult set")
            throw StubError.notSet
        }
        return result
    }

    func deleteUserRate(
        configuration: ShikimoriConfiguration,
        animeId: Int,
        userId: Int,
        rateId: Int
    ) async throws {
        // no-op — tests that need to assert delete behaviour can subclass.
    }

    func toggleFavorite(
        configuration: ShikimoriConfiguration,
        animeId: Int,
        userId: Int,
        currentlyFavorite: Bool
    ) async throws -> Bool {
        XCTFail("Unexpected toggleFavorite call in stub")
        throw StubError.unreachable
    }
}

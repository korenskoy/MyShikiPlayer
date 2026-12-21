import XCTest
@testable import MyShikiPlayer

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

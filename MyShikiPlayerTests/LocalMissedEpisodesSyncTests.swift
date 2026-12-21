import XCTest
@testable import MyShikiPlayer

extension AnimeDetailsViewModelTests {
    func testAutomaticFailurePreservesLocalGapAndRetryFlushesToServer() async {
        let settings = makeMissedSettings()
        defer { settings.defaults.removePersistentDomain(forName: settings.suiteName) }
        let mutations = StubUserRateMutating()
        var shouldFail = true
        var sent: [Int] = []
        mutations.onUpdate = { changes in
            let episodes = changes.episodesWatched ?? 0
            sent.append(episodes)
            if shouldFail { throw URLError(.notConnectedToInternet) }
            return UserRateMutationResult(
                rateId: 1, status: "watching", score: 7, episodesWatched: episodes
            )
        }
        let viewModel = await loadedForMarking(
            mutations,
            detail: makeMissedDetail(watched: 2),
            settingsDefaults: settings.defaults
        )
        let failedThird = await viewModel.markEpisodeWatched(3) { 42 }
        XCTAssertFalse(failedThird)
        XCTAssertEqual(viewModel.autoWatchFailure?.episode, 3)

        let savedLocal = await viewModel.markEpisodeWatched(5) { 42 }
        XCTAssertTrue(savedLocal)
        XCTAssertEqual(sent, [3])
        XCTAssertEqual(viewModel.autoWatchFailure?.episode, 3)
        XCTAssertEqual(viewModel.userEpisodesWatched, 2)
        XCTAssertEqual(viewModel.localMissedEpisodes, Set([5]))

        shouldFail = false
        let retriedThird = await viewModel.retryAutoWatchFailure { 42 }
        XCTAssertTrue(retriedThird)
        XCTAssertNil(viewModel.autoWatchFailure)
        XCTAssertEqual(sent, [3, 3])
        XCTAssertEqual(viewModel.userEpisodesWatched, 3)
        XCTAssertEqual(viewModel.localMissedEpisodes, Set([5]))

        shouldFail = true
        let failedFlush = await viewModel.markEpisodeWatched(4) { 42 }
        XCTAssertFalse(failedFlush)
        XCTAssertEqual(sent, [3, 3, 5])
        XCTAssertEqual(viewModel.autoWatchFailure?.episode, 4)
        XCTAssertEqual(viewModel.userEpisodesWatched, 3)
        XCTAssertEqual(viewModel.localMissedEpisodes, Set([5]))

        shouldFail = false
        let retriedFlush = await viewModel.retryAutoWatchFailure { 42 }
        XCTAssertTrue(retriedFlush)
        XCTAssertNil(viewModel.autoWatchFailure)
        XCTAssertEqual(sent, [3, 3, 5, 5])
        XCTAssertEqual(viewModel.userEpisodesWatched, 5)
        XCTAssertTrue(viewModel.localMissedEpisodes.isEmpty)
    }

    func testManualAutoWatchModeSkipsLocalPlaybackMarkButExplicitMarkWrites() async {
        let settings = makeMissedSettings(enabled: true, mode: .manual)
        defer { settings.defaults.removePersistentDomain(forName: settings.suiteName) }
        let mutations = StubUserRateMutating()
        var sent: [Int] = []
        mutations.onUpdate = { changes in
            let episodes = changes.episodesWatched ?? 0
            sent.append(episodes)
            return UserRateMutationResult(
                rateId: 1, status: "watching", score: 7, episodesWatched: episodes
            )
        }
        let viewModel = await loadedForMarking(
            mutations,
            detail: makeMissedDetail(watched: 2),
            settingsDefaults: settings.defaults
        )

        let automatic = await viewModel.markEpisodeWatched(5) { 42 }
        XCTAssertFalse(automatic)
        XCTAssertTrue(sent.isEmpty)
        XCTAssertTrue(viewModel.localMissedEpisodes.isEmpty)
        let store = LocalMissedEpisodesStore(defaults: settings.defaults)
        XCTAssertTrue(store.episodes(userId: 42, animeId: viewModel.shikimoriId).isEmpty)

        await viewModel.markEpisodesWatched(upTo: 3, from: 2, expectedUserId: 42)
        XCTAssertEqual(sent, [3])
        XCTAssertEqual(viewModel.userEpisodesWatched, 3)
    }

    func testForeignAccountCannotMarkOrFlushLocalMissedEpisodes() async {
        let settings = makeMissedSettings()
        defer { settings.defaults.removePersistentDomain(forName: settings.suiteName) }
        let mutations = StubUserRateMutating()
        var sent: [Int] = []
        mutations.onUpdate = { changes in
            let episodes = changes.episodesWatched ?? 0
            sent.append(episodes)
            return UserRateMutationResult(
                rateId: 1, status: "watching", score: 7, episodesWatched: episodes
            )
        }
        let viewModel = await loadedForMarking(
            mutations,
            detail: makeMissedDetail(watched: 2),
            settingsDefaults: settings.defaults
        )
        let savedLocal = await viewModel.markEpisodeWatched(5) { 42 }
        XCTAssertTrue(savedLocal)

        let foreign = await viewModel.markEpisodeWatched(4) { 99 }
        let anonymous = await viewModel.markEpisodeWatched(4) { nil }
        XCTAssertFalse(foreign)
        XCTAssertFalse(anonymous)
        XCTAssertTrue(sent.isEmpty)
        XCTAssertEqual(viewModel.localMissedEpisodes, Set([5]))
    }

    func testStaleResponseAfterResetIsIgnoredAndClearsLocalMissedEpisodes() async {
        let settings = makeMissedSettings()
        defer { settings.defaults.removePersistentDomain(forName: settings.suiteName) }
        let mutations = StubUserRateMutating()
        let viewModel = await loadedForMarking(
            mutations,
            detail: makeMissedDetail(watched: 2),
            settingsDefaults: settings.defaults
        )
        let savedLocal = await viewModel.markEpisodeWatched(5) { 42 }
        XCTAssertTrue(savedLocal)

        let started = expectation(description: "Automatic update started")
        var pending: CheckedContinuation<UserRateMutationResult, Error>?
        mutations.onUpdate = { _ in
            try await withCheckedThrowingContinuation { continuation in
                pending = continuation
                started.fulfill()
            }
        }
        let task = Task { await viewModel.markEpisodeWatched(3) { 42 } }
        await fulfillment(of: [started], timeout: 2)
        XCTAssertTrue(viewModel.isUpdatingList)

        viewModel.apply(mutationResult: nil)
        XCTAssertNil(viewModel.userRateId)
        XCTAssertEqual(viewModel.userEpisodesWatched, 0)
        XCTAssertTrue(viewModel.localMissedEpisodes.isEmpty)
        let store = LocalMissedEpisodesStore(defaults: settings.defaults)
        XCTAssertTrue(store.episodes(userId: 42, animeId: viewModel.shikimoriId).isEmpty)

        pending?.resume(returning: UserRateMutationResult(
            rateId: 1, status: "watching", score: 7, episodesWatched: 3
        ))
        let saved = await task.value
        XCTAssertFalse(saved)
        XCTAssertNil(viewModel.userRateId)
        XCTAssertEqual(viewModel.userEpisodesWatched, 0)
        XCTAssertTrue(viewModel.localMissedEpisodes.isEmpty)
        XCTAssertNil(viewModel.autoWatchFailure)
        XCTAssertEqual(mutations.updateCallCount, 1)
    }

    func testExplicitResetAndDeleteClearStoredPendingEpisodes() async {
        let settings = makeMissedSettings()
        defer { settings.defaults.removePersistentDomain(forName: settings.suiteName) }
        let mutations = StubUserRateMutating()
        let viewModel = await loadedForMarking(
            mutations,
            detail: makeMissedDetail(watched: 2),
            settingsDefaults: settings.defaults
        )
        let savedLocal = await viewModel.markEpisodeWatched(5) { 42 }
        XCTAssertTrue(savedLocal)
        let store = LocalMissedEpisodesStore(defaults: settings.defaults)
        XCTAssertEqual(store.episodes(userId: 42, animeId: viewModel.shikimoriId), Set([5]))

        viewModel.apply(mutationResult: UserRateMutationResult(
            rateId: 1, status: "watching", score: 7, episodesWatched: 0
        ))
        XCTAssertEqual(viewModel.userEpisodesWatched, 0)
        XCTAssertTrue(viewModel.localMissedEpisodes.isEmpty)
        XCTAssertTrue(store.episodes(userId: 42, animeId: viewModel.shikimoriId).isEmpty)

        let savedAgain = await viewModel.markEpisodeWatched(5) { 42 }
        XCTAssertTrue(savedAgain)
        XCTAssertEqual(viewModel.localMissedEpisodes, Set([5]))

        viewModel.apply(mutationResult: nil)
        XCTAssertNil(viewModel.userRateId)
        XCTAssertTrue(viewModel.localMissedEpisodes.isEmpty)
        XCTAssertTrue(store.episodes(userId: 42, animeId: viewModel.shikimoriId).isEmpty)
    }

    func testStaleLowerResponseDoesNotLowerKnownProgress() async {
        let settings = makeMissedSettings()
        defer { settings.defaults.removePersistentDomain(forName: settings.suiteName) }
        let mutations = StubUserRateMutating()
        var sent: [Int] = []
        mutations.onUpdate = { changes in
            sent.append(changes.episodesWatched ?? 0)
            return UserRateMutationResult(
                rateId: 1, status: "watching", score: 7, episodesWatched: 1
            )
        }
        let viewModel = await loadedForMarking(
            mutations,
            detail: makeMissedDetail(watched: 2),
            settingsDefaults: settings.defaults
        )

        let saved = await viewModel.markEpisodeWatched(3) { 42 }
        XCTAssertTrue(saved)
        XCTAssertEqual(sent, [3])
        XCTAssertEqual(viewModel.userEpisodesWatched, 3)
    }
}

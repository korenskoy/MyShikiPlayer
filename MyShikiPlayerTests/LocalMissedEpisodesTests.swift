//
//  LocalMissedEpisodesTests.swift
//  MyShikiPlayerTests
//

import XCTest
@testable import MyShikiPlayer

final class LocalMissedEpisodesStoreTests: XCTestCase {
    private func makeDefaults() -> (defaults: UserDefaults, suiteName: String) {
        let suiteName = "local-missed-store-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        return (defaults, suiteName)
    }

    func testSettingDefaultsOffAndStorePersistsIsolatedByUserAndAnime() {
        let settings = makeDefaults()
        defer { settings.defaults.removePersistentDomain(forName: settings.suiteName) }

        XCTAssertFalse(LocalMissedEpisodesStore.isEnabled(in: settings.defaults))
        settings.defaults.set(true, forKey: SettingsKeys.autoWatchMissedEpisodes)
        XCTAssertTrue(LocalMissedEpisodesStore.isEnabled(in: settings.defaults))

        let store = LocalMissedEpisodesStore(defaults: settings.defaults)
        store.save([5], userId: 42, animeId: 1)
        store.save([7], userId: 43, animeId: 1)
        store.save([9], userId: 42, animeId: 2)

        let reloaded = LocalMissedEpisodesStore(defaults: settings.defaults)
        XCTAssertEqual(reloaded.episodes(userId: 42, animeId: 1), Set([5]))
        XCTAssertEqual(reloaded.episodes(userId: 43, animeId: 1), Set([7]))
        XCTAssertEqual(reloaded.episodes(userId: 42, animeId: 2), Set([9]))
        XCTAssertTrue(store.episodes(userId: 0, animeId: 1).isEmpty)
        XCTAssertTrue(store.episodes(userId: 42, animeId: 0).isEmpty)

        reloaded.clear(userId: 42, animeId: 1)
        XCTAssertTrue(reloaded.episodes(userId: 42, animeId: 1).isEmpty)
        XCTAssertEqual(reloaded.episodes(userId: 43, animeId: 1), Set([7]))
        XCTAssertEqual(reloaded.episodes(userId: 42, animeId: 2), Set([9]))
    }

    func testAutomaticPlanKeepsOnlyGapsAndAdvancesContiguousPrefix() {
        let first = LocalMissedEpisodesPolicy.automaticPlan(
            episode: 1, serverProgress: 0, pending: []
        )
        XCTAssertEqual(first.serverTarget, 1)
        XCTAssertTrue(first.remaining.isEmpty)

        let localFive = LocalMissedEpisodesPolicy.automaticPlan(
            episode: 5, serverProgress: 2, pending: []
        )
        XCTAssertNil(localFive.serverTarget)
        XCTAssertEqual(localFive.remaining, Set([5]))

        let watchThree = LocalMissedEpisodesPolicy.automaticPlan(
            episode: 3, serverProgress: 2, pending: [5]
        )
        XCTAssertEqual(watchThree.serverTarget, 3)
        XCTAssertEqual(watchThree.remaining, Set([5]))

        let watchFour = LocalMissedEpisodesPolicy.automaticPlan(
            episode: 4, serverProgress: 3, pending: [5]
        )
        XCTAssertEqual(watchFour.serverTarget, 5)
        XCTAssertTrue(watchFour.remaining.isEmpty)

        let outOfOrderFour = LocalMissedEpisodesPolicy.automaticPlan(
            episode: 4, serverProgress: 2, pending: [5]
        )
        XCTAssertNil(outOfOrderFour.serverTarget)
        XCTAssertEqual(outOfOrderFour.remaining, Set([4, 5]))

        let outOfOrderThree = LocalMissedEpisodesPolicy.automaticPlan(
            episode: 3, serverProgress: 2, pending: [4, 5]
        )
        XCTAssertEqual(outOfOrderThree.serverTarget, 5)
        XCTAssertTrue(outOfOrderThree.remaining.isEmpty)
    }

    func testManualPlanExtendsThroughPendingAndClearsUpToTarget() {
        let markThree = LocalMissedEpisodesPolicy.manualPlan(
            upTo: 3, serverProgress: 2, pending: [5]
        )
        XCTAssertEqual(markThree.target, 3)
        XCTAssertEqual(markThree.remaining, Set([5]))

        let markFour = LocalMissedEpisodesPolicy.manualPlan(
            upTo: 4, serverProgress: 2, pending: [5]
        )
        XCTAssertEqual(markFour.target, 5)
        XCTAssertTrue(markFour.remaining.isEmpty)

        let markThreeOfGap = LocalMissedEpisodesPolicy.manualPlan(
            upTo: 3, serverProgress: 2, pending: [4, 5, 8]
        )
        XCTAssertEqual(markThreeOfGap.target, 5)
        XCTAssertEqual(markThreeOfGap.remaining, Set([8]))
    }
}

@MainActor
extension AnimeDetailsViewModelTests {
    private func makeMissedSettings(
        enabled: Bool = true,
        mode: AutoWatchSyncMode = .addWhileWatching
    ) -> (defaults: UserDefaults, suiteName: String) {
        let suiteName = "local-missed-vm-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        defaults.set(enabled, forKey: SettingsKeys.autoWatchMissedEpisodes)
        defaults.set(mode.rawValue, forKey: SettingsKeys.autoWatchSyncMode)
        return (defaults, suiteName)
    }

    private func makeMissedDetail(episodes: Int = 12, watched: Int = 2) -> AnimeDetail {
        makeDetail(
            episodes: episodes,
            episodesAired: episodes,
            userRate: UserRateREST(
                id: 1, score: 7, status: "watching", episodes: watched, rewatches: 2
            )
        )
    }

    func testHomeDoesNotResumeAnAlreadyWatchedLocalEpisode() async {
        let settings = makeMissedSettings()
        defer { settings.defaults.removePersistentDomain(forName: settings.suiteName) }
        let repo = StubAnimeDetailsRepository()
        repo.snapshotResult = .success(makeSnapshot(detail: makeMissedDetail(watched: 2)))
        let store = WatchProgressStore(defaults: nil)
        store.save(shikimoriId: 1, episode: 5, seconds: 900)
        let model = AnimeDetailsViewModel(
            shikimoriId: 1,
            configuration: .testing(),
            currentUserId: 42,
            session: PlaybackSession(sourceRegistry: SourceRegistry(adapters: [:]), progressStore: store),
            kodikClient: KodikClient(),
            repository: repo,
            mutations: StubUserRateMutating(),
            settingsDefaults: settings.defaults
        )
        await model.load()
        XCTAssertEqual(model.homeWatchEpisode, 5)

        let saved = await model.markEpisodeWatched(5) { 42 }
        XCTAssertTrue(saved)
        XCTAssertEqual(model.homeWatchEpisode, 3)

        settings.defaults.set(false, forKey: SettingsKeys.autoWatchMissedEpisodes)
        model.missedEpisodesSettingChanged()
        XCTAssertEqual(model.homeWatchEpisode, 5)
    }

    func testLocalMissedSequenceSavesGapLocallyAndFlushesAfterContiguousEpisodes() async {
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
            detail: makeMissedDetail(watched: 0),
            settingsDefaults: settings.defaults
        )

        let first = await viewModel.markEpisodeWatched(1) { 42 }
        let second = await viewModel.markEpisodeWatched(2) { 42 }
        XCTAssertTrue(first)
        XCTAssertTrue(second)

        let fifth = await viewModel.markEpisodeWatched(5) { 42 }
        XCTAssertTrue(fifth)
        XCTAssertEqual(sent, [1, 2])
        XCTAssertEqual(viewModel.userEpisodesWatched, 2)
        XCTAssertEqual(viewModel.localMissedEpisodes, Set([5]))
        XCTAssertEqual(viewModel.catalogEpisode, 3)
        XCTAssertEqual(viewModel.nextEpisodeToWatch, 3)
        let store = LocalMissedEpisodesStore(defaults: settings.defaults)
        XCTAssertEqual(store.episodes(userId: 42, animeId: viewModel.shikimoriId), Set([5]))

        let duplicate = await viewModel.markEpisodeWatched(5) { 42 }
        XCTAssertFalse(duplicate)
        XCTAssertEqual(sent, [1, 2])

        let third = await viewModel.markEpisodeWatched(3) { 42 }
        XCTAssertTrue(third)
        XCTAssertEqual(sent, [1, 2, 3])
        XCTAssertEqual(viewModel.userEpisodesWatched, 3)
        XCTAssertEqual(viewModel.localMissedEpisodes, Set([5]))

        let fourth = await viewModel.markEpisodeWatched(4) { 42 }
        XCTAssertTrue(fourth)
        XCTAssertEqual(sent, [1, 2, 3, 5])
        XCTAssertEqual(viewModel.userEpisodesWatched, 5)
        XCTAssertTrue(viewModel.localMissedEpisodes.isEmpty)
        XCTAssertEqual(viewModel.catalogEpisode, 6)
        XCTAssertTrue(store.episodes(userId: 42, animeId: viewModel.shikimoriId).isEmpty)
    }

    func testLocalMissedEpisodesPersistAcrossRestartAndIsolateAccounts() async {
        let settings = makeMissedSettings()
        defer { settings.defaults.removePersistentDomain(forName: settings.suiteName) }
        let mutations = StubUserRateMutating()
        mutations.onUpdate = { changes in
            UserRateMutationResult(
                rateId: 1, status: "watching", score: 7,
                episodesWatched: changes.episodesWatched ?? 0
            )
        }
        let first = await loadedForMarking(
            mutations,
            detail: makeMissedDetail(watched: 2),
            settingsDefaults: settings.defaults
        )
        let savedLocal = await first.markEpisodeWatched(5) { 42 }
        XCTAssertTrue(savedLocal)
        XCTAssertEqual(first.localMissedEpisodes, Set([5]))

        let restarted = await loadedForMarking(
            mutations,
            detail: makeMissedDetail(watched: 2),
            settingsDefaults: settings.defaults
        )
        XCTAssertEqual(restarted.localMissedEpisodes, Set([5]))
        XCTAssertEqual(restarted.userEpisodesWatched, 2)
        XCTAssertEqual(restarted.catalogEpisode, 3)

        let otherAccount = await loadedForMarking(
            mutations,
            userId: 43,
            detail: makeMissedDetail(watched: 2),
            settingsDefaults: settings.defaults
        )
        XCTAssertTrue(otherAccount.localMissedEpisodes.isEmpty)
        let savedOther = await otherAccount.markEpisodeWatched(4) { 43 }
        XCTAssertTrue(savedOther)

        let store = LocalMissedEpisodesStore(defaults: settings.defaults)
        XCTAssertEqual(store.episodes(userId: 42, animeId: first.shikimoriId), Set([5]))
        XCTAssertEqual(store.episodes(userId: 43, animeId: first.shikimoriId), Set([4]))
        XCTAssertEqual(first.localMissedEpisodes, Set([5]))

        let third = await restarted.markEpisodeWatched(3) { 42 }
        let fourth = await restarted.markEpisodeWatched(4) { 42 }
        XCTAssertTrue(third)
        XCTAssertTrue(fourth)
        XCTAssertEqual(restarted.userEpisodesWatched, 5)
        XCTAssertTrue(restarted.localMissedEpisodes.isEmpty)
        XCTAssertTrue(store.episodes(userId: 42, animeId: first.shikimoriId).isEmpty)
        XCTAssertEqual(store.episodes(userId: 43, animeId: first.shikimoriId), Set([4]))
    }

    func testDisabledOptionDoesNotFlushStoredGapOnAutomaticMark() async {
        let settings = makeMissedSettings(enabled: true)
        defer { settings.defaults.removePersistentDomain(forName: settings.suiteName) }
        let store = LocalMissedEpisodesStore(defaults: settings.defaults)
        store.save([5], userId: 42, animeId: 1)
        settings.defaults.set(false, forKey: SettingsKeys.autoWatchMissedEpisodes)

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
        XCTAssertTrue(viewModel.localMissedEpisodes.isEmpty)

        let saved = await viewModel.markEpisodeWatched(4) { 42 }
        XCTAssertTrue(saved)
        XCTAssertEqual(sent, [4])
        XCTAssertEqual(viewModel.userEpisodesWatched, 4)
        XCTAssertFalse(sent.contains(5))
    }

    func testDisablingOptionRejectsRetryWithoutSending() async {
        let settings = makeMissedSettings()
        defer { settings.defaults.removePersistentDomain(forName: settings.suiteName) }
        let mutations = StubUserRateMutating()
        mutations.onUpdate = { _ in throw URLError(.notConnectedToInternet) }
        let viewModel = await loadedForMarking(
            mutations,
            detail: makeMissedDetail(watched: 2),
            settingsDefaults: settings.defaults
        )
        let savedLocal = await viewModel.markEpisodeWatched(5) { 42 }
        XCTAssertTrue(savedLocal)
        let failed = await viewModel.markEpisodeWatched(3) { 42 }
        XCTAssertFalse(failed)
        XCTAssertEqual(mutations.updateCallCount, 1)
        XCTAssertNotNil(viewModel.autoWatchFailure)

        settings.defaults.set(false, forKey: SettingsKeys.autoWatchMissedEpisodes)
        let retried = await viewModel.retryAutoWatchFailure { 42 }
        XCTAssertFalse(retried)
        XCTAssertNil(viewModel.autoWatchFailure)
        XCTAssertEqual(mutations.updateCallCount, 1)
        let store = LocalMissedEpisodesStore(defaults: settings.defaults)
        XCTAssertEqual(store.episodes(userId: 42, animeId: viewModel.shikimoriId), Set([5]))
    }

    func testManualMarkFlushesLocalPendingAndRetriesAfterFailure() async {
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
        let savedLocal = await viewModel.markEpisodeWatched(5) { 42 }
        XCTAssertTrue(savedLocal)
        XCTAssertEqual(sent, [])

        await viewModel.markEpisodesWatched(upTo: 3, from: 2, expectedUserId: 42)
        XCTAssertTrue(viewModel.episodeMarkFailed)
        XCTAssertEqual(sent, [3])
        XCTAssertEqual(viewModel.userEpisodesWatched, 2)
        XCTAssertEqual(viewModel.localMissedEpisodes, Set([5]))

        shouldFail = false
        await viewModel.markEpisodesWatched(upTo: 3, from: 2, expectedUserId: 42)
        XCTAssertFalse(viewModel.episodeMarkFailed)
        XCTAssertEqual(sent, [3, 3])
        XCTAssertEqual(viewModel.userEpisodesWatched, 3)
        XCTAssertEqual(viewModel.localMissedEpisodes, Set([5]))

        shouldFail = true
        await viewModel.markEpisodesWatched(upTo: 4, from: 3, expectedUserId: 42)
        XCTAssertTrue(viewModel.episodeMarkFailed)
        XCTAssertEqual(sent, [3, 3, 5])
        XCTAssertEqual(viewModel.userEpisodesWatched, 3)
        XCTAssertEqual(viewModel.localMissedEpisodes, Set([5]))

        shouldFail = false
        await viewModel.markEpisodesWatched(upTo: 4, from: 3, expectedUserId: 42)
        XCTAssertFalse(viewModel.episodeMarkFailed)
        XCTAssertEqual(sent, [3, 3, 5, 5])
        XCTAssertEqual(viewModel.userEpisodesWatched, 5)
        XCTAssertTrue(viewModel.localMissedEpisodes.isEmpty)
    }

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

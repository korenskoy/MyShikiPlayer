import Combine
import XCTest
@testable import MyShikiPlayer

@MainActor
final class LibraryContextMutationTests: XCTestCase {
    func makeItem(
        id: Int = 1,
        shikimoriId: Int = 100,
        status: String = "watching",
        score: Int = 7,
        watched: Int = 1,
        animeStatus: String? = "released",
        total: Int? = 3,
        aired: Int? = 3
    ) -> AnimeListViewModel.Item {
        AnimeListViewModel.Item(
            id: id,
            shikimoriId: shikimoriId,
            title: "Test",
            kind: "TV",
            year: "2026",
            status: status,
            score: score,
            episodesWatched: watched,
            posterURL: nil,
            updatedAt: Date(),
            animeStatus: animeStatus,
            animeSeason: nil,
            animeScore: nil,
            animeEpisodes: total,
            animeEpisodesAired: aired
        )
    }

    lazy var defaults: UserDefaults = {
        let suite = "LibraryContextMutationTests." + UUID().uuidString
        let store = UserDefaults(suiteName: suite)!
        addTeardownBlock { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite) }
        return store
    }()

    func testIncrementSendsOnlyEpisodesUntilReleasedFinalEpisode() async {
        let mutations = LibraryRateMock()
        let userId = 910_001
        let model = AnimeListViewModel(
            saveRate: mutations.save,
            items: [makeItem(watched: 1, animeStatus: "released", total: 3, aired: 3)],
            userId: userId, defaults: defaults
        )

        await model.incrementEpisode(for: model.allItems[0], configuration: .testing(), userId: userId)
        await model.flushPendingEpisodeChangesAndWait()

        XCTAssertEqual(mutations.calls.count, 1)
        XCTAssertEqual(mutations.calls[0].episodesWatched, 2)
        XCTAssertNil(mutations.calls[0].status)
        XCTAssertNil(mutations.calls[0].score)
        XCTAssertEqual(model.allItems[0].episodesWatched, 2)
        XCTAssertEqual(model.allItems[0].status, "watching")
        XCTAssertEqual(model.allItems[0].score, 7)
        XCTAssertEqual(model.allItems[0].progressBadge?.text, "2 / 3")

        await model.incrementEpisode(for: model.allItems[0], configuration: .testing(), userId: userId)
        await model.flushPendingEpisodeChangesAndWait()

        XCTAssertEqual(mutations.calls.count, 2)
        XCTAssertEqual(mutations.calls[1].episodesWatched, 3)
        XCTAssertEqual(mutations.calls[1].status, "completed")
        XCTAssertNil(mutations.calls[1].score)
        XCTAssertEqual(model.allItems[0].episodesWatched, 3)
        XCTAssertEqual(model.allItems[0].status, "completed")
    }

    func testOngoingLastAiredEpisodeIsNotTreatedAsFinale() async {
        let mutations = LibraryRateMock()
        let item = makeItem(watched: 4, animeStatus: "ongoing", total: 5, aired: 5)
        let model = AnimeListViewModel(saveRate: mutations.save, items: [item], userId: 42, defaults: defaults)

        await model.incrementEpisode(for: item, configuration: .testing(), userId: 42)
        await model.flushPendingEpisodeChangesAndWait()

        XCTAssertEqual(mutations.calls.count, 1)
        XCTAssertEqual(mutations.calls[0].episodesWatched, 5)
        XCTAssertNil(mutations.calls[0].status)
        XCTAssertEqual(model.allItems[0].status, "watching")
    }

    func testIncrementRespectsAiredTotalAndAnonsBounds() async {
        let mutations = LibraryRateMock()
        let anons = makeItem(watched: 0, animeStatus: "anons", total: 12, aired: 0)
        let caughtUpOngoing = makeItem(id: 2, shikimoriId: 101, watched: 5, animeStatus: "ongoing", total: 12, aired: 5)
        let caughtUpReleased = makeItem(id: 3, shikimoriId: 102, watched: 3, animeStatus: "released", total: 3, aired: 0)
        let model = AnimeListViewModel(
            saveRate: mutations.save,
            items: [anons, caughtUpOngoing, caughtUpReleased, makeItem(
                id: 4, shikimoriId: 103, watched: 0, animeStatus: "ongoing", total: 12, aired: 0
            )],
            userId: 42, defaults: defaults
        )

        for item in model.allItems {
            XCTAssertNil(item.nextWatchedEpisode)
            await model.incrementEpisode(for: item, configuration: .testing(), userId: 42)
        }

        XCTAssertTrue(mutations.calls.isEmpty)
        XCTAssertEqual(model.allItems.map(\.episodesWatched), [0, 5, 3, 0])
    }

    func testIncrementCapsOngoingAtAiredAndReleasedFallsBackToTotal() async {
        let mutations = LibraryRateMock()
        let ongoing = makeItem(watched: 4, animeStatus: "ongoing", total: 12, aired: 5)
        let released = makeItem(id: 2, shikimoriId: 101, watched: 11, animeStatus: "released", total: 12, aired: 0)
        XCTAssertEqual(ongoing.nextWatchedEpisode, 5)
        XCTAssertEqual(released.nextWatchedEpisode, 12)
        XCTAssertTrue(released.reachesKnownFinal(after: 12))
        XCTAssertFalse(ongoing.reachesKnownFinal(after: 5))
        let model = AnimeListViewModel(saveRate: mutations.save, items: [ongoing, released], userId: 42, defaults: defaults)

        await model.incrementEpisode(for: ongoing, configuration: .testing(), userId: 42)
        await model.incrementEpisode(for: model.allItems[1], configuration: .testing(), userId: 42)
        await model.flushPendingEpisodeChangesAndWait()

        XCTAssertEqual(mutations.calls.map(\.episodesWatched), [5, 12])
        XCTAssertEqual(mutations.calls.map(\.status), [nil, "completed"])
    }

    func testUnchangedStatusScoreAndEpisodesDoNotSendRequests() async {
        let mutations = LibraryRateMock()
        let item = makeItem(watched: 1, animeStatus: "released", total: 3, aired: 3)
        let model = AnimeListViewModel(saveRate: mutations.save, items: [item], userId: 42, defaults: defaults)

        await model.setStatus(for: item, status: .watching, configuration: .testing(), userId: 42)
        await model.setScore(for: item, score: 7, configuration: .testing(), userId: 42)
        await model.setEpisodesWatched(for: item, episodes: 1, configuration: .testing(), userId: 42)
        await model.setStatus(for: item, status: .all, configuration: .testing(), userId: 42)
        XCTAssertTrue(mutations.calls.isEmpty)

        await model.setStatus(for: item, status: .completed, configuration: .testing(), userId: 42)
        XCTAssertEqual(mutations.calls[0].status, "completed")
        XCTAssertNil(mutations.calls[0].score)
        XCTAssertNil(mutations.calls[0].episodesWatched)

        await model.setScore(for: model.allItems[0], score: 0, configuration: .testing(), userId: 42)
        XCTAssertEqual(mutations.calls[1].score, 0)
        XCTAssertNil(mutations.calls[1].status)
        XCTAssertNil(mutations.calls[1].episodesWatched)
        XCTAssertEqual(model.allItems[0].score, 0)
    }
}

extension LibraryContextMutationTests {
    func testIncrementDuringInFlightRequestKeepsFinalTarget() async {
        let started = expectation(description: "started")
        let mutations = LibraryRateMock()
        var continuation: CheckedContinuation<UserRateMutationResult, Error>?
        mutations.onUpdate = { change in
            if change.episodesWatched == 2 {
                return try await withCheckedThrowingContinuation { pending in
                    continuation = pending
                    started.fulfill()
                }
            }
            return UserRateMutationResult(
                rateId: 1, status: "completed", score: nil, episodesWatched: 3
            )
        }
        let item = makeItem(watched: 1)
        let model = AnimeListViewModel(saveRate: mutations.save, items: [item], userId: 42, defaults: defaults)
        model.episodeSync.delayNanoseconds = 60_000_000_000

        await model.incrementEpisode(for: item, configuration: .testing(), userId: 42)
        let flush = Task { await model.flushPendingEpisodeChangesAndWait() }
        await fulfillment(of: [started], timeout: 2)
        XCTAssertTrue(model.isUpdating)
        await model.incrementEpisode(for: item, configuration: .testing(), userId: 42)
        XCTAssertEqual(model.allItems[0].episodesWatched, 3)

        continuation?.resume(returning: UserRateMutationResult(
            rateId: 1, status: "watching", score: nil, episodesWatched: 2
        ))
        await flush.value
        XCTAssertEqual(mutations.calls.map(\.episodesWatched), [2, 3])
        XCTAssertEqual(mutations.calls.last?.status, "completed")
        XCTAssertFalse(model.isUpdating)
        XCTAssertEqual(model.allItems[0].episodesWatched, 3)
        XCTAssertEqual(model.allItems[0].status, "completed")
    }

    func testAccountChangeCancelsPendingAndIgnoresInFlightResponse() async {
        let started = expectation(description: "started")
        let mutations = LibraryRateMock()
        var continuation: CheckedContinuation<UserRateMutationResult, Error>?
        mutations.onUpdate = { _ in
            try await withCheckedThrowingContinuation { pending in
                continuation = pending
                started.fulfill()
            }
        }
        let item = makeItem()
        let model = AnimeListViewModel(saveRate: mutations.save, items: [item], userId: 1, defaults: defaults)
        model.episodeSync.delayNanoseconds = 60_000_000_000
        await model.incrementEpisode(for: item, configuration: .testing(), userId: 1)
        let flush = Task { await model.flushPendingEpisodeChangesAndWait() }

        await fulfillment(of: [started], timeout: 2)
        model.switchAccount(to: 2)
        continuation?.resume(throwing: URLError(.timedOut))
        await flush.value
        await model.incrementEpisode(for: item, configuration: .testing(), userId: 1)
        XCTAssertEqual(mutations.calls.count, 1)
        XCTAssertTrue(model.allItems.isEmpty)
        XCTAssertFalse(model.isUpdating)
        XCTAssertNil(model.mutationError)
    }

    func testNewerProgressInvalidatesFailedIncrement() async {
        let mutations = LibraryRateMock()
        mutations.onUpdate = { _ in throw URLError(.timedOut) }
        let item = makeItem()
        let model = AnimeListViewModel(saveRate: mutations.save, items: [item], userId: 42, defaults: defaults)
        model.episodeSync.delayNanoseconds = 60_000_000_000
        await model.incrementEpisode(for: item, configuration: .testing(), userId: 42)
        await model.flushPendingEpisodeChangesAndWait()
        XCTAssertNotNil(model.mutationError)

        let changed = expectation(description: "Progress from details")
        let subscription = model.$allItems.sink { if $0.first?.episodesWatched == 3 { changed.fulfill() } }
        defer { subscription.cancel() }
        CacheEvents.postUserRateChanged(
            animeId: 100, userId: 42,
            payload: .init(rateId: 1, status: "completed", score: 9, episodes: 3, updatedAt: nil)
        )
        await fulfillment(of: [changed], timeout: 2)
        await model.retryLastMutation(configuration: .testing(), userId: 42)
        XCTAssertEqual(mutations.calls.count, 1)
        XCTAssertNil(model.mutationError)
        XCTAssertEqual(model.allItems.first?.episodesWatched, 3)
    }

    func testLateSuccessExpiresOnlyPreviousAccountsCache() async {
        let mutations = LibraryRateMock()
        let item = makeItem()
        let model = AnimeListViewModel(saveRate: mutations.save, items: [item], userId: 1, defaults: defaults)
        model.episodeSync.delayNanoseconds = 60_000_000_000
        let previous = "animeList.cache.v5.u=1|k=all|r=all|s=|q="
        let current = "animeList.cache.v5.u=10|k=all|r=all|s=|q="
        defaults.set(Data([1]), forKey: previous)
        defaults.set(Data([2]), forKey: current)

        mutations.onUpdate = { [weak model] _ in
            model?.switchAccount(to: 10)
            return UserRateMutationResult(rateId: 1, status: "watching", score: 7, episodesWatched: 2)
        }

        await model.incrementEpisode(for: item, configuration: .testing(), userId: 1)
        await model.flushPendingEpisodeChangesAndWait()

        XCTAssertNil(defaults.data(forKey: previous))
        XCTAssertEqual(defaults.data(forKey: current), Data([2]))
        XCTAssertTrue(model.allItems.isEmpty)
    }

    func testEditingAnotherTitleKeepsFailedIncrementAvailable() async {
        let mutations = LibraryRateMock()
        let first = makeItem()
        let second = makeItem(id: 2, shikimoriId: 200)
        let model = AnimeListViewModel(saveRate: mutations.save, items: [first, second], userId: 42, defaults: defaults)
        model.episodeSync.delayNanoseconds = 60_000_000_000

        mutations.onUpdate = { _ in throw URLError(.timedOut) }
        await model.incrementEpisode(for: first, configuration: .testing(), userId: 42)
        await model.flushPendingEpisodeChangesAndWait()
        mutations.onUpdate = nil
        await model.setScore(for: second, score: 10, configuration: .testing(), userId: 42)
        XCTAssertNotNil(model.mutationError)

        await model.retryLastMutation(configuration: .testing(), userId: 42)
        XCTAssertEqual(model.allItems[0].episodesWatched, 2)
        XCTAssertEqual(model.allItems[1].score, 10)
        XCTAssertNil(model.mutationError)
    }

    func testFailurePreservesDataAndRetryRepeatsSameMutation() async {
        let mutations = LibraryRateMock()
        var attempts = 0
        mutations.onUpdate = { call in
            attempts += 1
            if attempts == 1 { throw URLError(.notConnectedToInternet) }
            return UserRateMutationResult(
                rateId: call.item.id,
                status: call.status ?? "watching",
                score: call.score,
                episodesWatched: call.episodesWatched ?? 0
            )
        }
        let item = makeItem(watched: 1)
        let model = AnimeListViewModel(saveRate: mutations.save, items: [item], userId: 42, defaults: defaults)
        model.episodeSync.delayNanoseconds = 60_000_000_000

        await model.incrementEpisode(for: item, configuration: .testing(), userId: 42)
        await model.flushPendingEpisodeChangesAndWait()

        XCTAssertNotNil(model.mutationError)
        XCTAssertFalse(model.mutationError?.contains("notConnectedToInternet") ?? true)
        XCTAssertEqual(model.allItems[0].episodesWatched, 1)
        XCTAssertEqual(model.allItems[0].status, "watching")
        XCTAssertTrue(model.allItems[0].progressBadge?.text.hasPrefix("1 /") ?? false)
        XCTAssertEqual(mutations.calls.count, 1)

        await model.retryLastMutation(configuration: .testing(), userId: 42)

        XCTAssertNil(model.mutationError)
        XCTAssertEqual(mutations.calls.count, 2)
        XCTAssertEqual(mutations.calls[1].episodesWatched, 2)
        XCTAssertNil(mutations.calls[1].status)
        XCTAssertNil(mutations.calls[1].score)
        XCTAssertEqual(model.allItems[0].episodesWatched, 2)
        XCTAssertEqual(model.allItems[0].status, "watching")
    }

    func testSuccessUpdatesFiltersBadgeAndCache() async throws {
        let mutations = LibraryRateMock()
        let userId = 910_002
        let item = makeItem(watched: 1)
        let model = AnimeListViewModel(saveRate: mutations.save, items: [item], userId: userId, defaults: defaults)
        model.selectedTab = .watching
        XCTAssertEqual(model.visibleItems.count, 1)

        await model.setStatus(for: item, status: .completed, configuration: .testing(), userId: userId)

        XCTAssertEqual(model.allItems[0].status, "completed")
        XCTAssertEqual(model.count(for: .watching), 0)
        XCTAssertEqual(model.count(for: .completed), 1)
        XCTAssertTrue(model.visibleItems.isEmpty)

        let restored = AnimeListViewModel(saveRate: mutations.save, defaults: defaults)
        let key = "animeList.cache.v5.u=\(userId)|k=all|r=all|s=|q="
        let data = try XCTUnwrap(defaults.data(forKey: key))
        var stored = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let loadedAt = Date(timeIntervalSinceNow: -840).timeIntervalSinceReferenceDate
        stored["savedAt"] = loadedAt
        defaults.set(try JSONSerialization.data(withJSONObject: stored), forKey: key)

        await restored.reload(configuration: .testing(apiBaseURL: URL(string: "https://api.test")!), currentUserId: userId)
        XCTAssertEqual(restored.allItems.first?.status, "completed")

        let row = try XCTUnwrap(restored.allItems.first)
        await restored.setScore(for: row, score: 8, configuration: .testing(), userId: userId)
        let saved = try XCTUnwrap(defaults.data(forKey: key))
        let updated = try XCTUnwrap(JSONSerialization.jsonObject(with: saved) as? [String: Any])
        XCTAssertEqual(try XCTUnwrap(updated["savedAt"] as? Double), loadedAt, accuracy: 0.001)
        XCTAssertEqual(restored.allItems.first?.score, 8)
    }

    func testExternalDetailsMutationUpdatesLibraryForMatchingAccountOnly() async {
        let model = AnimeListViewModel(items: [makeItem(watched: 1)], userId: 42, defaults: defaults)

        CacheEvents.postUserRateChanged(
            animeId: 100,
            userId: 99,
            payload: .init(rateId: 1, status: "completed", score: 9, episodes: 3, updatedAt: nil)
        )
        await Task.yield()
        XCTAssertEqual(model.allItems[0].episodesWatched, 1)
        XCTAssertEqual(model.allItems[0].status, "watching")

        let updated = expectation(description: "Matching account updated")
        let subscription = model.$allItems.sink { if $0.first?.episodesWatched == 3 { updated.fulfill() } }
        defer { subscription.cancel() }
        CacheEvents.postUserRateChanged(
            animeId: 100,
            userId: 42,
            payload: .init(rateId: 1, status: "completed", score: 9, episodes: 3, updatedAt: nil)
        )
        await fulfillment(of: [updated], timeout: 2)
        XCTAssertEqual(model.allItems[0].episodesWatched, 3)
        XCTAssertEqual(model.allItems[0].status, "completed")
        XCTAssertEqual(model.allItems[0].score, 9)
    }
}

@MainActor
final class LibraryRateMock {
    private(set) var calls: [LibraryRateChange] = []
    var onUpdate: ((LibraryRateChange) async throws -> UserRateMutationResult)?

    func save(_ change: LibraryRateChange, configuration: ShikimoriConfiguration, userId: Int) async throws -> UserRateMutationResult {
        calls.append(change)
        if let onUpdate { return try await onUpdate(change) }

        return UserRateMutationResult(
            rateId: change.item.id,
            status: change.status ?? change.item.status,
            score: change.score,
            episodesWatched: change.episodesWatched ?? change.item.episodesWatched
        )
    }
}

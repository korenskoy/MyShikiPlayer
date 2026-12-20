//
//  LibraryEpisodeCoalescingTests.swift
//  MyShikiPlayerTests
//

import XCTest
@testable import MyShikiPlayer

@MainActor
extension LibraryContextMutationTests {
    func testFastIncrementsSameTitleCoalesceFinalNumber() async {
        let mutations = LibraryRateMock()
        let item = makeItem(watched: 1, animeStatus: "released", total: 3, aired: 3)
        let model = AnimeListViewModel(saveRate: mutations.save, items: [item], userId: 42, defaults: defaults)
        model.episodeSync.delayNanoseconds = 60_000_000_000

        for _ in 0..<5 {
            await model.incrementEpisode(for: item, configuration: .testing(), userId: 42)
        }
        XCTAssertEqual(model.allItems[0].episodesWatched, 3)
        XCTAssertTrue(mutations.calls.isEmpty)

        await model.flushPendingEpisodeChangesAndWait()

        XCTAssertEqual(mutations.calls.count, 1)
        XCTAssertEqual(mutations.calls[0].episodesWatched, 3)
        XCTAssertEqual(mutations.calls[0].status, "completed")
        XCTAssertEqual(model.allItems[0].episodesWatched, 3)
        XCTAssertEqual(model.allItems[0].status, "completed")
    }

    func testFastIncrementsOfTwoTitlesStayIndependent() async {
        let mutations = LibraryRateMock()
        let first = makeItem(id: 1, shikimoriId: 100, watched: 1)
        let second = makeItem(id: 2, shikimoriId: 200, watched: 1)
        let model = AnimeListViewModel(
            saveRate: mutations.save, items: [first, second], userId: 42, defaults: defaults
        )
        model.episodeSync.delayNanoseconds = 60_000_000_000

        await model.incrementEpisode(for: first, configuration: .testing(), userId: 42)
        await model.incrementEpisode(for: second, configuration: .testing(), userId: 42)
        await model.incrementEpisode(for: first, configuration: .testing(), userId: 42)
        await model.incrementEpisode(for: second, configuration: .testing(), userId: 42)

        XCTAssertEqual(model.allItems.map(\.episodesWatched), [3, 3])

        await model.flushPendingEpisodeChangesAndWait()

        XCTAssertEqual(mutations.calls.count, 2)
        let firstCall = mutations.calls.first { $0.item.shikimoriId == 100 }
        let secondCall = mutations.calls.first { $0.item.shikimoriId == 200 }
        XCTAssertEqual(firstCall?.episodesWatched, 3)
        XCTAssertEqual(firstCall?.status, "completed")
        XCTAssertEqual(secondCall?.episodesWatched, 3)
        XCTAssertEqual(secondCall?.status, "completed")
        XCTAssertEqual(model.allItems.map(\.episodesWatched), [3, 3])
    }

    func testCacheOnlyIncludesConfirmedEpisodeCounts() async throws {
        let mutations = LibraryRateMock()
        mutations.onUpdate = { change in
            guard change.item.id == 1 else { throw URLError(.notConnectedToInternet) }
            return UserRateMutationResult(rateId: 1, status: "watching", score: 7, episodesWatched: 2)
        }
        let items = [makeItem(), makeItem(id: 2, shikimoriId: 200)]
        let model = AnimeListViewModel(saveRate: mutations.save, items: items, userId: 42, defaults: defaults)
        for item in items { await model.incrementEpisode(for: item, configuration: .testing(), userId: 42) }
        await model.flushPendingEpisodeChangesAndWait()

        XCTAssertNotNil(model.mutationError)
        XCTAssertEqual(model.allItems.map(\.episodesWatched), [2, 1])
        let restored = AnimeListViewModel(saveRate: mutations.save, defaults: defaults)
        let key = "animeList.cache.v5.u=42|k=all|r=all|s=|q="
        guard defaults.data(forKey: key) != nil else { return XCTFail("Missing cache") }
        await restored.reload(configuration: .testing(), currentUserId: 42)
        XCTAssertEqual(restored.allItems.map(\.episodesWatched), [2, 1])
    }

    func testTwoFailuresCanBeRetriedIndependently() async {
        let mutations = LibraryRateMock()
        mutations.onUpdate = { _ in throw URLError(.notConnectedToInternet) }
        let items = [makeItem(), makeItem(id: 2, shikimoriId: 200)]
        let model = AnimeListViewModel(saveRate: mutations.save, items: items, userId: 42, defaults: defaults)
        for item in items { await model.incrementEpisode(for: item, configuration: .testing(), userId: 42) }
        await model.flushPendingEpisodeChangesAndWait()

        mutations.onUpdate = nil
        await model.retryLastMutation(configuration: .testing(), userId: 42)
        XCTAssertNotNil(model.mutationError)
        await model.retryLastMutation(configuration: .testing(), userId: 42)

        XCTAssertNil(model.mutationError)
        XCTAssertEqual(model.allItems.map(\.episodesWatched), [2, 2])
    }

    func testPendingEpisodeIsDroppedIfAccountChangesAfterClosingLibrary() async {
        var signedIn = true
        let mutations = LibraryRateMock()
        let item = makeItem()
        let model = AnimeListViewModel(
            saveRate: mutations.save, items: [item], userId: 42, defaults: defaults,
            isCurrentAccount: { _ in signedIn }
        )
        await model.incrementEpisode(for: item, configuration: .testing(), userId: 42)
        signedIn = false
        await model.flushPendingEpisodeChangesAndWait()

        XCTAssertTrue(mutations.calls.isEmpty)
        XCTAssertTrue(model.allItems.isEmpty)
    }

    func testFastIncrementThenDecrementCancelsPendingWrite() async {
        let mutations = LibraryRateMock()
        let item = makeItem(watched: 1)
        let model = AnimeListViewModel(saveRate: mutations.save, items: [item], userId: 42, defaults: defaults)
        model.episodeSync.delayNanoseconds = 60_000_000_000

        await model.incrementEpisode(for: item, configuration: .testing(), userId: 42)
        XCTAssertEqual(model.allItems[0].episodesWatched, 2)
        await model.setEpisodesWatched(for: item, episodes: 1, configuration: .testing(), userId: 42)
        XCTAssertEqual(model.allItems[0].episodesWatched, 1)

        await model.flushPendingEpisodeChangesAndWait()
        XCTAssertTrue(mutations.calls.isEmpty)
    }

    func testSignOutCancelsDelayedIncrement() async {
        let mutations = LibraryRateMock()
        let item = makeItem(watched: 1)
        let model = AnimeListViewModel(saveRate: mutations.save, items: [item], userId: 42, defaults: defaults)
        model.episodeSync.delayNanoseconds = 60_000_000_000

        await model.incrementEpisode(for: item, configuration: .testing(), userId: 42)
        model.switchAccount(to: nil)
        await model.flushPendingEpisodeChangesAndWait()

        XCTAssertTrue(mutations.calls.isEmpty)
        XCTAssertTrue(model.allItems.isEmpty)
    }

    func testLeavingScreenFlushesSinglePendingClick() async {
        let mutations = LibraryRateMock()
        let item = makeItem(watched: 1)
        let model = AnimeListViewModel(saveRate: mutations.save, items: [item], userId: 42, defaults: defaults)
        model.episodeSync.delayNanoseconds = 60_000_000_000

        await model.incrementEpisode(for: item, configuration: .testing(), userId: 42)
        model.flushPendingEpisodeChanges()
        await model.flushPendingEpisodeChangesAndWait()

        XCTAssertEqual(mutations.calls.count, 1)
        XCTAssertEqual(mutations.calls[0].episodesWatched, 2)
        XCTAssertEqual(model.allItems[0].episodesWatched, 2)
    }
}

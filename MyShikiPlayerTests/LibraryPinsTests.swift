//
//  LibraryPinsTests.swift
//  MyShikiPlayerTests
//

import CoreTransferable
import XCTest
@testable import MyShikiPlayer

@MainActor
final class LibraryPinsTests: XCTestCase {
    private func makeItem(
        id: Int,
        title: String? = nil,
        status: String = "watching",
        updatedAt: TimeInterval = 0
    ) -> AnimeListViewModel.Item {
        AnimeListViewModel.Item(
            id: id,
            shikimoriId: id * 100,
            title: title ?? "Title \(id)",
            kind: "TV",
            year: "2026",
            status: status,
            score: 0,
            episodesWatched: 1,
            posterURL: nil,
            updatedAt: Date(timeIntervalSince1970: updatedAt),
            animeStatus: "released",
            animeSeason: nil,
            animeScore: 8.0,
            animeEpisodes: 12,
            animeEpisodesAired: 12
        )
    }

    private func makeDefaults() -> UserDefaults {
        let suite = "LibraryPinsTests." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        addTeardownBlock {
            UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite)
        }
        return defaults
    }

    func testPinsPersistPerUserAndTabIncludingAll() {
        let defaults = makeDefaults()
        let first = makeItem(id: 1)
        let second = makeItem(id: 2)
        let model = AnimeListViewModel(items: [first, second], userId: 42, defaults: defaults)
        model.selectedTab = .all
        model.togglePin(for: second)
        model.togglePin(for: first)
        XCTAssertEqual(model.pinnedIds(in: .all), [200, 100])

        model.selectedTab = .watching
        model.togglePin(for: first)
        XCTAssertEqual(model.pinnedIds(in: .watching), [100])

        let restored = AnimeListViewModel(items: [first, second], userId: 42, defaults: defaults)
        XCTAssertEqual(restored.pinnedIds(in: .all), [200, 100])
        XCTAssertEqual(restored.pinnedIds(in: .watching), [100])
        XCTAssertTrue(restored.pinnedIds(in: .planned).isEmpty)

        let otherUser = AnimeListViewModel(items: [first, second], userId: 99, defaults: defaults)
        XCTAssertTrue(otherUser.pinnedIds(in: .all).isEmpty)
        XCTAssertTrue(otherUser.pinnedIds(in: .watching).isEmpty)
    }

    func testPinnedItemsLeadAndHiddenPinsSurviveReorderBothWays() {
        let defaults = makeDefaults()
        let first = makeItem(id: 1, title: "B")
        let second = makeItem(id: 2, title: "A")
        let third = makeItem(id: 3, title: "C")
        let model = AnimeListViewModel(items: [first, second, third], userId: 42, defaults: defaults)
        model.selectedTab = .all
        model.togglePin(for: first)
        model.togglePin(for: second)
        model.togglePin(for: third)
        XCTAssertEqual(model.pinnedIds(in: .all), [100, 200, 300])

        let displayed = LibraryFiltering.displayedItems(
            from: model.allItems,
            criteria: .init(),
            sort: .title,
            ascending: true,
            pinnedIds: [300, 999, 100]
        )
        XCTAssertEqual(displayed.map(\.shikimoriId), [300, 100, 200])

        let forward = LibraryPinDragPayload(scope: model.pinDragScope, tab: "all", animeId: 100)
        XCTAssertTrue(model.reorderPinnedItem(
            payload: forward,
            targetAnimeId: 300,
            visiblePinnedIds: [100, 300]
        ))
        XCTAssertEqual(model.pinnedIds(in: .all), [300, 200, 100])

        let backward = LibraryPinDragPayload(scope: model.pinDragScope, tab: "all", animeId: 300)
        XCTAssertTrue(model.reorderPinnedItem(
            payload: backward,
            targetAnimeId: 100,
            visiblePinnedIds: [300, 100]
        ))
        XCTAssertEqual(model.pinnedIds(in: .all), [100, 200, 300])
    }

    func testDragIsOnlyExportedWithinThisApp() {
        XCTAssertTrue(LibraryPinDragPayload.exportedContentTypes(visibility: .all).isEmpty)
        XCTAssertFalse(LibraryPinDragPayload.exportedContentTypes(visibility: .ownProcess).isEmpty)
    }

    func testReorderRejectsForeignPayloadsAndAccountSwitchIsolatesPins() {
        let defaults = makeDefaults()
        let first = makeItem(id: 1)
        let second = makeItem(id: 2)
        let third = makeItem(id: 3)
        let model = AnimeListViewModel(items: [first, second, third], userId: 42, defaults: defaults)
        model.selectedTab = .all
        model.togglePin(for: first)
        model.togglePin(for: second)

        XCTAssertFalse(model.reorderPinnedItem(
            payload: LibraryPinDragPayload(scope: UUID(), tab: "all", animeId: 100),
            targetAnimeId: 200,
            visiblePinnedIds: [100, 200]
        ))
        XCTAssertFalse(model.reorderPinnedItem(
            payload: LibraryPinDragPayload(scope: model.pinDragScope, tab: "watching", animeId: 100),
            targetAnimeId: 200,
            visiblePinnedIds: [100, 200]
        ))
        XCTAssertFalse(model.reorderPinnedItem(
            payload: LibraryPinDragPayload(scope: model.pinDragScope, tab: "all", animeId: 100),
            targetAnimeId: 200,
            visiblePinnedIds: [200]
        ))
        XCTAssertFalse(model.reorderPinnedItem(
            payload: LibraryPinDragPayload(scope: model.pinDragScope, tab: "all", animeId: 300),
            targetAnimeId: 200,
            visiblePinnedIds: [300, 200]
        ))
        XCTAssertFalse(model.reorderPinnedItem(
            payload: LibraryPinDragPayload(scope: model.pinDragScope, tab: "all", animeId: 100),
            targetAnimeId: 300,
            visiblePinnedIds: [100, 200, 300]
        ))
        XCTAssertEqual(model.pinnedIds(in: .all), [100, 200])

        let previousScope = model.pinDragScope
        model.switchAccount(to: 99)
        XCTAssertNotEqual(previousScope, model.pinDragScope)
        XCTAssertTrue(model.pinnedIds(in: .all).isEmpty)
        model.switchAccount(to: 42)
        XCTAssertEqual(model.pinnedIds(in: .all), [100, 200])
    }

    func testStatusChangeRemovesOldTabPinButKeepsAll() async {
        let defaults = makeDefaults()
        let watching = makeItem(id: 1, status: "watching")
        let model = AnimeListViewModel(
            saveRate: { change, _, _ in
                UserRateMutationResult(
                    rateId: change.item.id,
                    status: change.status ?? change.item.status,
                    score: change.score ?? change.item.score,
                    episodesWatched: change.episodesWatched ?? change.item.episodesWatched
                )
            },
            items: [watching],
            userId: 42,
            defaults: defaults
        )
        model.selectedTab = .watching
        model.togglePin(for: watching)
        model.selectedTab = .all
        model.togglePin(for: watching)
        XCTAssertEqual(model.pinnedIds(in: .watching), [100])
        XCTAssertEqual(model.pinnedIds(in: .all), [100])

        await model.setStatus(for: watching, status: .completed, configuration: .testing(), userId: 42)

        XCTAssertEqual(model.allItems.first?.status, "completed")
        XCTAssertTrue(model.pinnedIds(in: .watching).isEmpty)
        XCTAssertTrue(model.pinnedIds(in: .completed).isEmpty)
        XCTAssertEqual(model.pinnedIds(in: .all), [100])

        let restored = AnimeListViewModel(items: model.allItems, userId: 42, defaults: defaults)
        XCTAssertTrue(restored.pinnedIds(in: .watching).isEmpty)
        XCTAssertEqual(restored.pinnedIds(in: .all), [100])
    }

    func testRemovalDropsPinsAndIncompleteReloadPreservesHiddenOnes() async {
        let defaults = makeDefaults()
        let first = makeItem(id: 1)
        let second = makeItem(id: 2)
        let model = AnimeListViewModel(items: [first, second], userId: 42, defaults: defaults)
        model.selectedTab = .all
        model.togglePin(for: first)
        model.togglePin(for: second)
        model.selectedTab = .watching
        model.togglePin(for: first)
        model.togglePin(for: second)

        let incomplete = AnimeListViewModel(items: [first], userId: 42, defaults: defaults)
        XCTAssertEqual(incomplete.pinnedIds(in: .all), [100, 200])
        XCTAssertEqual(incomplete.pinnedIds(in: .watching), [100, 200])
        incomplete.reconcilePinsWithLoadedItems()
        XCTAssertEqual(incomplete.pinnedIds(in: .all), [100, 200])
        XCTAssertEqual(incomplete.pinnedIds(in: .watching), [100, 200])

        let changed = AnimeListViewModel(
            items: [makeItem(id: 1, status: "completed")],
            userId: 42,
            defaults: defaults
        )
        changed.reconcilePinsWithLoadedItems()
        XCTAssertEqual(changed.pinnedIds(in: .watching), [200])
        XCTAssertEqual(changed.pinnedIds(in: .all), [100, 200])

        CacheEvents.postUserRateRemoved(animeId: 200, userId: 42)
        for _ in 0..<3 { await Task.yield() }
        XCTAssertEqual(model.pinnedIds(in: .all), [100])
        XCTAssertEqual(model.pinnedIds(in: .watching), [100])
    }
}

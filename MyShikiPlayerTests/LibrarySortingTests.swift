//
//  LibrarySortingTests.swift
//  MyShikiPlayerTests
//

import XCTest
@testable import MyShikiPlayer

@MainActor
final class LibrarySortingTests: XCTestCase {
    private struct Spec {
        var id: Int
        var title: String = "Title"
        var score: Int = 0
        var watched: Int = 0
        var status: String = "watching"
        var animeStatus: String? = "released"
        var total: Int? = 12
        var aired: Int? = 12
        var updatedAt: TimeInterval = 0
    }

    private func item(_ spec: Spec) -> AnimeListViewModel.Item {
        AnimeListViewModel.Item(
            id: spec.id,
            shikimoriId: spec.id * 100,
            title: spec.title,
            kind: "TV",
            year: "2026",
            status: spec.status,
            score: spec.score,
            episodesWatched: spec.watched,
            posterURL: nil,
            updatedAt: Date(timeIntervalSince1970: spec.updatedAt),
            animeStatus: spec.animeStatus,
            animeSeason: nil,
            animeScore: nil,
            animeEpisodes: spec.total,
            animeEpisodesAired: spec.aired
        )
    }

    func testPersonalScorePutsMissingScoresAtEndInBothDirections() {
        let items = [
            item(Spec(id: 1, title: "Бета", score: 7)),
            item(Spec(id: 2, title: "Альфа", score: 9)),
            item(Spec(id: 3, title: "Гамма", score: 0)),
            item(Spec(id: 4, title: "Вектор", score: 9))
        ]

        XCTAssertEqual(
            LibraryFiltering.sort(items, by: .myScore, ascending: false).map(\.id),
            [2, 4, 1, 3]
        )
        XCTAssertEqual(
            LibraryFiltering.sort(items, by: .myScore, ascending: true).map(\.id),
            [1, 2, 4, 3]
        )
    }

    func testWatchedSortTreatsZeroAsRealValueAndBreaksTiesByTitle() {
        let items = [
            item(Spec(id: 1, title: "Б", watched: 0, total: 3, aired: 3)),
            item(Spec(id: 2, title: "А", watched: 2, total: 3, aired: 3)),
            item(Spec(id: 3, title: "В", watched: 0, total: 3, aired: 3)),
            item(Spec(id: 4, title: "Г", watched: 3, total: nil, aired: nil))
        ]

        XCTAssertEqual(
            LibraryFiltering.sort(items, by: .watched, ascending: true).map(\.id),
            [1, 3, 2, 4]
        )
        XCTAssertEqual(
            LibraryFiltering.sort(items, by: .watched, ascending: false).map(\.id),
            [4, 2, 1, 3]
        )
    }

    func testRemainingUsesAiredForOngoingAndTotalForReleasedWithZeroAired() {
        let release = item(Spec(id: 1, title: "Релиз", watched: 2, total: 12, aired: 0))
        let ongoing = item(Spec(id: 2, title: "Онгоинг", watched: 2, animeStatus: "ongoing", total: 12, aired: 5))
        let finished = item(Spec(id: 3, title: "Догоняет", watched: 10, total: 10, aired: 0))
        let anons = item(Spec(id: 4, title: "Анонс", watched: 0, animeStatus: "anons", total: 12, aired: 0))
        let items = [release, ongoing, finished, anons]

        XCTAssertEqual(release.sortRemainingEpisodes, 10)
        XCTAssertEqual(ongoing.sortRemainingEpisodes, 3)
        XCTAssertEqual(finished.sortRemainingEpisodes, 0)
        XCTAssertEqual(anons.sortRemainingEpisodes, 0)
        XCTAssertEqual(
            LibraryFiltering.sort(items, by: .remaining, ascending: false).map(\.id),
            [1, 2, 4, 3]
        )
        XCTAssertEqual(
            LibraryFiltering.sort(items, by: .remaining, ascending: true).map(\.id),
            [4, 3, 2, 1]
        )
    }

    func testRemainingClampsProgressAboveLimitAndKeepsUnknownAtEnd() {
        let ahead = item(Spec(id: 1, title: "Пересмотрел", watched: 9, animeStatus: "ongoing", total: 12, aired: 5))
        let known = item(Spec(id: 2, title: "Известно", watched: 1, animeStatus: "ongoing", total: 12, aired: 5))
        let unknownRelease = item(Spec(id: 3, title: "Неизвестно 1", watched: 0, total: nil, aired: nil))
        let unknownOngoing = item(
            Spec(id: 4, title: "Неизвестно 2", watched: 3, animeStatus: "ongoing", total: nil, aired: nil)
        )
        let noAired = item(
            Spec(id: 6, title: "Неизвестно 3", watched: 1, animeStatus: "ongoing", total: 15, aired: nil)
        )
        let zeroCounts = item(Spec(id: 5, title: "Нули", watched: 0, total: 0, aired: 0))
        let items = [ahead, known, unknownRelease, unknownOngoing, noAired, zeroCounts]

        XCTAssertEqual(ahead.sortRemainingEpisodes, 0)
        XCTAssertNil(unknownRelease.sortableEpisodeCount)
        XCTAssertNil(unknownOngoing.sortableEpisodeCount)
        XCTAssertNil(noAired.sortableEpisodeCount)
        XCTAssertNil(noAired.sortRemainingEpisodes)
        XCTAssertNil(zeroCounts.sortableEpisodeCount)
        XCTAssertEqual(
            LibraryFiltering.sort(items, by: .remaining, ascending: false).map(\.id),
            [2, 1, 3, 4, 6, 5]
        )
        XCTAssertEqual(
            LibraryFiltering.sort(items, by: .remaining, ascending: true).map(\.id),
            [1, 2, 3, 4, 6, 5]
        )
    }

    func testTitleUsesNaturalOrderAndReversesWithDirection() {
        let items = [
            item(Spec(id: 1, title: "Серия 10")),
            item(Spec(id: 2, title: "Серия 2")),
            item(Spec(id: 3, title: "Серия 1")),
            item(Spec(id: 4, title: "Серия 2"))
        ]

        XCTAssertEqual(
            LibraryFiltering.sort(items, by: .title, ascending: true).map(\.id),
            [3, 2, 4, 1]
        )
        XCTAssertEqual(
            LibraryFiltering.sort(items, by: .title, ascending: false).map(\.id),
            [1, 2, 4, 3]
        )
    }

    func testLibrarySortAndFiltersPersist() {
        let scope = "test.library.sort.\(UUID())"
        defer { UserDefaults.standard.removeObject(forKey: "animeFilter.v1.\(scope)") }
        let filter = AnimeFilterViewModel(scope: scope)
        filter.selectedKinds = [.tv]
        filter.selectedYears = [2026]
        filter.selectedMyListStatuses = [.watching]
        filter.selectedLibrarySort = .remaining
        filter.selectedAscending = true
        filter.flushPersistence()

        let restored = AnimeFilterViewModel(scope: scope)

        XCTAssertEqual(restored.selectedLibrarySort, .remaining)
        XCTAssertNil(restored.buildQuery().order)
        XCTAssertTrue(restored.selectedAscending)
        XCTAssertEqual(restored.selectedKinds, [.tv])
        XCTAssertEqual(restored.selectedYears, [2026])
        XCTAssertEqual(restored.selectedMyListStatuses, [.watching])
    }

    func testLibrarySortDoesNotAddNewOrdersToCatalogQueries() {
        let scope = "test.library.order.\(UUID())"
        defer { UserDefaults.standard.removeObject(forKey: "animeFilter.v1.\(scope)") }
        let filter = AnimeFilterViewModel(scope: scope)

        for order in AnimeOrder.allCases {
            filter.selectedOrder = order
            XCTAssertEqual(filter.buildQuery().order, order.rawValue)
        }

        for order in LibrarySort.allCases {
            filter.selectedLibrarySort = order
            filter.flushPersistence()
            let restored = AnimeFilterViewModel(scope: scope)
            XCTAssertEqual(restored.selectedLibrarySort, order)
            let expected = order == .ranked || order == .airedOn ? order.rawValue : nil
            XCTAssertEqual(restored.buildQuery().order, expected)
        }

        filter.clearFacets()
        XCTAssertEqual(filter.selectedLibrarySort, .updated)
        XCTAssertTrue(filter.isEmpty)
    }

    func testLegacyLibraryOrderPreferencesMapToLocalSort() {
        let yearScope = "test.library.legacy.year.\(UUID())"
        let updatedScope = "test.library.legacy.updated.\(UUID())"
        defer {
            UserDefaults.standard.removeObject(forKey: "animeFilter.v1.\(yearScope)")
            UserDefaults.standard.removeObject(forKey: "animeFilter.v1.\(updatedScope)")
        }
        storeLegacySnapshot(order: "aired_on", ascending: true, scope: yearScope)
        storeLegacySnapshot(order: nil, ascending: true, scope: updatedScope)

        let year = AnimeFilterViewModel(scope: yearScope)
        let updated = AnimeFilterViewModel(scope: updatedScope)

        XCTAssertEqual(year.selectedOrder, .airedOn)
        XCTAssertEqual(year.selectedLibrarySort, .airedOn)
        XCTAssertTrue(year.selectedAscending)
        XCTAssertEqual(updated.selectedOrder, nil)
        XCTAssertEqual(updated.selectedLibrarySort, .updated)
        XCTAssertTrue(updated.selectedAscending)
    }

    func testIncrementAndScoreResortModelItems() async {
        let suiteName = "test.library.sort.mutation.\(UUID())"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let first = item(Spec(id: 1, title: "Я", watched: 2, total: 4, aired: 4))
        let second = item(Spec(id: 2, title: "А", score: 5, watched: 3, total: 4, aired: 4))
        let model = AnimeListViewModel(
            saveRate: { change, _, _ in
                UserRateMutationResult(
                    rateId: change.item.id,
                    status: change.status ?? change.item.status,
                    score: change.score ?? change.item.score,
                    episodesWatched: change.episodesWatched ?? change.item.episodesWatched
                )
            },
            items: [first, second],
            userId: 42,
            defaults: defaults
        )
        XCTAssertEqual(LibraryFiltering.sort(model.allItems, by: .remaining, ascending: false).map(\.id), [1, 2])

        await model.incrementEpisode(for: first, configuration: .testing(), userId: 42)

        XCTAssertEqual(LibraryFiltering.sort(model.allItems, by: .remaining, ascending: false).map(\.id), [2, 1])
        XCTAssertEqual(
            LibraryFiltering.sort(model.allItems, by: .myScore, ascending: false).map(\.id),
            [2, 1]
        )

        await model.flushPendingEpisodeChangesAndWait()
        XCTAssertFalse(model.hasPendingEpisodes)
        let updatedFirst = model.allItems.first { $0.id == 1 }!
        await model.setScore(for: updatedFirst, score: 8, configuration: .testing(), userId: 42)
        XCTAssertEqual(model.allItems.first { $0.id == 1 }?.score, 8)

        XCTAssertEqual(LibraryFiltering.sort(model.allItems, by: .myScore, ascending: false).map(\.id), [1, 2])
    }

    private func storeLegacySnapshot(order: String?, ascending: Bool, scope: String) {
        let orderJSON = order.map { "\"\($0)\"" } ?? "null"
        let json = """
        {"kinds":[],"statuses":[],"ratings":[],"durations":[],"seasons":[],"origins":[],
         "genreIds":[],"studioIds":[],"mylistStatuses":[],"order":\(orderJSON),
         "ascending":\(ascending),"licensedOnly":false,"excludeCensored":false,"searchText":""}
        """
        UserDefaults.standard.set(Data(json.utf8), forKey: "animeFilter.v1.\(scope)")
    }
}

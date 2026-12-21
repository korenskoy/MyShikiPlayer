//
//  LibraryFilteringTests.swift
//  MyShikiPlayerTests
//

import XCTest
@testable import MyShikiPlayer

@MainActor
final class LibraryFilteringTests: XCTestCase {

    func testOnlyWorkingSectionsAndOptionsAreExposed() {
        XCTAssertEqual(LibraryFiltering.sections, [.year, .status, .kind, .myList])
        XCTAssertFalse(LibraryFiltering.sections.contains(.genres))
        XCTAssertFalse(LibraryFiltering.sections.contains(.earlier))
        XCTAssertFalse(LibraryFiltering.sections.contains(.customSeason))
        XCTAssertFalse(LibraryFiltering.sections.contains(.kindWithLength))
        XCTAssertEqual(LibraryFiltering.animeStatuses, [.anons, .ongoing, .released])
        XCTAssertEqual(CatalogFilterSidebar.shortKinds, [.tv, .movie, .ova, .ona, .special])
        XCTAssertFalse(LibraryFiltering.sidebarShowsExcludeMyList)
    }

    func testYearFilterKeepsOnlyMatchingYear() {
        let first = makeItem(id: 1, year: "2024")
        let second = makeItem(id: 2, year: "2020")

        let result = LibraryFiltering.filter([first, second], criteria: .init(years: [2024]))

        XCTAssertEqual(result.items.map(\.id), [1])
    }

    func testAnimeStatusFilterKeepsOnlyMatchingProductionStatus() {
        let ongoing = makeItem(id: 1, animeStatus: "ongoing")
        let released = makeItem(id: 2, animeStatus: "released")

        let result = LibraryFiltering.filter([ongoing, released], criteria: .init(statuses: [.ongoing]))

        XCTAssertEqual(result.items.map(\.id), [1])
    }

    func testKindFilterMatchesUppercasedItemKind() {
        let tv = makeItem(id: 1, kind: "TV")
        let movie = makeItem(id: 2, kind: "MOVIE")

        let result = LibraryFiltering.filter([tv, movie], criteria: .init(kinds: [.movie]))

        XCTAssertEqual(result.items.map(\.id), [2])
    }

    func testExcludedKindFiltersLocallyAndAffectsCounts() {
        let tv = makeItem(id: 1, kind: "TV")
        let movie = makeItem(id: 2, kind: "MOVIE")
        let criteria = LibraryFiltering.Criteria(kinds: [.tv, .movie], excludedKinds: [.movie])

        let result = LibraryFiltering.filter([tv, movie], criteria: criteria)
        let counts = result.counts

        XCTAssertEqual(result.items.map(\.id), [1])
        XCTAssertEqual(counts[.all], 1)
    }

    func testMyListStatusFilterSupportsSingleAndMultipleSelections() {
        let watching = makeItem(id: 1, status: "watching")
        let completed = makeItem(id: 2, status: "completed")
        let items = [watching, completed]

        XCTAssertEqual(
            LibraryFiltering.filter(items, criteria: .init(myListStatuses: [.watching])).items.map(\.id),
            [1]
        )
        XCTAssertEqual(
            LibraryFiltering.filter(items, criteria: .init(myListStatuses: [.watching, .completed])).items.map(\.id),
            [1, 2]
        )
    }

    func testSelectedTabFiltersWhenSidebarHasNoListStatuses() {
        let watching = makeItem(id: 1, status: "watching")
        let completed = makeItem(id: 2, status: "completed")

        let result = LibraryFiltering.filter(
            [watching, completed],
            criteria: .init(selectedTab: .watching)
        )

        XCTAssertEqual(result.items.map(\.id), [1])
    }

    func testTabCountsRespectSidebarFiltersAndMatchDisplayedGrid() {
        let recentWatching = makeItem(id: 1, year: "2024", status: "watching")
        let recentCompleted = makeItem(id: 2, year: "2024", status: "completed")
        let oldWatching = makeItem(id: 3, year: "2020", status: "watching")
        let items = [recentWatching, recentCompleted, oldWatching]
        let criteria = LibraryFiltering.Criteria(years: [2024], selectedTab: .watching)

        let selection = LibraryFiltering.filter(items, criteria: criteria)
        let counts = selection.counts
        let displayed = selection.items
        XCTAssertEqual(selection.totalInTab, 2)

        XCTAssertEqual(counts[.all], 2)
        XCTAssertEqual(counts[.watching], 1)
        XCTAssertEqual(counts[.completed], 1)
        XCTAssertEqual(displayed.count, counts[.watching])
        XCTAssertEqual(displayed.map(\.id), [1])
    }

    func testZeroMatchesHasZeroCounts() {
        let first = makeItem(id: 1, year: "2024")
        let second = makeItem(id: 2, year: "2020")
        let criteria = LibraryFiltering.Criteria(years: [2023])

        let selection = LibraryFiltering.filter([first, second], criteria: criteria)
        let displayed = selection.items
        let counts = selection.counts
        XCTAssertEqual(selection.totalInTab, 2)

        XCTAssertTrue(displayed.isEmpty)
        XCTAssertEqual(counts[.all], 0)
        XCTAssertEqual(counts[.watching], 0)
    }

    func testUncheckingLastListStatusResetsTabToAll() {
        XCTAssertEqual(
            LibraryFiltering.resolvedTab(
                current: .watching,
                previousStatuses: [.watching],
                newStatuses: []
            ),
            .all
        )
    }

    func testManualTabSelectionIsPreservedWhenNoListStatusWasSelected() {
        XCTAssertEqual(
            LibraryFiltering.resolvedTab(
                current: .planned,
                previousStatuses: [],
                newStatuses: []
            ),
            .planned
        )
    }

    func testListStatusSelectionResolvesSingleTabAndMultipleToAll() {
        XCTAssertEqual(
            LibraryFiltering.resolvedTab(
                current: .all,
                previousStatuses: [],
                newStatuses: [.watching]
            ),
            .watching
        )
        XCTAssertEqual(
            LibraryFiltering.resolvedTab(
                current: .watching,
                previousStatuses: [.watching],
                newStatuses: [.watching, .completed]
            ),
            .all
        )
    }
}

// MARK: - Persistence and sorting

extension LibraryFilteringTests {
    func testSanitizeDropsHiddenFiltersAndPreservesWorkingState() {
        let scope = "test.library.sanitize.\(UUID())"
        defer { UserDefaults.standard.removeObject(forKey: "animeFilter.v1.\(scope)") }
        let filter = AnimeFilterViewModel(scope: scope)
        let referenceDate = Calendar.current.date(from: DateComponents(year: 2026, month: 6, day: 1))!

        configureHiddenFilters(filter)

        LibraryFiltering.sanitize(filter, referenceDate: referenceDate)
        filter.flushPersistence()

        XCTAssertEqual(filter.selectedKinds, [.tv])
        XCTAssertEqual(filter.excludedKinds, [.movie])
        XCTAssertEqual(filter.selectedStatuses, [.ongoing])
        XCTAssertEqual(filter.selectedYears, [2026])
        XCTAssertTrue(filter.selectedRatings.isEmpty)
        XCTAssertTrue(filter.selectedDurations.isEmpty)
        XCTAssertTrue(filter.selectedSeasons.isEmpty)
        XCTAssertTrue(filter.selectedSeasonExpressions.isEmpty)
        XCTAssertTrue(filter.selectedOrigins.isEmpty)
        XCTAssertTrue(filter.selectedGenreIds.isEmpty)
        XCTAssertTrue(filter.excludedGenreIds.isEmpty)
        XCTAssertTrue(filter.selectedGenreV2Ids.isEmpty)
        XCTAssertTrue(filter.excludedGenreV2Ids.isEmpty)
        XCTAssertTrue(filter.selectedStudioIds.isEmpty)
        XCTAssertEqual(filter.selectedMyListStatuses, [.watching, .planned])
        XCTAssertFalse(filter.excludeMyList)
        XCTAssertEqual(filter.selectedOrder, .ranked)
        XCTAssertTrue(filter.selectedAscending)
        XCTAssertFalse(filter.licensedOnly)
        XCTAssertFalse(filter.excludeCensored)
        XCTAssertNil(filter.minScore)
        XCTAssertEqual(filter.searchText, "")

        let restored = AnimeFilterViewModel(scope: scope)
        XCTAssertEqual(restored.selectedKinds, [.tv])
        XCTAssertEqual(restored.excludedKinds, [.movie])
        XCTAssertEqual(restored.selectedStatuses, [.ongoing])
        XCTAssertEqual(restored.selectedYears, [2026])
        XCTAssertTrue(restored.selectedSeasons.isEmpty)
        XCTAssertTrue(restored.selectedSeasonExpressions.isEmpty)
        XCTAssertEqual(restored.selectedOrder, .ranked)
        XCTAssertTrue(restored.selectedAscending)
        XCTAssertEqual(restored.searchText, "")
    }

    private func configureHiddenFilters(_ filter: AnimeFilterViewModel) {
        filter.selectedKinds = [.tv, .tvSpecial]
        filter.excludedKinds = [.movie, .music]
        filter.selectedStatuses = [.ongoing, .latest]
        filter.selectedYears = [2026, 2019]
        filter.selectedRatings = [.pg13]
        filter.selectedDurations = [.medium]
        filter.selectedSeasons = [.range23to24]
        filter.selectedSeasonExpressions = [.range(from: 2001, to: 2009), .season(.spring, year: 2009)]
        filter.selectedOrigins = [.manga]
        filter.selectedGenreIds = [1]
        filter.excludedGenreIds = [14]
        filter.selectedGenreV2Ids = ["1"]
        filter.excludedGenreV2Ids = ["14"]
        filter.selectedStudioIds = [2]
        filter.selectedMyListStatuses = [.watching, .planned]
        filter.excludeMyList = true
        filter.selectedOrder = .ranked
        filter.selectedAscending = true
        filter.licensedOnly = true
        filter.excludeCensored = true
        filter.minScore = 7
        filter.searchText = "hidden"
    }

    func testSortingByRankedAndAiredOnPreservesOrderAndDirection() {
        let olderLowScore = makeItem(
            id: 1,
            year: "2020",
            animeScore: 7.0,
            updatedAt: Date(timeIntervalSince1970: 300)
        )
        let newerHighScore = makeItem(
            id: 2,
            year: "2024",
            animeScore: 9.0,
            updatedAt: Date(timeIntervalSince1970: 100)
        )
        let unscored = makeItem(
            id: 3,
            year: "—",
            animeScore: nil,
            updatedAt: Date(timeIntervalSince1970: 200)
        )
        let items = [olderLowScore, unscored, newerHighScore]

        XCTAssertEqual(
            LibraryFiltering.sort(items, by: .ranked, ascending: false).map(\.id),
            [2, 1, 3]
        )
        XCTAssertEqual(
            LibraryFiltering.sort(items, by: .ranked, ascending: true).map(\.id),
            [1, 2, 3]
        )
        XCTAssertEqual(
            LibraryFiltering.sort(items, by: .airedOn, ascending: false).map(\.id),
            [2, 1, 3]
        )
        XCTAssertEqual(
            LibraryFiltering.sort(items, by: .updated, ascending: false).map(\.id),
            [1, 3, 2]
        )
    }

    func testLibraryCacheExpiresByUserAndPurgesAllVersionsOnSignOut() {
        let suite = "LibraryListCacheTests." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        let cache = LibraryListCache(defaults: defaults)
        let legacy = "animeList.cache.v2.u=1|k=all"
        defaults.set("old", forKey: legacy)
        defaults.set("watching", forKey: "animeList.selectedTab")
        cache.save([], savedAt: Date(), userId: 10)
        cache.save([], savedAt: Date(timeIntervalSinceNow: -901), userId: 1)
        XCTAssertNil(cache.load(userId: 1))
        XCTAssertNotNil(cache.load(userId: 10))

        cache.purgeAllVersions()
        XCTAssertNil(defaults.object(forKey: legacy))
        XCTAssertNil(cache.load(userId: 10))
        XCTAssertEqual(defaults.string(forKey: "animeList.selectedTab"), "watching")
    }

    func testSnapshotDropsLegacyFiltersAndKeepsTabAndStatuses() {
        let suiteName = "test.library.persistence.\(UUID())"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set("watching", forKey: LibraryFilterPersistence.Key.selectedTab)
        defaults.set(["watching", "completed", "bogus"], forKey: LibraryFilterPersistence.Key.selectedStatuses)
        defaults.set("hidden", forKey: LibraryFilterPersistence.Key.searchText)
        defaults.set("tv", forKey: LibraryFilterPersistence.Key.selectedKind)
        defaults.set("pg13", forKey: LibraryFilterPersistence.Key.selectedRating)
        defaults.set("2020", forKey: LibraryFilterPersistence.Key.selectedSeason)

        let snapshot = LibraryFilterPersistence.loadSnapshot(defaults: defaults)

        XCTAssertEqual(snapshot.selectedTab, .watching)
        XCTAssertEqual(snapshot.selectedStatuses, Set(["watching", "completed"]))
        XCTAssertNil(defaults.object(forKey: LibraryFilterPersistence.Key.searchText))
        XCTAssertNil(defaults.object(forKey: LibraryFilterPersistence.Key.selectedKind))
        XCTAssertNil(defaults.object(forKey: LibraryFilterPersistence.Key.selectedRating))
        XCTAssertNil(defaults.object(forKey: LibraryFilterPersistence.Key.selectedSeason))
    }

    private func makeItem(
        id: Int,
        kind: String = "TV",
        year: String = "2024",
        status: String = "watching",
        animeStatus: String? = "released",
        animeScore: Double? = 7.5,
        updatedAt: Date = Date(timeIntervalSince1970: 0)
    ) -> AnimeListViewModel.Item {
        AnimeListViewModel.Item(
            id: id,
            shikimoriId: id * 100,
            title: "Title \(id)",
            kind: kind,
            year: year,
            status: status,
            score: 0,
            episodesWatched: 0,
            posterURL: nil,
            updatedAt: updatedAt,
            animeStatus: animeStatus,
            animeSeason: nil,
            animeScore: animeScore,
            animeEpisodes: 12,
            animeEpisodesAired: 12
        )
    }
}

extension LibraryFilteringTests {
    func testRandomPickUsesAnimeIdFromCurrentSelection() throws {
        let items = [makeItem(id: 1, status: "watching"), makeItem(id: 2, status: "completed")]
        let single = LibraryFiltering.filter(items, criteria: .init(selectedTab: .completed)).ordered(
            by: .title,
            ascending: true
        )

        XCTAssertEqual(LibraryFiltering.randomAnimeId(from: single), items[1].shikimoriId)
        XCTAssertNil(LibraryFiltering.randomAnimeId(from: []))

        let animeId = try XCTUnwrap(LibraryFiltering.randomAnimeId(from: items))
        XCTAssertTrue(items.contains { $0.shikimoriId == animeId })
    }
}

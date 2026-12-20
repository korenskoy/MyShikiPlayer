//
//  CatalogQuickFilterTests.swift
//  MyShikiPlayerTests
//

import XCTest
@testable import MyShikiPlayer

@MainActor
final class CatalogQuickFilterTests: XCTestCase {
    func testGenreQuickFilterReplacesFiltersWithSingleGenreQuery() {
        let filter = AnimeFilterViewModel(scope: uniqueScope(), persists: false)
        filter.selectedKinds = [.tv]
        filter.excludedKinds = [.movie]
        filter.selectedStatuses = [.ongoing]
        filter.excludedGenreIds = [10]
        filter.selectedGenreV2Ids = ["14"]
        filter.excludedGenreV2Ids = ["9"]
        filter.selectedStudioIds = [99]
        filter.searchText = "old"

        let selection = CatalogQuickFilter(kind: .genre, id: 10, name: "Экшен")
        XCTAssertEqual(selection.title, "Жанр: Экшен")
        selection.apply(to: filter)

        XCTAssertEqual(filter.selectedGenreIds, [10])
        XCTAssertTrue(filter.excludedGenreIds.isEmpty)
        XCTAssertTrue(filter.selectedGenreV2Ids.isEmpty)
        XCTAssertTrue(filter.excludedGenreV2Ids.isEmpty)
        XCTAssertTrue(filter.excludedKinds.isEmpty)
        XCTAssertTrue(filter.selectedStudioIds.isEmpty)
        XCTAssertTrue(filter.selectedKinds.isEmpty)
        XCTAssertTrue(filter.selectedStatuses.isEmpty)
        XCTAssertEqual(filter.searchText, "")

        let query = ExploreViewModel().makeQuery(from: filter)
        XCTAssertEqual(query.genre, "10")
        XCTAssertNil(query.studio)
        XCTAssertNil(query.kind)
        XCTAssertNil(query.status)
        XCTAssertNil(query.search)
        XCTAssertNil(query.mylist)
    }

    func testStudioQuickFilterBuildsSingleStudioQuery() {
        let filter = AnimeFilterViewModel(scope: uniqueScope(), persists: false)
        filter.selectedGenreIds = [10]

        let selection = CatalogQuickFilter(kind: .studio, id: 20, name: "Studio MAPPA")
        XCTAssertEqual(selection.title, "Студия: Studio MAPPA")
        XCTAssertNotEqual(selection.id, CatalogQuickFilter(kind: .genre, id: 20, name: "Studio MAPPA").id)
        selection.apply(to: filter)

        XCTAssertEqual(filter.selectedStudioIds, [20])
        XCTAssertTrue(filter.selectedGenreIds.isEmpty)

        let query = ExploreViewModel().makeQuery(from: filter)
        XCTAssertEqual(query.studio, "20")
        XCTAssertNil(query.genre)
    }

    func testTemporaryFiltersDoNotChangeSavedCatalogScope() {
        let scope = uniqueScope()
        defer { UserDefaults.standard.removeObject(forKey: "animeFilter.v1.\(scope)") }
        let saved = AnimeFilterViewModel(scope: scope)
        saved.selectedGenreIds = [10]
        saved.selectedStatuses = [.ongoing]
        saved.flushPersistence()

        let temporary = AnimeFilterViewModel(scope: scope, persists: false)
        XCTAssertTrue(temporary.selectedGenreIds.isEmpty)
        temporary.selectedStudioIds = [20]
        temporary.flushPersistence()

        let restored = AnimeFilterViewModel(scope: scope)
        XCTAssertEqual(restored.selectedGenreIds, [10])
        XCTAssertEqual(restored.selectedStatuses, [.ongoing])
        XCTAssertTrue(restored.selectedStudioIds.isEmpty)
    }

    func testCatalogSidebarShowsStudiosByDefault() {
        XCTAssertTrue(CatalogFilterSidebar.Section.catalogDefault.contains(.studios))
        XCTAssertTrue(CatalogFilterSidebar.Section.catalogDefault.contains(.customSeason))
    }

    private func uniqueScope() -> String {
        "quick-filter-test-\(UUID().uuidString)"
    }
}

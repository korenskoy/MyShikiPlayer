import XCTest
@testable import MyShikiPlayer

@MainActor
final class AnimeFilterViewModelTests: XCTestCase {
  func testClearFacetsKeepsSearchText() {
    let filter = AnimeFilterViewModel(scope: "test.facets.\(UUID())")
    filter.searchText = "Naruto"
    filter.selectedGenreIds = [8]
    filter.selectedStudioIds = [7]
    filter.selectedYears = [2002]
    filter.selectedStatuses = [.released]
    filter.minScore = 7

    filter.clearFacets()

    XCTAssertEqual(filter.searchText, "Naruto")
    XCTAssertEqual(filter.activeFacetCount, 1)
    XCTAssertEqual(filter.buildQuery().search, "Naruto")
  }

  func testFlushPersistenceWritesWithoutWaitingForDebounce() {
    let scope = "test.flush.\(UUID())"
    defer { UserDefaults.standard.removeObject(forKey: "animeFilter.v1.\(scope)") }
    let filter = AnimeFilterViewModel(scope: scope)
    filter.searchText = "One Piece"
    filter.selectedStudioIds = [18]

    filter.flushPersistence()

    let restored = AnimeFilterViewModel(scope: scope)
    XCTAssertEqual(restored.searchText, "One Piece")
    XCTAssertEqual(restored.selectedStudioIds, [18])
  }
}

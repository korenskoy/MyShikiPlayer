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

  func testExclusionsBuildQueryAndCancelSameInclusions() {
    let filter = AnimeFilterViewModel(scope: "test.exclusions.\(UUID())", persists: false)
    filter.selectedKinds = [.tv]
    filter.excludedKinds = [.movie]
    filter.selectedGenreIds = [1]
    filter.excludedGenreIds = [10, 14]

    XCTAssertEqual(filter.buildQuery().kind, "tv,!movie")
    XCTAssertEqual(filter.buildQuery().genre, "1,!10,!14")
    XCTAssertEqual(filter.activeFacetCount, 5)
    XCTAssertFalse(filter.isEmpty)

    filter.selectedKinds.insert(.movie)
    XCTAssertTrue(filter.excludedKinds.isEmpty)
    XCTAssertEqual(filter.buildQuery().kind, "movie,tv")
    filter.excludedGenreIds.insert(1)
    XCTAssertTrue(filter.selectedGenreIds.isEmpty)
    XCTAssertEqual(filter.buildQuery().genre, "!1,!10,!14")

    filter.clearFacets()
    XCTAssertTrue(filter.excludedKinds.isEmpty)
    XCTAssertTrue(filter.excludedGenreIds.isEmpty)
    XCTAssertTrue(filter.isEmpty)

    let onlyExcluded = AnimeFilterViewModel(scope: "test.only-excluded.\(UUID())", persists: false)
    onlyExcluded.excludedKinds = [.tv]
    onlyExcluded.excludedGenreIds = [14]
    XCTAssertEqual(onlyExcluded.buildQuery().kind, "!tv")
    XCTAssertEqual(onlyExcluded.buildQuery().genre, "!14")
    XCTAssertEqual(onlyExcluded.activeFacetCount, 2)
    XCTAssertFalse(onlyExcluded.isEmpty)
  }

  func testExclusionsPersistAndLegacySnapshotLoadsWithoutThem() throws {
    let legacyScope = "test.legacy.\(UUID())"
    defer { UserDefaults.standard.removeObject(forKey: "animeFilter.v1.\(legacyScope)") }
    let legacyJSON = """
    {
      "kinds": ["tv"], "statuses": [], "ratings": [], "durations": [], "seasons": [],
      "origins": [], "genreIds": [1], "studioIds": [], "mylistStatuses": [],
      "licensedOnly": false, "excludeCensored": false, "searchText": ""
    }
    """
    UserDefaults.standard.set(Data(legacyJSON.utf8), forKey: "animeFilter.v1.\(legacyScope)")

    let legacy = AnimeFilterViewModel(scope: legacyScope)
    XCTAssertEqual(legacy.selectedKinds, [.tv])
    XCTAssertEqual(legacy.selectedGenreIds, [1])
    XCTAssertTrue(legacy.excludedKinds.isEmpty)
    XCTAssertTrue(legacy.excludedGenreIds.isEmpty)

    let scope = "test.exclusions.persist.\(UUID())"
    defer { UserDefaults.standard.removeObject(forKey: "animeFilter.v1.\(scope)") }
    let filter = AnimeFilterViewModel(scope: scope)
    filter.excludedKinds = [.movie]
    filter.excludedGenreIds = [14]
    filter.flushPersistence()

    let restored = AnimeFilterViewModel(scope: scope)
    XCTAssertEqual(restored.excludedKinds, [.movie])
    XCTAssertEqual(restored.excludedGenreIds, [14])
    XCTAssertEqual(restored.buildQuery().kind, "!movie")
    XCTAssertEqual(restored.buildQuery().genre, "!14")
  }

  func testClientSideFilterAndLabelsRespectExclusions() {
    let filter = AnimeFilterViewModel(scope: "test.client.\(UUID())", persists: false)
    filter.selectedKinds = [.tv, .movie]
    filter.excludedKinds = [.movie]
    XCTAssertEqual(filter.selectedKinds, [.tv])
    filter.selectedGenreIds = [1]
    filter.excludedGenreIds = [10]

    let items = [
      makeAnime(title: "Allowed", kind: "tv", genreIds: [1]),
      makeAnime(title: "Horror", kind: "tv", genreIds: [1, 10]),
      makeAnime(title: "Movie", kind: "movie", genreIds: [1]),
    ]
    let filtered = filter.applyClientSide(to: items, summary: { $0 })
    XCTAssertEqual(filtered.map(\.title), ["Allowed"])

    let catalog = FilterCatalog()
    let facets = filter.activeFacetItems(catalog: catalog)
    XCTAssertTrue(facets.map(\.label).contains("TV Сериал"))
    XCTAssertTrue(facets.map(\.label).contains("Без фильмов"))
    XCTAssertTrue(facets.map(\.label).contains("Без жанра №10"))
    XCTAssertTrue(filter.activeFacetLabels(catalog: catalog, showUnknownIDs: true).contains("Без фильмов"))

    if let facet = facets.first(where: { $0.label == "Без фильмов" }) { filter.remove(facet) }
    XCTAssertTrue(filter.excludedKinds.isEmpty)
    if let facet = facets.first(where: { $0.label == "Без жанра №10" }) { filter.remove(facet) }
    XCTAssertTrue(filter.excludedGenreIds.isEmpty)
  }

  private func makeAnime(title: String, kind: String, genreIds: [Int]) -> FilterableAnime {
    FilterableAnime(
      kind: kind,
      status: nil,
      rating: nil,
      durationMinutes: nil,
      origin: nil,
      genreIds: genreIds,
      studioIds: [],
      score: nil,
      title: title,
      titleRussian: nil,
      titleEnglish: nil
    )
  }
}

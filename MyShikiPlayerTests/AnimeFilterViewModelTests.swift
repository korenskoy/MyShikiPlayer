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
    XCTAssertTrue(legacy.selectedGenreV2Ids.isEmpty)
    XCTAssertTrue(legacy.excludedGenreV2Ids.isEmpty)
    XCTAssertTrue(legacy.selectedSeasonExpressions.isEmpty)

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

  func testSeasonExpressionsValidateYearsOrderAndRawValues() {
    XCTAssertEqual(
      AnimeSeasonExpression.range(fromText: " 2001 ", toText: "2009"),
      .success(.range(from: 2001, to: 2009))
    )
    XCTAssertEqual(
      AnimeSeasonExpression.range(fromText: "2009", toText: "2001"),
      .failure(.invalidOrder)
    )
    XCTAssertEqual(
      AnimeSeasonExpression.range(fromText: "201", toText: "2009"),
      .failure(.invalidYear)
    )
    XCTAssertEqual(
      AnimeSeasonExpression.range(fromText: "abcd", toText: "2009"),
      .failure(.invalidYear)
    )
    XCTAssertEqual(
      AnimeSeasonExpression.seasonYear(.winter, yearText: "2009"),
      .success(.season(.winter, year: 2009))
    )
    XCTAssertEqual(
      AnimeSeasonExpression.seasonYear(.fall, yearText: "2101"),
      .failure(.invalidYear)
    )
    XCTAssertEqual(
      AnimeSeasonExpression.seasonYear(.summer, yearText: ""),
      .failure(.invalidYear)
    )

    let range = AnimeSeasonExpression(rawValue: "2001_2009")
    XCTAssertEqual(range, .range(from: 2001, to: 2009))
    XCTAssertEqual(range?.rawValue, "2001_2009")
    XCTAssertEqual(range?.displayName, "2001-2009")

    let season = AnimeSeasonExpression(rawValue: "fall_2023")
    XCTAssertEqual(season, .season(.fall, year: 2023))
    XCTAssertEqual(season?.rawValue, "fall_2023")
    XCTAssertEqual(season?.displayName, "Осень 2023")

    XCTAssertNil(AnimeSeasonExpression(rawValue: "2009_2001"))
    XCTAssertNil(AnimeSeasonExpression(rawValue: "spring"))
    XCTAssertNil(AnimeSeasonExpression(rawValue: "spring_99"))
    XCTAssertNil(AnimeSeasonExpression(rawValue: "2001_2009_2010"))
    XCTAssertNil(AnimeSeasonExpression(rawValue: "summer_1899"))
    XCTAssertEqual(
      AnimeSeasonExpression.ValidationError.invalidOrder.message,
      "Год «С» не может быть больше года «По»"
    )
  }

  func testCustomRangeMatchingPresetHasOnlyOneRemovableLabel() throws {
    let filter = AnimeFilterViewModel(scope: "test.season.preset", persists: false)
    let range = AnimeSeasonExpression.range(from: 2023, to: 2024)

    XCTAssertTrue(filter.addSeasonExpression(range))
    XCTAssertFalse(filter.addSeasonExpression(range))
    XCTAssertEqual(filter.selectedSeasons, [.range23to24])
    XCTAssertTrue(filter.selectedSeasonExpressions.isEmpty)
    XCTAssertEqual(filter.activeFacetCount, 1)
    let facet = try XCTUnwrap(filter.activeFacetItems(catalog: FilterCatalog()).first)
    filter.remove(facet)
    XCTAssertNil(filter.buildQuery().season)
  }

  func testSeasonExpressionsBuildQueryKeepSelectionRemoveAndPersist() {
    let scope = "test.season.expressions.\(UUID())"
    defer { UserDefaults.standard.removeObject(forKey: "animeFilter.v1.\(scope)") }
    let filter = AnimeFilterViewModel(scope: scope)
    filter.selectedYears = [2012, 1998]
    filter.selectedSeasons = [.range23to24]
    filter.selectedSeasonExpressions = [
      .range(from: 2001, to: 2009),
      .season(.spring, year: 2009),
    ]

    XCTAssertEqual(
      filter.buildQuery().season,
      "1998,2001_2009,2012,2023_2024,spring_2009"
    )
    XCTAssertEqual(filter.activeFacetCount, 5)

    let catalog = FilterCatalog()
    let facets = filter.activeFacetItems(catalog: catalog)
    XCTAssertTrue(facets.map(\.label).contains("2001-2009"))
    XCTAssertTrue(facets.map(\.label).contains("Весна 2009"))
    if let facet = facets.first(where: { $0.label == "Весна 2009" }) { filter.remove(facet) }
    XCTAssertEqual(filter.selectedSeasonExpressions, [.range(from: 2001, to: 2009)])
    XCTAssertEqual(filter.selectedYears, [2012, 1998])
    XCTAssertEqual(filter.selectedSeasons, [.range23to24])

    filter.flushPersistence()
    let restored = AnimeFilterViewModel(scope: scope)
    XCTAssertEqual(restored.selectedSeasonExpressions, [.range(from: 2001, to: 2009)])
    XCTAssertEqual(restored.selectedYears, [2012, 1998])
    XCTAssertEqual(restored.selectedSeasons, [.range23to24])
    XCTAssertEqual(restored.buildQuery().season, "1998,2001_2009,2012,2023_2024")

    restored.clearFacets()
    XCTAssertTrue(restored.selectedSeasonExpressions.isEmpty)
    XCTAssertTrue(restored.selectedYears.isEmpty)
    XCTAssertTrue(restored.selectedSeasons.isEmpty)
    XCTAssertTrue(restored.isEmpty)
  }

  func testGenreV2SelectionsCoexistWithLegacyAndUseOwnQueryParam() {
    let filter = AnimeFilterViewModel(scope: "test.genre.v2.query", persists: false)
    filter.selectedGenreIds = [1, 3]
    filter.excludedGenreIds = [5]
    filter.selectedGenreV2Ids = ["1"]
    filter.excludedGenreV2Ids = ["10", "14"]

    let query = filter.buildQuery()
    XCTAssertEqual(query.genre, "1,3,!5")
    XCTAssertEqual(query.genreV2, "1,!10,!14")
    XCTAssertEqual(
      query.queryItems().filter { $0.name == "genre" || $0.name == "genre_v2" },
      [
        URLQueryItem(name: "genre", value: "1,3,!5"),
        URLQueryItem(name: "genre_v2", value: "1,!10,!14"),
      ]
    )
    XCTAssertEqual(filter.activeFacetCount, 6)
    XCTAssertFalse(filter.isEmpty)

    filter.selectedGenreV2Ids.insert("10")
    XCTAssertEqual(filter.excludedGenreV2Ids, ["14"])
    XCTAssertEqual(filter.buildQuery().genreV2, "1,10,!14")
    filter.excludedGenreV2Ids.insert("1")
    XCTAssertEqual(filter.selectedGenreV2Ids, ["10"])
    XCTAssertEqual(filter.buildQuery().genreV2, "10,!1,!14")
    XCTAssertEqual(filter.selectedGenreIds, [1, 3])
    XCTAssertEqual(filter.excludedGenreIds, [5])

    filter.selectedGenreIds.insert(5)
    XCTAssertEqual(filter.excludedGenreIds, [])
    XCTAssertEqual(filter.selectedGenreV2Ids, ["10"])

    filter.clearFacets()
    XCTAssertTrue(filter.selectedGenreIds.isEmpty)
    XCTAssertTrue(filter.excludedGenreIds.isEmpty)
    XCTAssertTrue(filter.selectedGenreV2Ids.isEmpty)
    XCTAssertTrue(filter.excludedGenreV2Ids.isEmpty)
    XCTAssertTrue(filter.isEmpty)

    let onlyExcluded = AnimeFilterViewModel(scope: "test.genre.v2.only-excluded", persists: false)
    onlyExcluded.excludedGenreV2Ids = ["14"]
    XCTAssertEqual(onlyExcluded.buildQuery().genreV2, "!14")
    XCTAssertNil(onlyExcluded.buildQuery().genre)
  }

  func testGenreV2PersistsAndLabelsRemoveMatchingDictionaryEntry() {
    let scope = "test.genre.v2.persist.\(UUID())"
    defer { UserDefaults.standard.removeObject(forKey: "animeFilter.v1.\(scope)") }
    let filter = AnimeFilterViewModel(scope: scope)
    filter.selectedGenreIds = [3]
    filter.excludedGenreIds = [5]
    filter.selectedGenreV2Ids = ["3"]
    filter.excludedGenreV2Ids = ["14"]
    filter.flushPersistence()

    let restored = AnimeFilterViewModel(scope: scope)
    XCTAssertEqual(restored.selectedGenreIds, [3])
    XCTAssertEqual(restored.excludedGenreIds, [5])
    XCTAssertEqual(restored.selectedGenreV2Ids, ["3"])
    XCTAssertEqual(restored.excludedGenreV2Ids, ["14"])
    XCTAssertEqual(restored.buildQuery().genre, "3,!5")
    XCTAssertEqual(restored.buildQuery().genreV2, "3,!14")

    let catalog = FilterCatalog.fixture(
      genresV2: [
        GenreV2(id: "3", name: "DramaV2", russian: "Драма V2", kind: "genre"),
        GenreV2(id: "14", name: "Horror", russian: "Ужасы", kind: "theme"),
      ],
      genres: [
        Genre(id: 3, name: "OldDrama", russian: "Старая драма", kind: "genre", entryType: "anime"),
        Genre(id: 5, name: "OldMystery", russian: "Старая мистерия", kind: "genre", entryType: "anime"),
      ]
    )
    let facets = restored.activeFacetItems(catalog: catalog, showUnknownIDs: true)
    let labels = facets.map(\.label)
    XCTAssertTrue(labels.contains("Старая драма"))
    XCTAssertTrue(labels.contains("Драма V2"))
    XCTAssertTrue(labels.contains("Без жанра «Старая мистерия»"))
    XCTAssertTrue(labels.contains("Без темы «Ужасы»"))

    if let facet = facets.first(where: { $0.label == "Старая драма" }) { restored.remove(facet) }
    XCTAssertTrue(restored.selectedGenreIds.isEmpty)
    XCTAssertEqual(restored.selectedGenreV2Ids, ["3"])
    if let facet = facets.first(where: { $0.label == "Без темы «Ужасы»" }) { restored.remove(facet) }
    XCTAssertTrue(restored.excludedGenreV2Ids.isEmpty)
    XCTAssertEqual(restored.excludedGenreIds, [5])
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

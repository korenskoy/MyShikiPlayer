import XCTest
@testable import MyShikiPlayer

@MainActor
final class ExploreViewModelTests: XCTestCase {
  func testReloadPublishesItemsAndEndsOnShortPage() async {
    let model = ExploreViewModel(pageLoader: { query, _ in
      XCTAssertEqual(query.page, 1)
      XCTAssertEqual(query.search, "Naruto")
      return [Self.item(1)]
    })
    let filter = makeFilter()
    filter.searchText = " Naruto "

    await model.reload(configuration: .testing(), filter: filter).value

    XCTAssertEqual(model.items.map(\.id), [1])
    XCTAssertTrue(model.reachedEnd)
    XCTAssertFalse(model.isLoading)
    XCTAssertNil(model.loadMoreIfNeeded(configuration: .testing()))
  }

  func testNewReloadSupersedesOldReloadWithoutClearingItsLoadingFlag() async {
    let oldPage = DeferredPageMock()
    let newPage = DeferredPageMock()
    let model = ExploreViewModel(pageLoader: { query, _ in
      if query.search == "Old" { return await oldPage.load() }
      return await newPage.load()
    })
    let filter = makeFilter()
    filter.searchText = "Old"
    let old = model.reload(configuration: .testing(), filter: filter)
    await waitForRequest(oldPage)

    filter.searchText = "New"
    let new = model.reload(configuration: .testing(), filter: filter)
    await waitForRequest(newPage)
    oldPage.resolve([Self.item(1)])
    await old.value

    XCTAssertTrue(model.isLoading)
    XCTAssertTrue(oldPage.wasCancelled)
    XCTAssertTrue(model.items.isEmpty)

    newPage.resolve([Self.item(2)])
    await new.value
    XCTAssertEqual(model.items.map(\.id), [2])
    XCTAssertFalse(model.isLoading)
  }

  func testLoadMoreUsesOriginalQueryAndDeduplicatesAcrossAndWithinPages() async throws {
    let model = ExploreViewModel(pageLoader: { query, _ in
      XCTAssertEqual(query.search, "Original")
      XCTAssertEqual(query.studio, "7")
      return query.page == 1 ? Self.fullPage() : [Self.item(50), Self.item(51), Self.item(51)]
    })
    let filter = makeFilter()
    filter.searchText = "Original"
    filter.selectedStudioIds = [7]

    await model.reload(configuration: .testing(), filter: filter).value
    XCTAssertFalse(model.reachedEnd)

    filter.searchText = "Not submitted"
    filter.selectedStudioIds = [8]
    let more = try XCTUnwrap(model.loadMoreIfNeeded(configuration: .testing()))
    await more.value

    XCTAssertEqual(model.items.map(\.id), Array(1...51))
    XCTAssertTrue(model.reachedEnd)
  }

  func testFailedLoadMoreCanRetryTheSamePage() async throws {
    var pages: [Int] = []
    let model = ExploreViewModel(pageLoader: { query, _ in
      let page = query.page ?? 0
      pages.append(page)
      if page == 1 { return Self.fullPage() }
      if pages.count == 2 { throw URLError(.timedOut) }
      return [Self.item(51)]
    })

    await model.reload(configuration: .testing(), filter: makeFilter()).value
    let failed = try XCTUnwrap(model.loadMoreIfNeeded(configuration: .testing()))
    await failed.value
    XCTAssertNotNil(model.errorMessage)
    XCTAssertFalse(model.reachedEnd)
    XCTAssertEqual(model.items.count, 50)

    let retry = try XCTUnwrap(model.loadMoreIfNeeded(configuration: .testing()))
    await retry.value
    XCTAssertEqual(pages, [1, 2, 2])
    XCTAssertNil(model.errorMessage)
    XCTAssertEqual(model.items.last?.id, 51)
  }

  func testOldLoadMoreCannotAppendAfterNewReloadFinishes() async throws {
    let oldPage = DeferredPageMock()
    let model = ExploreViewModel(pageLoader: { query, _ in
      if query.search == "New" { return [Self.item(100)] }
      if query.page == 1 { return Self.fullPage() }
      return await oldPage.load()
    })
    let filter = makeFilter()
    await model.reload(configuration: .testing(), filter: filter).value
    let more = try XCTUnwrap(model.loadMoreIfNeeded(configuration: .testing()))
    await waitForRequest(oldPage)

    filter.searchText = "New"
    await model.reload(configuration: .testing(), filter: filter).value
    oldPage.resolve([Self.item(51)])
    await more.value

    XCTAssertTrue(oldPage.wasCancelled)
    XCTAssertEqual(model.items.map(\.id), [100])
    XCTAssertFalse(model.isLoadingMore)
  }

  func testClearCancelsReloadAndDropsItsLateResponse() async {
    let pending = DeferredPageMock()
    let model = ExploreViewModel(pageLoader: { _, _ in await pending.load() })
    let reload = model.reload(configuration: .testing(), filter: makeFilter())
    await waitForRequest(pending)

    model.clear()
    pending.resolve(Self.fullPage())
    await reload.value

    XCTAssertTrue(pending.wasCancelled)
    XCTAssertTrue(model.items.isEmpty)
    XCTAssertNil(model.errorMessage)
    XCTAssertFalse(model.reachedEnd)
    XCTAssertFalse(model.isLoading)
    XCTAssertFalse(model.isLoadingMore)
    XCTAssertNil(model.loadMoreIfNeeded(configuration: .testing()))
  }

  func testLoadMoreUsesConfigurationPassedAtRequestTime() async throws {
    var tokens: [String] = []
    let model = ExploreViewModel(pageLoader: { query, configuration in
      tokens.append(configuration.accessToken ?? "nil")
      return query.page == 1 ? Self.fullPage() : [Self.item(51)]
    })

    await model.reload(configuration: .testing(accessToken: "old"), filter: makeFilter()).value
    let more = try XCTUnwrap(model.loadMoreIfNeeded(configuration: .testing(accessToken: "new")))
    await more.value

    XCTAssertEqual(tokens, ["old", "new"])
  }

  func testFailedReloadDropsPreviousItemsAndRetryLoadsAgain() async {
    var shouldFail = false
    let model = ExploreViewModel(pageLoader: { _, _ in
      if shouldFail { throw URLError(.timedOut) }
      return [Self.item(1)]
    })
    let filter = makeFilter()

    await model.reload(configuration: .testing(), filter: filter).value
    XCTAssertEqual(model.items.map(\.id), [1])

    shouldFail = true
    await model.reload(configuration: .testing(), filter: filter).value
    XCTAssertTrue(model.items.isEmpty)
    XCTAssertNotNil(model.errorMessage)
    XCTAssertFalse(model.isLoading)

    shouldFail = false
    await model.reload(configuration: .testing(), filter: filter).value
    XCTAssertEqual(model.items.map(\.id), [1])
    XCTAssertNil(model.errorMessage)
  }

  func testGenreQueryItemsMatchAcrossSearchCatalogAndReleases() {
    let filter = makeFilter()
    filter.selectedGenreIds = [8, 1]

    for (name, items) in screenQueryItems(for: filter) {
      let genreItems = items.filter { $0.name == "genre" || $0.name == "genre_v2" }
      XCTAssertEqual(genreItems, [URLQueryItem(name: "genre", value: "1,8")], name)
    }
  }

  func testEmptyGenreSelectionOmitsBothGenreParametersOnAllScreens() {
    let filter = makeFilter()

    for (name, items) in screenQueryItems(for: filter) {
      XCTAssertFalse(items.contains { $0.name == "genre" || $0.name == "genre_v2" }, name)
    }
  }

  func testSearchPolicyLeavesExplicitGenreV2Untouched() {
    var query = AnimeListQuery()
    query.genreV2 = "3456"
    query.mylist = "watching"
    query.order = "ranked"

    SearchQueryPolicy.apply(&query)

    XCTAssertEqual(query.genreV2, "3456")
    XCTAssertNil(query.genre)
    XCTAssertNil(query.mylist)
    XCTAssertNil(query.order)
    let genreItems = query.queryItems().filter { $0.name == "genre" || $0.name == "genre_v2" }
    XCTAssertEqual(genreItems, [URLQueryItem(name: "genre_v2", value: "3456")])
  }

  private func screenQueryItems(for filter: AnimeFilterViewModel) -> [(String, [URLQueryItem])] {
    [
      ("search", ExploreViewModel(pinQueryFields: SearchQueryPolicy.apply).makeQuery(from: filter).queryItems()),
      ("catalog", ExploreViewModel().makeQuery(from: filter).queryItems()),
      (
        "releases",
        ExploreViewModel(pinQueryFields: { $0.status = "ongoing" }).makeQuery(from: filter).queryItems()
      ),
    ]
  }

  private func waitForRequest(_ page: DeferredPageMock) async {
    let result = await XCTWaiter.fulfillment(of: [page.started], timeout: 2)
    XCTAssertEqual(result, .completed)
  }

  private func makeFilter() -> AnimeFilterViewModel {
    AnimeFilterViewModel(scope: "test.search.\(UUID())")
  }

  private static func fullPage() -> [AnimeListItem] {
    (1...50).map(item)
  }

  private static func item(_ id: Int) -> AnimeListItem {
    AnimeListItem(
      id: id,
      name: "Anime \(id)",
      russian: nil,
      image: nil,
      url: nil,
      kind: nil,
      score: nil,
      status: nil,
      episodes: nil,
      episodesAired: nil,
      airedOn: nil,
      releasedOn: nil
    )
  }
}

@MainActor
private final class DeferredPageMock {
  let started = XCTestExpectation(description: "Page request started")
  private var continuation: CheckedContinuation<[AnimeListItem], Never>?
  private var response: [AnimeListItem]?
  private(set) var wasCancelled = false

  func load() async -> [AnimeListItem] {
    started.fulfill()
    let items = await withCheckedContinuation { continuation in
      if let response {
        continuation.resume(returning: response)
      } else {
        self.continuation = continuation
      }
    }
    wasCancelled = Task.isCancelled
    return items
  }

  func resolve(_ items: [AnimeListItem]) {
    response = items
    continuation?.resume(returning: items)
    continuation = nil
  }
}

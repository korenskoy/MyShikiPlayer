import XCTest
@testable import MyShikiPlayer

@MainActor
final class NavigationHistoryStoreTests: XCTestCase {
  func testReopeningSearchFromDetailKeepsBothDestinationsInHistory() throws {
    try withHistory { history in
      history.push(.branch(.search))
      history.push(.detail(shikimoriId: 1, title: nil))
      history.push(.branch(.search))

      XCTAssertEqual(history.currentEntry, .branch(.search))
      XCTAssertEqual(history.goBack(), .detail(shikimoriId: 1, title: nil))
      XCTAssertEqual(history.detailOrigin, .branch(.search))
      XCTAssertEqual(history.goForward(), .branch(.search))
    }
  }

  func testDetailOriginSkipsRelatedDetailsAndUsesSocialEntry() throws {
    try withHistory { history in
      history.push(.branch(.search))
      history.push(.socialTopic(id: 1, title: "Тема"))
      history.push(.detail(shikimoriId: 2, title: nil))
      history.push(.detail(shikimoriId: 3, title: nil))
      history.push(.branch(.search))

      XCTAssertEqual(history.goBack(), .detail(shikimoriId: 3, title: nil))
      XCTAssertEqual(history.detailOrigin, .socialTopic(id: 1, title: "Тема"))
    }
  }

  private func withHistory(_ test: (NavigationHistoryStore) -> Void) throws {
    let suite = "NavigationHistoryStoreTests.\(UUID())"
    let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    test(NavigationHistoryStore(defaults: defaults))
  }
}

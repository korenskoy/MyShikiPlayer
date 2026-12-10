import XCTest
@testable import MyShikiPlayer

@MainActor
final class SearchHistoryStoreTests: XCTestCase {
  func testRecordTrimsMovesToFrontAndDeduplicatesIgnoringCase() throws {
    try withDefaults { defaults in
      let history = SearchHistoryStore(defaults: defaults)
      history.record("  Naruto  ")
      history.record("Bleach")
      history.record("NARUTO")
      history.record(" \n ")

      XCTAssertEqual(history.queries, ["NARUTO", "Bleach"])
    }
  }

  func testHistoryKeepsEightNewestQueriesAcrossInstances() throws {
    try withDefaults { defaults in
      let history = SearchHistoryStore(defaults: defaults)
      for index in 1...10 { history.record("Query \(index)") }
      let expected = (3...10).reversed().map { "Query \($0)" }

      XCTAssertEqual(history.queries, expected)
      XCTAssertEqual(SearchHistoryStore(defaults: defaults).queries, expected)
    }
  }

  func testRemoveAndClearPersist() throws {
    try withDefaults { defaults in
      let history = SearchHistoryStore(defaults: defaults)
      history.record("Bleach")
      history.record("Naruto")
      history.remove("bleach")
      XCTAssertEqual(SearchHistoryStore(defaults: defaults).queries, ["Naruto"])

      history.clear()
      XCTAssertTrue(history.queries.isEmpty)
      XCTAssertTrue(SearchHistoryStore(defaults: defaults).queries.isEmpty)
    }
  }

  private func withDefaults(_ test: (UserDefaults) -> Void) throws {
    let suite = "SearchHistoryStoreTests.\(UUID())"
    let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    test(defaults)
  }
}

import XCTest
@testable import MyShikiPlayer

final class EpisodeJumpTests: XCTestCase {
  func testEpisodeNumberAndChunkBoundaries() {
    for (number, chunk) in [(1, 0), (40, 0), (41, 1), (80, 1), (100, 2)] {
      let target = EpisodeJump(" 0\(number) ", count: 100)
      XCTAssertEqual(target?.episode, number)
      XCTAssertEqual(target?.chunk(size: 40), chunk)
    }
  }

  func testRejectsMissingInvalidAndFutureEpisodes() {
    for text in ["", " ", "0", "101", "-1", "3.5", "+3", "100abc", String(repeating: "9", count: 80)] {
      XCTAssertNil(EpisodeJump(text, count: 100))
    }
    XCTAssertNil(EpisodeJump("1", count: 0))
  }
}

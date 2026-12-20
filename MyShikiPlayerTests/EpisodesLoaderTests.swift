import XCTest
@testable import MyShikiPlayer

@MainActor
final class EpisodesLoaderTests: XCTestCase {
  func testTranslationCountDeclension() {
    XCTAssertEqual([1, 2, 5, 11, 24].map(EpisodesLoader.translationWord),
                   ["перевод", "перевода", "переводов", "переводов", "перевода"])
  }

  func testEpisodeCountDeclension() {
    let forms = [
      "эпизод": [1, 21, 101],
      "эпизода": [2, 3, 4, 22, 104],
      "эпизодов": [0, 5, 11, 12, 14, 111, 113]
    ]

    for (word, counts) in forms {
      for count in counts {
        XCTAssertEqual(EpisodesLoader.episodeWord(count), word, "Количество \(count)")
      }
    }
  }
}

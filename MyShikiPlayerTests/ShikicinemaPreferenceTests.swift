import XCTest
@testable import MyShikiPlayer

final class ShikicinemaPreferenceTests: XCTestCase {
  func testSuccessfulOpenKeepsOnlyTranslationAndHostForOneAccountAndTitle() throws {
    let suite = "test.shikicinema.\(UUID().uuidString)"
    let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }

    let first = try entry(1)
    let progressKey = "watchProgressStore.records"
    let progress = UserDefaults.standard.data(forKey: progressKey)
    var opened: [URL] = []
    let success = ShikicinemaPreference.open(first, userId: 7, animeId: 3, defaults: defaults) {
      opened.append($0)
      return true
    }
    XCTAssertTrue(success)
    XCTAssertEqual(opened, [first.url])
    XCTAssertEqual(UserDefaults.standard.data(forKey: progressKey), progress)
    XCTAssertNil(defaults.data(forKey: progressKey))

    let preference = try XCTUnwrap(ShikicinemaPreference.load(userId: 7, animeId: 3, defaults: defaults))
    XCTAssertTrue(preference.matches(try entry(2)))
    XCTAssertFalse(preference.matches(try entry(2, author: "Другая студия")))
    XCTAssertNil(ShikicinemaPreference.load(userId: 8, animeId: 3, defaults: defaults))
    XCTAssertNil(ShikicinemaPreference.load(userId: 7, animeId: 4, defaults: defaults))

    let other = try entry(2, author: "Другая студия")
    XCTAssertFalse(ShikicinemaPreference.open(other, userId: 7, animeId: 3, defaults: defaults) { _ in false })
    XCTAssertEqual(ShikicinemaPreference.load(userId: 7, animeId: 3, defaults: defaults), preference)

    defaults.set("Студия", forKey: "details.preferredStudioName")
    ShikicinemaPreference.clear(defaults: defaults)
    XCTAssertNil(ShikicinemaPreference.load(userId: 7, animeId: 3, defaults: defaults))
    XCTAssertEqual(defaults.string(forKey: "details.preferredStudioName"), "Студия")
  }

  func testUntrustedLinkCannotReachBrowser() throws {
    let url = try XCTUnwrap(URL(string: "https://ok.ru.example.org/videoembed/123"))
    let invalid = ShikicinemaEntry(id: 1, url: url, kind: "озвучка", language: "ru", author: nil)
    let opened = ShikicinemaPreference.open(invalid, userId: nil, animeId: 3) { _ in
      XCTFail("Untrusted host passed to browser")
      return true
    }
    XCTAssertFalse(opened)
  }

  private func entry(_ id: Int, author: String = "Студия") throws -> ShikicinemaEntry {
    let url = try XCTUnwrap(URL(string: "https://ok.ru/videoembed/\(id)"))
    return ShikicinemaEntry(id: id, url: url, kind: "озвучка", language: "ru", author: author)
  }
}

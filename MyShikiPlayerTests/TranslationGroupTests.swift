import XCTest
@testable import MyShikiPlayer

@MainActor
final class TranslationGroupTests: XCTestCase {
  func testStudioAndKindFilterOnlyTheSelectedService() {
    let voice = TranslationOption(provider: .anime365, studioId: 7, author: "Студия 7", language: "ru", kind: "озвучка")
    let subs = TranslationOption(provider: .anime365, studioId: 8, author: "Студия 7", language: "en", kind: "субтитры")
    let other = TranslationOption(provider: .kodik, studioId: 7, author: "Студия 7", language: "ru", kind: "озвучка")
    let options = [voice, subs, other]
    let locale = Locale(identifier: "ru")
    let matches = TranslationGroup.grouped(options, provider: .anime365, locale: locale, studio: " студИЯ ", kind: "озвучка")
    XCTAssertEqual(matches.flatMap(\.entries), [voice])
    XCTAssertTrue(TranslationGroup.grouped(options, provider: .anime365, locale: locale, studio: "нет").isEmpty)
    XCTAssertEqual(TranslationGroup.grouped(options, provider: .anime365, locale: locale).flatMap(\.entries), [voice, subs])
  }

  func testLanguageOrderFollowsInterfaceAndKeepsUnknownLast() {
    let options = [
      TranslationOption(provider: .anime365, studioId: 1, author: nil, language: "unknown", kind: "озвучка"),
      TranslationOption(provider: .anime365, studioId: 2, author: "Original", language: "ja", kind: "оригинал"),
      TranslationOption(provider: .anime365, studioId: 3, author: "Dub", language: "ru", kind: "озвучка"),
      TranslationOption(provider: .anime365, studioId: 4, author: "Subs", language: "en", kind: "субтитры")
    ]

    let russian = TranslationGroup.grouped(options, provider: .anime365, locale: Locale(identifier: "ru_RU"))
    let english = TranslationGroup.grouped(options, provider: .anime365, locale: Locale(identifier: "en_US"))

    XCTAssertEqual(russian.map(\.id), ["ru", "en", "ja", "unknown"])
    XCTAssertEqual(english.map(\.id), ["en", "ja", "ru", "unknown"])
    XCTAssertEqual(russian.first?.title, "Русский")
    XCTAssertTrue(TranslationGroup.grouped(options, provider: .kodik, locale: .current).isEmpty)
  }

  func testSameNameAndIDFromDifferentServicesRemainSeparate() {
    let kodik = TranslationOption(provider: .kodik, studioId: 7, author: "Dub 2", language: "ru", kind: "озвучка")
    let lastKodik = TranslationOption(provider: .kodik, studioId: 9, author: "Zulu", language: "ru", kind: "субтитры")
    let anime = TranslationOption(provider: .anime365, studioId: 7, author: "Dub 2", language: "ru", kind: "озвучка")
    let other = TranslationOption(provider: .anime365, studioId: 8, author: "dub 10", language: "ru", kind: "субтитры")
    let anonymous = TranslationOption(provider: .anime365, studioId: 3, author: nil, language: "ru", kind: "озвучка")

    let options = [anonymous, other, lastKodik, anime, kodik]
    let kodikGroups = TranslationGroup.grouped(options, provider: .kodik, locale: Locale(identifier: "ru"))
    let animeGroups = TranslationGroup.grouped(options, provider: .anime365, locale: Locale(identifier: "ru"))

    XCTAssertEqual(kodikGroups.flatMap(\.entries), [kodik, lastKodik])
    XCTAssertEqual(animeGroups.flatMap(\.entries), [anime, other, anonymous])
    XCTAssertNotEqual(kodik.id, anime.id)
  }

  func testQualityMenuOnlyOffersCurrentTranslationAndEpisode() {
    let current = source(.anime365, studio: 7, quality: "720p")
    let lower = source(.anime365, studio: 7, quality: "480p")
    let sources = [
      source(.kodik, studio: 7, quality: "1080p"),
      source(.anime365, studio: 8, quality: "1080p"),
      source(.anime365, studio: 7, quality: "1080p", episode: 2),
      current, lower, lower
    ]

    XCTAssertEqual(PlayerBottomBar.qualityOptions(sources, for: current), [current, lower])
    XCTAssertTrue(PlayerBottomBar.qualityOptions(sources, for: nil).isEmpty)
  }

  private func source(_ provider: SourceProvider, studio: Int, quality: String, episode: Int = 1) -> PlaybackSession.MediaSource {
    PlaybackSession.MediaSource(
      provider: provider,
      streamURL: URL(fileURLWithPath: "/sample/\(studio)/\(quality)"),
      qualityLabel: quality,
      studioLabel: nil,
      studioId: studio,
      openingRangeSeconds: nil,
      endingRangeSeconds: nil,
      episode: episode,
      title: "Test"
    )
  }
}

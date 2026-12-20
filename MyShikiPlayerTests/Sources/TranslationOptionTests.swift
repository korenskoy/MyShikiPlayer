import Foundation
import Testing
@testable import MyShikiPlayer

struct TranslationOptionTests {
  private func option(
    _ id: Int, author: String? = "Studio", language: String = "ru", kind: String = "субтитры", edition: String? = "BD"
  ) -> TranslationOption {
    TranslationOption(provider: .anime365, studioId: id, author: author, language: language, kind: kind, edition: edition)
  }

  @Test func sourceKeepsEqualTranslationIdsDistinct() throws {
    let kodik = TranslationOption(KodikCatalogEntry(
      translation: KodikTranslation(id: 7, title: "Studio", kind: .subtitles), episodes: [:], fallbackLink: nil
    ))
    let video = ShikicinemaEntry(
      id: 53, url: URL(string: "https://smotret-anime.org/translations/embed/7")!,
      kind: "субтитры", language: "ru", author: " Studio ", edition: "BD"
    )
    let anime365 = try #require(TranslationOption(video))
    #expect(anime365 == option(7))
    #expect(kodik.kind == "субтитры")
    #expect(kodik.id != anime365.id)
    #expect(TranslationPreference(kodik).match(in: [anime365, kodik]) == kodik)
    #expect(TranslationPreference(anime365).match(in: [kodik, anime365]) == anime365)
    #expect(TranslationPreference(kodik).match(in: [anime365]) == nil)
    #expect(TranslationPreference(anime365).match(in: [kodik]) == nil)
  }

  @Test func anime365MatchesOnlyAnUnambiguousRelease() {
    let selection = TranslationPreference(option(1))
    let other = [
      option(2, author: "Other"), option(3, language: "en"), option(4, kind: "озвучка"),
      option(5, edition: "TV"), option(6, edition: nil)
    ]
    #expect(selection.studioId == nil)
    #expect(selection.match(in: other) == nil)
    #expect(selection.match(in: other + [option(7)]) == option(7))
    #expect(selection.match(in: [option(7), option(8)]) == nil)
    #expect(TranslationPreference(option(9, author: nil)).match(in: [option(10, author: nil)]) == nil)

    let legacy = TranslationPreference(option(11, edition: nil))
    #expect(legacy.match(in: [option(12)]) == option(12))
    #expect(legacy.match(in: [option(12), option(13, edition: "TV")]) == nil)
  }

  @Test func savedTranslationDoesNotCrossEpisodeTypes() throws {
    var entry = ShikicinemaEntry(
      id: 5, url: URL(string: "https://smotret-anime.org/translations/embed/5")!,
      kind: "озвучка", language: "ru", author: "Studio", episodeType: "tv"
    )
    let regular = try #require(TranslationOption(entry))
    entry.episodeType = "special"
    let extra = try #require(TranslationOption(entry))
    #expect(TranslationPreference(regular).match(in: [extra]) == nil)
    #expect(TranslationPreference(regular).match(in: [extra, regular]) == regular)
  }

  @Test func choiceBelongsToOneAccountAndTitleAndIsIndependentFromBrowser() throws {
    let suite = "test.translation.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }

    let selection = TranslationPreference(option(3))
    selection.save(userId: 1, animeId: 5, defaults: defaults)
    #expect(TranslationPreference.load(userId: 1, animeId: 5, defaults: defaults) == selection)
    #expect(TranslationPreference.load(userId: 2, animeId: 5, defaults: defaults) == nil)
    #expect(TranslationPreference.load(userId: 1, animeId: 6, defaults: defaults) == nil)
    #expect(TranslationPreference.load(userId: nil, animeId: 5, defaults: defaults) == nil)

    let link = ShikicinemaEntry(id: 4, url: URL(string: "https://ok.ru/videoembed/4")!, kind: "озвучка", language: "ru", author: nil)
    #expect(TranslationOption(link) == nil)
    ShikicinemaPreference(link).save(userId: 1, animeId: 5, defaults: defaults)
    #expect(TranslationPreference.load(userId: 1, animeId: 5, defaults: defaults) == selection)
    TranslationPreference.clear(defaults: defaults)
    #expect(TranslationPreference.load(userId: 1, animeId: 5, defaults: defaults) == nil)
    #expect(ShikicinemaPreference.load(userId: 1, animeId: 5, defaults: defaults) == ShikicinemaPreference(link))
  }
}

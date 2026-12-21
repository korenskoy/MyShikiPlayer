import XCTest
@testable import MyShikiPlayer

extension ShikicinemaSheetTests {
  private func makeHostDefaults() -> (defaults: UserDefaults, suiteName: String) {
    let suiteName = "shikicinema-hosts-\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suiteName)!
    defaults.removePersistentDomain(forName: suiteName)
    return (defaults, suiteName)
  }

  func testHiddenHostsPersistBetweenTitlesAndCanBeRestored() async {
    let settings = makeHostDefaults()
    defer { settings.defaults.removePersistentDomain(forName: settings.suiteName) }
    let firstClient = ArchiveMock { _, _ in
      Self.page([Self.entry(1, host: "ok.ru"), Self.entry(2, host: "example.org")])
    }
    let first = ShikicinemaSelection(
      animeId: 1, initialEpisode: 1, episodeCount: 1, client: firstClient, defaults: settings.defaults
    )
    await first.load()
    XCTAssertEqual(first.hostOptions, ["example.org", "ok.ru"])
    first.setHostHidden("OK.RU", true)
    XCTAssertTrue(first.isHostHidden("ok.ru"))
    XCTAssertEqual(first.groups.first?.value.map(\.id), [2])

    let secondClient = ArchiveMock { _, _ in
      Self.page([Self.entry(3, host: "ok.ru"), Self.entry(4, host: "example.org")])
    }
    let second = ShikicinemaSelection(
      animeId: 2, initialEpisode: 1, episodeCount: 1, client: secondClient, defaults: settings.defaults
    )
    await second.load()
    XCTAssertTrue(second.isHostHidden("ok.ru"))
    XCTAssertEqual(second.groups.first?.value.map(\.id), [4])
    XCTAssertEqual(second.hostOptions, ["example.org", "ok.ru"])

    second.showAllHosts()
    XCTAssertFalse(second.isHostHidden("ok.ru"))
    XCTAssertEqual(second.groups.first?.value.map(\.id), [3, 4])
    let thirdClient = ArchiveMock { _, _ in
      Self.page([Self.entry(5, host: "ok.ru"), Self.entry(6, host: "example.org")])
    }
    let third = ShikicinemaSelection(
      animeId: 3, initialEpisode: 1, episodeCount: 1, client: thirdClient, defaults: settings.defaults
    )
    await third.load()
    XCTAssertFalse(third.isHostHidden("ok.ru"))
    XCTAssertEqual(third.groups.first?.value.map(\.id), [5, 6])
  }

  func testHiddenPreferredHostNeverAppearsOrOpensUntilRestored() async {
    let settings = makeHostDefaults()
    defer { settings.defaults.removePersistentDomain(forName: settings.suiteName) }
    let preferred = Self.entry(1, host: "ok.ru")
    let client = ArchiveMock { episode, _ in
      Self.page([
        Self.entry(episode * 10, host: "ok.ru"),
        Self.entry(episode * 10 + 1, host: "example.org"),
      ])
    }
    let model = ShikicinemaSelection(
      animeId: 7, initialEpisode: 1, episodeCount: 2, client: client,
      preferred: ShikicinemaPreference(preferred), defaults: settings.defaults
    )
    model.setHostHidden("ok.ru", true)
    await model.load()
    XCTAssertEqual(model.groups.first?.value.map(\.id), [11])

    var opened: [ShikicinemaEntry] = []
    let hidden = Self.entry(10, host: "ok.ru")
    XCTAssertFalse(model.open(hidden) { opened.append($0); return true })
    XCTAssertTrue(opened.isEmpty)
    let visible = Self.entry(11, host: "example.org")
    XCTAssertTrue(model.open(visible) { opened.append($0); return true })
    XCTAssertEqual(opened.map(\.id), [11])

    model.selectEpisode(2)
    await model.load()
    XCTAssertEqual(model.groups.first?.value.map(\.id), [21])
    XCTAssertFalse(model.open(Self.entry(20, host: "ok.ru")) { _ in true })
    model.showAllHosts()
    XCTAssertEqual(Set(model.groups.first?.value.map(\.id) ?? []), Set([20, 21]))
  }

  func testHiddenFilterExplainsEmptyEpisodeWithoutConfusingMissingOrAnime365() async {
    let settings = makeHostDefaults()
    defer { settings.defaults.removePersistentDomain(forName: settings.suiteName) }
    let client = ArchiveMock { episode, _ in
      if episode == 2 { return Self.page([]) }
      return Self.page([Self.entry(1, host: "ok.ru")])
    }
    client.video = { _ in Anime365Catalog.Episode(count: 2, entries: [Self.video(7)]) }
    let model = ShikicinemaSelection(
      animeId: 7, initialEpisode: 1, episodeCount: 2, client: client, defaults: settings.defaults
    )
    await model.loadVideo()
    await model.load()
    model.setHostHidden("ok.ru", true)
    XCTAssertTrue(model.hiddenByHostFilter)
    XCTAssertTrue(model.groups.isEmpty)
    XCTAssertEqual(model.emptyMessage, "Все подходящие ссылки на хостинги скрыты.")
    XCTAssertTrue(model.hasAnime365)
    XCTAssertEqual(model.videoOptions.map(\.anime365TranslationId), [7])
    XCTAssertEqual(
      model.defaultVideo(in: model.videoOptions, locale: Locale(identifier: "ru_RU"))?.anime365TranslationId,
      7
    )

    model.showAllHosts()
    XCTAssertFalse(model.hiddenByHostFilter)
    XCTAssertEqual(model.groups.first?.value.map(\.id), [1])
    model.kind = "субтитры"
    XCTAssertFalse(model.hiddenByHostFilter)
    XCTAssertEqual(model.emptyMessage, "Нет переводов выбранного вида")
    model.setHostHidden("ok.ru", true)
    XCTAssertFalse(model.hiddenByHostFilter)
    XCTAssertEqual(model.emptyMessage, "Нет переводов выбранного вида")

    model.kind = ""
    model.showAllHosts()
    model.selectEpisode(2)
    await model.load()
    XCTAssertFalse(model.hiddenByHostFilter)
    XCTAssertEqual(model.emptyMessage, "Нет переводов этой серии")
  }
}

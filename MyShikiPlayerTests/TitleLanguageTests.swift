//
//  TitleLanguageTests.swift
//  MyShikiPlayerTests
//

import XCTest
@testable import MyShikiPlayer

@MainActor
final class TitleLanguageTests: XCTestCase {
    func testResolvesPreferenceFallbackAndAlternateTitles() {
        XCTAssertEqual(
            TitleLanguage.russian.resolve(russian: "Атака титанов", romaji: "Shingeki no Kyojin"),
            "Атака титанов"
        )
        XCTAssertEqual(
            TitleLanguage.romaji.resolve(russian: "Атака титанов", romaji: "Shingeki no Kyojin"),
            "Shingeki no Kyojin"
        )
        XCTAssertEqual(TitleLanguage.russian.resolve(russian: nil, romaji: "Solo Leveling"), "Solo Leveling")
        XCTAssertEqual(TitleLanguage.romaji.resolve(russian: "Соло", romaji: "  "), "Соло")
        XCTAssertEqual(TitleLanguage.russian.resolve(russian: " ", romaji: nil), "")

        XCTAssertEqual(
            TitleLanguage.romaji.alternate(
                russian: "Атака титанов",
                romaji: "Shingeki no Kyojin",
                primary: "Shingeki no Kyojin"
            ),
            "Атака титанов"
        )
        XCTAssertNil(
            TitleLanguage.russian.alternate(
                russian: nil,
                romaji: "Solo Leveling",
                primary: "Solo Leveling"
            )
        )
        XCTAssertTrue(TitleLanguage.matches("shingeki", russian: "Атака титанов", romaji: "Shingeki no Kyojin"))
        XCTAssertTrue(TitleLanguage.matches("атака", russian: "Атака титанов", romaji: "Shingeki no Kyojin"))
        XCTAssertFalse(TitleLanguage.matches("нет такого", russian: "Атака титанов", romaji: "Shingeki no Kyojin"))

        let anime = AnimeListItem(
            id: 1,
            name: "Shingeki no Kyojin",
            russian: "Атака титанов",
            image: nil,
            url: nil,
            kind: "tv",
            score: nil,
            status: "released",
            episodes: 25,
            episodesAired: 25,
            airedOn: nil,
            releasedOn: nil
        )
        XCTAssertEqual(anime.displayTitle(for: .russian), "Атака титанов")
        XCTAssertEqual(anime.displayTitle(for: .romaji), "Shingeki no Kyojin")
        XCTAssertEqual(anime.alternateTitle(for: .romaji), "Атака титанов")
    }

    func testTitleLanguageRawValuesLabelsAndSettingKey() {
        let raw = TitleLanguage.romaji.rawValue
        XCTAssertEqual(TitleLanguage(rawValue: raw), .romaji)
        XCTAssertEqual(TitleLanguage.russian.rawValue, "russian")
        XCTAssertFalse(SettingsKeys.titleLanguage.isEmpty)
        XCTAssertEqual(TitleLanguage.russian.title, "Русские названия")
        XCTAssertEqual(TitleLanguage.romaji.title, "Ромадзи")
    }

    func testLibraryLoaderTitlesKeepBothNamesWithFallback() {
        let both = LibraryLoader.titles(russian: " Атака ", romaji: " Shingeki ", fallbackId: 1)
        XCTAssertEqual(both.title, "Атака")
        XCTAssertEqual(both.titleRomaji, "Shingeki")

        let onlyRomaji = LibraryLoader.titles(russian: " ", romaji: "Solo Leveling", fallbackId: 2)
        XCTAssertEqual(onlyRomaji.title, "Solo Leveling")
        XCTAssertEqual(onlyRomaji.titleRomaji, "Solo Leveling")

        let missing = LibraryLoader.titles(russian: nil, romaji: nil, fallbackId: 3)
        XCTAssertEqual(missing.title, "Anime #3")
        XCTAssertNil(missing.titleRomaji)
    }

    func testLibraryItemMapsBothNamesAndSortsBySelectedLanguage() throws {
        let items = [
            makeItem(id: 1, title: "Яблоко", romaji: "Alpha"),
            makeItem(id: 2, title: "Апельсин", romaji: "Zeta"),
            makeItem(id: 3, title: "Банан", romaji: "Beta"),
        ]

        XCTAssertEqual(
            LibraryFiltering.sort(items, by: .title, ascending: true).map(\.id),
            [2, 3, 1]
        )
        XCTAssertEqual(
            LibraryFiltering.sort(items, by: .title, ascending: true, titleLanguage: .romaji).map(\.id),
            [1, 3, 2]
        )
        XCTAssertEqual(
            LibraryFiltering.filter(items, criteria: .init()).ordered(
                by: .title,
                ascending: true,
                titleLanguage: .romaji
            ).map(\.id),
            [1, 3, 2]
        )

        XCTAssertEqual(items[0].displayTitle(for: .russian), "Яблоко")
        XCTAssertEqual(items[0].displayTitle(for: .romaji), "Alpha")
        let mapped = items[0].asAnimeListItem
        XCTAssertEqual(mapped.russian, "Яблоко")
        XCTAssertEqual(mapped.name, "Alpha")
        XCTAssertEqual(mapped.displayTitle(for: .romaji), "Alpha")

        let legacyJSON = #"""
        {"id":1,"shikimoriId":100,"title":"Старое название","kind":"TV","year":"2026",
         "status":"watching","score":0,"episodesWatched":0,"posterURL":null,
         "updatedAt":0,"animeStatus":"released","animeSeason":null,
         "animeScore":null,"animeEpisodes":null,"animeEpisodesAired":null}
        """#
        let oldCache = try JSONDecoder().decode(AnimeListViewModel.Item.self, from: Data(legacyJSON.utf8))
        XCTAssertEqual(oldCache.displayTitle(for: .russian), "Старое название")
        XCTAssertEqual(oldCache.displayTitle(for: .romaji), "Старое название")
    }

    func testHistoryAndLocalJournalKeepBothTitlesForMapping() throws {
        let day = Date(timeIntervalSince1970: 1_800_000_000)
        let remote = UserHistoryEntry(
            id: 1,
            createdAt: day,
            description: "Просмотрен 1-й эпизод",
            target: HistoryTarget(
                id: 42,
                name: "Shingeki no Kyojin",
                russian: "Атака титанов",
                image: nil,
                url: nil,
                kind: "tv",
                score: nil,
                status: nil,
                episodes: nil,
                episodesAired: nil,
                airedOn: nil,
                releasedOn: nil
            )
        )
        let remoteItem = try XCTUnwrap(HistoryMerger.mapRemote(remote))
        XCTAssertEqual(remoteItem.displayTitle(for: .russian), "Атака титанов")
        XCTAssertEqual(remoteItem.displayTitle(for: .romaji), "Shingeki no Kyojin")
    }

    func testJournalPreservesBothTitlesAndReadsLegacyEvents() throws {
        let day = Date(timeIntervalSince1970: 1_800_000_000)
        let local = WatchHistoryStore.Event(
            id: UUID(),
            shikimoriId: 42,
            episode: 1,
            title: "Атака титанов",
            action: .completed,
            position: 100,
            duration: 1400,
            occurredAt: day,
            titleRomaji: "Shingeki no Kyojin"
        )
        let collapsed = HistoryMerger.collapseLocal([local])
        XCTAssertEqual(collapsed.first?.displayTitle(for: .russian), "Атака титанов")
        XCTAssertEqual(collapsed.first?.displayTitle(for: .romaji), "Shingeki no Kyojin")

        let legacyEvent = WatchHistoryStore.Event(
            id: UUID(),
            shikimoriId: 7,
            episode: 2,
            title: "Старое событие",
            action: .started,
            position: 0,
            duration: 0,
            occurredAt: day
        )
        XCTAssertEqual(legacyEvent.displayTitle(for: .romaji), "Старое событие")
        let legacyEncoded = try JSONEncoder().encode(legacyEvent)
        let legacyDecoded = try JSONDecoder().decode(WatchHistoryStore.Event.self, from: legacyEncoded)
        XCTAssertEqual(legacyDecoded.displayTitle(for: .romaji), "Старое событие")
        let encoded = try JSONEncoder().encode(local)
        let decoded = try JSONDecoder().decode(WatchHistoryStore.Event.self, from: encoded)
        XCTAssertEqual(decoded.displayTitle(for: .romaji), "Shingeki no Kyojin")
    }

    private func makeItem(id: Int, title: String, romaji: String) -> AnimeListViewModel.Item {
        AnimeListViewModel.Item(
            id: id,
            shikimoriId: id * 100,
            title: title,
            kind: "TV",
            year: "2026",
            status: "watching",
            score: 0,
            episodesWatched: 0,
            posterURL: nil,
            updatedAt: Date(timeIntervalSince1970: 0),
            animeStatus: "released",
            animeSeason: nil,
            animeScore: nil,
            animeEpisodes: nil,
            animeEpisodesAired: nil,
            titleRomaji: romaji
        )
    }
}

//
//  AnimeRelatedTests.swift
//  MyShikiPlayerTests
//

import XCTest
@testable import MyShikiPlayer

@MainActor
final class AnimeRelatedTests: XCTestCase {
    private let animeId = 808_808
    private let testConfig = ShikimoriConfiguration.testing(
        apiBaseURL: URL(string: "https://api.test")!,
        oauthBaseURL: URL(string: "https://shikimori.one")!
    )

    func testRESTClientRequestsRelatedEndpointAndDecodesAnimeAndManga() async throws {
        let log = RelatedRequestLog()
        let payload = makeRelatedPayload([
            relatedAnime(20, relation: "Sequel", relationRussian: "Продолжение"),
            relatedManga(
                30, relation: "Adaptation", relationRussian: "Адаптация",
                name: "Manga", russian: "Манга", url: "https://evil.example/manga/30"
            ),
        ])
        let session = makeSession(
            log: log, id: 77, detailPayload: makeDetailData(animeId: 77),
            relatedPayload: payload
        )
        let client = ShikimoriRESTClient(configuration: testConfig, session: session)

        let entries = try await client.animeRelated(id: 77)

        XCTAssertEqual(entries.count, 2)
        XCTAssertEqual(entries[0].anime?.id, 20)
        XCTAssertEqual(entries[0].relation, "Sequel")
        XCTAssertNil(entries[0].manga)
        XCTAssertNil(entries[1].anime)
        XCTAssertEqual(entries[1].manga?.id, 30)
        XCTAssertEqual(entries[1].manga?.name, "Manga")
        let requests = log.entries()
        XCTAssertEqual(requests.count, 1)
        XCTAssertEqual(requests.first?.method, "GET")
        XCTAssertEqual(requests.first?.path, "/api/animes/77/related")
    }

    func testRelationLabelsCoverDirectTypesAndAdaptation() {
        func label(_ relation: String?, _ source: String? = nil, _ kind: String? = nil, russian: String? = nil) -> String {
            AnimeRelatedREST(relation: relation, relationRussian: russian, anime: nil, manga: nil)
                .label(source: source, mangaKind: kind)
        }

        XCTAssertEqual(label("Prequel"), "Предыстория")
        XCTAssertEqual(label("Sequel"), "Продолжение")
        XCTAssertEqual(label("Side Story", russian: "Другая история"), "Ответвление")
        XCTAssertEqual(label("Spin-off"), "Ответвление")
        XCTAssertEqual(label("Source"), "Первоисточник")
        XCTAssertEqual(label("Adaptation", "Manga", "manga"), "Первоисточник")
        XCTAssertEqual(label("Adaptation", nil, "manga"), "Адаптация")
        XCTAssertEqual(label("Adaptation", "Original", "manga"), "Адаптация")
        XCTAssertEqual(label("Adaptation", "Light novel", "manga"), "Адаптация")
        XCTAssertEqual(label("Adaptation", "Manga"), "Адаптация")
        XCTAssertEqual(label("Parent story"), "Основная история")
        XCTAssertEqual(label("Unknown", russian: "Другая история"), "Другая история")
        XCTAssertEqual(label("Other"), "Связано")
        XCTAssertEqual(label(nil), "Связано")
    }

    func testSnapshotMergesDirectAnimeLabelsMangaAndKeepsOrder() async throws {
        let filename = "test-related-merge-\(UUID().uuidString).json"
        defer { DiskBackup.remove(filename: filename) }
        let log = RelatedRequestLog()
        let relatedPayload = mixedRelations(animeId: animeId)
        let franchisePayload = makeItemsData(
            [30, 20], airedOn: [20: "2018-01-01", 30: "2020-01-01"]
        )
        let similarPayload = makeItemsData([20, 10, 40, 50, animeId, 60, 60, 99])
        let session = makeSession(
            log: log, id: animeId,
            detailPayload: makeDetailData(animeId: animeId, franchise: "franchise-1", source: "Manga"),
            relatedPayload: relatedPayload,
            franchisePayload: franchisePayload,
            similarPayload: similarPayload
        )
        let repo = AnimeDetailRepo(session: session, diskFilename: filename, kodikToken: { nil })

        let snapshot = try await repo.snapshot(
            id: animeId, configuration: testConfig,
            kodikClient: KodikClient(session: session), forceRefresh: true
        )

        XCTAssertEqual(snapshot.franchiseItems.map(\.id), [20, 30, 10, 40, 50])
        XCTAssertEqual(snapshot.franchiseRelations[20], "Продолжение")
        XCTAssertNil(snapshot.franchiseRelations[30])
        XCTAssertEqual(snapshot.franchiseRelations[10], "Предыстория")
        XCTAssertEqual(snapshot.franchiseRelations[40], "Ответвление")
        XCTAssertEqual(snapshot.franchiseRelations[50], "Ответвление")
        XCTAssertEqual(snapshot.related.map(\.id), [60, 99])
        XCTAssertEqual(snapshot.relatedSource, .similar)
        XCTAssertEqual(snapshot.relatedManga.map(\.id), [animeId, 60])
        XCTAssertEqual(snapshot.relatedManga.first?.relationLabel, "Первоисточник")
        XCTAssertEqual(snapshot.relatedManga.first?.displayTitle, "Манга-источник")
        let mangaURL = snapshot.relatedManga.first?.publicURL(configuration: testConfig)
        XCTAssertEqual(mangaURL?.absoluteString, "https://shikimori.one/mangas/\(animeId)")
        XCTAssertTrue(log.entries().contains { $0.path == "/api/animes/\(self.animeId)/related" })
        XCTAssertTrue(log.entries().contains {
            $0.path == "/api/animes" && $0.query.contains("franchise=")
        })
    }

    func testDirectAnimeAppearEvenWhenFranchiseIsEmpty() async throws {
        let filename = "test-related-empty-franchise-\(UUID().uuidString).json"
        defer { DiskBackup.remove(filename: filename) }
        let log = RelatedRequestLog()
        let relatedPayload = makeRelatedPayload([
            relatedAnime(20, relation: "Sequel"),
            relatedAnime(40, relation: "Spin-off"),
            relatedManga(
                70, relation: "Adaptation", name: "Original Manga", russian: "Оригинальная манга",
                url: "https://evil.example/manga/70"
            ),
        ])
        let session = makeSession(
            log: log, id: animeId,
            detailPayload: makeDetailData(animeId: animeId, franchise: nil, source: "Original"),
            relatedPayload: relatedPayload,
            similarPayload: makeItemsData([20, 40, 80])
        )
        let repo = AnimeDetailRepo(session: session, diskFilename: filename, kodikToken: { nil })

        let snapshot = try await repo.snapshot(
            id: animeId, configuration: testConfig,
            kodikClient: KodikClient(session: session), forceRefresh: true
        )

        XCTAssertEqual(snapshot.franchiseItems.map(\.id), [20, 40])
        XCTAssertEqual(snapshot.franchiseRelations[20], "Продолжение")
        XCTAssertEqual(snapshot.franchiseRelations[40], "Ответвление")
        XCTAssertEqual(snapshot.related.map(\.id), [80])
        XCTAssertEqual(snapshot.relatedManga.map(\.id), [70])
        XCTAssertEqual(snapshot.relatedManga.first?.relationLabel, "Адаптация")
        let requests = log.entries()
        XCTAssertFalse(requests.contains {
            $0.path == "/api/animes" && $0.query.contains("franchise=")
        })
    }

    func testRelatedErrorPreservesPreviousFranchiseList() async throws {
        let filename = "test-related-error-\(UUID().uuidString).json"
        defer { DiskBackup.remove(filename: filename) }
        let log = RelatedRequestLog()
        let status = RelatedStatusBox()
        let session = makeSession(
            log: log, id: animeId,
            detailPayload: makeDetailData(animeId: animeId, franchise: "franchise-1", source: "Manga"),
            relatedPayload: makeRelatedPayload([
                relatedAnime(20, relation: "Sequel"),
                relatedManga(
                    70, relation: "Adaptation", name: "Source Manga",
                    russian: "Манга-источник", url: "https://evil.example/manga/70"
                ),
            ]),
            franchisePayload: makeItemsData([30]),
            similarPayload: makeItemsData([20, 30, 90]),
            relatedStatusProvider: { status.get() }
        )
        let repo = AnimeDetailRepo(session: session, diskFilename: filename, kodikToken: { nil })
        let client = KodikClient(session: session)

        let first = try await repo.snapshot(
            id: animeId, configuration: testConfig, kodikClient: client, forceRefresh: true
        )
        XCTAssertEqual(first.franchiseItems.map(\.id), [30, 20])
        XCTAssertEqual(first.franchiseRelations[20], "Продолжение")
        XCTAssertEqual(first.relatedManga.map(\.id), [70])

        status.set(500)
        let second = try await repo.snapshot(
            id: animeId, configuration: testConfig, kodikClient: client, forceRefresh: true
        )

        XCTAssertEqual(second.franchiseItems.map(\.id), [30, 20])
        XCTAssertEqual(second.franchiseRelations[20], "Продолжение")
        XCTAssertEqual(second.relatedManga.map(\.id), [70])
        XCTAssertEqual(second.relatedManga.first?.relationLabel, "Первоисточник")
        let relatedRequests = log.entries().filter { $0.path == "/api/animes/\(self.animeId)/related" }
        XCTAssertEqual(relatedRequests.count, 2)
    }
}

// MARK: - Snapshot decoding and presentation

extension AnimeRelatedTests {
    func testOldSnapshotWithoutRelatedFieldsDecodesWithDefaults() throws {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let detail = try decoder.decode(AnimeDetail.self, from: makeDetailData(animeId: animeId))
        XCTAssertNil(detail.source)
        let item = try decoder.decode([AnimeListItem].self, from: makeItemsData([20])).first
        let snapshot = AnimeDetailRepo.Snapshot(
            detail: detail, stats: nil, kodikCatalog: [], screenshots: [], videos: [],
            related: item.map { [$0] } ?? [], franchiseItems: item.map { [$0] } ?? [],
            relatedSource: .similar,
            franchiseRelations: [20: "Продолжение"],
            relatedManga: [RelatedMangaItem(
                id: 70, displayTitle: "Манга",
                relationLabel: "Первоисточник"
            )]
        )
        let encoded = try JSONEncoder().encode(snapshot)
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        object.removeValue(forKey: "franchiseRelations")
        object.removeValue(forKey: "relatedManga")
        let legacy = try JSONSerialization.data(withJSONObject: object)

        let decoded = try JSONDecoder().decode(AnimeDetailRepo.Snapshot.self, from: legacy)

        XCTAssertTrue(decoded.franchiseRelations.isEmpty)
        XCTAssertTrue(decoded.relatedManga.isEmpty)
        XCTAssertEqual(decoded.franchiseItems.map(\.id), [20])
        XCTAssertTrue(decoded.related.isEmpty)
    }

    func testMangaPublicURLUsesValidatedKnownHostAndPositiveID() {
        let item = RelatedMangaItem(
            id: 30, displayTitle: "Манга",
            relationLabel: "Первоисточник"
        )
        XCTAssertEqual(item.displayTitle, "Манга")
        XCTAssertEqual(
            item.publicURL(configuration: testConfig)?.absoluteString,
            "https://shikimori.one/mangas/30"
        )
        let mirrors = ShikimoriHostsStore.knownMirrors
        for host in mirrors {
            let config = ShikimoriConfiguration.testing(
                oauthBaseURL: URL(string: "https://\(host)")!
            )
            XCTAssertEqual(
                item.publicURL(configuration: config)?.absoluteString,
                "https://\(host)/mangas/30"
            )
        }

        let invalidID = RelatedMangaItem(
            id: 0, displayTitle: "Manga", relationLabel: "Связано"
        )
        XCTAssertNil(invalidID.publicURL(configuration: testConfig))
        let rejectedURLs = [
            "https://evil.example",
            "http://shikimori.one",
            "https://shikimori.one?token=secret",
            "https://shikimori.one#fragment",
            "https://user:pass@shikimori.one",
            "https://shikimori.one/prefix",
        ]
        for raw in rejectedURLs {
            let config = ShikimoriConfiguration.testing(
                oauthBaseURL: URL(string: raw)!
            )
            XCTAssertNil(item.publicURL(configuration: config), "Expected rejection for \(raw)")
        }
    }

    func testViewModelPublishesFranchiseRelationsAndManga() async throws {
        let item = try JSONDecoder().decode([AnimeListItem].self, from: makeItemsData([20])).first
        let detail = try JSONDecoder().decode(AnimeDetail.self, from: makeDetailData(animeId: animeId))
        let manga = RelatedMangaItem(
            id: 70, displayTitle: "Манга",
            relationLabel: "Первоисточник"
        )
        let snapshot = AnimeDetailRepo.Snapshot(
            detail: detail, stats: nil, kodikCatalog: [], screenshots: [], videos: [],
            related: [], franchiseItems: item.map { [$0] } ?? [],
            franchiseRelations: [20: "Продолжение"], relatedManga: [manga]
        )
        let vm = AnimeDetailsViewModel(
            shikimoriId: animeId,
            configuration: testConfig,
            currentUserId: nil,
            repository: RelatedStubRepository(storedSnapshot: snapshot)
        )

        await vm.load()

        XCTAssertEqual(vm.franchiseItems.map(\.id), [20])
        XCTAssertEqual(vm.franchiseRelations[20], "Продолжение")
        XCTAssertEqual(vm.relatedManga.map(\.id), [70])
    }
}

extension AnimeRelatedTests {
    func testRelatedMangaDistinguishesMangaAndRanobeAndDecodesLegacyCache() throws {
        let legacy = Data("""
        {"id":30,"displayTitle":"Манга","relationLabel":"Первоисточник"}
        """.utf8)
        let old = try JSONDecoder().decode(RelatedMangaItem.self, from: legacy)
        XCTAssertNil(old.kind)
        XCTAssertEqual(old.typeLabel, "Манга")
        XCTAssertEqual(
            old.publicURL(configuration: testConfig)?.absoluteString,
            "https://shikimori.one/mangas/30"
        )
        let manga = RelatedMangaItem(
            id: 31, displayTitle: "Манга", relationLabel: "Первоисточник", kind: "manga"
        )
        XCTAssertEqual(
            manga.publicURL(configuration: testConfig)?.absoluteString,
            "https://shikimori.one/mangas/31"
        )
        let novel = RelatedMangaItem(
            id: 32, displayTitle: "Роман", relationLabel: "Первоисточник", kind: "novel"
        )
        XCTAssertEqual(novel.typeLabel, "Ранобэ")
        XCTAssertEqual(
            novel.publicURL(configuration: testConfig)?.absoluteString,
            "https://shikimori.one/ranobe/32"
        )
        let lightNovel = RelatedMangaItem(
            id: 33, displayTitle: "Ранобэ", relationLabel: "Первоисточник", kind: "light_novel"
        )
        XCTAssertEqual(lightNovel.typeLabel, "Ранобэ")
        XCTAssertEqual(
            lightNovel.publicURL(configuration: testConfig)?.absoluteString,
            "https://shikimori.one/ranobe/33"
        )
        let encoded = try JSONEncoder().encode(lightNovel)
        let decoded = try JSONDecoder().decode(RelatedMangaItem.self, from: encoded)
        XCTAssertEqual(decoded.kind, "light_novel")
        XCTAssertEqual(
            decoded.publicURL(configuration: testConfig)?.absoluteString,
            "https://shikimori.one/ranobe/33"
        )
    }

    func testSnapshotPreservesRanobeKindForSourceLink() async throws {
        let filename = "test-related-ranobe-\(UUID().uuidString).json"
        defer { DiskBackup.remove(filename: filename) }
        let log = RelatedRequestLog()
        let relatedPayload = makeRelatedPayload([
            relatedManga(
                90, relation: "Adaptation", name: "Light Novel", russian: "Ранобэ-источник",
                url: "/ranobe/z90-title", kind: "light_novel"
            ),
        ])
        let session = makeSession(
            log: log, id: animeId,
            detailPayload: makeDetailData(animeId: animeId, franchise: nil, source: "Light novel"),
            relatedPayload: relatedPayload,
            similarPayload: makeItemsData([80])
        )
        let repo = AnimeDetailRepo(session: session, diskFilename: filename, kodikToken: { nil })

        let snapshot = try await repo.snapshot(
            id: animeId, configuration: testConfig,
            kodikClient: KodikClient(session: session), forceRefresh: true
        )

        XCTAssertEqual(snapshot.relatedManga.first?.kind, "light_novel")
        XCTAssertEqual(snapshot.relatedManga.first?.relationLabel, "Первоисточник")
        XCTAssertEqual(
            snapshot.relatedManga.first?.publicURL(configuration: testConfig)?.absoluteString,
            "https://shikimori.one/ranobe/z90"
        )
    }
}

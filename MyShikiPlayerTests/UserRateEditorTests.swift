//
//  UserRateEditorTests.swift
//  MyShikiPlayerTests
//

import XCTest
@testable import MyShikiPlayer

@MainActor
final class UserRateEditorTests: XCTestCase {
    private func makeRate(
        id: Int = 7,
        userId: Int = 42,
        targetId: Int = 100,
        status: String = "watching",
        score: Int = 7,
        episodes: Int = 3,
        rewatches: Int = 2,
        text: String? = "Старая заметка"
    ) -> UserRateV2 {
        UserRateV2(
            id: id,
            userId: userId,
            targetId: targetId,
            targetType: "Anime",
            score: score,
            status: status,
            rewatches: rewatches,
            episodes: episodes,
            volumes: 0,
            chapters: 0,
            text: text,
            textHtml: text,
            createdAt: Date(timeIntervalSince1970: 0),
            updatedAt: Date(timeIntervalSince1970: 0)
        )
    }

    private func makeItem(
        id: Int = 1,
        shikimoriId: Int = 100,
        status: String = "watching",
        score: Int = 7,
        episodesWatched: Int = 3
    ) -> AnimeListViewModel.Item {
        AnimeListViewModel.Item(
            id: id,
            shikimoriId: shikimoriId,
            title: "Тест",
            kind: "TV",
            year: "2026",
            status: status,
            score: score,
            episodesWatched: episodesWatched,
            posterURL: nil,
            updatedAt: Date(timeIntervalSince1970: 0),
            animeStatus: "released",
            animeSeason: nil,
            animeScore: 8.0,
            animeEpisodes: 12,
            animeEpisodesAired: 12
        )
    }

    private func makeViewModel(service: UserRateServiceMock) -> UserRateEditorViewModel {
        UserRateEditorViewModel(
            configuration: .testing(),
            userId: 42,
            animeId: 100,
            rateId: 7,
            title: "Тест",
            mutations: service
        )
    }

    func testLoadFetchesLatestServerRecordBeforeEditing() async {
        let service = UserRateServiceMock()
        service.fetchHandler = { _ in self.makeRate() }
        let model = makeViewModel(service: service)

        await model.load()

        XCTAssertTrue(model.hasLoaded)
        XCTAssertNil(model.loadError)
        XCTAssertEqual(service.fetchCallCount, 1)
        XCTAssertEqual(model.status, "watching")
        XCTAssertEqual(model.score, 7)
        XCTAssertEqual(model.episodesInput, "3")
        XCTAssertEqual(model.rewatchesInput, "2")
        XCTAssertEqual(model.note, "Старая заметка")
        XCTAssertTrue(model.changes.isEmpty)
        XCTAssertFalse(model.hasChanges)
    }

    func testSaveWithoutChangesSendsNothing() async {
        let service = UserRateServiceMock()
        service.fetchHandler = { _ in self.makeRate() }
        let model = makeViewModel(service: service)
        await model.load()

        let result = await model.save()

        XCTAssertNil(result)
        XCTAssertTrue(service.patches.isEmpty)
        XCTAssertEqual(service.fetchCallCount, 1)
    }

    func testPatchDistinguishesZeroEmptyAndUntouched() async {
        let service = UserRateServiceMock()
        service.fetchHandler = { _ in self.makeRate() }
        let model = makeViewModel(service: service)
        await model.load()

        model.note = ""
        XCTAssertEqual(model.changes, UserRatePatch(text: ""))
        service.updateHandler = { _ in
            UserRateMutationResult(
                rateId: 7, status: "watching", score: 7, episodesWatched: 3,
                rewatches: 2, text: nil
            )
        }
        _ = await model.save()
        XCTAssertEqual(service.patches, [UserRatePatch(text: "")])
        XCTAssertFalse(model.hasChanges)

        model.status = "completed"
        model.score = 0
        model.episodesInput = "0"
        model.rewatchesInput = "0"
        let zeroPatch = UserRatePatch(
            status: "completed", score: 0, episodesWatched: 0, rewatches: 0
        )
        XCTAssertEqual(model.changes, zeroPatch)
        service.updateHandler = { _ in
            UserRateMutationResult(
                rateId: 7, status: "completed", score: 0, episodesWatched: 0,
                rewatches: 0, text: nil
            )
        }
        _ = await model.save()
        XCTAssertEqual(service.patches.last, zeroPatch)
        XCTAssertEqual(model.score, 0)
        XCTAssertEqual(model.episodesInput, "0")
        XCTAssertEqual(model.rewatchesInput, "0")
        XCTAssertEqual(model.note, "")
    }

    func testSaveFailurePreservesDraftAndRetryUsesSamePatch() async {
        let service = UserRateServiceMock()
        service.fetchHandler = { _ in self.makeRate() }
        var attempts = 0
        service.updateHandler = { _ in
            attempts += 1
            if attempts == 1 { throw URLError(.notConnectedToInternet) }
            return UserRateMutationResult(
                rateId: 7, status: "watching", score: 9, episodesWatched: 3,
                rewatches: 2, text: "Старая заметка"
            )
        }
        let model = makeViewModel(service: service)
        await model.load()
        model.score = 9

        let first = await model.save()

        XCTAssertNil(first)
        XCTAssertNotNil(model.saveError)
        XCTAssertEqual(model.score, 9)
        XCTAssertTrue(model.hasChanges)
        XCTAssertEqual(service.patches, [UserRatePatch(score: 9)])

        let second = await model.save()

        XCTAssertNotNil(second)
        XCTAssertNil(model.saveError)
        XCTAssertFalse(model.hasChanges)
        XCTAssertEqual(service.patches, [UserRatePatch(score: 9), UserRatePatch(score: 9)])
        XCTAssertEqual(service.fetchCallCount, 1)
    }

    func testLoadFailureCanBeRetried() async {
        let service = UserRateServiceMock()
        var attempts = 0
        service.fetchHandler = { _ in
            attempts += 1
            if attempts == 1 { throw URLError(.timedOut) }
            return self.makeRate()
        }
        let model = makeViewModel(service: service)

        await model.load()
        XCTAssertNotNil(model.loadError)
        XCTAssertFalse(model.hasLoaded)

        await model.load()
        XCTAssertNil(model.loadError)
        XCTAssertTrue(model.hasLoaded)
        XCTAssertEqual(service.fetchCallCount, 2)
    }

    func testLoadRejectsRateOwnedByAnotherAccount() async {
        let service = UserRateServiceMock()
        service.fetchHandler = { _ in self.makeRate(userId: 99) }
        let model = makeViewModel(service: service)

        await model.load()

        XCTAssertFalse(model.hasLoaded)
        XCTAssertNotNil(model.loadError)
        XCTAssertTrue(model.note.isEmpty)
        XCTAssertTrue(model.changes.isEmpty)
    }

    func testInvalidProgressOrRewatchCountDoesNotSendPatch() async {
        let service = UserRateServiceMock()
        service.fetchHandler = { _ in self.makeRate() }
        let model = UserRateEditorViewModel(
            configuration: .testing(), userId: 42, animeId: 100, rateId: 7,
            title: "Тест", episodeLimit: 12, mutations: service
        )
        await model.load()

        for (episodes, rewatches) in [("-1", "0"), ("13", "0"), ("", "2"), ("3", "2.5"), ("3", "-1")] {
            model.episodesInput = episodes
            model.rewatchesInput = rewatches
            XCTAssertNotNil(model.validationError)
            _ = await model.save()
        }

        XCTAssertTrue(service.patches.isEmpty)
        model.rewatchesInput = "0"
        XCTAssertNil(model.validationError)
    }
}

extension UserRateEditorTests {
    func testOrdinaryLibraryMutationSendsOnlyEditedFields() async throws {
        let service = UserRateServiceMock()
        service.updateHandler = { _ in
            UserRateMutationResult(
                rateId: 1, status: "watching", score: 7, episodesWatched: 2
            )
        }
        let item = makeItem(episodesWatched: 1)
        _ = try await LibraryRateChange(item: item, episodesWatched: 2)
            .save(using: service, configuration: .testing(), userId: 42)
        _ = try await LibraryRateChange(item: item, status: "completed")
            .save(using: service, configuration: .testing(), userId: 42)
        _ = try await LibraryRateChange(item: item, score: 9)
            .save(using: service, configuration: .testing(), userId: 42)

        XCTAssertEqual(service.patches, [
            UserRatePatch(episodesWatched: 2),
            UserRatePatch(status: "completed"),
            UserRatePatch(score: 9)
        ])
        XCTAssertTrue(service.patches.allSatisfy { $0.rewatches == nil && $0.text == nil })
    }

    func testApplyEditedRateUpdatesLibraryCacheAndStatusPins() async {
        let suite = "UserRateEditorTests." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        addTeardownBlock {
            UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite)
        }
        let item = makeItem(status: "watching", score: 7, episodesWatched: 3)
        let model = AnimeListViewModel(items: [item], userId: 42, defaults: defaults)
        model.selectedTab = .all
        model.togglePin(for: item)
        model.selectedTab = .watching
        model.togglePin(for: item)
        XCTAssertEqual(model.pinnedIds(in: .all), [100])
        XCTAssertEqual(model.pinnedIds(in: .watching), [100])

        model.applyEditedRate(
            animeId: 100,
            result: UserRateMutationResult(
                rateId: 1, status: "completed", score: 9, episodesWatched: 5,
                rewatches: 3, text: "Новая заметка"
            ),
            userId: 42
        )

        XCTAssertEqual(model.allItems.first?.status, "completed")
        XCTAssertEqual(model.allItems.first?.score, 9)
        XCTAssertEqual(model.allItems.first?.episodesWatched, 5)
        XCTAssertTrue(model.pinnedIds(in: .watching).isEmpty)
        XCTAssertEqual(model.pinnedIds(in: .all), [100])

        model.applyEditedRate(
            animeId: 100,
            result: UserRateMutationResult(
                rateId: 1, status: "watching", score: 1, episodesWatched: 1
            ),
            userId: 99
        )
        XCTAssertEqual(model.allItems.first?.status, "completed")

        let restored = AnimeListViewModel(items: [], userId: 42, defaults: defaults)
        await restored.reload(configuration: .testing(), currentUserId: 42)
        XCTAssertEqual(restored.allItems.first?.status, "completed")
    }

    func testServiceReadsLatestRateAndPatchesOnlyEditedFields() async throws {
        let session = MockURLSession.make()
        defer { session.mshpMockHandler = nil }

        let service = UserRateMutationService(session: session)
        let configuration = ShikimoriConfiguration.testing(apiBaseURL: URL(string: "https://api.test")!)
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        encoder.dateEncodingStrategy = .iso8601
        let responseData = try encoder.encode(makeRate())
        var requests: [URLRequest] = []

        session.mshpMockHandler = { request in
            requests.append(request)
            let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (response, responseData)
        }

        let rate = try await service.fetchUserRate(configuration: configuration, rateId: 7)
        XCTAssertEqual(rate.text, "Старая заметка")
        XCTAssertEqual(rate.rewatches, 2)

        for patch in [UserRatePatch(episodesWatched: 4), UserRatePatch(score: 0, episodesWatched: 0, rewatches: 0, text: "")] {
            _ = try await service.updateUserRate(configuration: configuration, animeId: 100, userId: 42, rateId: 7, changes: patch)
        }

        XCTAssertEqual(requests.map(\.httpMethod), ["GET", "PATCH", "PATCH"])
        XCTAssertTrue(requests.allSatisfy { $0.url?.path == "/api/v2/user_rates/7" })
        let bodies = try requests.dropFirst().map {
            try JSONDecoder().decode([String: [String: String]].self, from: $0.mshpInterceptedBody())
        }
        XCTAssertEqual(bodies, [
            ["user_rate": ["episodes": "4"]],
            ["user_rate": ["score": "0", "episodes": "0", "rewatches": "0", "text": ""]]
        ])
    }
}

@MainActor
private final class UserRateServiceMock: UserRateEditing {
    var fetchHandler: (@MainActor (Int) async throws -> UserRateV2)?
    var updateHandler: (@MainActor (UserRatePatch) async throws -> UserRateMutationResult)?
    private(set) var fetchCallCount = 0
    private(set) var patches: [UserRatePatch] = []

    func fetchUserRate(configuration: ShikimoriConfiguration, rateId: Int) async throws -> UserRateV2 {
        fetchCallCount += 1
        guard let fetchHandler else { throw URLError(.badServerResponse) }
        return try await fetchHandler(rateId)
    }

    func updateUserRate(
        configuration: ShikimoriConfiguration,
        animeId: Int,
        userId: Int,
        rateId: Int,
        changes: UserRatePatch
    ) async throws -> UserRateMutationResult {
        patches.append(changes)
        guard let updateHandler else { throw URLError(.badServerResponse) }
        return try await updateHandler(changes)
    }
}

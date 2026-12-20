//
//  AnimeRelatedStatusTests.swift
//  MyShikiPlayerTests
//

import XCTest
@testable import MyShikiPlayer

@MainActor
final class AnimeRelatedStatusTests: XCTestCase {
    private let configuration = ShikimoriConfiguration.testing(
        apiBaseURL: URL(string: "https://api.test")!
    )

    func testServiceUpdatesExistingRecordByRealRateIDAndPreservesFields() async throws {
        let log = RelatedStatusRequestLog()
        let existing = makeUserRate(id: 77, userId: 42, targetId: 201, status: "watching")
        let updated = makeUserRate(
            id: 77, userId: 42, targetId: 201, status: "completed",
            score: 7, episodes: 5, rewatches: 2, text: "Заметка"
        )
        let session = makeStatusSession(
            log: log,
            lookupData: try encodeUserRates([existing]),
            updateData: try encodeUserRate(updated)
        )
        let service = UserRateMutationService(session: session)
        let event = expectation(description: "User rate change event")
        var observed: CacheEvents.UserRatePayload?
        let observer = CacheEvents.observeUserRateChanged { animeId, userId, payload in
            if animeId == 201, userId == 42 {
                observed = payload
                event.fulfill()
            }
        }
        defer { NotificationCenter.default.removeObserver(observer) }

        let result = try await service.setAnimeStatus(
            configuration: configuration,
            userId: 42,
            animeId: 201,
            status: "completed", isCurrentUser: { true }
        )
        await fulfillment(of: [event], timeout: 2)

        XCTAssertEqual(observed?.rateId, 77)
        XCTAssertEqual(observed?.status, "completed")
        XCTAssertEqual(result.rateId, 77)
        XCTAssertEqual(result.status, "completed")
        XCTAssertEqual(result.score, 7)
        XCTAssertEqual(result.episodesWatched, 5)
        XCTAssertEqual(result.rewatches, 2)
        XCTAssertEqual(result.text, "Заметка")
        let requests = log.entries()
        XCTAssertEqual(requests.map(\.method), ["GET", "PATCH"])
        XCTAssertEqual(requests[0].path, "/api/v2/user_rates")
        XCTAssertEqual(requests[0].query["user_id"], "42")
        XCTAssertEqual(requests[0].query["target_id"], "201")
        XCTAssertEqual(requests[0].query["target_type"], "Anime")
        XCTAssertEqual(requests[1].path, "/api/v2/user_rates/77")
        let patchBody = try JSONDecoder().decode(
            [String: [String: String]].self, from: requests[1].body
        )
        XCTAssertEqual(patchBody, ["user_rate": ["status": "completed"]])
    }

    func testServiceCreatesMissingRecordAfterSuccessfulEmptyLookup() async throws {
        let log = RelatedStatusRequestLog()
        let created = makeUserRate(
            id: 91, userId: 42, targetId: 201, status: "planned",
            score: 0, episodes: 0, rewatches: 0, text: nil
        )
        let session = makeStatusSession(
            log: log,
            lookupData: try encodeUserRates([]),
            createData: try encodeUserRate(created),
            createStatus: 201
        )
        let service = UserRateMutationService(session: session)

        let result = try await service.setAnimeStatus(
            configuration: configuration,
            userId: 42,
            animeId: 201,
            status: "planned", isCurrentUser: { true }
        )

        XCTAssertEqual(result.rateId, 91)
        XCTAssertEqual(result.status, "planned")
        let requests = log.entries()
        XCTAssertEqual(requests.map(\.method), ["GET", "POST"])
        XCTAssertEqual(requests[1].path, "/api/v2/user_rates")
        let createBody = try JSONDecoder().decode(
            [String: [String: String]].self, from: requests[1].body
        )
        XCTAssertEqual(createBody, [
            "user_rate": [
                "user_id": "42",
                "target_id": "201",
                "target_type": "Anime",
                "status": "planned",
            ],
        ])
    }

    func testAccountChangeAfterLookupPreventsCreationAndUpdate() async throws {
        let existing = makeUserRate(id: 77, userId: 42, targetId: 201, status: "watching")
        for rates in [[], [existing]] {
            let log = RelatedStatusRequestLog()
            let session = makeStatusSession(log: log, lookupData: try encodeUserRates(rates))
            let service = UserRateMutationService(session: session)

            do {
                _ = try await service.setAnimeStatus(
                    configuration: configuration, userId: 42, animeId: 201,
                    status: "completed", isCurrentUser: { false }
                )
                XCTFail("Expected cancellation")
            } catch is CancellationError {}

            XCTAssertEqual(log.entries().map(\.method), ["GET"])
        }
    }

    func testServicePropagatesLookupNetworkErrorWithoutCreating() async throws {
        let log = RelatedStatusRequestLog()
        let session = makeStatusSession(
            log: log,
            lookupError: URLError(.notConnectedToInternet)
        )
        let service = UserRateMutationService(session: session)

        do {
            _ = try await service.setAnimeStatus(
                configuration: configuration,
                userId: 42,
                animeId: 201,
                status: "watching", isCurrentUser: { true }
            )
            XCTFail("Expected lookup network error to be thrown")
        } catch {
            XCTAssertNotNil(error as? URLError)
        }
        XCTAssertEqual(log.entries().map(\.method), ["GET"])
    }

    func testServiceRejectsUntrustedLookupResponseWithoutMutation() async throws {
        let valid = makeUserRate(id: 77, userId: 42, targetId: 201, status: "watching")
        let cases: [[UserRateV2]] = [
            [makeUserRate(id: 77, userId: 99, targetId: 201, status: "watching")],
            [makeUserRate(id: 77, userId: 42, targetId: 999, status: "watching")],
            [makeUserRate(id: 77, userId: 42, targetId: 201, targetType: "Manga", status: "watching")],
            [valid, valid],
        ]
        for payload in cases {
            let log = RelatedStatusRequestLog()
            let session = makeStatusSession(
                log: log,
                lookupData: try encodeUserRates(payload),
                updateData: try encodeUserRate(valid)
            )
            let service = UserRateMutationService(session: session)
            do {
                _ = try await service.setAnimeStatus(
                    configuration: configuration,
                    userId: 42,
                    animeId: 201,
                    status: "completed", isCurrentUser: { true }
                )
                XCTFail("Expected invalid lookup response to be rejected")
            } catch let error as UserRateStatusMutationError {
                XCTAssertEqual(error, .invalidResponse)
            } catch {
                XCTFail("Unexpected error: \(error)")
            }
            XCTAssertEqual(log.entries().map(\.method), ["GET"])
        }
    }

    func testServiceRejectsUntrustedUpdateResponseWithoutMutation() async throws {
        let existing = makeUserRate(id: 77, userId: 42, targetId: 201, status: "watching")
        let wrongStatus = makeUserRate(id: 77, userId: 42, targetId: 201, status: "watching")
        let wrongTarget = makeUserRate(id: 77, userId: 42, targetId: 999, status: "completed")
        for response in [wrongStatus, wrongTarget] {
            let log = RelatedStatusRequestLog()
            let session = makeStatusSession(
                log: log,
                lookupData: try encodeUserRates([existing]),
                updateData: try encodeUserRate(response)
            )
            let service = UserRateMutationService(session: session)
            do {
                _ = try await service.setAnimeStatus(
                    configuration: configuration,
                    userId: 42,
                    animeId: 201,
                    status: "completed", isCurrentUser: { true }
                )
                XCTFail("Expected invalid update response to be rejected")
            } catch let error as UserRateStatusMutationError {
                XCTAssertEqual(error, .invalidResponse)
            } catch {
                XCTFail("Unexpected error: \(error)")
            }
            XCTAssertEqual(log.entries().map(\.method), ["GET", "PATCH"])
        }
    }

    func testServiceRejectsUntrustedCreateResponseWithoutMutation() async throws {
        let log = RelatedStatusRequestLog()
        let malformed = makeUserRate(id: 91, userId: 42, targetId: 999, status: "planned")
        let session = makeStatusSession(
            log: log,
            lookupData: try encodeUserRates([]),
            createData: try encodeUserRate(malformed),
            createStatus: 201
        )
        let service = UserRateMutationService(session: session)
        do {
            _ = try await service.setAnimeStatus(
                configuration: configuration,
                userId: 42,
                animeId: 201,
                status: "planned", isCurrentUser: { true }
            )
            XCTFail("Expected invalid create response to be rejected")
        } catch let error as UserRateStatusMutationError {
            XCTAssertEqual(error, .invalidResponse)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
        XCTAssertEqual(log.entries().map(\.method), ["GET", "POST"])
    }

    func testViewModelChangesRelatedStatusForTargetAnimeAndActiveUser() async throws {
        let mutations = RelatedStatusMutationMock()
        mutations.onSetStatus = { _, _, status in
            UserRateMutationResult(
                rateId: 77, status: status, score: 7, episodesWatched: 5,
                rewatches: 2, text: "Заметка"
            )
        }
        let snapshot = try makeRelatedStatusSnapshot(
            currentId: 100, relatedIds: [201], franchiseIds: [202]
        )
        let viewModel = makeRelatedStatusViewModel(
            currentUserId: 42, mutations: mutations, snapshot: snapshot
        )
        await viewModel.load()

        await viewModel.setRelatedStatus(animeId: 201, status: .completed) { 42 }

        XCTAssertNil(viewModel.relatedStatusError)
        XCTAssertEqual(mutations.calls.count, 1)
        XCTAssertEqual(mutations.calls.first?.animeId, 201)
        XCTAssertEqual(mutations.calls.first?.userId, 42)
        XCTAssertEqual(mutations.calls.first?.status, "completed")
        XCTAssertEqual(viewModel.related.map(\.id), [201])
        XCTAssertEqual(viewModel.franchiseItems.map(\.id), [202])
    }

    func testViewModelRejectsStatusChangesWithoutLoginOrForCurrentTitle() async throws {
        let mutations = RelatedStatusMutationMock()
        mutations.onSetStatus = { _, _, status in
            UserRateMutationResult(
                rateId: 77, status: status, score: 7, episodesWatched: 5
            )
        }
        let snapshot = try makeRelatedStatusSnapshot(currentId: 100, relatedIds: [201])
        let loggedOut = makeRelatedStatusViewModel(
            currentUserId: nil, mutations: mutations, snapshot: snapshot
        )
        await loggedOut.setRelatedStatus(animeId: 201, status: .watching) { 42 }
        let wrongAccount = makeRelatedStatusViewModel(
            currentUserId: 42, mutations: mutations, snapshot: snapshot
        )
        await wrongAccount.setRelatedStatus(animeId: 201, status: .watching) { 99 }
        let currentTitle = makeRelatedStatusViewModel(
            currentUserId: 42, mutations: mutations, snapshot: snapshot
        )
        await currentTitle.setRelatedStatus(animeId: 100, status: .watching) { 42 }
        await currentTitle.setRelatedStatus(animeId: 201, status: .all) { 42 }

        XCTAssertTrue(mutations.calls.isEmpty)
        XCTAssertNil(loggedOut.relatedStatusError)
        XCTAssertNil(wrongAccount.relatedStatusError)
        XCTAssertNil(currentTitle.relatedStatusError)
    }

    func testViewModelShowsErrorKeepsDataAndBlocksDuplicateTap() async throws {
        let started = expectation(description: "Status lookup started")
        let mutations = RelatedStatusMutationMock()
        var continuation: CheckedContinuation<UserRateMutationResult, Error>?
        mutations.onSetStatus = { _, _, _ in
            try await withCheckedThrowingContinuation { pending in
                continuation = pending
                started.fulfill()
            }
        }
        let snapshot = try makeRelatedStatusSnapshot(
            currentId: 100, relatedIds: [201], franchiseIds: [202]
        )
        let viewModel = makeRelatedStatusViewModel(
            currentUserId: 42, mutations: mutations, snapshot: snapshot
        )
        await viewModel.load()

        let first = Task {
            await viewModel.setRelatedStatus(animeId: 201, status: .watching) { 42 }
        }
        await fulfillment(of: [started], timeout: 2)
        XCTAssertTrue(viewModel.isUpdatingRelatedStatus)
        let duplicate = Task {
            await viewModel.setRelatedStatus(animeId: 202, status: .completed) { 42 }
        }
        await duplicate.value
        XCTAssertEqual(mutations.calls.count, 1)

        continuation?.resume(throwing: URLError(.notConnectedToInternet))
        await first.value

        XCTAssertFalse(viewModel.isUpdatingRelatedStatus)
        XCTAssertNotNil(viewModel.relatedStatusError)
        XCTAssertEqual(viewModel.related.map(\.id), [201])
        XCTAssertEqual(viewModel.franchiseItems.map(\.id), [202])
        XCTAssertEqual(viewModel.detail?.id, 100)
    }

    func testViewModelShowsInvalidResponseErrorWithoutDataLoss() async throws {
        let mutations = RelatedStatusMutationMock()
        mutations.onSetStatus = { _, _, _ in
            UserRateMutationResult(
                rateId: 77, status: "watching", score: 7, episodesWatched: 5
            )
        }
        let snapshot = try makeRelatedStatusSnapshot(currentId: 100, relatedIds: [201])
        let viewModel = makeRelatedStatusViewModel(
            currentUserId: 42, mutations: mutations, snapshot: snapshot
        )
        await viewModel.load()

        await viewModel.setRelatedStatus(animeId: 201, status: .completed) { 42 }

        XCTAssertEqual(
            viewModel.relatedStatusError,
            UserRateStatusMutationError.invalidResponse.errorDescription
        )
        XCTAssertEqual(viewModel.related.map(\.id), [201])
        XCTAssertEqual(viewModel.detail?.id, 100)
    }
}

private extension AnimeRelatedStatusTests {
    func makeUserRate(
        id: Int,
        userId: Int,
        targetId: Int,
        targetType: String = "Anime",
        status: String,
        score: Int = 7,
        episodes: Int = 5,
        rewatches: Int = 2,
        text: String? = "Заметка"
    ) -> UserRateV2 {
        UserRateV2(
            id: id,
            userId: userId,
            targetId: targetId,
            targetType: targetType,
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

    func encodeUserRate(_ rate: UserRateV2) throws -> Data {
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(rate)
    }

    func encodeUserRates(_ rates: [UserRateV2]) throws -> Data {
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(rates)
    }

    func makeStatusSession(
        log: RelatedStatusRequestLog,
        lookupData: Data = Data("[]".utf8),
        lookupStatus: Int = 200,
        lookupError: URLError? = nil,
        updateData: Data = Data("{}".utf8),
        updateStatus: Int = 200,
        createData: Data = Data("{}".utf8),
        createStatus: Int = 200
    ) -> URLSession {
        MockURLSession.make { request in
            log.record(request)
            let method = request.httpMethod ?? ""
            let path = request.url?.path ?? ""
            if method == "GET", path == "/api/v2/user_rates" {
                if let lookupError { throw lookupError }
                let data = lookupStatus == 200 ? lookupData : Data("{}".utf8)
                return (relatedStatusHTTPResponse(request, status: lookupStatus), data)
            }
            if method == "PATCH", path == "/api/v2/user_rates/77" {
                let data = updateStatus == 200 ? updateData : Data("{}".utf8)
                return (relatedStatusHTTPResponse(request, status: updateStatus), data)
            }
            if method == "POST", path == "/api/v2/user_rates" {
                let data = createStatus == 200 || createStatus == 201 ? createData : Data("{}".utf8)
                return (relatedStatusHTTPResponse(request, status: createStatus), data)
            }
            return (relatedStatusHTTPResponse(request, status: 404), Data("{}".utf8))
        }
    }

    func makeRelatedStatusViewModel(
        currentUserId: Int?,
        mutations: RelatedStatusMutationMock,
        snapshot: AnimeDetailRepo.Snapshot
    ) -> AnimeDetailsViewModel {
        AnimeDetailsViewModel(
            shikimoriId: snapshot.detail.id,
            configuration: configuration,
            currentUserId: currentUserId,
            repository: RelatedStatusStubRepository(storedSnapshot: snapshot),
            mutations: mutations
        )
    }
}

private func relatedStatusHTTPResponse(_ request: URLRequest, status: Int = 200) -> HTTPURLResponse {
    HTTPURLResponse(
        url: request.url!,
        statusCode: status,
        httpVersion: nil,
        headerFields: ["Content-Type": "application/json"]
    )!
}

private func makeRelatedStatusSnapshot(
    currentId: Int,
    relatedIds: [Int] = [],
    franchiseIds: [Int] = []
) throws -> AnimeDetailRepo.Snapshot {
    let decoder = JSONDecoder()
    decoder.keyDecodingStrategy = .convertFromSnakeCase
    let detailJSON = """
    {"id":\(currentId),"name":"Current","russian":"Текущий","status":"released",
    "episodes":12,"episodes_aired":12}
    """
    let detail = try decoder.decode(AnimeDetail.self, from: Data(detailJSON.utf8))
    let related = try decoder.decode([AnimeListItem].self, from: makeItemsJSON(relatedIds))
    let franchise = try decoder.decode([AnimeListItem].self, from: makeItemsJSON(franchiseIds))
    return AnimeDetailRepo.Snapshot(
        detail: detail, stats: nil, kodikCatalog: [], screenshots: [], videos: [],
        related: related, franchiseItems: franchise
    )
}

private func makeItemsJSON(_ ids: [Int]) -> Data {
    let items = ids.map { id in
        let image = "https://img.test/\(id).jpg"
        return """
        {"id":\(id),"name":"Item \(id)","russian":"Тайтл \(id)",
        "image":{"original":"\(image)","preview":"\(image)","x96":"\(image)","x48":"\(image)"}}
        """
    }
    return Data(("[" + items.joined(separator: ",") + "]").utf8)
}

private struct RelatedStatusLoggedRequest {
    let method: String
    let path: String
    let query: [String: String]
    let body: Data
}

private final class RelatedStatusRequestLog: @unchecked Sendable {
    private let lock = NSLock()
    private var recorded: [RelatedStatusLoggedRequest] = []

    func record(_ request: URLRequest) {
        let components = request.url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false) }
        var query: [String: String] = [:]
        for item in components?.queryItems ?? [] {
            query[item.name] = item.value ?? ""
        }
        lock.lock()
        recorded.append(RelatedStatusLoggedRequest(
            method: request.httpMethod ?? "",
            path: request.url?.path ?? "",
            query: query,
            body: request.mshpInterceptedBody()
        ))
        lock.unlock()
    }

    func entries() -> [RelatedStatusLoggedRequest] {
        lock.lock()
        defer { lock.unlock() }
        return recorded
    }
}

extension UserRateMutating {
    func setAnimeStatus(
        configuration: ShikimoriConfiguration,
        userId: Int,
        animeId: Int,
        status: String,
        isCurrentUser: () -> Bool
    ) async throws -> UserRateMutationResult {
        XCTFail("Unexpected change to a related title")
        throw URLError(.unsupportedURL)
    }
}

@MainActor
private final class RelatedStatusMutationMock: UserRateMutating {
    struct Call {
        let animeId: Int
        let userId: Int
        let status: String
    }

    private(set) var calls: [Call] = []
    var onSetStatus: (@MainActor (Int, Int, String) async throws -> UserRateMutationResult)?

    func setAnimeStatus(
        configuration: ShikimoriConfiguration,
        userId: Int,
        animeId: Int,
        status: String,
        isCurrentUser: () -> Bool
    ) async throws -> UserRateMutationResult {
        guard isCurrentUser() else { throw CancellationError() }
        calls.append(Call(animeId: animeId, userId: userId, status: status))
        guard let onSetStatus else { throw URLError(.badServerResponse) }
        return try await onSetStatus(animeId, userId, status)
    }

    func updateUserRate(
        configuration: ShikimoriConfiguration,
        animeId: Int,
        userId: Int,
        rateId: Int,
        changes: UserRatePatch
    ) async throws -> UserRateMutationResult {
        throw URLError(.unsupportedURL)
    }

    func fetchUserRate(
        configuration: ShikimoriConfiguration,
        rateId: Int
    ) async throws -> UserRateV2 {
        throw URLError(.unsupportedURL)
    }

    func createUserRate(
        configuration: ShikimoriConfiguration,
        animeId: Int,
        userId: Int,
        status: String,
        score: Int?,
        episodesWatched: Int?
    ) async throws -> UserRateMutationResult {
        throw URLError(.unsupportedURL)
    }

    func deleteUserRate(
        configuration: ShikimoriConfiguration,
        animeId: Int,
        userId: Int,
        rateId: Int
    ) async throws {
        throw URLError(.unsupportedURL)
    }

    func toggleFavorite(
        configuration: ShikimoriConfiguration,
        animeId: Int,
        userId: Int,
        currentlyFavorite: Bool
    ) async throws -> Bool {
        throw URLError(.unsupportedURL)
    }
}

@MainActor
private final class RelatedStatusStubRepository: AnimeDetailsRepository {
    let storedSnapshot: AnimeDetailRepo.Snapshot

    init(storedSnapshot: AnimeDetailRepo.Snapshot) {
        self.storedSnapshot = storedSnapshot
    }

    func cachedSnapshot(id: Int, allowStale: Bool) -> AnimeDetailRepo.Snapshot? { nil }

    func snapshot(
        id: Int,
        configuration: ShikimoriConfiguration,
        kodikClient: KodikClient,
        forceRefresh: Bool
    ) async throws -> AnimeDetailRepo.Snapshot {
        storedSnapshot
    }

    func reloadKodikCatalog(id: Int, kodikClient: KodikClient) async -> KodikCatalogResult {
        KodikCatalogResult(entries: [], failed: false)
    }
}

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
}

// MARK: - View model updates

extension AnimeRelatedStatusTests {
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

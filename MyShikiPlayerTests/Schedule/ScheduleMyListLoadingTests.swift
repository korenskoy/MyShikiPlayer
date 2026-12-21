//
//  ScheduleMyListLoadingTests.swift
//  MyShikiPlayerTests
//

import XCTest
@testable import MyShikiPlayer

/// The schedule waits for `MyListIndex` on personal filters; a failed load
/// must surface an error state and allow a retry instead of spinning forever.
@MainActor
final class ScheduleMyListLoadingTests: XCTestCase {

    func testFailedLoadSurfacesErrorAndRetrySucceeds() async {
        let session = MockURLSession.make()
        defer { session.mshpMockHandler = nil }
        let config = ShikimoriConfiguration.testing(apiBaseURL: URL(string: "https://api.test")!)
        let index = MyListIndex(session: session)

        session.mshpMockHandler = { _ in throw URLError(.notConnectedToInternet) }
        index.loadIfNeeded(configuration: config, userId: 904_500)
        await waitUntil { index.loadFailed }

        XCTAssertTrue(index.loadFailed)
        XCTAssertFalse(index.isReady)
        XCTAssertNil(index.status(for: 904_501))

        let payload = ratesPayload([(904_501, "watching")])
        session.mshpMockHandler = { request in
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: 200,
                httpVersion: nil,
                headerFields: ["Content-Type": "application/json"]
            )!
            return (response, payload)
        }

        index.loadIfNeeded(configuration: config, userId: 904_500)
        XCTAssertFalse(index.loadFailed)

        await waitUntil(timeout: 3.0) { index.isReady }
        XCTAssertTrue(index.isReady)
        XCTAssertFalse(index.loadFailed)
        XCTAssertEqual(index.status(for: 904_501), .watching)
        XCTAssertEqual(index.watchedEpisodes(for: 904_500), 1)

        postRate(animeId: 904_501, status: "watching", episodes: 6)
        await waitUntil { index.watchedEpisodes(for: 904_500) == 6 }
        XCTAssertEqual(index.watchedEpisodes(for: 904_500), 6)

        CacheEvents.postUserRateRemoved(animeId: 904_501, userId: 904_500)
        await waitUntil { index.status(for: 904_501) == nil }
        XCTAssertEqual(index.watchedEpisodes(for: 904_500), 0)
    }

    func testRemovalDuringLoadIsNotRevivedAndLaterAdditionWins() async {
        let started = expectation(description: "userRates request started")
        let gate = DispatchSemaphore(value: 0)
        let payload = ratesPayload([
            (904_501, "watching"),
            (904_502, "planned"),
            (904_503, "dropped"),
        ])
        let session = MockURLSession.make { request in
            started.fulfill()
            _ = gate.wait(timeout: .now() + 3)
            return (okResponse(for: request), payload)
        }
        defer { session.mshpMockHandler = nil }
        let config = ShikimoriConfiguration.testing(apiBaseURL: URL(string: "https://api.test")!)
        let index = MyListIndex(session: session)
        index.loadIfNeeded(configuration: config, userId: 904_500)
        await fulfillment(of: [started], timeout: 2)

        postRate(animeId: 904_501, status: "planned")
        await waitUntil { index.status(for: 904_501) == .planned }
        CacheEvents.postUserRateRemoved(animeId: 904_501, userId: 904_500)
        await waitUntil { index.status(for: 904_501) == nil }
        postRate(animeId: 904_501, status: "completed")
        await waitUntil { index.status(for: 904_501) == .completed }
        postRate(animeId: 904_503, status: "watching")
        await waitUntil { index.status(for: 904_503) == .watching }
        CacheEvents.postUserRateRemoved(animeId: 904_503, userId: 904_500)
        await waitUntil { index.status(for: 904_503) == nil }

        gate.signal()
        await waitUntil(timeout: 3.0) { index.isReady }

        XCTAssertEqual(index.status(for: 904_501), .completed)
        XCTAssertNil(index.status(for: 904_503))
        XCTAssertEqual(index.watchedEpisodes(for: 904_500), 2)
        XCTAssertNil(index.watchedEpisodes(for: 904_501))
        XCTAssertEqual(index.status(for: 904_502), .planned)
    }

    func testEventsFromAnotherUserDoNotAffectBoundOwner() async {
        let started = expectation(description: "userRates request started")
        let gate = DispatchSemaphore(value: 0)
        let payload = ratesPayload([
            (904_611, "watching"),
            (904_617, "watching"),
        ], userId: 904_601)
        let session = MockURLSession.make { request in
            started.fulfill()
            _ = gate.wait(timeout: .now() + 3)
            return (okResponse(for: request), payload)
        }
        defer { session.mshpMockHandler = nil }
        let config = ShikimoriConfiguration.testing(apiBaseURL: URL(string: "https://api.test")!)
        let index = MyListIndex(session: session)
        index.loadIfNeeded(configuration: config, userId: 904_601)
        await fulfillment(of: [started], timeout: 2)

        CacheEvents.postUserRateRemoved(animeId: 904_611, userId: 904_602)
        postRate(animeId: 904_618, status: "watching", userId: 904_602)
        postRate(animeId: 904_699, status: "planned", userId: 904_601)
        await waitUntil { index.status(for: 904_699) == .planned }
        XCTAssertNil(index.status(for: 904_618))

        gate.signal()
        await waitUntil(timeout: 3.0) { index.isReady }
        XCTAssertEqual(index.status(for: 904_611), .watching)
        XCTAssertEqual(index.status(for: 904_617), .watching)
        XCTAssertNil(index.status(for: 904_618))
        XCTAssertEqual(index.status(for: 904_699), .planned)

        CacheEvents.postUserRateRemoved(animeId: 904_617, userId: 904_602)
        postRate(animeId: 904_699, status: "completed", userId: 904_602)
        postRate(animeId: 904_698, status: "planned", userId: 904_601)
        await waitUntil { index.status(for: 904_698) == .planned }
        XCTAssertEqual(index.status(for: 904_617), .watching)
        XCTAssertEqual(index.status(for: 904_699), .planned)
    }

    func testSwitchingOwnerStartsNewLoadEvenWhilePreviousRequestIsInFlight() async {
        let firstStarted = expectation(description: "first user request started")
        let secondStarted = expectation(description: "second user request started")
        let firstGate = DispatchSemaphore(value: 0)
        let firstPayload = ratesPayload([(904_611, "watching")], userId: 904_601)
        let secondPayload = ratesPayload([(904_612, "planned")], userId: 904_602)
        let session = MockURLSession.make { request in
            let query = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?.queryItems
            let userId = query?.first { $0.name == "user_id" }?.value
            if userId == "904601" {
                firstStarted.fulfill()
                _ = firstGate.wait(timeout: .now() + 3)
                return (okResponse(for: request), firstPayload)
            }
            secondStarted.fulfill()
            return (okResponse(for: request), secondPayload)
        }
        defer {
            firstGate.signal()
            session.mshpMockHandler = nil
        }
        let config = ShikimoriConfiguration.testing(apiBaseURL: URL(string: "https://api.test")!)
        let index = MyListIndex(session: session)
        index.loadIfNeeded(configuration: config, userId: 904_601)
        await fulfillment(of: [firstStarted], timeout: 2)

        index.loadIfNeeded(configuration: config, userId: 904_602)
        firstGate.signal()
        await fulfillment(of: [secondStarted], timeout: 2)
        await waitUntil(timeout: 3.0) { index.isReady }

        XCTAssertEqual(index.status(for: 904_612), .planned)
        XCTAssertNil(index.status(for: 904_611))
        try? await Task.sleep(nanoseconds: 150_000_000)
        XCTAssertEqual(index.status(for: 904_612), .planned)
        XCTAssertNil(index.status(for: 904_611))
    }

    func testResetDiscardsResponseFromCancelledLoad() async {
        let started = expectation(description: "userRates request started")
        let returned = expectation(description: "stale response returned")
        let gate = DispatchSemaphore(value: 0)
        let payload = ratesPayload([(904_511, "watching")])
        let session = MockURLSession.make { request in
            started.fulfill()
            _ = gate.wait(timeout: .now() + 3)
            returned.fulfill()
            return (okResponse(for: request), payload)
        }
        defer { session.mshpMockHandler = nil }
        let config = ShikimoriConfiguration.testing(apiBaseURL: URL(string: "https://api.test")!)
        let index = MyListIndex(session: session)
        index.loadIfNeeded(configuration: config, userId: 904_500)
        await fulfillment(of: [started], timeout: 2)

        let generation = index.resetGeneration
        CacheEvents.postClearAllCaches()
        await waitUntil { index.resetGeneration > generation }

        gate.signal()
        await fulfillment(of: [returned], timeout: 2)
        try? await Task.sleep(nanoseconds: 150_000_000)

        XCTAssertFalse(index.isReady)
        XCTAssertTrue(index.statuses.isEmpty)
        XCTAssertFalse(index.loadFailed)
    }

    private func postRate(animeId: Int, status: String, userId: Int = 904_500, episodes: Int = 1) {
        CacheEvents.postUserRateChanged(
            animeId: animeId,
            userId: userId,
            payload: CacheEvents.UserRatePayload(
                rateId: animeId,
                status: status,
                score: 0,
                episodes: episodes,
                updatedAt: nil
            )
        )
    }

    private func ratesPayload(_ rates: [(animeId: Int, status: String)], userId: Int = 904_500) -> Data {
        let rows = rates.map { rate in
            """
            {
              "id": \(rate.animeId),
              "user_id": \(userId),
              "target_id": \(rate.animeId),
              "target_type": "Anime",
              "score": 0,
              "status": "\(rate.status)",
              "rewatches": 0,
              "episodes": 1,
              "volumes": 0,
              "chapters": 0,
              "text": null,
              "text_html": "",
              "created_at": "2026-01-01T00:00:00.000+03:00",
              "updated_at": "2026-01-01T00:00:00.000+03:00"
            }
            """
        }
        return Data("[\(rows.joined(separator: ","))]".utf8)
    }

    private func waitUntil(
        timeout: TimeInterval = 3.0,
        _ condition: () -> Bool
    ) async {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition(), Date() < deadline {
            try? await Task.sleep(nanoseconds: 5_000_000)
        }
    }
}

private func okResponse(for request: URLRequest) -> HTTPURLResponse {
    HTTPURLResponse(
        url: request.url!,
        statusCode: 200,
        httpVersion: nil,
        headerFields: ["Content-Type": "application/json"]
    )!
}

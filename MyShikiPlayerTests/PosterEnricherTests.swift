//
//  PosterEnricherTests.swift
//  MyShikiPlayerTests
//

import Combine
import Foundation
import XCTest
@testable import MyShikiPlayer

@MainActor
final class PosterEnricherTests: XCTestCase {
    private let configuration = ShikimoriConfiguration.testing(
        apiBaseURL: URL(string: "https://api.test")!
    )

    func testHomeUsesFallbackPosterForRepeatedIDsAndKeepsExistingImages() async throws {
        let filename = uniqueDiskFilename()
        defer { DiskBackup.remove(filename: filename) }
        let session = MockURLSession.make { request in
            let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            if request.url?.path == "/api/graphql" {
                let body = try JSONSerialization.jsonObject(with: request.mshpInterceptedBody()) as? [String: Any]
                let variables = body?["variables"] as? [String: Any]
                XCTAssertEqual(variables?["ids"] as? String, "7")
                return (response, Data("""
                {"data":{"animes":[{"id":"7"},{"id":"7","poster":{"originalUrl":"missing_7.jpg","mainUrl":"https://cdn.test/7"}}]}}
                """.utf8))
            }

            return (response, Data("""
            [{"id":7,"name":"A","image":{"preview":"missing_7"}},{"id":8,"name":"B","image":{"preview":"https://cdn.test/8"}}]
            """.utf8))
        }
        let home = HomeSectionsRepo(session: session, diskFilename: filename)
        let result = try await home.snapshot(configuration: configuration, userId: nil)
        for items in [result.trending, result.newEpisodes, result.recommendations] {
            XCTAssertEqual(items.compactMap { $0.image?.preview }, ["https://cdn.test/7", "https://cdn.test/8"])
        }
    }

    func testConcurrentBatchesCoalesceAndPauseOnRepeated429() async throws {
        let filename = uniqueDiskFilename()
        defer { DiskBackup.remove(filename: filename) }
        let server = PosterMockServer(rateLimited: true)
        let sleepStarted = expectation(description: "Cooldown started")
        let sleepGate = PosterSleepGate(started: sleepStarted)
        let enricher = makeEnricher(server: server, filename: filename, sleepGate: sleepGate, retryDelays: [0, 0])
        let batches = [
            Array(1...10), Array(6...15), Array(11...20), Array(16...25), Array(21...30),
        ]

        let tasks = batches.map { ids in
            Task { await enricher.enrich(configuration: configuration, ids: ids) }
        }
        await fulfillment(of: [sleepStarted], timeout: 3)
        for task in tasks { await task.value }
        XCTAssertEqual(server.requestCount, 2)
        XCTAssertEqual(sleepGate.delays, [123_456])

        let queuedReturned = expectation(description: "Paused enrich returned")
        Task {
            await enricher.enrich(configuration: configuration, ids: [31, 32])
            queuedReturned.fulfill()
        }
        await fulfillment(of: [queuedReturned], timeout: 1)
        XCTAssertEqual(server.requestCount, 2)

        let refreshed = expectation(description: "Cached posters published")
        var cancellables = Set<AnyCancellable>()
        enricher.$revision.dropFirst().sink { _ in refreshed.fulfill() }.store(in: &cancellables)
        defer { cancellables.removeAll() }
        server.setRateLimited(false)
        sleepGate.resume()
        await fulfillment(of: [refreshed], timeout: 3)

        XCTAssertEqual(server.requestCount, 3)
        XCTAssertEqual(server.requests().last?.ids, Array(1...32))
        for id in 1...32 {
            XCTAssertEqual(enricher.cachedURL(id: id), "https://cdn.test/\(id).jpg")
        }
    }

    func testPausedQueueChunksMergedIDsAndRespectsBatchLimit() async throws {
        let filename = uniqueDiskFilename()
        defer { DiskBackup.remove(filename: filename) }
        let server = PosterMockServer(rateLimited: true)
        let sleepStarted = expectation(description: "Cooldown started")
        let sleepGate = PosterSleepGate(started: sleepStarted)
        let enricher = makeEnricher(
            server: server, filename: filename, sleepGate: sleepGate,
            maxBatchSize: 4, maxDeferredRetries: 1, retryDelays: [0]
        )

        await enricher.enrich(configuration: configuration, ids: [999])
        await fulfillment(of: [sleepStarted], timeout: 3)
        await enricher.enrich(configuration: configuration, ids: [1, 2, 3, 4, 5])
        await enricher.enrich(configuration: configuration, ids: [4, 5, 6, 7, 8, 9])
        XCTAssertEqual(server.requestCount, 1)

        var updates = 0
        let published = expectation(description: "Three chunks published")
        let cancellable = enricher.$revision.dropFirst().sink { _ in
            updates += 1
            if updates == 3 { published.fulfill() }
        }
        defer { cancellable.cancel() }
        server.setRateLimited(false)
        sleepGate.resume()
        await fulfillment(of: [published], timeout: 3)

        XCTAssertEqual(Array(server.requests().dropFirst().map(\.ids)), [
            [1, 2, 3, 4], [5, 6, 7, 8], [9, 999],
        ])
        XCTAssertTrue(server.requests().allSatisfy { $0.limit == $0.ids.count })
        XCTAssertNotNil(enricher.cachedURL(id: 9))
        XCTAssertEqual(enricher.cachedURL(id: 999), "https://cdn.test/999.jpg")
        DiskBackup.flushPending()
        let reloaded = PosterEnricher(
            session: server.session, throttler: unthrottled(), diskFilename: filename
        )
        XCTAssertEqual(reloaded.cachedURL(id: 9), "https://cdn.test/9.jpg")
    }

    func testNonRateLimitErrorDoesNotPauseOrBlockNextRequest() async throws {
        let filename = uniqueDiskFilename()
        defer { DiskBackup.remove(filename: filename) }
        let server = PosterMockServer(failureStatus: 500)
        let enricher = makeEnricher(
            server: server, filename: filename, sleepGate: nil,
            maxDeferredRetries: 1, retryDelays: [0, 0]
        )

        await enricher.enrich(configuration: configuration, ids: [1, 2])
        XCTAssertEqual(server.requestCount, 1)
        XCTAssertNil(enricher.cachedURL(id: 1))

        server.setFailureStatus(nil)
        await enricher.enrich(configuration: configuration, ids: [1, 2])
        XCTAssertEqual(server.requestCount, 2)
        XCTAssertEqual(enricher.cachedURL(id: 1), "https://cdn.test/1.jpg")
    }

    func testDeferredRetryIsBoundedOnRepeated429() async throws {
        let filename = uniqueDiskFilename()
        defer { DiskBackup.remove(filename: filename) }
        let server = PosterMockServer(rateLimited: true)
        var sleepCalls = 0
        let enricher = PosterEnricher(
            session: server.session,
            throttler: unthrottled(),
            diskFilename: filename,
            cooldownNanoseconds: 1,
            maxDeferredRetries: 1,
            retryDelays: [0],
            sleep: { _ in sleepCalls += 1 }
        )

        await enricher.enrich(configuration: configuration, ids: [1, 2])
        let retried = await waitUntil(timeout: 2) { server.requestCount == 2 && sleepCalls == 1 }
        XCTAssertTrue(retried)
        try await Task.sleep(nanoseconds: 80_000_000)
        XCTAssertEqual(server.requestCount, 2)
        XCTAssertEqual(sleepCalls, 1)
        XCTAssertNil(enricher.cachedURL(id: 1))
    }

    func testInvalidateAllCancelsDeferredRetryAndClearsCache() async throws {
        let filename = uniqueDiskFilename()
        defer { DiskBackup.remove(filename: filename) }
        let server = PosterMockServer()
        let sleepStarted = expectation(description: "Cooldown started")
        let sleepGate = PosterSleepGate(started: sleepStarted)
        let enricher = makeEnricher(
            server: server, filename: filename, sleepGate: sleepGate,
            maxDeferredRetries: 1, retryDelays: [0]
        )

        await enricher.enrich(configuration: configuration, ids: [1])
        XCTAssertEqual(enricher.cachedURL(id: 1), "https://cdn.test/1.jpg")

        server.setRateLimited(true)
        await enricher.enrich(configuration: configuration, ids: [2])
        await fulfillment(of: [sleepStarted], timeout: 3)
        enricher.invalidateAll()
        sleepGate.resume()
        try await Task.sleep(nanoseconds: 80_000_000)

        XCTAssertNil(enricher.cachedURL(id: 1))
        XCTAssertNil(enricher.cachedURL(id: 2))
        XCTAssertEqual(server.requestCount, 2)
    }

    // MARK: - Helpers

    private func makeEnricher(
        server: PosterMockServer,
        filename: String,
        sleepGate: PosterSleepGate?,
        maxBatchSize: Int = 50,
        maxDeferredRetries: Int = 2,
        retryDelays: [UInt64]
    ) -> PosterEnricher {
        PosterEnricher(
            session: server.session,
            throttler: unthrottled(),
            diskFilename: filename,
            maxBatchSize: maxBatchSize,
            cooldownNanoseconds: 123_456,
            maxDeferredRetries: maxDeferredRetries,
            retryDelays: retryDelays,
            sleep: { delay in
                if let sleepGate {
                    await sleepGate.sleep(delay)
                }
            }
        )
    }

    private func unthrottled() -> RequestThrottler {
        RequestThrottler(minInterval: 0, windowDuration: 60, maxRequestsInWindow: 10_000)
    }

    private func uniqueDiskFilename() -> String {
        "poster-enricher-test-\(UUID().uuidString).json"
    }

    private func waitUntil(timeout: TimeInterval, condition: () -> Bool) async -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition(), Date() < deadline {
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
        return condition()
    }
}

@MainActor
private final class PosterSleepGate {
    private let started: XCTestExpectation
    private var continuation: CheckedContinuation<Void, Never>?
    private(set) var delays: [UInt64] = []

    init(started: XCTestExpectation) {
        self.started = started
    }

    func sleep(_ delay: UInt64) async {
        delays.append(delay)
        started.fulfill()
        await withCheckedContinuation { continuation = $0 }
    }

    func resume() {
        continuation?.resume()
        continuation = nil
    }
}

private struct PosterRequestRecord {
    let ids: [Int]
    let limit: Int
}

private final class PosterMockServer: @unchecked Sendable {
    private let lock = NSLock()
    private var rateLimited: Bool
    private var failureStatus: Int?
    private var recorded: [PosterRequestRecord] = []
    lazy var session: URLSession = MockURLSession.make { [weak self] request in
        guard let self else { throw URLError(.badURL) }
        return try self.handle(request)
    }

    init(rateLimited: Bool = false, failureStatus: Int? = nil) {
        self.rateLimited = rateLimited
        self.failureStatus = failureStatus
    }

    var requestCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return recorded.count
    }

    func requests() -> [PosterRequestRecord] {
        lock.lock()
        defer { lock.unlock() }
        return recorded
    }

    func setRateLimited(_ value: Bool) {
        lock.lock()
        rateLimited = value
        lock.unlock()
    }

    func setFailureStatus(_ value: Int?) {
        lock.lock()
        failureStatus = value
        lock.unlock()
    }

    private func handle(_ request: URLRequest) throws -> (HTTPURLResponse, Data) {
        let body = try? JSONSerialization.jsonObject(with: request.mshpInterceptedBody()) as? [String: Any]
        let variables = body?["variables"] as? [String: Any]
        let rawIds = variables?["ids"] as? String ?? ""
        let ids = rawIds.split(separator: ",").compactMap { Int($0) }
        let limit = variables?["limit"] as? Int ?? -1
        lock.lock()
        recorded.append(PosterRequestRecord(ids: ids, limit: limit))
        let status = failureStatus ?? (rateLimited ? 429 : 200)
        lock.unlock()

        let response = HTTPURLResponse(
            url: request.url!, statusCode: status, httpVersion: nil,
            headerFields: ["Content-Type": "application/json"]
        )!
        guard status == 200 else { return (response, Data("{}".utf8)) }
        let items = ids.map { id in
            "{\"id\":\(id),\"poster\":{\"originalUrl\":\"https://cdn.test/\(id).jpg\","
                + "\"mainUrl\":\"https://cdn.test/\(id)m.jpg\"}}"
        }.joined(separator: ",")
        return (response, Data("{\"data\":{\"animes\":[\(items)]}}".utf8))
    }
}

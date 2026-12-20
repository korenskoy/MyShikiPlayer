//
//  AnimeFranchiseTests.swift
//  MyShikiPlayerTests
//

import XCTest
@testable import MyShikiPlayer

@MainActor
final class AnimeFranchiseTests: XCTestCase {
    private let configuration = ShikimoriConfiguration.testing(apiBaseURL: URL(string: "https://api.test")!)

    func testRESTClientRequestsFranchiseAndDecodesSnakeCaseIDs() async throws {
        let log = FranchiseRequestLog()
        let payload = Data("""
        {
          "current_id": 16498,
          "links": [
            {"source_id": 16498, "target_id": 25777, "relation": "sequel"},
            {"source_id": 25777, "target_id": 16498, "relation": "prequel"}
          ],
          "nodes": [
            {"id": 16498, "name": "Current", "russian": "Текущий", "aired_on": "2020-01-01"},
            {"id": 25777, "name": "Sequel", "russian": "Продолжение", "aired_on": "2021-01-01"}
          ]
        }
        """.utf8)
        let session = MockURLSession.make { request in
            log.record(request)
            return (franchiseResponse(request), payload)
        }
        let client = ShikimoriRESTClient(configuration: configuration, session: session)

        let franchise = try await client.animeFranchise(id: 16498)

        XCTAssertEqual(franchise.currentId, 16498)
        XCTAssertEqual(franchise.links?.map(\.sourceId), [16498, 25777])
        XCTAssertEqual(franchise.links?.map(\.targetId), [25777, 16498])
        XCTAssertEqual(franchise.links?.map(\.relation), ["sequel", "prequel"])
        XCTAssertEqual(franchise.nodes?.map(\.id), [16498, 25777])
        XCTAssertEqual(franchise.nodes?.first?.russian, "Текущий")
        let requests = log.entries()
        XCTAssertEqual(requests.map(\.path), ["/api/animes/16498/franchise"])
        XCTAssertEqual(requests.first?.method, "GET")
    }

    func testPlanBuildsReleaseOrderedMainlineAndIgnoresSideBranches() {
        let current = makeItem(id: 1, date: "2020-01-01")
        let part2 = makeItem(id: 2, date: "2022-01-01")
        let part3 = makeItem(id: 3, date: "2021-01-01")
        let side = makeItem(id: 202, date: "2021-06-01")
        let unrelatedA = makeItem(id: 5, date: "2010-01-01")
        let unrelatedB = makeItem(id: 6, date: "2011-01-01")
        let response = AnimeFranchiseREST(
            currentId: 1,
            links: [
                link(1, 2, "sequel"),
                link(2, 1, "prequel"),
                link(2, 3, "sequel"),
                link(3, 2, "prequel"),
                link(1, 202, "side story"),
                link(5, 6, "sequel"),
                link(6, 18, "sequel"),
            ],
            nodes: [current, part2, part3, side, unrelatedA, unrelatedB]
        )

        let plan = AnimeFranchisePlan.build(
            currentId: 1,
            response: response,
            fallbackItems: [part2, part3, side]
        )

        let mismatched = AnimeFranchisePlan.build(currentId: 2, response: response, fallbackItems: [part3, side])
        XCTAssertFalse(mismatched.isTrustedChain)
        XCTAssertNil(mismatched.nextUnwatched { _ in nil })

        XCTAssertTrue(plan.isTrustedChain)
        XCTAssertEqual(plan.currentId, 1)
        XCTAssertEqual(plan.chainIds, [1, 2, 3])
        XCTAssertEqual(plan.mainlineItems.map(\.id), [1, 3, 2])
        XCTAssertFalse(plan.mainlineItems.contains { [202, 5, 6].contains($0.id) })
        XCTAssertEqual(plan.nextUnwatched { _ in nil }?.id, 2)
        XCTAssertEqual(plan.nextUnwatched { id in id == 2 ? .completed : nil }?.id, 3)
        XCTAssertNil(plan.nextUnwatched { _ in .completed })
    }

    func testPlanFallsBackToReleaseOrderForCyclesBranchesGapsAndUnavailableData() {
        let unavailable = AnimeFranchisePlan.build(
            currentId: 1,
            response: nil,
            fallbackItems: [makeItem(id: 2, date: "2022-01-01"), makeItem(id: 3, date: "2021-01-01")]
        )
        XCTAssertFalse(unavailable.isTrustedChain)
        XCTAssertEqual(unavailable.mainlineItems.map(\.id), [3, 2])
        XCTAssertNil(unavailable.nextUnwatched { _ in nil })

        let nodes = [
            makeItem(id: 1, date: "2020-01-01"),
            makeItem(id: 2, date: "2021-01-01"),
            makeItem(id: 3, date: "2022-01-01"),
        ]
        let cycle = AnimeFranchisePlan.build(
            currentId: 1,
            response: AnimeFranchiseREST(
                currentId: 1,
                links: [link(1, 2, "sequel"), link(2, 3, "sequel"), link(3, 1, "sequel")],
                nodes: nodes
            ),
            fallbackItems: []
        )
        XCTAssertFalse(cycle.isTrustedChain)
        XCTAssertEqual(cycle.mainlineItems.map(\.id), [1, 2, 3])
        XCTAssertNil(cycle.nextUnwatched { _ in nil })

        let branch = AnimeFranchisePlan.build(
            currentId: 1,
            response: AnimeFranchiseREST(
                currentId: 1,
                links: [link(1, 2, "sequel"), link(1, 3, "sequel")],
                nodes: nodes
            ),
            fallbackItems: []
        )
        XCTAssertFalse(branch.isTrustedChain)
        XCTAssertEqual(branch.mainlineItems.map(\.id), [1, 2, 3])
        XCTAssertNil(branch.nextUnwatched { _ in nil })

        let gap = AnimeFranchisePlan.build(
            currentId: 1,
            response: AnimeFranchiseREST(
                currentId: 1,
                links: [link(1, 2, "sequel")],
                nodes: [nodes[0]]
            ),
            fallbackItems: []
        )
        XCTAssertFalse(gap.isTrustedChain)
        XCTAssertEqual(gap.mainlineItems.map(\.id), [1])
        XCTAssertNil(gap.nextUnwatched { _ in nil })
    }

    func testLoaderLoadsOnceIgnoresLateTitleAndReportsFailure() async {
        let started = expectation(description: "First franchise request started")
        let release = DispatchSemaphore(value: 0)
        let log = FranchiseRequestLog()
        let firstPayload = Data("""
        {"current_id":100,"links":[],"nodes":[{"id":100,"name":"First","russian":"Первый"}]}
        """.utf8)
        let secondPayload = Data("""
        {"current_id":101,"links":[],"nodes":[{"id":101,"name":"Second","russian":"Второй"}]}
        """.utf8)
        let session = MockURLSession.make { request in
            log.record(request)
            if request.url?.path == "/api/animes/100/franchise" {
                started.fulfill()
                _ = release.wait(timeout: .now() + 2)
                return (franchiseResponse(request), firstPayload)
            }
            if request.url?.path == "/api/animes/200/franchise" {
                return (franchiseResponse(request, status: 500), Data("{}".utf8))
            }
            return (franchiseResponse(request), secondPayload)
        }
        let loader = AnimeFranchiseLoader(session: session)
        let firstTask = Task { await loader.load(animeId: 100, configuration: configuration) }
        await fulfillment(of: [started], timeout: 2)

        let secondTask = Task { await loader.load(animeId: 101, configuration: configuration) }
        await secondTask.value
        XCTAssertEqual(loader.response?.currentId, 101)
        release.signal()
        await firstTask.value
        XCTAssertEqual(loader.state, .loaded)
        XCTAssertEqual(loader.response?.currentId, 101)

        await loader.load(animeId: 101, configuration: configuration)
        XCTAssertEqual(log.entries().count, 2)

        await loader.load(animeId: 200, configuration: configuration)
        guard case .failed = loader.state else {
            return XCTFail("Expected failed franchise state")
        }
        XCTAssertNil(loader.response)
        XCTAssertEqual(log.entries().last?.path, "/api/animes/200/franchise")
    }

    private func makeItem(id: Int, date: String) -> AnimeListItem {
        AnimeListItem(
            id: id, name: "Title \(id)", russian: "Тайтл \(id)", image: nil, url: nil,
            kind: "tv", score: nil, status: "released", episodes: 12, episodesAired: 12,
            airedOn: date, releasedOn: date
        )
    }

    private func link(_ source: Int, _ target: Int, _ relation: String) -> AnimeFranchiseLinkREST {
        AnimeFranchiseLinkREST(sourceId: source, targetId: target, relation: relation)
    }
}

private func franchiseResponse(_ request: URLRequest, status: Int = 200) -> HTTPURLResponse {
    HTTPURLResponse(
        url: request.url!, statusCode: status, httpVersion: nil,
        headerFields: ["Content-Type": "application/json"]
    )!
}

private final class FranchiseRequestLog: @unchecked Sendable {
    private let lock = NSLock()
    private var recorded: [(method: String, path: String)] = []

    func record(_ request: URLRequest) {
        lock.lock()
        recorded.append((request.httpMethod ?? "", request.url?.path ?? ""))
        lock.unlock()
    }

    func entries() -> [(method: String, path: String)] {
        lock.lock()
        defer { lock.unlock() }
        return recorded
    }
}

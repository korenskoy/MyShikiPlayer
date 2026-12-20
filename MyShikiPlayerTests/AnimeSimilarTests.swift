//
//  AnimeSimilarTests.swift
//  MyShikiPlayerTests
//

import XCTest
@testable import MyShikiPlayer

@MainActor
final class AnimeSimilarTests: XCTestCase {
    private let animeId = 808_808
    private let testConfig = ShikimoriConfiguration.testing(apiBaseURL: URL(string: "https://api.test")!)

    func testRESTClientRequestsSimilarEndpoint() async throws {
        let log = RequestLog()
        let payload = makeItemsData([2, 3])
        let session = MockURLSession.make { request in
            log.record(request)
            return (httpResponse(request), payload)
        }
        let client = ShikimoriRESTClient(configuration: testConfig, session: session)

        let items = try await client.animeSimilar(id: 77)

        XCTAssertEqual(items.map(\.id), [2, 3])
        let requests = log.entries()
        XCTAssertEqual(requests.count, 1)
        XCTAssertEqual(requests.first?.method, "GET")
        XCTAssertEqual(requests.first?.path, "/api/animes/77/similar")
    }

    func testSimilarExcludesCurrentDuplicatesAndFranchiseKeepingOrder() async throws {
        try await withSnapshot(
            similarIds: [animeId, 20, 30, 20, 40, 50, 30],
            franchiseIds: [40],
            genreIds: [999, 888]
        ) { snapshot, log in
            XCTAssertEqual(snapshot.related.map(\.id), [20, 30, 50])
            XCTAssertEqual(snapshot.relatedSource, .similar)
            XCTAssertEqual(snapshot.franchiseItems.map(\.id), [40])
            let requests = log.entries()
            XCTAssertTrue(requests.contains { $0.path == "/api/animes/\(self.animeId)/similar" })
            XCTAssertFalse(requests.contains { $0.path == "/api/animes" && $0.query.contains("genre=10") })
        }
    }

    func testLargeResponseIsLimitedAfterExcludingDuplicatesAndFranchise() async throws {
        try await withSnapshot(similarIds: [animeId, 40, 1, 1] + Array(2...234)) { snapshot, _ in
            XCTAssertEqual(snapshot.related.map(\.id), Array(1...10))
            XCTAssertEqual(snapshot.relatedSource, .similar)
        }
    }

    func testEmptySimilarFallsBackToGenreWithExclusions() async throws {
        try await assertGenreFallback(similarIds: [], similarStatus: 200)
    }

    func testSimilarErrorFallsBackToGenre() async throws {
        try await assertGenreFallback(similarIds: [20, 30], similarStatus: 500)
    }

    func testFullyFilteredSimilarFallsBackToGenre() async throws {
        try await assertGenreFallback(similarIds: [animeId, 40, 40], similarStatus: 200)
    }

    func testOldSnapshotWithoutRelatedSourceDecodesAsGenre() throws {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let detail = try decoder.decode(AnimeDetail.self, from: makeDetailData(animeId: animeId))
        let legacyItems = try decoder.decode([AnimeListItem].self, from: makeItemsData([animeId, 20, 40, 20]))
        let snapshot = AnimeDetailRepo.Snapshot(
            detail: detail, stats: nil, kodikCatalog: [], screenshots: [], videos: [],
            related: legacyItems, franchiseItems: [legacyItems[2]], relatedSource: .similar
        )
        let encoded = try JSONEncoder().encode(snapshot)
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        object.removeValue(forKey: "relatedSource")
        let legacy = try JSONSerialization.data(withJSONObject: object)

        let decoded = try JSONDecoder().decode(AnimeDetailRepo.Snapshot.self, from: legacy)

        XCTAssertEqual(decoded.relatedSource, .genre)
        XCTAssertEqual(decoded.related.map(\.id), [20])
    }

    func testViewModelReflectsRelatedSourceAndTitle() async throws {
        let item = try JSONDecoder().decode([AnimeListItem].self, from: makeItemsData([20])).first
        let detailDecoder = JSONDecoder()
        detailDecoder.keyDecodingStrategy = .convertFromSnakeCase
        let detail = try detailDecoder.decode(AnimeDetail.self, from: makeDetailData(animeId: animeId))

        for source in [AnimeDetailRepo.RelatedSource.similar, .genre] {
            let snapshot = AnimeDetailRepo.Snapshot(
                detail: detail, stats: nil, kodikCatalog: [], screenshots: [], videos: [],
                related: item.map { [$0] } ?? [], franchiseItems: [], relatedSource: source
            )
            let vm = AnimeDetailsViewModel(
                shikimoriId: animeId,
                configuration: testConfig,
                currentUserId: nil,
                repository: SimilarStubRepository(storedSnapshot: snapshot)
            )
            await vm.load()
            XCTAssertEqual(vm.relatedSource, source)
            XCTAssertEqual(vm.relatedSectionTitle, source == .similar ? "Похожее" : "В том же жанре")
        }
    }

    // MARK: - Helpers

    private func assertGenreFallback(similarIds: [Int], similarStatus: Int) async throws {
        let genreIds = [animeId, 20, 30, 20, 40, 50]
        try await withSnapshot(
            similarStatus: similarStatus,
            similarIds: similarIds,
            franchiseIds: [40],
            genreIds: genreIds
        ) { snapshot, log in
            XCTAssertEqual(snapshot.related.map(\.id), [20, 30, 50])
            XCTAssertEqual(snapshot.relatedSource, .genre)
            let requests = log.entries()
            XCTAssertTrue(requests.contains { $0.path == "/api/animes/\(self.animeId)/similar" })
            XCTAssertTrue(requests.contains { $0.path == "/api/animes" && $0.query.contains("genre=10") })
        }
    }

    private func withSnapshot(
        similarStatus: Int = 200,
        similarIds: [Int],
        franchiseIds: [Int] = [40],
        genreIds: [Int] = [],
        check: (AnimeDetailRepo.Snapshot, RequestLog) throws -> Void
    ) async throws {
        let filename = "test-similar-\(UUID().uuidString).json"
        defer { DiskBackup.remove(filename: filename) }
        let id = animeId
        let log = RequestLog()
        let detailPayload = makeDetailData(animeId: id)
        let similarPayload = similarStatus == 200 ? makeItemsData(similarIds) : Data("{}".utf8)
        let franchisePayload = makeItemsData(franchiseIds)
        let genrePayload = makeItemsData(genreIds)
        let session = MockURLSession.make { request in
            log.record(request)
            let path = request.url?.path ?? ""
            let query = request.url?.query ?? ""
            switch path {
            case "/api/animes/\(id)":
                return (httpResponse(request), detailPayload)
            case "/api/animes/\(id)/similar":
                return (httpResponse(request, status: similarStatus), similarPayload)
            case "/api/animes/\(id)/screenshots", "/api/animes/\(id)/videos":
                return (httpResponse(request), Data("[]".utf8))
            case "/api/animes":
                if query.contains("franchise=") {
                    return (httpResponse(request), franchisePayload)
                }
                if query.contains("genre=10") {
                    return (httpResponse(request), genrePayload)
                }
                return (httpResponse(request), Data("[]".utf8))
            default:
                return (httpResponse(request, status: 404), Data("{}".utf8))
            }
        }
        let repo = AnimeDetailRepo(session: session, diskFilename: filename, kodikToken: { nil })
        let snapshot = try await repo.snapshot(
            id: id,
            configuration: testConfig,
            kodikClient: KodikClient(session: session),
            forceRefresh: true
        )
        try check(snapshot, log)
    }
}

private func httpResponse(_ request: URLRequest, status: Int = 200) -> HTTPURLResponse {
    HTTPURLResponse(
        url: request.url!,
        statusCode: status,
        httpVersion: nil,
        headerFields: ["Content-Type": "application/json"]
    )!
}

private func makeDetailData(animeId: Int) -> Data {
    Data("""
    {"id":\(animeId),"name":"Title","russian":"Тайтл","status":"released",
    "episodes":12,"episodes_aired":12,"franchise":"franchise-1",
    "genres":[{"id":10,"name":"Action","russian":"Экшен"}]}
    """.utf8)
}

private func makeItemsData(_ ids: [Int]) -> Data {
    let items = ids.map { id in
        let image = "https://img.test/\(id).jpg"
        return """
        {"id":\(id),"name":"Item \(id)","russian":"Тайтл \(id)",
        "image":{"original":"\(image)","preview":"\(image)","x96":"\(image)","x48":"\(image)"}}
        """
    }
    return Data(("[" + items.joined(separator: ",") + "]").utf8)
}

private struct LoggedRequest {
    let method: String
    let path: String
    let query: String
}

private final class RequestLog: @unchecked Sendable {
    private let lock = NSLock()
    private var recorded: [LoggedRequest] = []

    func record(_ request: URLRequest) {
        lock.lock()
        recorded.append(LoggedRequest(
            method: request.httpMethod ?? "",
            path: request.url?.path ?? "",
            query: request.url?.query ?? ""
        ))
        lock.unlock()
    }

    func entries() -> [LoggedRequest] {
        lock.lock()
        defer { lock.unlock() }
        return recorded
    }
}

@MainActor
private final class SimilarStubRepository: AnimeDetailsRepository {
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

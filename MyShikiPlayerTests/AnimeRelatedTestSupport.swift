import XCTest
@testable import MyShikiPlayer

func relatedHTTPResponse(_ request: URLRequest, status: Int = 200) -> HTTPURLResponse {
    HTTPURLResponse(
        url: request.url!,
        statusCode: status,
        httpVersion: nil,
        headerFields: ["Content-Type": "application/json"]
    )!
}

func makeDetailData(animeId: Int, franchise: String? = "franchise-1", source: String? = nil) -> Data {
    let franchiseValue = franchise.map { "\"\($0)\"" } ?? "null"
    let sourceValue = source.map { "\"\($0)\"" } ?? "null"
    return Data("""
    {"id":\(animeId),"name":"Title","russian":"Тайтл","status":"released",
    "episodes":12,"episodes_aired":12,"franchise":\(franchiseValue),"source":\(sourceValue),
    "genres":[{"id":10,"name":"Action","russian":"Экшен"}]}
    """.utf8)
}

func makeItemsData(_ ids: [Int], airedOn: [Int: String] = [:]) -> Data {
    let items = ids.map { id in
        let image = "https://img.test/\(id).jpg"
        let aired = airedOn[id].map { "\"\($0)\"" } ?? "null"
        return """
        {"id":\(id),"name":"Item \(id)","russian":"Тайтл \(id)","aired_on":\(aired),
        "image":{"original":"\(image)","preview":"\(image)","x96":"\(image)","x48":"\(image)"}}
        """
    }
    return Data(("[" + items.joined(separator: ",") + "]").utf8)
}

func makeRelatedPayload(_ entries: [String]) -> Data {
    Data(("[" + entries.joined(separator: ",") + "]").utf8)
}

func relatedAnime(
    _ id: Int,
    relation: String,
    relationRussian: String? = nil
) -> String {
    let russian = relationRussian.map { "\"\($0)\"" } ?? "null"
    let image = "https://img.test/\(id).jpg"
    return """
    {"relation":"\(relation)","relation_russian":\(russian),
    "anime":{"id":\(id),"name":"Item \(id)","russian":"Тайтл \(id)",
    "image":{"original":"\(image)","preview":"\(image)","x96":"\(image)","x48":"\(image)"}},
    "manga":null}
    """
}

func relatedManga(
    _ id: Int,
    relation: String,
    relationRussian: String? = nil,
    name: String,
    russian: String,
    url: String,
    kind: String = "manga"
) -> String {
    let relationRussianValue = relationRussian.map { "\"\($0)\"" } ?? "null"
    return """
    {"relation":"\(relation)","relation_russian":\(relationRussianValue),"anime":null,
    "manga":{"id":\(id),"name":"\(name)","russian":"\(russian)",
    "kind":"\(kind)","url":"\(url)"}}
    """
}

struct RelatedLoggedRequest {
    let method: String
    let path: String
    let query: String
}

final class RelatedRequestLog: @unchecked Sendable {
    private let lock = NSLock()
    private var recorded: [RelatedLoggedRequest] = []

    func record(_ request: URLRequest) {
        lock.lock()
        recorded.append(RelatedLoggedRequest(
            method: request.httpMethod ?? "",
            path: request.url?.path ?? "",
            query: request.url?.query ?? ""
        ))
        lock.unlock()
    }

    func entries() -> [RelatedLoggedRequest] {
        lock.lock()
        defer { lock.unlock() }
        return recorded
    }
}

final class RelatedStatusBox: @unchecked Sendable {
    private let lock = NSLock()
    private var status = 200

    func get() -> Int {
        lock.lock()
        defer { lock.unlock() }
        return status
    }

    func set(_ value: Int) {
        lock.lock()
        status = value
        lock.unlock()
    }
}

@MainActor
final class RelatedStubRepository: AnimeDetailsRepository {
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

extension AnimeRelatedTests {
    func makeSession(
        log: RelatedRequestLog,
        id: Int,
        detailPayload: Data,
        relatedStatus: Int = 200,
        relatedPayload: Data = Data("[]".utf8),
        franchisePayload: Data = Data("[]".utf8),
        similarPayload: Data = Data("[]".utf8),
        genrePayload: Data = Data("[]".utf8),
        relatedStatusProvider: (@Sendable () -> Int)? = nil
    ) -> URLSession {
        MockURLSession.make { request in
            log.record(request)
            let path = request.url?.path ?? ""
            let query = request.url?.query ?? ""
            let resolvedRelatedStatus = relatedStatusProvider?() ?? relatedStatus
            switch path {
            case "/api/animes/\(id)":
                return (relatedHTTPResponse(request), detailPayload)
            case "/api/animes/\(id)/related":
                let payload = resolvedRelatedStatus == 200 ? relatedPayload : Data("{}".utf8)
                return (relatedHTTPResponse(request, status: resolvedRelatedStatus), payload)
            case "/api/animes/\(id)/similar":
                return (relatedHTTPResponse(request), similarPayload)
            case "/api/animes/\(id)/screenshots", "/api/animes/\(id)/videos":
                return (relatedHTTPResponse(request), Data("[]".utf8))
            case "/api/animes":
                if query.contains("franchise=") {
                    return (relatedHTTPResponse(request), franchisePayload)
                }
                if query.contains("genre=") {
                    return (relatedHTTPResponse(request), genrePayload)
                }
                return (relatedHTTPResponse(request), Data("[]".utf8))
            default:
                return (relatedHTTPResponse(request, status: 404), Data("{}".utf8))
            }
        }
    }

    func mixedRelations(animeId: Int) -> Data {
        return makeRelatedPayload([
            relatedAnime(20, relation: "Sequel"),
            relatedAnime(10, relation: "Prequel"),
            relatedAnime(40, relation: "Side Story"),
            relatedAnime(10, relation: "Sequel"),
            relatedAnime(animeId, relation: "Sequel"),
            relatedAnime(50, relation: "Spin-off"),
            relatedManga(
                animeId, relation: "Adaptation", name: "Source Manga", russian: "Манга-источник",
                url: "https://evil.example/manga/\(animeId)"
            ),
            relatedManga(
                animeId, relation: "Sequel", name: "Duplicate Manga", russian: "Дубль",
                url: "https://evil.example/manga/duplicate"
            ),
            relatedManga(
                60, relation: "Adaptation", name: "Manga 60", russian: "Манга 60",
                url: "https://evil.example/manga/60"
            ),
        ])
    }
}

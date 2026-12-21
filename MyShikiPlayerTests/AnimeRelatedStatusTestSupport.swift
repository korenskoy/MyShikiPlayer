import XCTest
@testable import MyShikiPlayer

func relatedStatusHTTPResponse(_ request: URLRequest, status: Int = 200) -> HTTPURLResponse {
    HTTPURLResponse(
        url: request.url!,
        statusCode: status,
        httpVersion: nil,
        headerFields: ["Content-Type": "application/json"]
    )!
}

func makeRelatedStatusSnapshot(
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

func makeItemsJSON(_ ids: [Int]) -> Data {
    let items = ids.map { id in
        let image = "https://img.test/\(id).jpg"
        return """
        {"id":\(id),"name":"Item \(id)","russian":"Тайтл \(id)",
        "image":{"original":"\(image)","preview":"\(image)","x96":"\(image)","x48":"\(image)"}}
        """
    }
    return Data(("[" + items.joined(separator: ",") + "]").utf8)
}

struct RelatedStatusLoggedRequest {
    let method: String
    let path: String
    let query: [String: String]
    let body: Data
}

final class RelatedStatusRequestLog: @unchecked Sendable {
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
final class RelatedStatusMutationMock: UserRateMutating {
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
        entry: NewUserRate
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
final class RelatedStatusStubRepository: AnimeDetailsRepository {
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

extension AnimeRelatedStatusTests {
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
}

//
//  FilterCatalogTests.swift
//  MyShikiPlayerTests
//

import XCTest
@testable import MyShikiPlayer

@MainActor
final class FilterCatalogTests: XCTestCase {
    @MainActor
    private struct TestFiles {
        let genres = "test-filter-catalog-genres-\(UUID().uuidString).json"
        let studios = "test-filter-catalog-studios-\(UUID().uuidString).json"
        let genresV2 = "test-filter-catalog-genres-v2-\(UUID().uuidString).json"

        func catalog(session: URLSession, v2File: String? = nil) -> FilterCatalog {
            FilterCatalog(
                session: session,
                throttler: RequestThrottler(minInterval: 0),
                genresDiskFilename: genres,
                studiosDiskFilename: studios,
                genresV2DiskFilename: v2File ?? genresV2
            )
        }

        func remove() {
            DiskBackup.remove(filename: genres)
            DiskBackup.remove(filename: studios)
            DiskBackup.remove(filename: genresV2)
        }
    }

    private func waitUntil(
        timeout: TimeInterval = 3,
        _ condition: @escaping @MainActor () -> Bool
    ) async -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() { return true }
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
        return condition()
    }

    func testLoadsAnimeGenresAndDeduplicatesStudios() async {
        let files = TestFiles()
        defer { files.remove() }
        let session = MockURLSession.make { req in
            req.url?.path == "/api/genres"
                ? filterTestResponse(req, filterTestGenresPayload)
                : filterTestResponse(req, filterTestStudiosPayload)
        }
        let config = ShikimoriConfiguration.testing(apiBaseURL: URL(string: "https://api.test")!)
        let catalog = files.catalog(session: session)

        catalog.loadIfNeeded(configuration: config)
        let finished = await waitUntil {
            !catalog.isLoading && !catalog.genres.isEmpty && !catalog.studios.isEmpty
        }

        XCTAssertTrue(finished)
        XCTAssertEqual(catalog.genres.map(\.id), [1, 3, 4])
        XCTAssertEqual(catalog.genres.first?.name, "Action")
        XCTAssertEqual(catalog.studios.map(\.id), [10, 11])
        XCTAssertFalse(catalog.genresLoadFailed)
        XCTAssertFalse(catalog.studiosLoadFailed)
    }

    func testOfflineStartupUsesPersistedGenresAndStudios() async {
        let files = TestFiles()
        defer { files.remove() }
        let config = ShikimoriConfiguration.testing(apiBaseURL: URL(string: "https://api.test")!)
        let online = MockURLSession.make { req in
            req.url?.path == "/api/genres"
                ? filterTestResponse(req, filterTestGenresPayload)
                : filterTestResponse(req, filterTestStudiosPayload)
        }
        let first = files.catalog(session: online)
        first.loadIfNeeded(configuration: config)
        _ = await waitUntil { !first.isLoading && !first.studios.isEmpty }
        DiskBackup.flushPending()

        let offline = MockURLSession.make { _ in throw URLError(.notConnectedToInternet) }
        let restored = files.catalog(session: offline)
        restored.loadIfNeeded(configuration: config)

        XCTAssertEqual(restored.genres.map(\.id), [1, 3, 4])
        XCTAssertEqual(restored.studios.map(\.id), [10, 11])

        _ = await waitUntil { !restored.isLoading && restored.genresLoadFailed && restored.studiosLoadFailed }
        XCTAssertEqual(restored.genres.map(\.id), [1, 3, 4])
        XCTAssertEqual(restored.studios.map(\.id), [10, 11])
    }

    func testPartialFailurePersistsAndRetriesOnlyFailedCatalog() async {
        let files = TestFiles()
        defer { files.remove() }
        let config = ShikimoriConfiguration.testing(apiBaseURL: URL(string: "https://api.test")!)
        let counter = LockedCounter()
        let session = MockURLSession.make { req in
            let path = req.url?.path ?? ""
            counter.bump(path)
            if path == "/api/studios" { throw URLError(.timedOut) }
            return filterTestResponse(req, filterTestGenresPayload)
        }
        let catalog = files.catalog(session: session)

        catalog.loadIfNeeded(configuration: config)
        _ = await waitUntil {
            !catalog.isLoading && !catalog.genres.isEmpty && catalog.studiosLoadFailed
        }

        XCTAssertEqual(catalog.genres.map(\.id), [1, 3, 4])
        XCTAssertTrue(catalog.studios.isEmpty)
        XCTAssertFalse(catalog.genresLoadFailed)
        XCTAssertTrue(catalog.studiosLoadFailed)
        XCTAssertEqual(counter.count("/api/genres"), 1)
        XCTAssertEqual(counter.count("/api/studios"), 1)

        session.mshpMockHandler = { req in
            let path = req.url?.path ?? ""
            counter.bump(path)
            return filterTestResponse(req, filterTestStudiosPayload)
        }
        catalog.retryFailed()
        _ = await waitUntil { !catalog.isLoading && !catalog.studios.isEmpty }

        XCTAssertEqual(catalog.studios.map(\.id), [10, 11])
        XCTAssertFalse(catalog.studiosLoadFailed)
        XCTAssertEqual(counter.count("/api/genres"), 1)
        XCTAssertEqual(counter.count("/api/studios"), 2)

        catalog.loadIfNeeded(configuration: config)
        try? await Task.sleep(nanoseconds: 80_000_000)
        XCTAssertEqual(counter.count("/api/genres"), 1)
        XCTAssertEqual(counter.count("/api/studios"), 2)
    }

    func testPartialFailurePersistsSuccessfulCatalogSeparately() async {
        let files = TestFiles()
        defer { files.remove() }
        let config = ShikimoriConfiguration.testing(apiBaseURL: URL(string: "https://api.test")!)
        let partial = MockURLSession.make { req in
            if req.url?.path == "/api/studios" { throw URLError(.timedOut) }
            return filterTestResponse(req, filterTestGenresPayload)
        }
        let first = files.catalog(session: partial)
        first.loadIfNeeded(configuration: config)
        _ = await waitUntil { !first.isLoading && !first.genres.isEmpty && first.studiosLoadFailed }
        DiskBackup.flushPending()

        let offline = MockURLSession.make { _ in throw URLError(.notConnectedToInternet) }
        let restored = files.catalog(session: offline)
        restored.loadIfNeeded(configuration: config)
        XCTAssertEqual(restored.genres.map(\.id), [1, 3, 4])
        XCTAssertTrue(restored.studios.isEmpty)
        _ = await waitUntil { !restored.isLoading && restored.genresLoadFailed && restored.studiosLoadFailed }
        XCTAssertEqual(restored.genres.map(\.id), [1, 3, 4])
        XCTAssertTrue(restored.studios.isEmpty)
    }
}

// MARK: - Loading and domain changes

extension FilterCatalogTests {
    func testConcurrentLoadsDoNotDuplicateRequests() async {
        let files = TestFiles()
        defer { files.remove() }
        let config = ShikimoriConfiguration.testing(apiBaseURL: URL(string: "https://api.test")!)
        let counter = LockedCounter()
        let session = MockURLSession.make { req in
            let path = req.url?.path ?? ""
            counter.bump(path)
            return filterTestResponse(req, path == "/api/genres" ? filterTestGenresPayload : filterTestStudiosPayload)
        }
        let catalog = files.catalog(session: session)

        catalog.loadIfNeeded(configuration: config)
        catalog.loadIfNeeded(configuration: config)
        catalog.loadIfNeeded(configuration: config)
        _ = await waitUntil { !catalog.isLoading && !catalog.genres.isEmpty && !catalog.studios.isEmpty }

        XCTAssertEqual(counter.count("/api/genres"), 1)
        XCTAssertEqual(counter.count("/api/studios"), 1)
    }

    private func genreSession() -> URLSession {
        MockURLSession.make { req in
            switch req.url?.path {
            case "/api/genres":
                return filterTestResponse(req, filterTestGenresPayload)
            case "/api/studios":
                return filterTestResponse(req, filterTestStudiosPayload)
            case "/api/graphql":
                return filterTestResponse(req, filterTestGenresV2Envelope)
            default:
                return filterTestResponse(req, Data())
            }
        }
    }

    func testLoadsGenresV2FromGraphQLAndFallsBackToLegacyRESTWhenUnavailable() async {
        let files = TestFiles()
        defer { files.remove() }
        let config = ShikimoriConfiguration.testing(apiBaseURL: URL(string: "https://api.test")!)
        let session = genreSession()
        let catalog = files.catalog(session: session)

        catalog.loadIfNeeded(configuration: config)
        let loaded = await waitUntil {
            !catalog.isLoading && !catalog.genres.isEmpty && !catalog.genresV2.isEmpty && !catalog.studios.isEmpty
        }

        XCTAssertTrue(loaded)
        XCTAssertEqual(catalog.genres.map(\.id), [1, 3, 4])
        XCTAssertEqual(catalog.genresV2.map(\.id), ["1", "14", "20"])
        XCTAssertEqual(catalog.genresV2.map(\.category), [.genre, .theme, .demographic])
        XCTAssertFalse(catalog.genresV2LoadFailed)
        XCTAssertTrue(ShikimoriGraphQLQueries.genresV2.contains("genres(entryType: Anime)"))

        let fallbackV2File = "test-filter-catalog-genres-v2-fallback-\(UUID().uuidString).json"
        defer { DiskBackup.remove(filename: fallbackV2File) }
        let fallbackSession = MockURLSession.make { req in
            if req.url?.path == "/api/graphql" { throw URLError(.timedOut) }
            return filterTestResponse(
                req,
                req.url?.path == "/api/genres" ? filterTestGenresPayload : filterTestStudiosPayload
            )
        }
        let fallback = files.catalog(session: fallbackSession, v2File: fallbackV2File)
        fallback.loadIfNeeded(configuration: config)
        let settled = await waitUntil {
            !fallback.isLoading && !fallback.genres.isEmpty && fallback.genresV2LoadFailed && !fallback.studios.isEmpty
        }

        XCTAssertTrue(settled)
        XCTAssertTrue(fallback.genresV2.isEmpty)
        XCTAssertEqual(fallback.genres.map(\.id), [1, 3, 4])
        XCTAssertFalse(fallback.genresLoadFailed)
    }

    func testDomainSwitchClearsOtherDomainAndIgnoresStaleResponse() async {
        let files = TestFiles()
        defer { files.remove() }
        let oldGenres = Data(#"[{"id":101,"name":"Old genre","entry_type":"anime"}]"#.utf8)
        let oldStudios = Data(#"[{"id":201,"name":"Old studio"}]"#.utf8)
        let newGenres = Data(#"[{"id":1,"name":"New genre","entry_type":"anime"}]"#.utf8)
        let newStudios = Data(#"[{"id":10,"name":"New studio"}]"#.utf8)
        let started = expectation(description: "old genres started")
        let gate = DispatchSemaphore(value: 0)
        let session = MockURLSession.make { req in
            let host = req.url?.host
            if host == "old.test" {
                if req.url?.path == "/api/genres" {
                    started.fulfill()
                    _ = gate.wait(timeout: .now() + 3)
                    return filterTestResponse(req, oldGenres)
                }
                return filterTestResponse(req, oldStudios)
            }
            return filterTestResponse(req, req.url?.path == "/api/genres" ? newGenres : newStudios)
        }
        defer {
            gate.signal()
            session.mshpMockHandler = nil
        }
        let oldConfig = ShikimoriConfiguration.testing(apiBaseURL: URL(string: "https://old.test")!)
        let newConfig = ShikimoriConfiguration.testing(apiBaseURL: URL(string: "https://new.test")!)
        let catalog = files.catalog(session: session)

        catalog.loadIfNeeded(configuration: oldConfig)
        await fulfillment(of: [started], timeout: 2)
        catalog.loadIfNeeded(configuration: newConfig)
        XCTAssertTrue(catalog.genres.isEmpty)
        XCTAssertTrue(catalog.studios.isEmpty)

        _ = await waitUntil {
            !catalog.isLoading && catalog.genres.map(\.id) == [1] && catalog.studios.map(\.id) == [10]
        }
        gate.signal()
        try? await Task.sleep(nanoseconds: 120_000_000)

        XCTAssertEqual(catalog.genres.map(\.id), [1])
        XCTAssertEqual(catalog.studios.map(\.id), [10])
    }
}

private let filterTestGenresPayload = Data("""
[
  {"id":1,"name":"Action","russian":"Экшен","entry_type":"anime"},
  {"id":2,"name":"Manga genre","entry_type":"manga"},
  {"id":3,"name":"Comedy","russian":"Комедия","entry_type":"anime"},
  {"id":1,"name":"Action duplicate","entry_type":"anime"},
  {"id":4,"name":"No type"}
]
""".utf8)

private let filterTestGenresV2Envelope = Data("""
{"data":{"genres":[
  {"id":"1","name":"Action","russian":"Экшен","kind":"genre"},
  {"id":"14","name":"Horror","russian":"Ужасы","kind":"theme"},
  {"id":"20","name":"Seinen","russian":"Сэйнэн","kind":"demographic"},
  {"id":"1","name":"Action duplicate","russian":"Дубль","kind":"genre"}
]}}
""".utf8)

private let filterTestStudiosPayload = Data("""
[
  {"id":10,"name":"Studio A"},
  {"id":11,"name":"Studio B"},
  {"id":10,"name":"Studio A duplicate"}
]
""".utf8)

private func filterTestResponse(
    _ request: URLRequest,
    _ body: Data,
    status: Int = 200
) -> (HTTPURLResponse, Data) {
    let response = HTTPURLResponse(
        url: request.url!,
        statusCode: status,
        httpVersion: nil,
        headerFields: ["Content-Type": "application/json"]
    )!
    return (response, body)
}

private final class LockedCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var counts: [String: Int] = [:]

    func bump(_ key: String) {
        lock.lock()
        defer { lock.unlock() }
        counts[key, default: 0] += 1
    }

    func count(_ key: String) -> Int {
        lock.lock()
        defer { lock.unlock() }
        return counts[key, default: 0]
    }
}

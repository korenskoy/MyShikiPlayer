//
//  FilterCatalogTests.swift
//  MyShikiPlayerTests
//

import XCTest
@testable import MyShikiPlayer

@MainActor
final class FilterCatalogTests: XCTestCase {
    private func makeFiles() -> (genres: String, studios: String) {
        let suffix = UUID().uuidString
        return (
            "test-filter-catalog-genres-\(suffix).json",
            "test-filter-catalog-studios-\(suffix).json"
        )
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
        let files = makeFiles()
        defer {
            DiskBackup.remove(filename: files.genres)
            DiskBackup.remove(filename: files.studios)
        }
        let session = MockURLSession.make { req in
            req.url?.path == "/api/genres"
                ? filterTestResponse(req, filterTestGenresPayload)
                : filterTestResponse(req, filterTestStudiosPayload)
        }
        let config = ShikimoriConfiguration.testing(apiBaseURL: URL(string: "https://api.test")!)
        let catalog = FilterCatalog(
            session: session,
            genresDiskFilename: files.genres,
            studiosDiskFilename: files.studios
        )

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
        let files = makeFiles()
        defer {
            DiskBackup.remove(filename: files.genres)
            DiskBackup.remove(filename: files.studios)
        }
        let config = ShikimoriConfiguration.testing(apiBaseURL: URL(string: "https://api.test")!)
        let online = MockURLSession.make { req in
            req.url?.path == "/api/genres"
                ? filterTestResponse(req, filterTestGenresPayload)
                : filterTestResponse(req, filterTestStudiosPayload)
        }
        let first = FilterCatalog(
            session: online,
            genresDiskFilename: files.genres,
            studiosDiskFilename: files.studios
        )
        first.loadIfNeeded(configuration: config)
        _ = await waitUntil { !first.isLoading && !first.studios.isEmpty }
        DiskBackup.flushPending()

        let offline = MockURLSession.make { _ in throw URLError(.notConnectedToInternet) }
        let restored = FilterCatalog(
            session: offline,
            genresDiskFilename: files.genres,
            studiosDiskFilename: files.studios
        )
        restored.loadIfNeeded(configuration: config)

        XCTAssertEqual(restored.genres.map(\.id), [1, 3, 4])
        XCTAssertEqual(restored.studios.map(\.id), [10, 11])

        _ = await waitUntil { !restored.isLoading && restored.genresLoadFailed && restored.studiosLoadFailed }
        XCTAssertEqual(restored.genres.map(\.id), [1, 3, 4])
        XCTAssertEqual(restored.studios.map(\.id), [10, 11])
    }

    func testPartialFailurePersistsAndRetriesOnlyFailedCatalog() async {
        let files = makeFiles()
        defer {
            DiskBackup.remove(filename: files.genres)
            DiskBackup.remove(filename: files.studios)
        }
        let config = ShikimoriConfiguration.testing(apiBaseURL: URL(string: "https://api.test")!)
        let counter = LockedCounter()
        let session = MockURLSession.make { req in
            let path = req.url?.path ?? ""
            counter.bump(path)
            if path == "/api/studios" { throw URLError(.timedOut) }
            return filterTestResponse(req, filterTestGenresPayload)
        }
        let catalog = FilterCatalog(
            session: session,
            genresDiskFilename: files.genres,
            studiosDiskFilename: files.studios
        )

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
        let files = makeFiles()
        defer {
            DiskBackup.remove(filename: files.genres)
            DiskBackup.remove(filename: files.studios)
        }
        let config = ShikimoriConfiguration.testing(apiBaseURL: URL(string: "https://api.test")!)
        let partial = MockURLSession.make { req in
            if req.url?.path == "/api/studios" { throw URLError(.timedOut) }
            return filterTestResponse(req, filterTestGenresPayload)
        }
        let first = FilterCatalog(
            session: partial,
            genresDiskFilename: files.genres,
            studiosDiskFilename: files.studios
        )
        first.loadIfNeeded(configuration: config)
        _ = await waitUntil { !first.isLoading && !first.genres.isEmpty && first.studiosLoadFailed }
        DiskBackup.flushPending()

        let offline = MockURLSession.make { _ in throw URLError(.notConnectedToInternet) }
        let restored = FilterCatalog(
            session: offline,
            genresDiskFilename: files.genres,
            studiosDiskFilename: files.studios
        )
        restored.loadIfNeeded(configuration: config)
        XCTAssertEqual(restored.genres.map(\.id), [1, 3, 4])
        XCTAssertTrue(restored.studios.isEmpty)
        _ = await waitUntil { !restored.isLoading && restored.genresLoadFailed && restored.studiosLoadFailed }
        XCTAssertEqual(restored.genres.map(\.id), [1, 3, 4])
        XCTAssertTrue(restored.studios.isEmpty)
    }

    func testConcurrentLoadsDoNotDuplicateRequests() async {
        let files = makeFiles()
        defer {
            DiskBackup.remove(filename: files.genres)
            DiskBackup.remove(filename: files.studios)
        }
        let config = ShikimoriConfiguration.testing(apiBaseURL: URL(string: "https://api.test")!)
        let counter = LockedCounter()
        let session = MockURLSession.make { req in
            let path = req.url?.path ?? ""
            counter.bump(path)
            return filterTestResponse(req, path == "/api/genres" ? filterTestGenresPayload : filterTestStudiosPayload)
        }
        let catalog = FilterCatalog(
            session: session,
            genresDiskFilename: files.genres,
            studiosDiskFilename: files.studios
        )

        catalog.loadIfNeeded(configuration: config)
        catalog.loadIfNeeded(configuration: config)
        catalog.loadIfNeeded(configuration: config)
        _ = await waitUntil { !catalog.isLoading && !catalog.genres.isEmpty && !catalog.studios.isEmpty }

        XCTAssertEqual(counter.count("/api/genres"), 1)
        XCTAssertEqual(counter.count("/api/studios"), 1)
    }

    func testLoadsGenresV2FromGraphQLAndFallsBackToLegacyRESTWhenUnavailable() async {
        let files = makeFiles()
        let genresV2File = "test-filter-catalog-genres-v2-\(UUID().uuidString).json"
        defer {
            DiskBackup.remove(filename: files.genres)
            DiskBackup.remove(filename: files.studios)
            DiskBackup.remove(filename: genresV2File)
        }
        let config = ShikimoriConfiguration.testing(apiBaseURL: URL(string: "https://api.test")!)
        let session = MockURLSession.make { req in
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
        let catalog = FilterCatalog(
            session: session,
            genresDiskFilename: files.genres,
            studiosDiskFilename: files.studios,
            genresV2DiskFilename: genresV2File
        )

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
        let fallback = FilterCatalog(
            session: fallbackSession,
            genresDiskFilename: files.genres,
            studiosDiskFilename: files.studios,
            genresV2DiskFilename: fallbackV2File
        )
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
        let files = makeFiles()
        defer {
            DiskBackup.remove(filename: files.genres)
            DiskBackup.remove(filename: files.studios)
        }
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
        let catalog = FilterCatalog(
            session: session,
            genresDiskFilename: files.genres,
            studiosDiskFilename: files.studios
        )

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

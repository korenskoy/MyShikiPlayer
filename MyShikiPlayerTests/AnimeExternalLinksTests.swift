//
//  AnimeExternalLinksTests.swift
//  MyShikiPlayerTests
//

import XCTest
@testable import MyShikiPlayer

@MainActor
final class AnimeExternalLinksTests: XCTestCase {
    private let configuration = ShikimoriConfiguration.testing(apiBaseURL: URL(string: "https://api.test")!)

    func testRESTClientRequestsExternalLinksEndpointOnly() async throws {
        let log = ExternalLinksLog(
            payload: externalLinksPayload("official_site", "http://www.cowboy-bebop.net/", 77)
        )
        let session = MockURLSession.make { request in
            log.record(request)
            return (externalLinksResponse(request), log.payload)
        }
        let client = ShikimoriRESTClient(configuration: configuration, session: session)

        let items = try await client.animeExternalLinks(id: 77)

        XCTAssertEqual(items.count, 1)
        XCTAssertEqual(items[0].kind, "official_site")
        XCTAssertEqual(items[0].url, "http://www.cowboy-bebop.net/")
        XCTAssertEqual(items[0].entryId, 77)
        XCTAssertEqual(items[0].entryType, "Anime")
        let requests = log.entries()
        XCTAssertEqual(requests.count, 1)
        XCTAssertEqual(requests.first?.method, "GET")
        XCTAssertEqual(requests.first?.host, "api.test")
        XCTAssertEqual(requests.first?.path, "/api/animes/77/external_links")
    }

    func testBuilderDeduplicatesKeepsWikiLanguagesAndRejectsUnsafeURLs() {
        let entries: [AnimeExternalLinkREST] = [
            ("wikipedia", "https://ru.wikipedia.org/wiki/Test"),
            ("wikipedia", "https://en.wikipedia.org/wiki/Test"),
            ("wikipedia", " https://ru.wikipedia.org/wiki/Test/ "),
            ("official_site", "http://www.cowboy-bebop.net/"),
            ("official_site", "http://www.cowboy-bebop.net"),
            ("myanimelist", "https://user:pass@example.com/anime"),
            ("myanimelist", "https://example.com:8443/anime"),
            ("myanimelist", "http://localhost/anime"),
            ("myanimelist", "http://127.0.0.1/anime"),
            ("myanimelist", "http://192.168.1.5/anime"),
            ("myanimelist", "http://10.0.0.1/anime"),
            ("myanimelist", "http://[::1]/anime"),
            ("myanimelist", "http://printer.local/anime"),
            ("myanimelist", "http://printer/anime"),
            ("myanimelist", "http://127.1/anime"),
            ("myanimelist", "http://[::ffff:127.0.0.1]/anime"),
            ("myanimelist", "ftp://example.com/anime"),
            ("myanimelist", "javascript:alert(1)"),
        ].enumerated().map { index, item in
            AnimeExternalLinkREST(
                id: index, kind: item.0, url: item.1, entryId: 77, entryType: "Anime"
            )
        }

        let links = AnimeExternalLinksBuilder.build(from: entries, animeId: 77)
        XCTAssertTrue(AnimeExternalLinksBuilder.build(from: entries, animeId: 78).isEmpty)

        XCTAssertEqual(links.count, 3)
        XCTAssertEqual(links.map(\.siteName), ["Википедия", "Википедия", "Официальный сайт"])
        XCTAssertEqual(links.map(\.domain), ["ru.wikipedia.org", "en.wikipedia.org", "www.cowboy-bebop.net"])
        XCTAssertEqual(
            links.filter { $0.siteName == "Википедия" }.map(\.url.host),
            ["ru.wikipedia.org", "en.wikipedia.org"]
        )
    }

    func testLoaderLoadsOnDemandCachesEmptyResponseAndRetriesError() async {
        let state = ExternalLinksLog(
            payload: externalLinksPayload("shiki", "https://shikimori.one/animes/77", 77)
        )
        let session = MockURLSession.make { request in
            state.record(request)
            if state.fails { throw URLError(.notConnectedToInternet) }
            return (externalLinksResponse(request), state.payload)
        }
        let loader = AnimeExternalLinksLoader(session: session)

        XCTAssertEqual(loader.state, .idle)
        XCTAssertTrue(state.entries().isEmpty)

        await loader.load(animeId: 77, configuration: configuration)
        XCTAssertEqual(loader.state, .loaded)
        XCTAssertEqual(loader.links.map(\.siteName), ["Shikimori"])
        XCTAssertEqual(state.entries().count, 1)

        await loader.load(animeId: 77, configuration: configuration)
        XCTAssertEqual(state.entries().count, 1)

        state.fails = true
        await loader.load(animeId: 78, configuration: configuration)
        guard case .failed = loader.state else { return XCTFail("Expected failed state") }
        XCTAssertTrue(loader.links.isEmpty)
        XCTAssertEqual(state.entries().count, 2)

        state.fails = false
        state.payload = Data("[]".utf8)
        await loader.retry(animeId: 78, configuration: configuration)
        XCTAssertEqual(loader.state, .loaded)
        XCTAssertTrue(loader.links.isEmpty)
        XCTAssertEqual(state.entries().count, 3)
        XCTAssertEqual(state.entries().last?.path, "/api/animes/78/external_links")
    }

    func testLoaderIgnoresLateResponseFromPreviousTitle() async {
        let started = expectation(description: "First title request started")
        let release = DispatchSemaphore(value: 0)
        let first = externalLinksPayload("official_site", "https://first.example.com/", 100)
        let second = externalLinksPayload("official_site", "https://second.example.org/", 101)
        let session = MockURLSession.make { request in
            if request.url?.path.contains("/100/") == true {
                started.fulfill()
                _ = release.wait(timeout: .now() + 2)
                return (externalLinksResponse(request), first)
            }
            return (externalLinksResponse(request), second)
        }
        let loader = AnimeExternalLinksLoader(session: session)
        let firstTask = Task { await loader.load(animeId: 100, configuration: configuration) }
        await fulfillment(of: [started], timeout: 2)

        let secondTask = Task { await loader.load(animeId: 101, configuration: configuration) }
        await secondTask.value
        XCTAssertEqual(loader.links.map(\.domain), ["second.example.org"])

        release.signal()
        await firstTask.value
        XCTAssertEqual(loader.state, .loaded)
        XCTAssertEqual(loader.links.map(\.domain), ["second.example.org"])
    }
}

private func externalLinksPayload(_ kind: String, _ url: String, _ animeId: Int) -> Data {
    Data("""
    [{"id":1,"kind":"\(kind)","url":"\(url)","entry_id":\(animeId),"entry_type":"Anime"}]
    """.utf8)
}

private func externalLinksResponse(_ request: URLRequest, status: Int = 200) -> HTTPURLResponse {
    HTTPURLResponse(
        url: request.url!, statusCode: status, httpVersion: nil,
        headerFields: ["Content-Type": "application/json"]
    )!
}

private struct ExternalLinksLoggedRequest {
    let method: String
    let host: String
    let path: String
}

private final class ExternalLinksLog: @unchecked Sendable {
    private let lock = NSLock()
    var fails = false
    var payload: Data
    private var recorded: [ExternalLinksLoggedRequest] = []

    init(payload: Data = Data("[]".utf8)) {
        self.payload = payload
    }

    func record(_ request: URLRequest) {
        lock.lock()
        recorded.append(ExternalLinksLoggedRequest(
            method: request.httpMethod ?? "", host: request.url?.host ?? "", path: request.url?.path ?? ""
        ))
        lock.unlock()
    }

    func entries() -> [ExternalLinksLoggedRequest] {
        lock.lock()
        defer { lock.unlock() }
        return recorded
    }
}

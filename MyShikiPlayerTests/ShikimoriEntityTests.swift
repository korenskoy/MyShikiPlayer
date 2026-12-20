//
//  ShikimoriEntityTests.swift
//  MyShikiPlayerTests
//

import XCTest
@testable import MyShikiPlayer

@MainActor
final class ShikimoriEntityTests: XCTestCase {
    private let configuration = ShikimoriConfiguration.testing(
        apiBaseURL: URL(string: "https://api.test")!,
        oauthBaseURL: URL(string: "https://shiki.test")!
    )

    func testRESTClientRequestsCharacterAndPersonAndDecodesWorks() async throws {
        let log = EntityRequestLog()
        let session = MockURLSession.make { request in
            log.record(request)
            switch request.url?.path {
            case "/api/characters/3":
                return (entityResponse(request), Data("""
                {"id":3,"name":"Naruto Uzumaki","russian":"Наруто Узумаки",
                 "url":"https://shikimori.one/characters/3",
                 "animes":[{"id":100,"name":"Naruto","russian":"Наруто"}],
                 "seyu":[{"id":601,"name":"Junko Takeuchi","russian":"Дзюнко Такэути"}]}
                """.utf8))
            case "/api/people/357":
                return (entityResponse(request), Data("""
                {"id":357,"name":"Hayato Date","russian":"Хаято Датэ",
                 "roles":[{"characters":[{"id":3,"name":"Naruto Uzumaki","russian":"Наруто Узумаки"}],
                           "animes":[{"id":100,"name":"Naruto","russian":"Наруто"},
                                     {"id":101,"name":"Shippuden","russian":"Ураганные хроники"}]}],
                 "works":[{"anime":{"id":100,"name":"Naruto","russian":"Наруто"},"role":"Director"},
                          {"manga":{"id":70,"name":"Manga","russian":"Манга","kind":"manga"},"role":"Author"}]}
                """.utf8))
            default:
                return (entityResponse(request, status: 404), Data("{}".utf8))
            }
        }
        let client = ShikimoriRESTClient(configuration: configuration, session: session)

        let character = try await client.character(id: 3)
        let person = try await client.person(id: 357)

        XCTAssertEqual(character.id, 3)
        XCTAssertEqual(character.russian, "Наруто Узумаки")
        XCTAssertEqual(character.animes?.map(\.id), [100])
        XCTAssertEqual(character.seyu?.map(\.id), [601])
        XCTAssertEqual(person.id, 357)
        XCTAssertEqual(person.roles?.count, 1)
        XCTAssertEqual(person.roles?.first?.characters?.map(\.id), [3])
        XCTAssertEqual(person.roles?.first?.animes?.map(\.id), [100, 101])
        XCTAssertEqual(person.works?.count, 2)
        XCTAssertEqual(person.works?.first?.role, "Director")
        XCTAssertEqual(person.works?.first?.anime?.id, 100)
        XCTAssertNil(person.works?.last?.anime)
        XCTAssertEqual(person.works?.last?.manga?.displayTitle, "Манга")
        let requests = log.entries()
        XCTAssertEqual(requests.map(\.path), ["/api/characters/3", "/api/people/357"])
        XCTAssertTrue(requests.allSatisfy { $0.method == "GET" })
    }

    func testMismatchedDetailsStayHidden() async {
        let session = MockURLSession.make { request in
            (entityResponse(request), Data(#"{"id":999,"name":"Other"}"#.utf8))
        }
        let loader = ShikimoriEntityLoader(session: session)

        for route in [ShikimoriEntityRoute.person(id: 1), .character(id: 1)] {
            await loader.load(route: route, configuration: configuration)
            guard case .failed = loader.state else { return XCTFail("Unexpected identity") }

            XCTAssertNil(loader.person)
            XCTAssertNil(loader.character)
        }
    }

    func testEntityRouteBuildsRelativeWebsitePathsOnlyForPositiveIDs() {
        XCTAssertEqual(ShikimoriEntityRoute.character(id: 3).webPath, "/characters/3")
        XCTAssertEqual(ShikimoriEntityRoute.person(id: 357).webPath, "/people/357")
        XCTAssertNil(ShikimoriEntityRoute.character(id: 0).webPath)
        XCTAssertNil(ShikimoriEntityRoute.person(id: -1).webPath)
        XCTAssertNil(ShikimoriEntityRoute.character(id: 0).webURL(configuration: configuration))
        XCTAssertEqual(
            ShikimoriEntityRoute.character(id: 3).webURL(configuration: configuration)?.absoluteString,
            "https://shiki.test/characters/3"
        )
        XCTAssertEqual(
            ShikimoriEntityRoute.person(id: 357).webURL(configuration: configuration)?.absoluteString,
            "https://shiki.test/people/357"
        )
        XCTAssertNil(FormattedBody.shikimoriWebURL(kind: "character", id: 0))
        XCTAssertEqual(FormattedBody.shikimoriWebURL(kind: "character", id: 3)?.path, "/characters/3")
    }

    func testPersonWorkMangaKindsBuildSafeLinks() {
        let mirror = ShikimoriConfiguration.testing(
            apiBaseURL: URL(string: "https://api.test")!,
            oauthBaseURL: URL(string: "https://shikimori.one")!
        )
        let manga = AnimePersonWorkMangaREST(id: 70, name: "Manga", russian: "Манга", kind: "manga")
        let novel = AnimePersonWorkMangaREST(id: 71, name: "Novel", russian: nil, kind: "novel")
        let lightNovel = AnimePersonWorkMangaREST(id: 72, name: nil, russian: nil, kind: "light_novel")
        XCTAssertEqual(manga.typeLabel, "Манга")
        XCTAssertEqual(
            manga.publicURL(configuration: mirror)?.absoluteString,
            "https://shikimori.one/mangas/70"
        )
        XCTAssertEqual(novel.typeLabel, "Ранобэ")
        XCTAssertEqual(
            novel.publicURL(configuration: mirror)?.absoluteString,
            "https://shikimori.one/ranobe/71"
        )
        XCTAssertEqual(lightNovel.typeLabel, "Ранобэ")
        XCTAssertEqual(lightNovel.displayTitle, "Ранобэ #72")
        XCTAssertEqual(
            lightNovel.publicURL(configuration: mirror)?.absoluteString,
            "https://shikimori.one/ranobe/72"
        )
        let invalid = AnimePersonWorkMangaREST(id: 0, name: "Manga", russian: nil, kind: "manga")
        XCTAssertNil(invalid.publicURL(configuration: mirror))
        let untrusted = ShikimoriConfiguration.testing(
            apiBaseURL: URL(string: "https://api.test")!,
            oauthBaseURL: URL(string: "https://evil.example")!
        )
        XCTAssertNil(lightNovel.publicURL(configuration: untrusted))
    }

    func testLoaderIgnoresLateCharacterResponseAfterNavigationAndDoesNotReloadLoadedRoute() async {
        let started = expectation(description: "Character request started")
        let release = DispatchSemaphore(value: 0)
        let log = EntityRequestLog()
        let session = MockURLSession.make { request in
            log.record(request)
            if request.url?.path == "/api/characters/100" {
                started.fulfill()
                _ = release.wait(timeout: .now() + 2)
                return (entityResponse(request), Data("{\"id\":100,\"name\":\"Old\"}".utf8))
            }
            return (entityResponse(request), Data("""
            {"id":357,"name":"Hayato Date","russian":"Хаято Датэ"}
            """.utf8))
        }
        let loader = ShikimoriEntityLoader(session: session)
        let firstTask = Task {
            await loader.load(route: .character(id: 100), configuration: configuration)
        }
        await fulfillment(of: [started], timeout: 2)

        let secondTask = Task {
            await loader.load(route: .person(id: 357), configuration: configuration)
        }
        await secondTask.value
        XCTAssertEqual(loader.person?.id, 357)
        XCTAssertNil(loader.character)

        release.signal()
        await firstTask.value
        XCTAssertEqual(loader.state, .loaded)
        XCTAssertEqual(loader.person?.id, 357)
        XCTAssertNil(loader.character)
        XCTAssertEqual(log.entries().map(\.path), ["/api/characters/100", "/api/people/357"])

        await loader.load(route: .person(id: 357), configuration: configuration)
        XCTAssertEqual(log.entries().map(\.path), ["/api/characters/100", "/api/people/357"])
    }

    func testLoaderCancellationResetsAndRetryRecoversAfterError() async {
        let started = expectation(description: "Cancelled request started")
        let release = DispatchSemaphore(value: 0)
        let log = EntityRequestLog()
        let session = MockURLSession.make { request in
            log.record(request)
            if request.url?.path == "/api/people/400" {
                started.fulfill()
                _ = release.wait(timeout: .now() + 2)
                return (entityResponse(request), Data("{\"id\":400,\"name\":\"Late\"}".utf8))
            }
            if log.isFailing(200) {
                return (entityResponse(request, status: 500), Data("{}".utf8))
            }
            return (entityResponse(request), Data("{\"id\":200,\"name\":\"Recovered\"}".utf8))
        }
        let loader = ShikimoriEntityLoader(session: session)
        let cancelledTask = Task {
            await loader.load(route: .person(id: 400), configuration: configuration)
        }
        await fulfillment(of: [started], timeout: 2)
        cancelledTask.cancel()
        release.signal()
        await cancelledTask.value
        XCTAssertEqual(loader.state, .idle)
        XCTAssertNil(loader.person)

        log.setFailing(200, true)
        await loader.load(route: .character(id: 200), configuration: configuration)
        guard case .failed = loader.state else {
            return XCTFail("Expected failed entity state")
        }
        XCTAssertNil(loader.character)
        log.setFailing(200, false)
        await loader.retry(route: .character(id: 200), configuration: configuration)
        XCTAssertEqual(loader.state, .loaded)
        XCTAssertEqual(loader.character?.id, 200)
        XCTAssertEqual(log.entries().last?.path, "/api/characters/200")

        await loader.load(route: .person(id: 0), configuration: configuration)
        guard case .failed = loader.state else {
            return XCTFail("Expected invalid id failure")
        }
        XCTAssertEqual(log.entries().count, 3)
    }
}

private func entityResponse(_ request: URLRequest, status: Int = 200) -> HTTPURLResponse {
    HTTPURLResponse(
        url: request.url!, statusCode: status, httpVersion: nil,
        headerFields: ["Content-Type": "application/json"]
    )!
}

private final class EntityRequestLog: @unchecked Sendable {
    private let lock = NSLock()
    private var failingIds: Set<Int> = []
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

    func setFailing(_ id: Int, _ failing: Bool) {
        lock.lock()
        if failing { failingIds.insert(id) } else { failingIds.remove(id) }
        lock.unlock()
    }

    func isFailing(_ id: Int) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return failingIds.contains(id)
    }
}

//
//  AnimeRolesTests.swift
//  MyShikiPlayerTests
//

import XCTest
@testable import MyShikiPlayer

@MainActor
final class AnimeRolesTests: XCTestCase {
    private let configuration = ShikimoriConfiguration.testing(apiBaseURL: URL(string: "https://api.test")!)

    func testRESTClientRequestsRolesAndCharacterEndpoints() async throws {
        let log = RolesRequestLog()
        let session = MockURLSession.make { request in
            log.record(request)
            switch request.url?.path {
            case "/api/animes/77/roles":
                return (rolesResponse(request), Data("""
                [{"roles":["Main"],"roles_russian":["Главный герой"],
                  "character":{"id":501,"name":"Naruto Uzumaki","russian":"Наруто Узумаки"},"person":null}]
                """.utf8))
            case "/api/characters/501":
                return (rolesResponse(request), Data("""
                {"id":501,"name":"Naruto Uzumaki","russian":"Наруто Узумаки",
                 "seyu":[{"id":601,"name":"Junko Takeuchi","russian":"Дзюнко Такэути"}]}
                """.utf8))
            default:
                return (rolesResponse(request, status: 404), Data("{}".utf8))
            }
        }
        let client = ShikimoriRESTClient(configuration: configuration, session: session)

        let roles = try await client.animeRoles(id: 77)
        let character = try await client.character(id: 501)

        XCTAssertEqual(roles.count, 1)
        XCTAssertEqual(roles.first?.roles, ["Main"])
        XCTAssertEqual(roles.first?.rolesRussian, ["Главный герой"])
        XCTAssertEqual(roles.first?.character?.id, 501)
        XCTAssertNil(roles.first?.person)
        XCTAssertEqual(character.seyu?.first?.id, 601)
        XCTAssertEqual(character.seyu?.first?.russian, "Дзюнко Такэути")
        let requests = log.entries()
        XCTAssertEqual(requests.map(\.path), ["/api/animes/77/roles", "/api/characters/501"])
        XCTAssertTrue(requests.allSatisfy { $0.method == "GET" })
    }

    func testLoaderLoadsRolesOnceDeduplicatesAndClassifiesExactRoles() async {
        let payload = Data("""
        [
          {"roles":["Main"],"roles_russian":["Main"],"character":{"id":1,"name":"A","russian":"А"},"person":null},
          {"roles":["Main"],"roles_russian":["Главный"],"character":{"id":1,"name":"A","russian":"А"},"person":null},
          {"roles":["Director"],"roles_russian":["Режиссёр"],"character":null,"person":{"id":2,"name":"Dir","russian":"Реж"}},
          {"roles":["Assistant Director"],"roles_russian":["Ассистент"],
           "character":null,"person":{"id":3,"name":"NotDir","russian":"Не реж"}},
          {"roles":["Supporting"],"roles_russian":["Второй план"],"character":{"id":4,"name":"B","russian":"Б"},"person":null},
          {"roles":null,"roles_russian":null,"character":null,"person":null}
        ]
        """.utf8)
        let log = RolesRequestLog()
        let session = MockURLSession.make { request in
            log.record(request)
            return (rolesResponse(request), payload)
        }
        let loader = AnimeRolesLoader(session: session)

        XCTAssertEqual(loader.state, .idle)
        await loader.load(animeId: 77, configuration: configuration)

        XCTAssertEqual(loader.state, .loaded)
        XCTAssertEqual(loader.entries.count, 4)
        XCTAssertEqual(loader.entries.first?.roleLabelsText, "Главный герой")
        XCTAssertEqual(loader.mainCharacters.map(\.stableID), ["c1"])
        XCTAssertEqual(loader.directors.map(\.stableID), ["p2"])
        XCTAssertEqual(log.entries().count, 1)

        await loader.load(animeId: 77, configuration: configuration)
        XCTAssertEqual(log.entries().count, 1)

        let emptySession = MockURLSession.make { request in
            (rolesResponse(request), Data("[]".utf8))
        }
        let emptyLoader = AnimeRolesLoader(session: emptySession)
        await emptyLoader.load(animeId: 78, configuration: configuration)
        XCTAssertEqual(emptyLoader.state, .loaded)
        XCTAssertTrue(emptyLoader.entries.isEmpty)
        XCTAssertTrue(emptyLoader.mainCharacters.isEmpty)
        XCTAssertTrue(emptyLoader.directors.isEmpty)
    }

    func testLoaderSearchMatchesRussianAndOriginalNames() async {
        let payload = Data("""
        [
          {"roles":["Main"],"roles_russian":["Главный"],
           "character":{"id":1,"name":"Naruto Uzumaki","russian":"Наруто Узумаки"},"person":null},
          {"roles":["Main"],"roles_russian":["Главный"],
           "character":{"id":2,"name":"Sasuke Uchiha","russian":"Саске Учиха"},"person":null},
          {"roles":["Director"],"roles_russian":["Режиссёр"],"character":null,
           "person":{"id":3,"name":"Hayato Date","russian":"Хаято Датэ"}}
        ]
        """.utf8)
        let session = MockURLSession.make { request in
            (rolesResponse(request), payload)
        }
        let loader = AnimeRolesLoader(session: session)
        await loader.load(animeId: 77, configuration: configuration)

        XCTAssertEqual(loader.entries(matching: "наруто").map(\.stableID), ["c1"])
        XCTAssertEqual(loader.entries(matching: "NARUTO").map(\.stableID), ["c1"])
        XCTAssertEqual(loader.entries(matching: "узумаки naruto").map(\.stableID), ["c1"])
        XCTAssertEqual(loader.entries(matching: "саске").map(\.stableID), ["c2"])
        XCTAssertEqual(loader.entries(matching: "hayato").map(\.stableID), ["p3"])
        XCTAssertEqual(loader.entries(matching: "  ").count, 3)
        XCTAssertTrue(loader.entries(matching: "unknown").isEmpty)
    }

    private func voiceActorSession(log: RolesRequestLog) -> URLSession {
        let rolesPayload = Data("""
        [
          {"roles":["Main"],"roles_russian":["Главный"],
           "character":{"id":501,"name":"Naruto Uzumaki","russian":"Наруто Узумаки"},"person":null},
          {"roles":["Main"],"roles_russian":["Главный"],
           "character":{"id":502,"name":"Sasuke Uchiha","russian":"Саске Учиха"},"person":null},
          {"roles":["Supporting"],"roles_russian":["Второй план"],
           "character":{"id":503,"name":"Sakura Haruno","russian":"Сакура Харуно"},"person":null}
        ]
        """.utf8)
        return MockURLSession.make { request in
            log.record(request)
            switch request.url?.path {
            case "/api/animes/77/roles":
                return (rolesResponse(request), rolesPayload)
            case "/api/characters/501":
                return (rolesResponse(request), Data("""
                {"id":501,"seyu":[{"id":601,"name":"Junko Takeuchi","russian":"Дзюнко Такэути"}]}
                """.utf8))
            case "/api/characters/502":
                return (rolesResponse(request), Data("{\"id\":502,\"seyu\":[]}".utf8))
            case "/api/characters/503":
                if log.isFailing(503) {
                    throw URLError(.notConnectedToInternet)
                }
                return (rolesResponse(request), Data("""
                {"id":503,"seyu":[{"id":603,"name":"Chie Nakamura","russian":"Тиэ Накамура"}]}
                """.utf8))
            default:
                return (rolesResponse(request, status: 404), Data("{}".utf8))
            }
        }
    }

    func testVoiceActorsLoadOnDemandOnceCacheEmptyAndRetryErrors() async {
        let log = RolesRequestLog()
        let session = voiceActorSession(log: log)
        let loader = AnimeRolesLoader(session: session)
        await loader.load(animeId: 77, configuration: configuration)
        XCTAssertEqual(log.characterPaths().count, 0)

        await loader.loadVoiceActors(characterId: 501, configuration: configuration)
        guard case .loaded(let firstActors) = loader.voiceActors[501] else {
            return XCTFail("Expected loaded voice actors")
        }
        XCTAssertEqual(firstActors.map(\.id), [601])
        XCTAssertEqual(log.characterPaths(), ["/api/characters/501"])
        await loader.loadVoiceActors(characterId: 501, configuration: configuration)
        XCTAssertEqual(log.characterPaths(), ["/api/characters/501"])

        await loader.loadVoiceActors(characterId: 502, configuration: configuration)
        guard case .loaded(let emptyActors) = loader.voiceActors[502] else {
            return XCTFail("Expected cached empty voice actors")
        }
        XCTAssertTrue(emptyActors.isEmpty)
        XCTAssertEqual(log.characterPaths(), ["/api/characters/501", "/api/characters/502"])
        await loader.loadVoiceActors(characterId: 502, configuration: configuration)
        XCTAssertEqual(log.characterPaths(), ["/api/characters/501", "/api/characters/502"])

        log.setFailing(503, true)
        await loader.loadVoiceActors(characterId: 503, configuration: configuration)
        guard case .failed = loader.voiceActors[503] else {
            return XCTFail("Expected failed voice actors state")
        }
        log.setFailing(503, false)
        await loader.loadVoiceActors(characterId: 503, configuration: configuration)
        guard case .loaded(let retriedActors) = loader.voiceActors[503] else {
            return XCTFail("Expected retried voice actors")
        }
        XCTAssertEqual(retriedActors.map(\.id), [603])
        XCTAssertEqual(
            log.characterPaths(),
            ["/api/characters/501", "/api/characters/502", "/api/characters/503", "/api/characters/503"]
        )
    }

    func testLoaderIgnoresLateResponseFromPreviousTitleAndResetsOnCancel() async {
        let started = expectation(description: "First title roles started")
        let release = DispatchSemaphore(value: 0)
        let firstPayload = Data("""
        [{"roles":["Main"],"roles_russian":["Главный"],
          "character":{"id":1,"name":"Old","russian":"Старый"},"person":null}]
        """.utf8)
        let secondPayload = Data("""
        [{"roles":["Main"],"roles_russian":["Главный"],
          "character":{"id":2,"name":"New","russian":"Новый"},"person":null}]
        """.utf8)
        let session = MockURLSession.make { request in
            if request.url?.path == "/api/animes/100/roles" {
                started.fulfill()
                _ = release.wait(timeout: .now() + 2)
                return (rolesResponse(request), firstPayload)
            }
            return (rolesResponse(request), secondPayload)
        }
        let loader = AnimeRolesLoader(session: session)
        let firstTask = Task { await loader.load(animeId: 100, configuration: configuration) }
        await fulfillment(of: [started], timeout: 2)

        let secondTask = Task { await loader.load(animeId: 101, configuration: configuration) }
        await secondTask.value
        XCTAssertEqual(loader.entries.map(\.stableID), ["c2"])

        release.signal()
        await firstTask.value
        XCTAssertEqual(loader.state, .loaded)
        XCTAssertEqual(loader.entries.map(\.stableID), ["c2"])

        let cancelStarted = expectation(description: "Cancelled title roles started")
        let cancelRelease = DispatchSemaphore(value: 0)
        let cancelSession = MockURLSession.make { request in
            if request.url?.path == "/api/animes/200/roles" {
                cancelStarted.fulfill()
                _ = cancelRelease.wait(timeout: .now() + 2)
            }
            return (rolesResponse(request), Data("[]".utf8))
        }
        let cancelLoader = AnimeRolesLoader(session: cancelSession)
        let cancelTask = Task { await cancelLoader.load(animeId: 200, configuration: configuration) }
        await fulfillment(of: [cancelStarted], timeout: 2)
        cancelTask.cancel()
        cancelRelease.signal()
        await cancelTask.value
        XCTAssertEqual(cancelLoader.state, .idle)
        XCTAssertTrue(cancelLoader.entries.isEmpty)
    }
}

private func rolesResponse(_ request: URLRequest, status: Int = 200) -> HTTPURLResponse {
    HTTPURLResponse(
        url: request.url!, statusCode: status, httpVersion: nil,
        headerFields: ["Content-Type": "application/json"]
    )!
}

private struct RolesLoggedRequest {
    let method: String
    let path: String
}

private final class RolesRequestLog: @unchecked Sendable {
    private let lock = NSLock()
    private var failingCharacterIds: Set<Int> = []
    private var recorded: [RolesLoggedRequest] = []

    func record(_ request: URLRequest) {
        lock.lock()
        recorded.append(RolesLoggedRequest(
            method: request.httpMethod ?? "", path: request.url?.path ?? ""
        ))
        lock.unlock()
    }

    func entries() -> [RolesLoggedRequest] {
        lock.lock()
        defer { lock.unlock() }
        return recorded
    }

    func characterPaths() -> [String] {
        entries().map(\.path).filter { $0.contains("/characters/") }
    }

    func setFailing(_ characterId: Int, _ failing: Bool) {
        lock.lock()
        if failing {
            failingCharacterIds.insert(characterId)
        } else {
            failingCharacterIds.remove(characterId)
        }
        lock.unlock()
    }

    func isFailing(_ characterId: Int) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return failingCharacterIds.contains(characterId)
    }
}

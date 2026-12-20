//
//  EpisodeDiscussionTests.swift
//  MyShikiPlayerTests
//

import XCTest
@testable import MyShikiPlayer

@MainActor
final class EpisodeDiscussionTests: XCTestCase {
    private let configuration = ShikimoriConfiguration.testing(
        apiBaseURL: URL(string: "https://api.test")!
    )

    func testRESTClientRequestsAnimeTopicsWithEpisodeQuery() async throws {
        let log = EpisodeDiscussionLog()
        let payload = Data("""
        [{"id":111,"linked_id":999,"linked_type":"Anime","type":"Topics::NewsTopic","episode":7,"event":"episode"},
         {"id":524685,"topic_title":"СПОЙЛЕР","body":{},
          "linked_id":52991,"linked_type":"Anime","type":"Topics::NewsTopic","episode":7,"event":"episode"}]
        """.utf8)
        let session = MockURLSession.make { request in
            log.record(request)
            return (episodeDiscussionHTTPResponse(request), payload)
        }
        let client = ShikimoriRESTClient(configuration: configuration, session: session)

        let topics = try await client.animeTopics(id: 52991, episode: 7)

        XCTAssertEqual(topics.map(\.id), [111, 524685])
        XCTAssertEqual(topics[1].linkedId, 52991)
        XCTAssertEqual(topics[1].linkedType, "Anime")
        XCTAssertEqual(topics[1].episode, 7)
        XCTAssertEqual(topics[1].event, "episode")
        let requests = log.entries()
        XCTAssertEqual(requests.count, 1)
        XCTAssertEqual(requests.first?.method, "GET")
        XCTAssertEqual(requests.first?.path, "/api/animes/52991/topics")
        XCTAssertEqual(requests.first?.query, "episode=7")
    }

    func testMatcherRequiresExactIdentityAndReturnsOnlyTopicID() {
        let topics = [
            makeTopic(id: 1, linkedId: 52992, episode: 7),
            makeTopic(id: 2, linkedId: 52991, linkedType: "Manga", episode: 7),
            makeTopic(id: 3, linkedId: 52991, event: "other", episode: 7),
            makeTopic(id: 4, linkedId: 52991, episode: 8),
            makeTopic(id: 524685, linkedId: 52991, episode: 7),
        ]

        XCTAssertEqual(
            EpisodeDiscussionMatcher.episodeTopicId(in: topics, animeId: 52991, episode: 7),
            524685
        )
        XCTAssertNil(EpisodeDiscussionMatcher.episodeTopicId(in: [], animeId: 52991, episode: 7))
        XCTAssertNil(EpisodeDiscussionMatcher.episodeTopicId(in: topics, animeId: 0, episode: 7))
        XCTAssertEqual(
            EpisodeDiscussionTitle.make(animeTitle: "Тайтл\nСтрока", episode: 7),
            "Обсуждение серии 7 — Тайтл Строка"
        )
    }

    func testViewModelNoMatchErrorAndRetryAreDistinct() async throws {
        let state = EpisodeDiscussionLog()
        state.payload = Data("[]".utf8)
        let session = MockURLSession.make { request in
            state.record(request)
            if state.fails { throw URLError(.notConnectedToInternet) }
            return (episodeDiscussionHTTPResponse(request), state.payload)
        }
        let viewModel = try await makeViewModel(session: session, topicId: 555)

        let missing = await viewModel.discussEpisode(7)
        XCTAssertEqual(missing, .notFound(generalTopicId: 555))
        XCTAssertNil(viewModel.episodeDiscussionLoadingEpisode)

        state.fails = true
        let failed = await viewModel.discussEpisode(7)
        XCTAssertEqual(failed, .failed)
        XCTAssertNotEqual(failed, .notFound(generalTopicId: 555))

        state.fails = false
        state.payload = Data("""
        [{"id":111,"linked_id":52992,"linked_type":"Anime","type":"Topics::NewsTopic","episode":7,"event":"episode"},
         {"id":524685,"linked_id":52991,"linked_type":"Anime","type":"Topics::NewsTopic","episode":7,"event":"episode"}]
        """.utf8)
        let found = await viewModel.discussEpisode(7)
        XCTAssertEqual(found, .found(topicId: 524685))
        XCTAssertEqual(state.entries().count, 3)
    }

    func testViewModelBlocksDoubleClickAndIgnoresCancelledResponse() async throws {
        let started = expectation(description: "Topic request started")
        let release = DispatchSemaphore(value: 0)
        let log = EpisodeDiscussionLog()
        let payload = Data("""
        [{"id":524685,"linked_id":52991,"linked_type":"Anime","type":"Topics::NewsTopic","episode":7,"event":"episode"}]
        """.utf8)
        let session = MockURLSession.make { request in
            log.record(request)
            started.fulfill()
            _ = release.wait(timeout: .now() + 2)
            return (episodeDiscussionHTTPResponse(request), payload)
        }
        let viewModel = try await makeViewModel(session: session, topicId: 555)

        let first = Task { await viewModel.discussEpisode(7) }
        await fulfillment(of: [started], timeout: 2)
        XCTAssertTrue(viewModel.isDiscussingEpisode)
        let duplicate = await viewModel.discussEpisode(7)
        XCTAssertNil(duplicate)
        XCTAssertEqual(log.entries().count, 1)

        viewModel.cancelEpisodeDiscussion()
        release.signal()
        let stale = await first.value
        XCTAssertNil(stale)
        XCTAssertFalse(viewModel.isDiscussingEpisode)
    }

    // MARK: - Helpers

    private func makeViewModel(
        session: URLSession,
        topicId: Int?
    ) async throws -> AnimeDetailsViewModel {
        let detailJSON = """
        {"id":52991,"name":"Title","russian":"Тайтл","status":"released",
        "episodes":12,"episodesAired":12,"topicId":\(topicId.map(String.init) ?? "null")}
        """
        let detail = try JSONDecoder().decode(AnimeDetail.self, from: Data(detailJSON.utf8))
        let snapshot = AnimeDetailRepo.Snapshot(
            detail: detail, stats: nil, kodikCatalog: [], screenshots: [], videos: [],
            related: [], franchiseItems: []
        )
        let repository = StubAnimeDetailsRepository()
        repository.snapshotResult = .success(snapshot)
        let viewModel = AnimeDetailsViewModel(
            shikimoriId: 52991,
            configuration: configuration,
            currentUserId: nil,
            repository: repository,
            episodeTopicsSession: session
        )
        await viewModel.load()
        return viewModel
    }

    private func makeTopic(
        id: Int,
        linkedId: Int,
        linkedType: String = "Anime",
        event: String = "episode",
        episode: Int
    ) -> EpisodeTopic {
        EpisodeTopic(id: id, linkedId: linkedId, linkedType: linkedType, episode: episode, event: event)
    }
}

private func episodeDiscussionHTTPResponse(_ request: URLRequest) -> HTTPURLResponse {
    HTTPURLResponse(
        url: request.url!, statusCode: 200, httpVersion: nil,
        headerFields: ["Content-Type": "application/json"]
    )!
}

private struct EpisodeDiscussionLoggedRequest {
    let method: String
    let path: String
    let query: String
}

private final class EpisodeDiscussionLog: @unchecked Sendable {
    private let lock = NSLock()
    var fails = false
    var payload = Data("[]".utf8)
    private var recorded: [EpisodeDiscussionLoggedRequest] = []

    func record(_ request: URLRequest) {
        lock.lock()
        recorded.append(EpisodeDiscussionLoggedRequest(
            method: request.httpMethod ?? "",
            path: request.url?.path ?? "",
            query: request.url?.query ?? ""
        ))
        lock.unlock()
    }

    func entries() -> [EpisodeDiscussionLoggedRequest] {
        lock.lock()
        defer { lock.unlock() }
        return recorded
    }
}

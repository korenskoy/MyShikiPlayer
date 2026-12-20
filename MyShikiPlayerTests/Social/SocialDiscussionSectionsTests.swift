//
//  SocialDiscussionSectionsTests.swift
//  MyShikiPlayerTests
//

import XCTest
@testable import MyShikiPlayer

@MainActor
final class SocialDiscussionSectionsTests: XCTestCase {
    func testSectionsUseSeparateForumsStateAndPagination() async {
        let repo = FakeSocialRepository()
        repo.feeds = [
            "animanga": makeTopics(prefix: 1000),
            "news": makeTopics(prefix: 2000),
            "articles": makeTopics(prefix: 3000),
            "critiques": makeTopics(prefix: 9000),
        ]
        repo.pages = ["news": [2: makeTopics(prefix: 2100)]]
        let viewModel = SocialViewModel(repository: repo)

        await viewModel.reloadForumFeed(configuration: .testing(), tab: .discussions)
        XCTAssertEqual(viewModel.discussions.topics.first?.id, 1000)
        XCTAssertTrue(viewModel.discussionState(for: .news).topics.isEmpty)
        XCTAssertEqual(repo.feedCalls, ["animanga"])

        await viewModel.reloadForumFeed(configuration: .testing(), tab: .discussions, section: .news)
        XCTAssertEqual(viewModel.discussionState(for: .animanga).topics.first?.id, 1000)
        XCTAssertEqual(viewModel.discussionState(for: .news).topics.first?.id, 2000)
        XCTAssertEqual(repo.feedCalls, ["animanga", "news"])

        await viewModel.loadMoreForumFeed(configuration: .testing(), tab: .discussions, section: .news)
        XCTAssertEqual(viewModel.discussionState(for: .news).page, 2)
        XCTAssertEqual(viewModel.discussionState(for: .news).topics.count, 60)
        XCTAssertEqual(viewModel.discussionState(for: .animanga).page, 1)
        XCTAssertEqual(viewModel.discussionState(for: .animanga).topics.count, 30)
        XCTAssertEqual(repo.pageCalls.first?.forum, "news")
        XCTAssertEqual(repo.pageCalls.first?.page, 2)

        let feedCallsBefore = repo.feedCalls
        await viewModel.loadForumFeedIfNeeded(
            configuration: .testing(), tab: .discussions, section: .news
        )
        XCTAssertEqual(repo.feedCalls, feedCallsBefore)
        XCTAssertEqual(viewModel.discussionState(for: .news).page, 2)

        await viewModel.loadForumFeedIfNeeded(
            configuration: .testing(), tab: .discussions, section: .articles
        )
        XCTAssertEqual(repo.feedCalls.last, "articles")
        XCTAssertEqual(viewModel.discussionState(for: .articles).topics.first?.id, 3000)

        await viewModel.reloadForumFeed(configuration: .testing(), tab: .reviews)
        XCTAssertEqual(viewModel.reviews.topics.first?.id, 9000)
        XCTAssertEqual(repo.feedCalls.last, "critiques")
        XCTAssertEqual(viewModel.discussionState(for: .animanga).topics.count, 30)
        XCTAssertEqual(viewModel.discussionState(for: .news).topics.count, 60)
    }

    func testCachedFeedAndLateResponseStayIsolatedBySection() async {
        let repo = FakeSocialRepository()
        let cachedNews = makeTopics(prefix: 5000, count: 2)
        repo.cachedFeeds["news"] = cachedNews
        repo.feeds = [
            "animanga": makeTopics(prefix: 1000),
            "news": makeTopics(prefix: 2000),
        ]
        repo.suspendedForums = ["news", "animanga"]
        let viewModel = SocialViewModel(repository: repo)

        let cachedLoad = Task {
            await viewModel.reloadForumFeed(
                configuration: .testing(), tab: .discussions, section: .news
            )
        }
        await repo.waitUntilFeedStarted("news")
        XCTAssertEqual(viewModel.discussionState(for: .news).topics.map(\.id), cachedNews.map(\.id))
        XCTAssertEqual(repo.cachedFeedCalls.count, 1)
        XCTAssertEqual(repo.cachedFeedCalls.first?.forum, "news")
        XCTAssertTrue(repo.cachedFeedCalls.first?.allowStale ?? false)
        XCTAssertNil(repo.feedCalls.firstIndex(of: "animanga"))
        XCTAssertNil(repo.feedCalls.firstIndex(of: "articles"))
        await viewModel.loadMoreForumFeed(configuration: .testing(), tab: .discussions, section: .news)
        XCTAssertTrue(repo.pageCalls.isEmpty)
        repo.resumeFeed(forum: "news")
        await cachedLoad.value
        repo.suspendedForums.remove("news")
        XCTAssertEqual(viewModel.discussionState(for: .news).topics.first?.id, 2000)

        let oldLoad = Task {
            await viewModel.reloadForumFeed(
                configuration: .testing(), tab: .discussions, section: .animanga
            )
        }
        await repo.waitUntilFeedStarted("animanga")
        await viewModel.reloadForumFeed(
            configuration: .testing(), tab: .discussions, section: .news, forceRefresh: true
        )
        XCTAssertEqual(viewModel.discussionState(for: .news).topics.first?.id, 2000)
        repo.resumeFeed(forum: "animanga")
        await oldLoad.value
        XCTAssertEqual(viewModel.discussionState(for: .news).topics.first?.id, 2000)
        XCTAssertEqual(viewModel.discussionState(for: .news).page, 1)
        XCTAssertEqual(viewModel.discussionState(for: .animanga).topics.first?.id, 1000)
        XCTAssertEqual(viewModel.discussionState(for: .animanga).topics.count, 30)
    }

    func testErrorInOneSectionKeepsOtherSectionsAvailable() async {
        let repo = FakeSocialRepository()
        repo.feeds = [
            "animanga": makeTopics(prefix: 1000),
            "news": makeTopics(prefix: 2000),
            "articles": makeTopics(prefix: 3000),
        ]
        repo.errors["news"] = URLError(.notConnectedToInternet)
        let viewModel = SocialViewModel(repository: repo)

        await viewModel.reloadForumFeed(configuration: .testing(), tab: .discussions, section: .animanga)
        await viewModel.reloadForumFeed(configuration: .testing(), tab: .discussions, section: .news)
        XCTAssertNotNil(viewModel.discussionState(for: .news).error)
        XCTAssertTrue(viewModel.discussionState(for: .news).topics.isEmpty)
        XCTAssertFalse(viewModel.discussionState(for: .news).isLoading)
        XCTAssertEqual(viewModel.discussionState(for: .animanga).topics.first?.id, 1000)

        await viewModel.reloadForumFeed(configuration: .testing(), tab: .discussions, section: .articles)
        XCTAssertEqual(viewModel.discussionState(for: .articles).topics.first?.id, 3000)
        XCTAssertEqual(viewModel.discussionState(for: .animanga).topics.first?.id, 1000)

        repo.errors["news"] = nil
        await viewModel.reloadForumFeed(configuration: .testing(), tab: .discussions, section: .news)
        XCTAssertNil(viewModel.discussionState(for: .news).error)
        XCTAssertEqual(viewModel.discussionState(for: .news).topics.first?.id, 2000)
    }

    private func makeTopics(
        prefix: Int,
        count: Int = 30
    ) -> [Topic] {
        (0..<count).map { index in
            Topic(
                id: prefix + index,
                topicTitle: "Topic \(prefix + index)",
                body: "Body",
                htmlBody: nil,
                createdAt: nil,
                commentsCount: 0,
                forum: nil,
                user: nil,
                type: nil,
                linkedId: nil,
                linkedType: nil,
                linked: nil
            )
        }
    }
}

@MainActor
private final class FakeSocialRepository: SocialRepository {
    var cachedFeeds: [String: [Topic]] = [:]
    var feeds: [String: [Topic]] = [:]
    var pages: [String: [Int: [Topic]]] = [:]
    var errors: [String: Error] = [:]
    var suspendedForums: Set<String> = []
    private(set) var feedCalls: [String] = []
    private(set) var pageCalls: [(forum: String, page: Int)] = []
    private(set) var cachedFeedCalls: [(forum: String, allowStale: Bool)] = []
    private var startedForums: [String] = []
    private var feedWaiters: [(forum: String, continuation: CheckedContinuation<Void, Never>)] = []
    private var suspensions: [String: [CheckedContinuation<Void, Never>]] = [:]

    func cachedFeed(forum: String, allowStale: Bool) -> [Topic]? {
        cachedFeedCalls.append((forum, allowStale))
        return cachedFeeds[forum]
    }

    func feed(
        configuration: ShikimoriConfiguration,
        forum: String,
        forceRefresh: Bool
    ) async throws -> [Topic] {
        feedCalls.append(forum)
        startedForums.append(forum)
        resumeWaiters(for: forum)
        if suspendedForums.contains(forum) {
            await withCheckedContinuation { continuation in
                suspensions[forum, default: []].append(continuation)
            }
        }
        if let error = errors[forum] { throw error }
        return feeds[forum] ?? []
    }

    func feedPage(
        configuration: ShikimoriConfiguration,
        forum: String,
        page: Int
    ) async throws -> [Topic] {
        pageCalls.append((forum, page))
        return pages[forum]?[page] ?? []
    }

    func cachedFriendsActivity(userId: Int, allowStale: Bool) -> [SocialRepo.FriendActivity]? { nil }

    func friendsActivity(
        configuration: ShikimoriConfiguration,
        userId: Int,
        forceRefresh: Bool
    ) async throws -> [SocialRepo.FriendActivity] {
        []
    }

    func cachedTopic(id: Int, allowStale: Bool) -> Topic? { nil }

    func topic(
        configuration: ShikimoriConfiguration,
        id: Int,
        forceRefresh: Bool
    ) async throws -> Topic {
        throw URLError(.resourceUnavailable)
    }

    func cachedComments(topicId: Int, allowStale: Bool) -> [TopicComment]? { nil }

    func comments(
        configuration: ShikimoriConfiguration,
        topicId: Int,
        forceRefresh: Bool
    ) async throws -> [TopicComment] {
        []
    }

    func commentsPage(
        configuration: ShikimoriConfiguration,
        topicId: Int,
        page: Int
    ) async throws -> [TopicComment] {
        []
    }

    func waitUntilFeedStarted(_ forum: String) async {
        while startedForums.filter({ $0 == forum }).isEmpty {
            await withCheckedContinuation { continuation in
                feedWaiters.append((forum, continuation))
            }
        }
    }

    func resumeFeed(forum: String) {
        guard var queue = suspensions[forum], !queue.isEmpty else { return }
        let continuation = queue.removeFirst()
        suspensions[forum] = queue
        continuation.resume(returning: ())
    }

    private func resumeWaiters(for forum: String) {
        let ready = feedWaiters.filter { $0.forum == forum }
        feedWaiters.removeAll { $0.forum == forum }
        ready.forEach { $0.continuation.resume() }
    }
}

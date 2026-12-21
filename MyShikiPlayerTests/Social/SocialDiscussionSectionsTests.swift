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

    func testTopicReloadRefreshesBothRequestsAndKeepsFormattedCommentsOnFailure() async throws {
        let repo = TopicRepositoryMock()
        let model = TopicDetailViewModel(topicId: 7, repository: repo)
        repo.page = [repo.comment(2), repo.comment(1)]
        await model.load(configuration: .testing())
        XCTAssertEqual(model.comments.map(\.id), [1, 2])
        let formatted = model.commentSegments
        XCTAssertFalse(try XCTUnwrap(formatted[1]).isEmpty)

        repo.failComments = true
        await model.load(configuration: .testing(), forceRefresh: true)
        XCTAssertEqual(repo.topicRefreshes, [false, true])
        XCTAssertEqual(repo.commentRefreshes, [false, true])
        XCTAssertEqual(model.topic?.topicTitle, "Updated")
        XCTAssertEqual(model.commentSegments, formatted)
        XCTAssertEqual(model.comments.map(\.id), [1, 2])

        repo.failComments = false
        repo.page = [repo.comment(3), repo.comment(3)]
        await model.load(configuration: .testing(), forceRefresh: true)
        XCTAssertEqual(model.comments.map(\.id), [3])
        XCTAssertEqual(Set(model.commentSegments.keys), [3])
    }

    func testOlderCommentsDeduplicateAcrossAndWithinPages() async {
        let repo = TopicRepositoryMock()
        let model = TopicDetailViewModel(topicId: 7, repository: repo)
        repo.page = (3...32).reversed().map(repo.comment)
        await model.load(configuration: .testing())
        XCTAssertTrue(model.canLoadMore)

        repo.page = [repo.comment(3), repo.comment(2), repo.comment(2), repo.comment(1)]
        await model.loadMore(configuration: .testing())
        XCTAssertEqual(model.comments.map(\.id), Array(1...32))
        XCTAssertEqual(model.commentSegments.count, 32)
        XCTAssertEqual(model.loadedPagesCount, 2)
        XCTAssertFalse(model.canLoadMore)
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
private final class FakeSocialRepository: SocialFeedRepository {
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

@MainActor
private final class TopicRepositoryMock: TopicRepository {
    var page: [TopicComment] = []
    var failComments = false
    var topicRefreshes: [Bool] = []
    var commentRefreshes: [Bool] = []

    func comment(_ id: Int) -> TopicComment {
        TopicComment(
            id: id, commentableId: 7, commentableType: "Topic", body: "Comment \(id)", htmlBody: nil,
            user: nil, createdAt: nil, updatedAt: nil, isOffended: nil, isSummary: nil
        )
    }

    func cachedTopic(id: Int, allowStale: Bool) -> Topic? { nil }

    func cachedComments(topicId: Int, allowStale: Bool) -> [TopicComment]? { nil }

    func topic(configuration: ShikimoriConfiguration, id: Int, forceRefresh: Bool) async throws -> Topic {
        topicRefreshes.append(forceRefresh)
        return Topic(
            id: id, topicTitle: forceRefresh ? "Updated" : "Original", body: "Body", htmlBody: nil,
            createdAt: nil, commentsCount: 32, forum: nil, user: nil, type: nil, linkedId: nil, linkedType: nil, linked: nil
        )
    }

    func comments(configuration: ShikimoriConfiguration, topicId: Int, forceRefresh: Bool) async throws -> [TopicComment] {
        commentRefreshes.append(forceRefresh)
        if failComments { throw URLError(.timedOut) }
        return page
    }

    func commentsPage(configuration: ShikimoriConfiguration, topicId: Int, page: Int) async throws -> [TopicComment] {
        self.page
    }
}

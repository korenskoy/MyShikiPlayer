#if DEBUG
import Foundation
import SwiftUI

/// Local Social UI smoke: no signed-in account, no network.
enum SocialFixture {
    static let enabled = ProcessInfo.processInfo.arguments.contains("-social-ui-test")

    @MainActor static let repository: SocialFixtureRepository = {
        let failNews = ProcessInfo.processInfo.arguments.contains("-social-news-error-ui-test")
        return SocialFixtureRepository(failNews: failNews)
    }()
}

@MainActor
final class SocialFixtureRepository: SocialRepository {
    private let failNews: Bool
    private let topicsByForum: [String: [Topic]]
    private let allTopics: [Topic]

    init(failNews: Bool) {
        self.failNews = failNews
        let animanga = Self.makeTopics(prefix: 1000, title: "Аниме-тема", forum: "Аниме и манга", count: 2)
        let news = Self.makeTopics(prefix: 2000, title: "Новость", forum: "Новости", count: 2)
        let articles = Self.makeTopics(prefix: 3000, title: "Статья", forum: "Статьи", count: 2)
        topicsByForum = ["animanga": animanga, "news": news, "articles": articles]
        allTopics = animanga + news + articles
    }

    func cachedFeed(forum: String, allowStale: Bool) -> [Topic]? { nil }

    func feed(
        configuration: ShikimoriConfiguration,
        forum: String,
        forceRefresh: Bool
    ) async throws -> [Topic] {
        if forum == "news", failNews { throw URLError(.notConnectedToInternet) }
        return topicsByForum[forum] ?? []
    }

    func feedPage(
        configuration: ShikimoriConfiguration,
        forum: String,
        page: Int
    ) async throws -> [Topic] {
        []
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
        guard let topic = allTopics.first(where: { $0.id == id }) else {
            throw URLError(.fileDoesNotExist)
        }
        return topic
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

    private static func makeTopics(
        prefix: Int,
        title: String,
        forum: String,
        count: Int
    ) -> [Topic] {
        (1...count).map { index in
            Topic(
                id: prefix + index,
                topicTitle: "\(title) \(index)",
                body: "Локальный текст раздела \(forum).",
                htmlBody: nil,
                createdAt: Date(timeIntervalSince1970: TimeInterval(index)),
                commentsCount: 0,
                forum: TopicForum(id: nil, name: forum, permalink: nil),
                user: TopicUser(
                    id: 1, nickname: "Fixture", avatar: nil, image: nil,
                    lastOnlineAt: nil, url: nil
                ),
                type: nil,
                linkedId: nil,
                linkedType: nil,
                linked: nil
            )
        }
    }
}

struct SocialFixtureHost: View {
    let auth: ShikimoriAuthController
    @StateObject private var socialNav: SocialNavigationState
    @StateObject private var history: NavigationHistoryStore

    init(auth: ShikimoriAuthController) {
        self.auth = auth
        let nav = SocialNavigationState()
        nav.selectedTab = .discussions
        _socialNav = StateObject(wrappedValue: nav)
        let defaults = UserDefaults(suiteName: "SocialFixture.\(UUID().uuidString)")!
        _history = StateObject(wrappedValue: NavigationHistoryStore(defaults: defaults))
    }

    var body: some View {
        SocialView(auth: auth, socialNav: socialNav, history: history, onOpenAnime: { _ in })
            .frame(minWidth: 1180, minHeight: 720)
            .appTheme(.midnight)
    }
}
#endif

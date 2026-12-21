#if DEBUG
import Foundation
import SwiftUI

/// Local Social UI smoke: no signed-in account, no network.
enum SocialFixture {
    static let enabled = ProcessInfo.processInfo.arguments.contains("-social-ui-test")
    static let friendFeedUserId = 42

    @MainActor static let repository: SocialFixtureRepository = {
        let arguments = ProcessInfo.processInfo.arguments
        return SocialFixtureRepository(
            failNews: arguments.contains("-social-news-error-ui-test"),
            failProfileAccess: arguments.contains("-social-profile-access-error-ui-test")
        )
    }()
}

@MainActor
final class SocialFixtureRepository: SocialFeedRepository, TopicRepository, ProfileRepository {
    private let failNews: Bool
    private let failProfileAccess: Bool
    private let topicsByForum: [String: [Topic]]
    private let allTopics: [Topic]
    private let friendActivity: [SocialRepo.FriendActivity]
    private let profileSnapshots: [Int: ProfileRepo.Snapshot]

    init(failNews: Bool, failProfileAccess: Bool) {
        self.failNews = failNews
        self.failProfileAccess = failProfileAccess
        let animanga = Self.makeTopics(prefix: 1000, title: "Аниме-тема", forum: "Аниме и манга", count: 2)
        let news = Self.makeTopics(prefix: 2000, title: "Новость", forum: "Новости", count: 2)
        let articles = Self.makeTopics(prefix: 3000, title: "Статья", forum: "Статьи", count: 2)
        topicsByForum = ["animanga": animanga, "news": news, "articles": articles]
        allTopics = animanga + news + articles
        let friend = UserFriend(
            id: 501, nickname: "Друг Фикстур", avatar: nil, image: nil, lastOnlineAt: nil, url: nil
        )
        friendActivity = [SocialRepo.FriendActivity(
            friend: friend,
            entries: [UserHistoryEntry(
                id: 1, createdAt: Date(timeIntervalSince1970: 10), description: "Смотрит аниме",
                target: HistoryTarget(
                    id: 700, name: "Favourite Offline", russian: "Избранное офлайн",
                    image: nil, url: nil, kind: "tv", score: nil, status: nil,
                    episodes: nil, episodesAired: nil, airedOn: nil, releasedOn: nil
                )
            )]
        )]
        profileSnapshots = [
            1: Self.makeSnapshot(profileId: 1, nickname: "Fixture", url: "/fixture"),
            501: Self.makeSnapshot(
                profileId: 501, nickname: "Друг Фикстур", url: "/Друг+Фикстур",
                characters: [UserFavouriteEntity(
                    id: 501, name: "Naruto Uzumaki", russian: "Наруто Узумаки", image: nil, url: nil
                )],
                people: [UserFavouriteEntity(
                    id: 601, name: "Junko Takeuchi", russian: "Дзюнко Такэути", image: nil, url: nil
                )]
            ),
        ]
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
        friendActivity
    }

    func cachedSnapshot(userId: Int, allowStale: Bool) -> ProfileRepo.Snapshot? { nil }

    func snapshot(
        configuration: ShikimoriConfiguration,
        userId: Int,
        forceRefresh: Bool
    ) async throws -> ProfileRepo.Snapshot {
        if failProfileAccess {
            throw ShikimoriAPIError.httpStatus(code: 403, body: nil)
        }
        guard let snapshot = profileSnapshots[userId] else {
            throw ShikimoriAPIError.httpStatus(code: 404, body: nil)
        }
        return snapshot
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

    private static func makeSnapshot(
        profileId: Int,
        nickname: String,
        url: String? = nil,
        characters: [UserFavouriteEntity] = [],
        people: [UserFavouriteEntity] = []
    ) -> ProfileRepo.Snapshot {
        let stats = UserStats(
            statuses: UserStatsByKind(anime: [
                UserStatBucket(id: nil, groupedId: "completed", name: "completed", size: 4, value: nil, type: nil),
                UserStatBucket(id: nil, groupedId: "watching", name: "watching", size: 2, value: nil, type: nil),
                UserStatBucket(id: nil, groupedId: "planned", name: "planned", size: 1, value: nil, type: nil),
            ]),
            scores: UserStatsByKind(anime: [
                UserStatBucket(id: nil, groupedId: nil, name: "8", size: 3, value: nil, type: nil),
                UserStatBucket(id: nil, groupedId: nil, name: "10", size: 1, value: nil, type: nil),
            ]),
            types: nil
        )
        let profile = UserProfile(
            id: profileId, nickname: nickname, avatar: nil, image: nil, lastOnlineAt: nil,
            url: url, name: nickname, sex: nil, website: nil, birthOn: nil, fullYears: nil,
            locale: "ru", commonInfo: nil, stats: stats
        )
        let favourite = AnimeListItem(
            id: 700, name: "Favourite Offline", russian: "Избранное офлайн", image: nil,
            url: nil, kind: "tv", score: "8.0", status: "released", episodes: 12,
            episodesAired: 12, airedOn: nil, releasedOn: nil
        )
        return ProfileRepo.Snapshot(
            profile: profile, favourites: [favourite],
            favouriteCharacters: characters, favouritePeople: people
        )
    }
}

struct SocialFixtureHost: View {
    let auth: ShikimoriAuthController
    @StateObject private var socialNav: SocialNavigationState
    @StateObject private var history: NavigationHistoryStore
    @State private var openedAnimeId: Int?

    init(auth: ShikimoriAuthController) {
        self.auth = auth
        let nav = SocialNavigationState()
        nav.selectedTab = .discussions
        _socialNav = StateObject(wrappedValue: nav)
        let defaults = UserDefaults(suiteName: "SocialFixture.\(UUID().uuidString)")!
        _history = StateObject(wrappedValue: NavigationHistoryStore(defaults: defaults))
    }

    var body: some View {
        SocialView(
            auth: auth, socialNav: socialNav, history: history,
            onOpenAnime: { openedAnimeId = $0 }
        )
        .overlay(alignment: .topLeading) {
            if let openedAnimeId {
                Text("ID \(openedAnimeId)")
                    .font(.dsMono(10))
                    .padding(4)
                    .background(Color.black.opacity(0.6))
                    .foregroundStyle(.white)
                    .accessibilityIdentifier("social.fixtureOpenedAnime.\(openedAnimeId)")
            }
        }
        .frame(minWidth: 1180, minHeight: 720)
        .appTheme(.midnight)
    }
}
#endif

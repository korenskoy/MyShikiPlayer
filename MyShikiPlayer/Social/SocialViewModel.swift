//
//  SocialViewModel.swift
//  MyShikiPlayer
//
//  Model for SocialView: three tabs (friends / discussions / reviews).
//  Per-forum feed state so switching tabs doesn't lose data.
//

import Foundation
import Combine

enum SocialTab: String, CaseIterable, Identifiable, Codable {
    case friends
    case discussions
    case reviews
    var id: String { rawValue }
    var title: String {
        switch self {
        case .friends:     return "Друзья"
        case .discussions: return "Обсуждения"
        case .reviews:     return "Обзоры"
        }
    }
    /// Shikimori forum code for tabs tied to /api/topics.
    /// Shikimori only accepts a specific list of values (see API 422 response)
    /// — reviews use `critiques`, not `reviews`.
    var forum: String? {
        switch self {
        case .friends:     return nil
        case .discussions: return "animanga"
        case .reviews:     return "critiques"
        }
    }
}

/// Sections of the Discussions tab. Each one is a separate Shikimori forum
/// with its own feed cache, pagination and scroll position.
enum DiscussionSection: String, CaseIterable, Identifiable, Codable {
    case animanga
    case news
    case articles
    var id: String { rawValue }
    var title: String {
        switch self {
        case .animanga: return "Аниме и манга"
        case .news:     return "Новости"
        case .articles: return "Статьи"
        }
    }
    var forum: String { rawValue }
}

/// State for a single forum feed (discussions, reviews). Kept separate per
/// tab/section so pagination and scroll position don't get mixed up.
struct ForumFeedState: Equatable {
    var topics: [Topic] = []
    var page: Int = 1
    var canLoadMore: Bool = true
    var isLoading: Bool = false
    var isLoadingMore: Bool = false
    var error: String?
}

@MainActor
final class SocialViewModel: ObservableObject {
    @Published private(set) var discussionFeeds: [DiscussionSection: ForumFeedState] = [:]
    @Published var reviews = ForumFeedState()

    @Published private(set) var friendsActivity: [SocialRepo.FriendActivity] = []
    @Published private(set) var isLoadingFriends: Bool = false
    @Published private(set) var friendsError: String?

    private let pageSize = 30
    let repository: SocialRepository
    private var feedGenerations: [String: Int] = [:]

    init(repository: SocialRepository? = nil) {
        self.repository = repository ?? SocialRepo.shared
    }

    var discussions: ForumFeedState { discussionState(for: .animanga) }

    func discussionState(for section: DiscussionSection) -> ForumFeedState {
        discussionFeeds[section] ?? ForumFeedState()
    }

    // MARK: - Forum feeds (discussions / reviews)

    func reloadForumFeed(
        configuration: ShikimoriConfiguration,
        tab: SocialTab,
        section: DiscussionSection = .animanga,
        forceRefresh: Bool = false
    ) async {
        guard let forum = forumCode(for: tab, section: section) else { return }
        feedGenerations[forum, default: 0] += 1
        let generation = feedGenerations[forum] ?? 0
        var state = stateFor(tab: tab, section: section)
        if !forceRefresh, let cached = repository.cachedFeed(forum: forum, allowStale: true) {
            state.topics = cached
            state.page = 1
            state.canLoadMore = cached.count >= pageSize
        }
        state.isLoading = true
        state.error = nil
        state.isLoadingMore = false
        apply(state, to: tab, section: section)

        do {
            let topics = try await repository.feed(
                configuration: configuration,
                forum: forum,
                forceRefresh: forceRefresh
            )
            state.topics = topics
            state.page = 1
            state.canLoadMore = topics.count >= pageSize
        } catch {
            if state.topics.isEmpty {
                state.error = error.localizedDescription
            }
        }
        guard feedGenerations[forum] == generation else { return }
        state.isLoading = false
        apply(state, to: tab, section: section)
    }

    func loadForumFeedIfNeeded(
        configuration: ShikimoriConfiguration,
        tab: SocialTab,
        section: DiscussionSection = .animanga
    ) async {
        let state = stateFor(tab: tab, section: section)
        guard state.topics.isEmpty, !state.isLoading, state.canLoadMore, state.error == nil else { return }
        await reloadForumFeed(configuration: configuration, tab: tab, section: section)
    }

    func loadMoreForumFeed(
        configuration: ShikimoriConfiguration,
        tab: SocialTab,
        section: DiscussionSection = .animanga
    ) async {
        guard let forum = forumCode(for: tab, section: section) else { return }
        var state = stateFor(tab: tab, section: section)
        guard state.canLoadMore, !state.isLoadingMore, !state.isLoading else { return }
        let generation = feedGenerations[forum] ?? 0
        state.isLoadingMore = true
        apply(state, to: tab, section: section)

        let nextPage = state.page + 1
        do {
            let more = try await repository.feedPage(
                configuration: configuration,
                forum: forum,
                page: nextPage
            )
            guard feedGenerations[forum] == generation else { return }
            var existing = Set(state.topics.map(\.id))
            let fresh = more.filter { existing.insert($0.id).inserted }
            state.topics.append(contentsOf: fresh)
            state.page = nextPage
            state.canLoadMore = more.count >= pageSize
        } catch {
            guard feedGenerations[forum] == generation else { return }
            NetworkLogStore.shared.logAppError(
                "social_load_more_failed forum=\(forum) page=\(nextPage) err=\(error.localizedDescription)"
            )
        }
        guard feedGenerations[forum] == generation else { return }
        state.isLoadingMore = false
        apply(state, to: tab, section: section)
    }

    private func forumCode(for tab: SocialTab, section: DiscussionSection) -> String? {
        tab == .discussions ? section.forum : tab.forum
    }

    private func stateFor(tab: SocialTab, section: DiscussionSection) -> ForumFeedState {
        switch tab {
        case .discussions: return discussionState(for: section)
        case .reviews:     return reviews
        case .friends:     return ForumFeedState()
        }
    }

    private func apply(_ state: ForumFeedState, to tab: SocialTab, section: DiscussionSection) {
        switch tab {
        case .discussions: discussionFeeds[section] = state
        case .reviews:     reviews = state
        case .friends:     break
        }
    }

    // MARK: - Friends activity

    func reloadFriends(
        configuration: ShikimoriConfiguration,
        userId: Int,
        forceRefresh: Bool = false
    ) async {
        if !forceRefresh, let cached = repository.cachedFriendsActivity(userId: userId, allowStale: true) {
            friendsActivity = cached
        } else {
            isLoadingFriends = true
        }
        friendsError = nil
        do {
            friendsActivity = try await repository.friendsActivity(
                configuration: configuration,
                userId: userId,
                forceRefresh: forceRefresh
            )
        } catch {
            if friendsActivity.isEmpty {
                friendsError = error.localizedDescription
            }
        }
        isLoadingFriends = false
    }
}

//
//  SocialView.swift
//  MyShikiPlayer
//
//  Social screen: three tabs — Friends, Discussions, Reviews.
//  Discussions and reviews share the same mechanism (forum topics);
//  friends is a separate stream (friends + histories).
//
//  Tab and topic state live in `SocialNavigationState` (owned by AppShell)
//  so the global browser-style history can read/write them on goBack/goForward.
//

import SwiftUI

struct SocialView: View {
    @Environment(\.appTheme) private var theme
    @ObservedObject var auth: ShikimoriAuthController
    @ObservedObject var socialNav: SocialNavigationState
    @ObservedObject var history: NavigationHistoryStore
    @StateObject private var vm: SocialViewModel
    @State private var showsScrollTop = false
    @State private var topicScrollPositions: [String: Int] = [:]
    @State private var publicProfileTarget: PublicProfileTarget?

    let onOpenAnime: (Int) -> Void

    init(
        auth: ShikimoriAuthController,
        socialNav: SocialNavigationState,
        history: NavigationHistoryStore,
        onOpenAnime: @escaping (Int) -> Void
    ) {
        self.auth = auth
        self.socialNav = socialNav
        self.history = history
        self.onOpenAnime = onOpenAnime
        #if DEBUG
        if SocialFixture.enabled {
            _vm = StateObject(wrappedValue: SocialViewModel(repository: SocialFixture.repository))
            return
        }
        #endif
        _vm = StateObject(wrappedValue: SocialViewModel())
    }

    var body: some View {
        Group {
            if socialNav.isTopicOpen, let config = activeConfiguration {
                topicDetail(config: config)
            } else {
                feedView
            }
        }
        .background(theme.bg)
        .task(id: auth.profile?.id) {
            await loadActiveTab()
        }
        .onChange(of: socialNav.selectedTab) { _, newTab in
            Task { await loadActiveTab() }
            guard !history.isNavigating else { return }
            history.push(.socialTab(newTab))
        }
        .onChange(of: socialNav.discussionSection) { _, _ in
            Task { await loadActiveTab() }
        }
        .onChange(of: socialNav.openedTopicId) { _, newId in
            guard !history.isNavigating else { return }
            guard let id = newId else { return }
            history.push(.socialTopic(id: id, title: socialNav.openedTopicTitle))
        }
        .sheet(item: $publicProfileTarget) { target in
            PublicProfileSheet(
                userId: target.id,
                initialNickname: target.nickname,
                configuration: target.configuration,
                currentUserId: auth.profile?.id,
                repository: profileRepository,
                openSite: { url in
                    #if DEBUG
                    if SocialFixture.enabled { return true }
                    #endif
                    return NSWorkspace.shared.open(url)
                },
                onOpenAnime: { id in
                    publicProfileTarget = nil
                    onOpenAnime(id)
                },
                onClose: { publicProfileTarget = nil }
            )
            .appTheme(theme)
        }
    }

    // MARK: - Topic detail

    @ViewBuilder
    private func topicDetail(config: ShikimoriConfiguration) -> some View {
        if let seed = socialNav.openedTopicSeed {
            TopicDetailView(
                configuration: config,
                topic: seed,
                repository: vm.repository,
                onClose: { socialNav.closeTopic() },
                onOpenAnime: { id in
                    socialNav.closeTopic()
                    onOpenAnime(id)
                },
                onOpenUser: { id, nickname in openUserProfile(id: id, nickname: nickname) },
                onTitleResolved: { id, title in
                    history.updateSocialTopicTitle(id: id, title: title)
                }
            )
            .id(seed.id)
        } else if let id = socialNav.restoredTopicId {
            TopicDetailView(
                configuration: config,
                topicId: id,
                title: socialNav.restoredTopicTitle,
                repository: vm.repository,
                onClose: { socialNav.closeTopic() },
                onOpenAnime: { animeId in
                    socialNav.closeTopic()
                    onOpenAnime(animeId)
                },
                onOpenUser: { id, nickname in openUserProfile(id: id, nickname: nickname) },
                onTitleResolved: { topicId, title in
                    history.updateSocialTopicTitle(id: topicId, title: title)
                }
            )
            .id(id)
        }
    }

    private var feedView: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    // Anchor for the scroll-to-top button. Zero-height so it
                    // doesn't push real content; .top in `scrollTo` lands the
                    // viewport here.
                    Color.clear.frame(height: 0).id(Self.feedTopAnchor)
                    header
                    SocialTabBar(selected: $socialNav.selectedTab)
                        .padding(.top, 18)
                        .padding(.bottom, socialNav.selectedTab == .discussions ? 12 : 16)
                    if socialNav.selectedTab == .discussions {
                        SocialForumSectionMenu(selected: $socialNav.discussionSection)
                            .padding(.bottom, 16)
                    }
                    tabContent
                    Spacer(minLength: 48)
                }
                .padding(.horizontal, 40)
                .padding(.top, 24)
                .frame(maxWidth: 820)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollPosition(id: activeTopicScrollBinding, anchor: .top)
            .id(activeFeedKey)
            .onScrollGeometryChange(for: CGFloat.self) { geo in
                geo.contentOffset.y
            } action: { _, newOffset in
                let shouldShow = ScrollTopThresholds.shouldShow(
                    previous: showsScrollTop,
                    offset: newOffset
                )
                guard shouldShow != showsScrollTop else { return }
                withAnimation(.easeOut(duration: 0.18)) {
                    showsScrollTop = shouldShow
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if showsScrollTop {
                    ScrollTopButton {
                        withAnimation(.easeInOut(duration: 0.35)) {
                            proxy.scrollTo(Self.feedTopAnchor, anchor: .top)
                        }
                    }
                    .padding(.trailing, 24)
                    .padding(.bottom, 24)
                    .transition(.opacity.combined(with: .scale(scale: 0.85, anchor: .bottomTrailing)))
                }
            }
        }
    }

    private static let feedTopAnchor = "social.feed.top"

    private var activeFeedKey: String {
        switch socialNav.selectedTab {
        case .friends:     return "friends"
        case .discussions: return socialNav.discussionSection.forum
        case .reviews:     return SocialTab.reviews.forum ?? "critiques"
        }
    }

    private var activeTopicScrollBinding: Binding<Int?> {
        let key = activeFeedKey
        return Binding(
            get: { topicScrollPositions[key] },
            set: { newValue in
                guard activeFeedKey == key, !socialNav.isTopicOpen else { return }
                topicScrollPositions[key] = newValue
            }
        )
    }

    private var activeConfiguration: ShikimoriConfiguration? {
        #if DEBUG
        if SocialFixture.enabled { return .testing() }
        #endif
        return auth.configuration
    }

    // MARK: - Header

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("Лента")
                    .font(.dsTitle(28, weight: .bold))
                    .tracking(-0.4)
                    .foregroundStyle(theme.fg)
                Spacer()
                Button(action: refreshActiveTab) {
                    HStack(spacing: 6) {
                        DSIcon(name: .refresh, size: 13, weight: .semibold)
                        Text("Обновить")
                            .font(.dsBody(12, weight: .medium))
                    }
                    .foregroundStyle(theme.fg2)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(theme.chipBg)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .stroke(theme.line, lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: - Tab content

    @ViewBuilder
    private var tabContent: some View {
        switch socialNav.selectedTab {
        case .friends:
            friendsContent
        case .discussions:
            forumContent(
                state: vm.discussionState(for: socialNav.discussionSection),
                tab: .discussions,
                section: socialNav.discussionSection
            )
        case .reviews:
            forumContent(state: vm.reviews, tab: .reviews)
        }
    }

    @ViewBuilder
    private var friendsContent: some View {
        if vm.friendsActivity.isEmpty {
            if vm.isLoadingFriends {
                centeredSpinner
            } else if let err = vm.friendsError {
                errorBlock(title: "Не удалось загрузить друзей", message: err) {
                    refreshActiveTab()
                }
            } else if auth.profile == nil {
                centeredText("Авторизуйтесь, чтобы увидеть ленту друзей.")
            } else {
                centeredText("Пока никого нет в списке друзей.")
            }
        } else {
            LazyVStack(alignment: .leading, spacing: 12) {
                ForEach(vm.friendsActivity) { activity in
                    FriendActivityCard(
                        activity: activity,
                        onOpenAnime: onOpenAnime,
                        onOpenUser: { id, nickname in
                            openUserProfile(id: id, nickname: nickname)
                        }
                    )
                }
            }
        }
    }

    @ViewBuilder
    private func forumContent(
        state: ForumFeedState,
        tab: SocialTab,
        section: DiscussionSection = .animanga
    ) -> some View {
        if state.topics.isEmpty {
            if state.isLoading {
                centeredSpinner
            } else if let err = state.error {
                errorBlock(title: emptyTitle(for: tab), message: err) {
                    refreshActiveTab()
                }
            } else {
                centeredText(emptyMessage(for: tab))
            }
        } else {
            LazyVStack(alignment: .leading, spacing: 12) {
                ForEach(state.topics, id: \.id) { topic in
                    TopicCard(topic: topic) { socialNav.openTopic(topic) }
                }
                loadMoreFooter(state: state, tab: tab, section: section)
            }
            .scrollTargetLayout()
        }
    }

    @ViewBuilder
    private func loadMoreFooter(
        state: ForumFeedState,
        tab: SocialTab,
        section: DiscussionSection = .animanga
    ) -> some View {
        if state.isLoadingMore {
            HStack {
                Spacer()
                ProgressView().controlSize(.small)
                Spacer()
            }
            .padding(.vertical, 16)
        } else if state.canLoadMore {
            Button {
                Task {
                    guard let config = activeConfiguration else { return }
                    await vm.loadMoreForumFeed(configuration: config, tab: tab, section: section)
                }
            } label: {
                Text("Загрузить ещё")
                    .font(.dsMono(11, weight: .semibold))
                    .tracking(1)
                    .foregroundStyle(theme.accent)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .frame(maxWidth: .infinity)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(theme.chipBg)
                    )
            }
            .buttonStyle(.plain)
            .padding(.top, 6)
        }
    }
}

extension SocialView {
    private var profileRepository: ProfileRepository? {
        #if DEBUG
        if SocialFixture.enabled { return SocialFixture.repository }
        #endif
        return nil
    }

    private func openUserProfile(id: Int, nickname: String?) {
        guard id > 0, let configuration = activeConfiguration else { return }
        publicProfileTarget = PublicProfileTarget(id: id, nickname: nickname, configuration: configuration.withAccessToken(nil))
    }

    // MARK: - Labels

    private func emptyTitle(for tab: SocialTab) -> String {
        switch tab {
        case .reviews:     return "Не удалось загрузить обзоры"
        case .discussions: return "Не удалось загрузить ленту"
        case .friends:     return "Не удалось загрузить"
        }
    }

    private func emptyMessage(for tab: SocialTab) -> String {
        switch tab {
        case .reviews:     return "Обзоров пока нет."
        case .discussions: return "В ленте пока пусто."
        case .friends:     return "Нет друзей."
        }
    }

    // MARK: - States

    private var centeredSpinner: some View {
        HStack {
            Spacer()
            ProgressView().controlSize(.small)
            Spacer()
        }
        .padding(.vertical, 80)
    }

    private func centeredText(_ text: String) -> some View {
        Text(text)
            .font(.dsBody(13))
            .foregroundStyle(theme.fg3)
            .frame(maxWidth: .infinity, alignment: .center)
            .padding(.vertical, 80)
    }

    private func errorBlock(title: String, message: String, retry: @escaping () -> Void) -> some View {
        VStack(spacing: 10) {
            Text(title)
                .font(.dsTitle(16, weight: .semibold))
                .foregroundStyle(theme.fg)
            Text(message)
                .font(.dsBody(12))
                .foregroundStyle(theme.fg3)
                .multilineTextAlignment(.center)
            Button("Повторить", action: retry)
                .buttonStyle(.bordered)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 80)
    }

    // MARK: - Load helpers

    private func loadActiveTab() async {
        guard let config = activeConfiguration else { return }
        switch socialNav.selectedTab {
        case .friends:
            #if DEBUG
            if SocialFixture.enabled {
                await vm.reloadFriends(configuration: config, userId: SocialFixture.friendFeedUserId)
                return
            }
            #endif
            guard let userId = auth.profile?.id else { return }
            await vm.reloadFriends(configuration: config, userId: userId)
        case .discussions, .reviews:
            await vm.loadForumFeedIfNeeded(
                configuration: config,
                tab: socialNav.selectedTab,
                section: socialNav.discussionSection
            )
        }
    }

    private func refreshActiveTab() {
        Task {
            guard let config = activeConfiguration else { return }
            switch socialNav.selectedTab {
            case .friends:
                #if DEBUG
                if SocialFixture.enabled {
                    await vm.reloadFriends(
                        configuration: config, userId: SocialFixture.friendFeedUserId, forceRefresh: true
                    )
                    return
                }
                #endif
                guard let userId = auth.profile?.id else { return }
                await vm.reloadFriends(configuration: config, userId: userId, forceRefresh: true)
            case .discussions, .reviews:
                await vm.reloadForumFeed(
                    configuration: config,
                    tab: socialNav.selectedTab,
                    section: socialNav.discussionSection,
                    forceRefresh: true
                )
            }
        }
    }
}

private struct PublicProfileTarget: Identifiable {
    let id: Int
    let nickname: String?
    let configuration: ShikimoriConfiguration
}

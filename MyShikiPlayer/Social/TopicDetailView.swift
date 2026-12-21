//
//  TopicDetailView.swift
//  MyShikiPlayer
//
//  Full topic: hero (author + title) + body (plain) + linked anime card
//  + list of comments. Opens on top of SocialView.
//

import SwiftUI

struct TopicDetailView: View {
    @Environment(\.appTheme) var theme
    @StateObject var vm: TopicDetailViewModel

    let configuration: ShikimoriConfiguration
    let onClose: () -> Void
    let onOpenAnime: (Int) -> Void
    let onOpenUser: ((Int, String?) -> Void)?
    /// Reports the resolved topic title to the global navigation history
    /// (replaces a stub like "Обсуждение" once the data has loaded).
    let onTitleResolved: (Int, String) -> Void

    init(
        configuration: ShikimoriConfiguration,
        topicId: Int,
        seed: Topic?,
        title: String?,
        repository: TopicRepository,
        onClose: @escaping () -> Void,
        onOpenAnime: @escaping (Int) -> Void,
        onOpenUser: ((Int, String?) -> Void)? = nil,
        onTitleResolved: @escaping (Int, String) -> Void = { _, _ in }
    ) {
        self.configuration = configuration
        self.onClose = onClose
        self.onOpenAnime = onOpenAnime
        self.onOpenUser = onOpenUser
        self.onTitleResolved = onTitleResolved
        let initial = seed ?? title.map { Topic(
            id: topicId, topicTitle: $0, body: nil, htmlBody: nil,
            createdAt: nil, commentsCount: nil, forum: nil, user: nil,
            type: nil, linkedId: nil, linkedType: nil, linked: nil
        ) }
        _vm = StateObject(wrappedValue: TopicDetailViewModel(
            topicId: topicId, seed: initial, repository: repository
        ))
    }

    @State private var highlightedCommentId: Int?
    /// Currently lightboxed image (tapped from topic body or any comment).
    /// `nil` keeps the lightbox dismissed. Single-image presentation — the
    /// lightbox renders one URL at a time, no cross-thread gallery navigation.
    @State private var lightboxImageURL: URL?
    /// Drives the floating "scroll to top" pill. Updated from
    /// `onScrollGeometryChange` with hysteresis (see `ScrollTopThresholds`).
    @State private var showsScrollTop = false
    @State private var entityPresentation: ShikimoriEntityPresentation?

    fileprivate static let scrollTopAnchor = "topic.detail.top"

    /// Window width below which the sidebar collapses to keep the main column
    /// wide enough to host the 180pt meta column + body. Picked empirically
    /// against the design's 1500-wide canvas (1fr / 320 + 28 gap + 80 padding
    /// ≈ 1100 minimum).
    private static let sidebarBreakpoint: CGFloat = 1100

    var body: some View {
        ZStack {
            GeometryReader { geo in
                let showSidebar = geo.size.width >= Self.sidebarBreakpoint
                ScrollViewReader { proxy in
                    ScrollView {
                        // Zero-height anchor at the very top of the scroll
                        // content so `proxy.scrollTo` lands the viewport on
                        // pixel 0 regardless of column layout.
                        Color.clear
                            .frame(height: 0)
                            .id(Self.scrollTopAnchor)
                        HStack(alignment: .top, spacing: 28) {
                            mainColumn(proxy: proxy)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            if showSidebar {
                                TopicSidebar(
                                    topic: vm.topic,
                                    stats: vm.linkedAnimeStats,
                                    isLoadingStats: vm.isLoadingLinkedAnimeStats,
                                    onOpenAnime: onOpenAnime
                                )
                                .frame(width: 320)
                            }
                        }
                        .padding(.horizontal, 40)
                        .padding(.top, 24)
                        .padding(.bottom, 48)
                        .frame(maxWidth: 1500)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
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
                                    proxy.scrollTo(Self.scrollTopAnchor, anchor: .top)
                                }
                            }
                            .padding(.trailing, 24)
                            .padding(.bottom, 24)
                            .transition(.opacity.combined(with: .scale(scale: 0.85, anchor: .bottomTrailing)))
                        }
                    }
                }
            }
            .background(theme.bg)

            // Single-image lightbox overlay shared by topic body and all
            // comment rows. Tapping any inline image sets `lightboxImageURL`,
            // which translates into the array+index API the lightbox expects.
            ImageLightbox(
                urls: lightboxImageURL.map { [$0] } ?? [],
                selectedIndex: Binding(
                    get: { lightboxImageURL == nil ? nil : 0 },
                    set: { if $0 == nil { lightboxImageURL = nil } }
                )
            )
        }
        .task {
            await vm.load(configuration: configuration)
            if let topic = vm.topic, let title = topic.topicTitle, !title.isEmpty {
                onTitleResolved(topic.id, title)
            }
            await vm.loadLinkedAnimeStats(configuration: configuration)
        }
        .sheet(item: $entityPresentation) { presentation in
            ShikimoriEntitySheet(
                route: presentation.route,
                initialSeed: presentation.seed,
                configuration: configuration,
                onOpenAnime: { item in
                    entityPresentation = nil
                    onOpenAnime(item.id)
                },
                onClose: { entityPresentation = nil }
            )
            .appTheme(theme)
        }
    }

    /// Main column — back-link, hero, topic body, then the flat-thread
    /// comments section. The linked-anime card is owned by the right sidebar
    /// (`RailPosterCTA`) so we don't duplicate it here. The auto-generated
    /// "Топик обсуждения [anime=N]…[/anime]." stub Shikimori uses for anime
    /// EntryTopics is also skipped — the title and poster already convey it.
    @ViewBuilder
    private func mainColumn(proxy: ScrollViewProxy) -> some View {
        // Vertical rhythm is paddings, not VStack spacing, so the gap below
        // the breadcrumbs can collapse to ~12pt for stub anime topics where
        // no body block sits between the hero and the comments header.
        let bodyShown: Bool = {
            guard let topic = vm.topic else { return false }
            return !vm.topicSegments.isEmpty && !isStubEntryTopic(topic)
        }()
        // Tight (12pt) only when the hero is shown without a body underneath;
        // every other case keeps the standard 24pt rhythm.
        let commentsTopPad: CGFloat = (vm.topic != nil && !bodyShown) ? 12 : 24

        VStack(alignment: .leading, spacing: 0) {
            backLink
            if let topic = vm.topic {
                topicHero(topic)
                    .padding(.top, 24)
                if bodyShown {
                    FormattedBody(
                        segments: vm.topicSegments,
                        onOpenAnimeId: onOpenAnime,
                        onOpenCharacterId: openCharacter,
                        onOpenPersonId: openPerson,
                        onOpenImageURL: { lightboxImageURL = $0 },
                        commentResolvers: buildTopicResolvers()
                    )
                    .padding(.top, 24)
                }
            }
            commentsSection(proxy: proxy)
                .padding(.top, commentsTopPad)
            Spacer(minLength: 48)
        }
    }

    /// Anime EntryTopics on Shikimori always carry an auto-generated
    /// "Топик обсуждения …" body — there's no human-authored content to
    /// surface, so we skip the body block entirely. We rely on `linkedType`
    /// rather than scanning the body itself because the stub localises to
    /// other languages and BBCode quirks would otherwise leak through.
    private func isStubEntryTopic(_ topic: Topic) -> Bool {
        topic.linkedType == "Anime" && topic.linkedId != nil
    }

    /// Scrolls to the post with the given comment id and flashes it briefly so
    /// the user can pick it out after a parent-chip jump.
    private func jumpToComment(_ id: Int, proxy: ScrollViewProxy) {
        withAnimation(.easeInOut(duration: 0.25)) {
            proxy.scrollTo(id, anchor: .top)
        }
        withAnimation(.easeInOut(duration: 0.15)) {
            highlightedCommentId = id
        }
        Task {
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            await MainActor.run {
                if highlightedCommentId == id {
                    withAnimation(.easeInOut(duration: 0.25)) {
                        highlightedCommentId = nil
                    }
                }
            }
        }
    }
}

// MARK: - View helpers (extension keeps the main struct body within
// SwiftLint's type_body_length budget; private members on an extension of
// the same type stay accessible to the main body's view builders).

extension TopicDetailView {

    // MARK: - Back link (inline, scrolls with content)

    private var backLink: some View {
        Button(action: onClose) {
            HStack(spacing: 6) {
                DSIcon(name: .chevL, size: 12, weight: .semibold)
                Text("К ленте")
                    .font(.dsMono(11, weight: .medium))
                    .tracking(1)
            }
            .foregroundStyle(theme.fg3)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Вернуться к ленте")
        .accessibilityIdentifier("social.topic.back")
    }

    // MARK: - Hero

    private func topicHero(_ topic: Topic) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                if let user = topic.user, let userId = user.id, userId > 0, let onOpenUser {
                    Button {
                        onOpenUser(userId, user.nickname)
                    } label: {
                        HStack(spacing: 12) {
                            TopicAvatar(user: user, size: 40)
                            authorNameBlock(topic)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("Открыть профиль")
                    .accessibilityIdentifier("social.topic.author.\(userId)")
                } else {
                    TopicAvatar(user: topic.user, size: 40)
                    authorNameBlock(topic)
                }
                Spacer()
            }
            Text(topic.topicTitle ?? "Без заголовка")
                .font(.dsTitle(26, weight: .bold))
                .tracking(-0.4)
                .foregroundStyle(theme.fg)
                .multilineTextAlignment(.leading)
            breadcrumb(topic)
        }
    }

    private func authorNameBlock(_ topic: Topic) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(topic.user?.nickname ?? "—")
                .font(.dsBody(13, weight: .semibold))
                .foregroundStyle(theme.fg)
            Text(headerSubline(topic))
                .font(.dsMono(11))
                .foregroundStyle(theme.fg3)
        }
    }

    // MARK: - Comments

    private func commentsSection(proxy: ScrollViewProxy) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            TopicCommentsHeader(vm: vm, configuration: configuration)

            if vm.comments.isEmpty && vm.isLoading {
                ProgressView()
                    .controlSize(.small)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 20)
            } else if vm.comments.isEmpty {
                Text("Комментариев пока нет.")
                    .font(.dsBody(12))
                    .foregroundStyle(theme.fg3)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 20)
            } else {
                let resolvers = buildCommentResolvers()
                let topicAuthorId = vm.topic?.user?.id
                let jump = { (id: Int) in jumpToComment(id, proxy: proxy) }
                let border = RoundedRectangle(cornerRadius: 12, style: .continuous)

                TopicOlderCommentsButton(vm: vm, configuration: configuration, proxy: proxy)
                pageNav
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(vm.comments.enumerated()), id: \.element.id) { idx, comment in
                        LinearPostRow(
                            comment: comment,
                            isFirst: idx == 0,
                            segments: vm.commentSegments[comment.id],
                            isTopicAuthor: topicAuthorId != nil && comment.user?.id == topicAuthorId,
                            parentRef: vm.parentRefs[comment.id],
                            isHighlighted: highlightedCommentId == comment.id,
                            onOpenAnimeId: onOpenAnime,
                            onOpenCharacterId: openCharacter,
                            onOpenPersonId: openPerson,
                            onOpenCommentId: jump,
                            onOpenImageURL: { lightboxImageURL = $0 },
                            commentResolvers: resolvers,
                            onJumpToParent: jump
                        )
                        .id(comment.id)
                    }
                }
                .padding(.horizontal, 22)
                .background(border.fill(theme.card))
                .overlay(border.stroke(theme.line, lineWidth: 1))
                pageNav
            }
        }
    }

    /// Decorative pager — actual paging is driven by the "Загрузить ещё"
    /// control above the list. Hidden until we know `topic.commentsCount`,
    /// otherwise `currentPage` would jump from 1 to N as soon as the topic
    /// resolves.
    @ViewBuilder
    private var pageNav: some View {
        let totalPages = vm.totalPages
        if totalPages > 0 {
            let loadedPages = max(1, vm.loadedPagesCount)
            let current = max(1, totalPages - loadedPages + 1)
            LinearPageNav(
                currentPage: current,
                totalPages: totalPages,
                loaded: vm.comments.count,
                total: vm.topic?.commentsCount ?? vm.comments.count
            )
        }
    }

    // MARK: - Helpers

    private func headerSubline(_ topic: Topic) -> String {
        // Forum name moved into the breadcrumb under the title — keep only
        // the relative timestamp here so the author block stays compact.
        guard let created = topic.createdAt else { return "" }
        return AppFormatters.relativeRu.localizedString(for: created, relativeTo: Date())
    }
}

extension TopicDetailView {
    private func openCharacter(_ id: Int) {
        guard id > 0 else { return }
        entityPresentation = ShikimoriEntityPresentation(route: .character(id: id), seed: nil)
    }

    private func openPerson(_ id: Int) {
        guard id > 0 else { return }
        entityPresentation = ShikimoriEntityPresentation(route: .person(id: id), seed: nil)
    }
}

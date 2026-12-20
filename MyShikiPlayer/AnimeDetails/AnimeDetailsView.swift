//
//  AnimeDetailsView.swift
//  MyShikiPlayer
//
//  Anime detail screen. Takes only shikimoriId — loads everything else by
//  itself. Top hero + two-column main section (1fr + 340px right column
//  with Score / Info table / Community stats).
//

import AppKit
import SwiftUI

private enum EpisodeDiscussionPrompt: Identifiable {
    case notFound(episode: Int, generalTopicId: Int?)
    case failed(episode: Int)

    var id: String {
        switch self {
        case .notFound(let episode, let generalTopicId):
            return "notFound-\(episode)-\(generalTopicId.map(String.init) ?? "nil")"
        case .failed(let episode):
            return "failed-\(episode)"
        }
    }
}

struct AnimeDetailsView: View {
    @Environment(\.appTheme) private var theme
    @ObservedObject var auth: ShikimoriAuthController
    @StateObject private var vm: AnimeDetailsViewModel
    @State private var editor: UserRateEditorViewModel?
    @State private var playerWindowCoordinator = PlayerWindowCoordinator()
    @State private var linkCopiedFlash: Bool = false
    @State private var lightboxIndex: Int? = nil
    @State private var episodesCollapsed: Bool
    @State private var episodeJump: EpisodeJump?
    @State private var showTranslations = false
    @State private var pendingMarkEpisode: (from: Int, to: Int)?
    @AppStorage(SettingsKeys.autoWatchMissedEpisodes) private var localMissedEpisodesEnabled = false
    @State private var consumedWatchRequestId: UUID?
    @State private var quickFilter: CatalogQuickFilter?
    @State private var episodeDiscussionTask: Task<Void, Never>?
    @State private var episodeDiscussionPrompt: EpisodeDiscussionPrompt?

    let onClose: () -> Void
    let onOpenAnime: (AnimeListItem) -> Void
    let onOpenAnimeId: ((Int) -> Void)?
    let onTitleResolved: ((Int, String) -> Void)?
    /// Opens the title's Shikimori discussion topic inside the in-app Social
    /// screen. Nil when the host does not wire navigation (e.g. previews).
    let onOpenTopic: ((Int, String?) -> Void)?
    let watchRequest: HomeWatchRequest?
    let onWatchRequestConsumed: () -> Void
    private let configuration: ShikimoriConfiguration
    private let suppliedUserId: Int?
    private var editorUserId: Int? { suppliedUserId ?? auth.profile?.id }

    init(
        auth: ShikimoriAuthController,
        configuration: ShikimoriConfiguration,
        shikimoriId: Int,
        repository: AnimeDetailsRepository? = nil,
        onClose: @escaping () -> Void,
        onOpenAnime: @escaping (AnimeListItem) -> Void,
        onOpenAnimeId: ((Int) -> Void)? = nil,
        onTitleResolved: ((Int, String) -> Void)? = nil,
        onOpenTopic: ((Int, String?) -> Void)? = nil,
        currentUserId: Int? = nil,
        mutations: UserRateMutating? = nil,
        watchRequest: HomeWatchRequest? = nil,
        onWatchRequestConsumed: @escaping () -> Void = {}
    ) {
        self.auth = auth
        self.configuration = configuration
        suppliedUserId = currentUserId
        self.onClose = onClose
        self.onOpenAnime = onOpenAnime
        self.onOpenAnimeId = onOpenAnimeId
        self.onTitleResolved = onTitleResolved
        self.onOpenTopic = onOpenTopic
        self.watchRequest = watchRequest
        self.onWatchRequestConsumed = onWatchRequestConsumed
        let service = mutations ?? UserRateMutationService.shared
        _vm = StateObject(wrappedValue: AnimeDetailsViewModel(
            shikimoriId: shikimoriId,
            configuration: configuration,
            currentUserId: currentUserId ?? auth.profile?.id,
            translationClient: repository as? ShikicinemaServing,
            repository: repository ?? AnimeDetailRepo.shared,
            mutations: service
        ))
        let storedCollapsed = UserDefaults.standard
            .object(forKey: Self.episodesCollapsedKey(shikimoriId: shikimoriId)) as? Bool ?? false
        _episodesCollapsed = State(initialValue: storedCollapsed)
    }

    private static func episodesCollapsedKey(shikimoriId: Int) -> String {
        "details.episodes.collapsed.\(shikimoriId)"
    }

    var body: some View {
        ScrollViewReader { proxy in
            content.task(id: episodeJump) {
                guard let target = episodeJump else { return }
                await Task.yield()
                guard !Task.isCancelled else { return }

                proxy.scrollTo("episode.target.\(target.episode)", anchor: .center)
            }
        }
        .onChange(of: localMissedEpisodesEnabled) { _, _ in
            vm.missedEpisodesSettingChanged()
        }
        .onChange(of: vm.gridEpisodeCount) { episodeJump = nil }
        .onDisappear {
            episodeDiscussionTask?.cancel()
            episodeDiscussionTask = nil
            episodeDiscussionPrompt = nil
            vm.cancelEpisodeDiscussion()
        }
    }

    private var content: some View {
        ZStack(alignment: .topLeading) {
            theme.bg.ignoresSafeArea()

            ScrollView(showsIndicators: true) {
                VStack(alignment: .leading, spacing: 0) {
                    DetailsHero(
                        vm: vm,
                        onWatch: openPlayer,
                        onShowTranslations: { showTranslations = true },
                        onToggleFavorite: { Task { await vm.toggleFavorite() } },
                        onOpenOnShikimori: openOnShikimori,
                        onCopyLink: copyLinkToClipboard,
                        onOpenTopic: openDiscussionTopic,
                        onOpenCatalogFilter: { quickFilter = $0 },
                        statusButton: AnyView(statusButton),
                        studioButton: AnyView(studioButton),
                        externalLinksButton: AnyView(ExternalLinksButton(
                            animeId: vm.shikimoriId, configuration: configuration
                        ).id(vm.shikimoriId)),
                        linkCopiedFlash: $linkCopiedFlash
                    )

                    main
                        .padding(.horizontal, 40)
                        .padding(.bottom, 48)
                        .frame(maxWidth: 1440)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }

            ImageLightbox(
                urls: screenshotOriginalURLs,
                previews: vm.allScreenshots.map { ScreenshotsSection.urlFor(raw: $0.preview) },
                selectedIndex: $lightboxIndex
            )
        }
        .task {
            await vm.load()
            #if DEBUG
            if LibraryFixture.detailsEnabled, ProcessInfo.processInfo.arguments.contains("-auto-watch-error-ui-test") {
                vm.autoWatchStatus.report(AutoWatchSyncFailure(
                    userId: LibraryFixture.userId, animeId: vm.shikimoriId, rateId: vm.userRateId,
                    episode: 2, previousEpisodesWatched: vm.userEpisodesWatched
                ))
            }
            if LibraryFixture.detailsEnabled,
               ProcessInfo.processInfo.arguments.contains("-local-missed-episodes-ui-test") {
                vm.seedLocalMissedEpisodesForUITest([3])
            }
            #endif
        }
        .task(id: vm.primaryResolved ? watchRequest?.id : nil) {
            guard vm.primaryResolved else { return }
            await handleWatchRequestIfNeeded()
        }
        .alert(
            "Отметить просмотр?",
            isPresented: Binding(
                get: { pendingMarkEpisode != nil },
                set: { if !$0 { pendingMarkEpisode = nil } }
            ),
            presenting: pendingMarkEpisode
        ) { mark in
            Button("Отменить", role: .cancel) {}
            Button("Отметить") {
                Task {
                    await vm.markEpisodesWatched(upTo: mark.to, from: mark.from, expectedUserId: editorUserId)
                }
            }
        } message: { mark in
            Text("Просмотрено по \(mark.to)-ю включительно.\nБыло: \(mark.from), станет: \(mark.to).")
        }
        .alert("Не удалось отметить просмотр", isPresented: $vm.episodeMarkFailed) {
            Button("Закрыть", role: .cancel) {}
        } message: {
            Text("Прогресс не изменился. Попробуйте ещё раз.")
        }
        .alert("Не удалось изменить статус", isPresented: Binding(
            get: { vm.relatedStatusError != nil },
            set: { if !$0 { vm.relatedStatusError = nil } }
        )) {
            Button("Закрыть", role: .cancel) {}
        } message: {
            Text(vm.relatedStatusError ?? "")
        }
        .alert(item: $episodeDiscussionPrompt) { prompt in
            switch prompt {
            case .notFound(let episode, let generalTopicId):
                if let generalTopicId {
                    return Alert(
                        title: Text("Обсуждение серии \(episode) не найдено"),
                        message: Text("Можно открыть общую тему тайтла."),
                        primaryButton: .default(Text("Открыть общую тему")) {
                            onOpenTopic?(generalTopicId, vm.title)
                        },
                        secondaryButton: .cancel(Text("Закрыть"))
                    )
                }
                return Alert(
                    title: Text("Обсуждение серии \(episode) не найдено"),
                    message: Text("Отдельной темы для этой серии нет."),
                    dismissButton: .cancel(Text("Закрыть"))
                )
            case .failed(let episode):
                return Alert(
                    title: Text("Не удалось загрузить обсуждение"),
                    message: Text("Проверьте подключение и попробуйте ещё раз."),
                    primaryButton: .default(Text("Повторить")) {
                        discussEpisode(episode)
                    },
                    secondaryButton: .cancel(Text("Закрыть"))
                )
            }
        }
        .userRateEditor($editor, currentUserId: editorUserId) { _, result in
            vm.apply(mutationResult: result)
        }
        .task(id: vm.translations.includesAnime365) {
            if vm.translations.includesAnime365, !vm.isAnons, let client = vm.translations.client as? ShikicinemaClient {
                await client.preloadSeries(animeId: vm.shikimoriId)
            }
        }
        .task(id: watchRequest == nil && vm.translations.includesAnime365 ? vm.catalogEpisode : nil) {
            guard watchRequest == nil else { return }
            if let episode = vm.catalogEpisode { await vm.translations.load(episode) }
        }
        .modifier(TranslationPrompts(playback: vm.playback, auth: auth, onStarted: showPlayer))
        .modifier(OtherTranslationsSheet(
            isPresented: $showTranslations,
            playback: vm.playback,
            auth: auth,
            watched: vm.userEpisodesWatched,
            episodeCount: vm.detail?.episodeCountForPickerFallback,
            onStarted: showPlayer
        ))
        .overlay {
            loadingOverlay
        }
        .disabled(quickFilter != nil)
        .accessibilityHidden(quickFilter != nil)
        .overlay { quickCatalog }
        .onChange(of: vm.detail?.id) { _, _ in
            // As soon as detail arrives — notify history about the title.
            // Use the computed vm.title (with fallback to romaji/"—").
            guard vm.detail != nil else { return }
            let resolved = vm.title
            guard resolved != "—", !resolved.isEmpty else { return }
            onTitleResolved?(vm.shikimoriId, resolved)
        }
    }
}

extension AnimeDetailsView {
    @ViewBuilder
    private var quickCatalog: some View {
        if let quickFilter {
            CatalogQuickSelectionView(
                selection: quickFilter,
                configuration: configuration,
                onOpenAnime: { item in
                    self.quickFilter = nil
                    if item.id != vm.shikimoriId { onOpenAnime(item) }
                },
                onBack: { self.quickFilter = nil }
            )
            .transition(.opacity)
        }
    }

    // MARK: - Status + Studio popovers (wired here, rendered inside hero)

    private var statusButton: some View {
        StatusPickerButton(
            currentStatus: vm.userStatus,
            isUpdating: vm.isUpdatingList,
            onSelect: { status in
                Task { await vm.setStatus(status) }
            }
        )
    }

    private var studioButton: some View {
        let catalog = vm.translations
        let episode = vm.nextEpisodeToWatch
        let target = vm.catalogEpisode ?? episode
        return StudioPickerButton(
            options: catalog.options(for: episode),
            selected: catalog.selected(for: episode),
            loading: catalog.loading.contains(target),
            failed: catalog.failed.contains(target),
            kodikLoading: catalog.kodikLoading,
            kodikFailed: catalog.kodikFailed,
            onRetry: { Task { await catalog.load(target) } },
            onRetryKodik: { Task { await catalog.retryKodik() } },
            onSelect: catalog.choose
        )
        .disabled(vm.isPreparingPlayback)
    }

    // MARK: - Main content

    @ViewBuilder
    private var main: some View {
        if vm.detail != nil {
            HStack(alignment: .top, spacing: 28) {
                leftColumn
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                rightColumn
                    .frame(width: 340)
            }
        }
    }

    private var leftColumn: some View {
        VStack(alignment: .leading, spacing: 0) {
            AutoWatchSyncBannerHost(
                status: vm.autoWatchStatus,
                accessibilityPrefix: "details.autoWatch",
                onRetry: retryAutoWatchFailure
            )
            if !vm.isAnons {
                episodeHeader
                if !episodesCollapsed {
                    EpisodeGrid(
                        jump: $episodeJump,
                        episodeCount: vm.gridEpisodeCount,
                        watchedUpTo: vm.userEpisodesWatched,
                        locallyWatched: localMissedEpisodesEnabled ? vm.localMissedEpisodes : [],
                        availability: vm.episodeAvailability,
                        episodePreviews: vm.episodePreviews,
                        episodeDurationMinutes: vm.detail?.duration,
                        onTap: openEpisode(_:),
                        canMarkWatched: { editorUserId == vm.currentUserId && vm.canMarkWatched(upTo: $0) },
                        onMarkWatched: { pendingMarkEpisode = (vm.userEpisodesWatched, $0) },
                        onDiscussEpisode: discussionAction,
                        gridAvailability: vm.episodeGridAvailability,
                        onServiceFailureTap: { episode in
                            vm.playback.prompt = .alternatives(episode)
                        }
                    )
                    .transition(.opacity.combined(with: .move(edge: .top)))
                }
            }

            // Prefer the pre-rendered HTML — Shikimori already resolved entity
            // names + image URLs there, saving us from re-resolving them via
            // BBCode + html_body pairing.
            if let description = vm.detail?.descriptionHtml?.nilIfEmpty
                ?? vm.detail?.description?.nilIfEmpty {
                DetailsSectionHeader(title: "Описание", action: nil)
                DescriptionSection(rawDescription: description, onOpenAnimeId: onOpenAnimeId)
            }

            DetailsSectionHeader(
                title: "Герои и команда",
                action: nil,
                titleAccessibilityIdentifier: "details.roles.header"
            )
            AnimeRolesSection(
                animeId: vm.shikimoriId,
                configuration: configuration,
                onOpenAnime: onOpenAnime
            )
            .id(vm.shikimoriId)

            if !vm.allScreenshots.isEmpty {
                DetailsSectionHeader(
                    title: "Скриншоты",
                    action: vm.allScreenshots.count > 1 ? "\(vm.allScreenshots.count) шт." : nil
                )
                ScreenshotsSection(screenshots: vm.allScreenshots) { index in
                    lightboxIndex = index
                }
            }

            if !vm.trailerVideos.isEmpty {
                DetailsSectionHeader(
                    title: "Трейлеры и ролики",
                    action: vm.trailerVideos.count > 1 ? "\(vm.trailerVideos.count) шт." : nil
                )
                TrailersSection(videos: vm.trailerVideos)
            }

            if !vm.franchiseItems.isEmpty || !vm.relatedManga.isEmpty {
                DetailsSectionHeader(
                    title: "Франшиза",
                    action: franchiseItemCount > 1 ? "\(franchiseItemCount) шт." : nil,
                    titleAccessibilityIdentifier: "details.franchise.header"
                )
                AnimeFranchiseSection(
                    animeId: vm.shikimoriId,
                    currentTitle: vm.title,
                    configuration: configuration,
                    items: vm.franchiseItems,
                    relationLabels: vm.franchiseRelations,
                    relatedManga: vm.relatedManga,
                    onOpen: onOpenAnime,
                    onSetStatus: relatedStatusAction,
                    isStatusUpdating: vm.isUpdatingRelatedStatus
                )
                .id(vm.shikimoriId)
            }

            if !vm.related.isEmpty {
                DetailsSectionHeader(
                    title: vm.relatedSectionTitle,
                    action: nil,
                    titleAccessibilityIdentifier: "details.relatedHeader"
                )
                SimilarSection(
                    items: vm.related,
                    onOpen: onOpenAnime,
                    accessibilityPrefix: "details.related",
                    onSetStatus: relatedStatusAction,
                    isStatusUpdating: vm.isUpdatingRelatedStatus
                )
            }
        }
    }

    private var franchiseItemCount: Int {
        vm.franchiseItems.count + vm.relatedManga.count
    }

    private var rightColumn: some View {
        VStack(alignment: .leading, spacing: 20) {
            // Rating is impossible until the title is released — hide for announcements.
            if !vm.isAnons {
                StarRatingSurface(
                    userScore: vm.userScore,
                    isUpdating: vm.isUpdatingList,
                    onSetScore: { value in
                        Task { await vm.setScore(value) }
                    }
                )
            }

            if vm.userRateId != nil, let userId = editorUserId, userId == vm.currentUserId {
                DSButton("Редактировать запись", variant: .secondary, size: .small) {
                    editor = vm.makeRateEditor()
                }
                .disabled(vm.isUpdatingList)
                .accessibilityIdentifier("details.editRate")
            }

            if let detail = vm.detail {
                InfoTableSurface(detail: detail)
            }

            if let stats = vm.stats {
                CommunityStatsSurface(stats: stats)
            }
        }
        .padding(.top, 32)
    }

    // MARK: - States

    @ViewBuilder
    private var loadingOverlay: some View {
        switch vm.state {
        case .loading where vm.detail == nil:
            VStack(spacing: 10) {
                ProgressView().controlSize(.small)
                Text("Загружаем тайтл…")
                    .font(.dsBody(13))
                    .foregroundStyle(theme.fg3)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(theme.bg)
        case .error(let message) where vm.detail == nil:
            VStack(spacing: 12) {
                Text("Не удалось загрузить тайтл")
                    .font(.dsTitle(16))
                    .foregroundStyle(theme.fg)
                Text(message)
                    .font(.dsBody(13))
                    .foregroundStyle(theme.fg2)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 400)
                DSButton("Повторить", variant: .secondary) { Task { await vm.load() } }
                DSButton("Назад", variant: .ghost, action: onClose)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(theme.bg)
        default:
            EmptyView()
        }
    }

    private var episodeHeader: some View {
        HStack(alignment: .lastTextBaseline, spacing: 12) {
            DetailsSectionHeader(
                title: "Эпизоды",
                action: episodesAction,
                isCollapsed: Binding(
                    get: { episodesCollapsed },
                    set: { newValue in
                        episodesCollapsed = newValue
                        episodeJump = nil
                        UserDefaults.standard.set(newValue, forKey: Self.episodesCollapsedKey(shikimoriId: vm.shikimoriId))
                    }
                )
            )

            if vm.gridEpisodeCount > 1, !episodesCollapsed {
                EpisodeJumpField(count: vm.gridEpisodeCount, jump: $episodeJump)
            }

            if vm.canWatch {
                OtherTranslationsButton(isPrimary: false) { showTranslations = true }
            }
        }
    }

    // MARK: - Derived data

    private var episodesAction: String? {
        guard vm.gridEpisodeCount > 0 else { return nil }
        let count = vm.translations.options(for: vm.nextEpisodeToWatch).count
        if count > 0 { return "Серия \(vm.nextEpisodeToWatch) · \(count) \(EpisodesLoader.translationWord(count))" }
        return "Всего \(vm.gridEpisodeCount)"
    }

    private var screenshotOriginalURLs: [URL?] {
        vm.allScreenshots.map { shot in
            ScreenshotsSection.urlFor(raw: shot.original)
        }
    }
}

// MARK: - Actions

extension AnimeDetailsView {
    private func handleWatchRequestIfNeeded() async {
        guard !Task.isCancelled, let request = watchRequest, request.id != consumedWatchRequestId else { return }
        consumedWatchRequestId = request.id
        defer { if !Task.isCancelled { onWatchRequestConsumed() } }

        guard vm.canAutoWatch(request, activeUserId: editorUserId) else { return }

        await vm.translations.subscription.refresh()
        let episode = vm.homeWatchEpisode
        if vm.translations.includesAnime365 {
            await vm.translations.load(episode)
        }

        guard !Task.isCancelled, vm.canAutoWatch(request, activeUserId: editorUserId),
              let target = vm.prepareHomeWatchEpisode() else { return }

        openEpisode(target)
    }

    private func openEpisode(_ episode: Int) {
        guard !vm.isAnons, !vm.isPreparingPlayback else { return }
        vm.playback.watch(episode, availability: vm.episodeAvailability)
    }

    private func showPlayer() {
        let session = vm.session
        guard session.selectedSource != nil else { return }

        session.onEpisodeWatched = { [weak vm, suppliedUserId, auth] episode in
            guard let vm else { return }

            Task { await vm.markEpisodeWatched(episode) { suppliedUserId ?? auth.profile?.id } }
        }

        playerWindowCoordinator.open(
            session: session,
            catalog: vm.translations,
            auth: auth,
            autoWatchStatus: vm.autoWatchStatus,
            onRetryAutoWatch: retryAutoWatchFailure
        ) {
            Task { await vm.load(forceRefresh: true) }
        }
    }

    private func retryAutoWatchFailure() {
        Task { await vm.retryAutoWatchFailure { suppliedUserId ?? auth.profile?.id } }
    }

    private func openPlayer() {
        openEpisode(vm.nextEpisodeToWatch)
    }

    private var relatedStatusAction: ((AnimeListItem, AnimeListViewModel.StatusTab) -> Void)? {
        guard editorUserId != nil, editorUserId == vm.currentUserId else { return nil }

        return { item, status in
            Task {
                await vm.setRelatedStatus(animeId: item.id, status: status) { editorUserId }
            }
        }
    }

    private func openOnShikimori() {
        guard let url = shikimoriWebURL else { return }
        NSWorkspace.shared.open(url)
    }

    private var discussionAction: ((Int) -> Void)? {
        guard onOpenTopic != nil else { return nil }
        return discussEpisode
    }

    private func discussEpisode(_ episode: Int) {
        guard let onOpenTopic, !vm.isDiscussingEpisode else { return }
        episodeDiscussionTask?.cancel()
        episodeDiscussionTask = Task { @MainActor in
            let outcome = await vm.discussEpisode(episode)
            guard !Task.isCancelled, let outcome else { return }
            switch outcome {
            case .found(let topicId):
                onOpenTopic(topicId, EpisodeDiscussionTitle.make(animeTitle: vm.title, episode: episode))
            case .notFound(let generalTopicId):
                episodeDiscussionPrompt = .notFound(episode: episode, generalTopicId: generalTopicId)
            case .failed:
                episodeDiscussionPrompt = .failed(episode: episode)
            }
        }
    }

    /// Tap on the chat-bubbles icon → hand the topic over to AppShell, which
    /// switches to the Social branch and restores the topic detail screen.
    /// The button itself is hidden when `topicId == nil`, so we only no-op
    /// for the rare race where it briefly stays mounted after detail reload.
    private func openDiscussionTopic() {
        NetworkLogStore.shared.logUIEvent(
            "details_open_topic_tap anime_id=\(vm.shikimoriId) topic_id=\(vm.detail?.topicId.map(String.init) ?? "nil")"
            + " has_callback=\(onOpenTopic != nil)"
        )
        guard let topicId = vm.detail?.topicId else {
            NetworkLogStore.shared.logUIEvent(
                "details_open_topic_skip reason=no_topic_id anime_id=\(vm.shikimoriId)"
            )
            return
        }
        guard let onOpenTopic else {
            NetworkLogStore.shared.logUIEvent(
                "details_open_topic_skip reason=no_callback anime_id=\(vm.shikimoriId) topic_id=\(topicId)"
            )
            return
        }
        onOpenTopic(topicId, vm.title)
    }

    private func copyLinkToClipboard() {
        guard let url = shikimoriWebURL else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(url.absoluteString, forType: .string)
        NetworkLogStore.shared.logUIEvent("details_link_copied id=\(vm.shikimoriId)")
        withAnimation(.easeInOut(duration: 0.15)) { linkCopiedFlash = true }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_400_000_000)
            withAnimation(.easeInOut(duration: 0.2)) { linkCopiedFlash = false }
        }
    }

    private var shikimoriWebURL: URL? {
        auth.configuration?.webURLForAnime(shikimoriId: vm.shikimoriId)
    }
}

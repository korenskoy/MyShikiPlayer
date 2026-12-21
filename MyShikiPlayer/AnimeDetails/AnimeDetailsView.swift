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
    @Environment(\.appTheme) var theme
    @ObservedObject var auth: ShikimoriAuthController
    @StateObject var vm: AnimeDetailsViewModel
    @State var editor: UserRateEditorViewModel?
    @State private var playerWindowCoordinator = PlayerWindowCoordinator()
    @State private var linkCopiedFlash: Bool = false
    @State var lightboxIndex: Int? = nil
    @State var episodesCollapsed: Bool
    @State var episodeJump: EpisodeJump?
    @State var showTranslations = false
    @State var pendingMarkEpisode: (from: Int, to: Int)?
    @AppStorage(SettingsKeys.autoWatchMissedEpisodes) var localMissedEpisodesEnabled = false
    @State private var consumedWatchRequestId: UUID?
    @State var quickFilter: CatalogQuickFilter?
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
    let configuration: ShikimoriConfiguration
    private let suppliedUserId: Int?
    var editorUserId: Int? { suppliedUserId ?? auth.profile?.id }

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

    static func episodesCollapsedKey(shikimoriId: Int) -> String {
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
            guard vm.detail != nil else { return }
            let resolved = vm.title
            guard resolved != "—", !resolved.isEmpty else { return }
            onTitleResolved?(vm.shikimoriId, resolved)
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

    func openEpisode(_ episode: Int) {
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
            autoWatch: (vm.autoWatchStatus, retryAutoWatchFailure)
        ) {
            Task { await vm.load(forceRefresh: true) }
        }
    }

    func retryAutoWatchFailure() {
        Task { await vm.retryAutoWatchFailure { suppliedUserId ?? auth.profile?.id } }
    }

    private func openPlayer() {
        openEpisode(vm.nextEpisodeToWatch)
    }

    var relatedStatusAction: ((AnimeListItem, AnimeListViewModel.StatusTab) -> Void)? {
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

    var discussionAction: ((Int) -> Void)? {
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

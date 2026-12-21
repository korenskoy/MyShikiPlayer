import SwiftUI

extension AnimeDetailsView {
    @ViewBuilder
    var quickCatalog: some View {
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

    var statusButton: some View {
        StatusPickerButton(
            currentStatus: vm.userStatus,
            isUpdating: vm.isUpdatingList,
            onSelect: { status in
                Task { await vm.setStatus(status) }
            }
        )
    }

    var studioButton: some View {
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
    var main: some View {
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
    var loadingOverlay: some View {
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

    var screenshotOriginalURLs: [URL?] {
        vm.allScreenshots.map { shot in
            ScreenshotsSection.urlFor(raw: shot.original)
        }
    }
}

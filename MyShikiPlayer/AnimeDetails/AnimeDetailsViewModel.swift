//
//  AnimeDetailsViewModel.swift
//  MyShikiPlayer
//
//  Loads and mutates data for the new anime detail screen:
//  - AnimeDetail from Shikimori REST,
//  - scoresStats + statusesStats from Shikimori GraphQL (for the community block),
//  - Kodik catalog (for episode list and studio count),
//  - related (REST /similar with genre fallback).
//
//  The playback layer (PlaybackSession) is driven externally — the VM only
//  calls prepare/select/load and exposes session to the caller for opening
//  the window.
//

import Foundation
import Combine

@MainActor
final class AnimeDetailsViewModel: ObservableObject {
    @Published private(set) var state: AnimeDetailsLoadState = .idle
    @Published private(set) var primaryResolved = false
    @Published private(set) var detail: AnimeDetail?
    @Published private(set) var stats: GraphQLAnimeStatsEntry?
    var catalogEntries: [KodikCatalogEntry] { translations.kodik }
    @Published private(set) var related: [AnimeListItem] = []
    @Published private(set) var relatedSource: AnimeDetailRepo.RelatedSource = .genre
    @Published private(set) var franchiseItems: [AnimeListItem] = []
    @Published private(set) var franchiseRelations: [Int: String] = [:]
    @Published private(set) var relatedManga: [RelatedMangaItem] = []
    @Published private(set) var allScreenshots: [AnimeScreenshotREST] = []
    @Published private(set) var allVideos: [AnimeVideoREST] = []
    var selectedTranslationId: Int? { translations.selected(for: nextEpisodeToWatch)?.studioId }
    @Published private(set) var userStatus: String?
    @Published private(set) var userScore: Int?
    @Published private(set) var userRateId: Int?
    @Published private(set) var userEpisodesWatched: Int = 0
    @Published private(set) var isFavorite: Bool = false
    @Published private(set) var isUpdatingList: Bool = false
    @Published private(set) var isUpdatingFavorite: Bool = false
    @Published private(set) var isUpdatingRelatedStatus = false
    @Published private(set) var episodeDiscussionLoadingEpisode: Int?
    @Published var relatedStatusError: String?
    @Published var episodeMarkFailed = false
    @Published private(set) var localMissedEpisodes: Set<Int> = []
    var isPreparingPlayback: Bool { playback.switching || session.isPreparing }
    let translations: TranslationCatalog
    let playback: PlaybackTranslations
    let autoWatchStatus = AutoWatchSyncStatus()
    var autoWatchFailure: AutoWatchSyncFailure? { autoWatchStatus.failure }

    let shikimoriId: Int
    let session: PlaybackSession
    private let configuration: ShikimoriConfiguration
    let currentUserId: Int?
    private let kodikClient: KodikClient
    private let repository: AnimeDetailsRepository
    private let mutations: UserRateMutating
    private let episodeTopicsSession: URLSession
    let settingsDefaults: UserDefaults

    /// Timestamp of the last successful local user_rate mutation. Used by
    /// `applyPrimary` to detect a stale-GET-after-PATCH race: when the
    /// snapshot's `user_rate` was fetched before our PATCH applied
    /// server-side, blindly overwriting would visibly revert status / score /
    /// episodes. Within the guard window we trust local state.
    private var lastLocalUserRateMutationAt: Date?
    private var rateStateGeneration = 0
    private var loadGeneration = 0
    private var episodeDiscussionGeneration = 0
    private static let localUserRateGuardWindow: TimeInterval = 5

    init(
        shikimoriId: Int,
        configuration: ShikimoriConfiguration,
        currentUserId: Int?,
        session: PlaybackSession? = nil,
        translationClient: ShikicinemaServing? = nil,
        subscription: Anime365Subscription? = nil,
        kodikClient: KodikClient = .init(),
        repository: AnimeDetailsRepository? = nil,
        mutations: UserRateMutating? = nil,
        settingsDefaults: UserDefaults = .standard,
        episodeTopicsSession: URLSession = .shared
    ) {
        self.shikimoriId = shikimoriId
        self.configuration = configuration
        self.currentUserId = currentUserId
        let repository = repository ?? AnimeDetailRepo.shared
        let session = session ?? PlaybackSession()
        self.session = session
        let catalog = TranslationCatalog(
            animeId: shikimoriId, userId: currentUserId, client: translationClient ?? session.videoClient,
            defaults: settingsDefaults, subscription: subscription
        )
        catalog.setKodikReloader {
            await repository.reloadKodikCatalog(id: shikimoriId, kodikClient: kodikClient)
        }

        self.translations = catalog
        self.playback = PlaybackTranslations(catalog: catalog, session: session, inPlayer: false)
        session.onTranslationChange = { [weak catalog] option in catalog?.remember(option) }
        self.kodikClient = kodikClient
        self.repository = repository
        self.mutations = mutations ?? UserRateMutationService.shared
        self.settingsDefaults = settingsDefaults
        self.episodeTopicsSession = episodeTopicsSession
        refreshLocalMissedEpisodes()
    }

    // MARK: - Derived

    var title: String {
        detail?.russian.flatMap { $0.isEmpty ? nil : $0 } ?? detail?.name ?? "—"
    }

    var romajiTitle: String { detail?.name ?? "" }

    /// Title is in the "Announcement" status — no episodes; player/score/episodes UI is hidden.
    var isAnons: Bool {
        detail?.blocksPlaybackBecauseAnon ?? false
    }

    var episodeCount: Int { translations.episodeCount }

    var nextUnwatchedEpisode: Int {
        var episode = max(1, userEpisodesWatched + 1)
        while episode < Int.max, localMissedEpisodes.contains(episode) {
            episode += 1
        }
        return episode
    }

    var catalogEpisode: Int? {
        guard let detail, !isAnons else { return nil }
        return max(1, min(nextUnwatchedEpisode, detail.episodeCountForPickerFallback ?? 10_000))
    }

    var isCatalogKnown: Bool { detail != nil }

    var episodeAvailability: EpisodeAvailability {
        translations.availability
    }

    var hasTranslationPicker: Bool {
        canWatch || !translations.failed.isEmpty || !translations.loading.isEmpty
            || translations.kodikFailed
    }

    var canWatch: Bool { episodeAvailability.hasPlayable }

    func canPlay(episode: Int) -> Bool { episodeAvailability.canPlay(episode) }

    /// Episode previews from `/api/animes/{id}/videos`, filtered by
    /// `kind == "episode_preview"`. Key is episode number (from `name`,
    /// usually a zero-padded string like "07").
    var episodePreviews: [Int: URL] {
        EpisodesLoader.episodePreviews(from: allVideos)
    }

    /// Only "real" trailers/clips — without per-episode previews (those live
    /// in EpisodeGrid, not TrailersSection).
    var trailerVideos: [AnimeVideoREST] {
        EpisodesLoader.trailerVideos(from: allVideos)
    }

    /// Best poster URL: prefer GraphQL (its `mainUrl`/`originalUrl` are the
    /// canonical links), fall back to the REST image, skipping every
    /// `/assets/globals/missing_*.jpg` placeholder Shikimori serves for titles
    /// without artwork. Aligns with `PosterEnricher`, `HomeSectionsRepo`,
    /// `CatalogPoster`, `ProfileRepo`, and `TopicDetailView`.
    var posterURL: URL? {
        if let raw = stats?.poster?.originalUrl ?? stats?.poster?.mainUrl,
           !raw.isEmpty, !raw.contains("missing_") {
            return raw.shikimoriResolvedURL
        }
        let raw = nonMissing(detail?.image?.original)
            ?? nonMissing(detail?.image?.preview)
            ?? nonMissing(detail?.image?.x96)
            ?? nonMissing(detail?.image?.x48)
        return raw?.shikimoriResolvedURL
    }

    private func nonMissing(_ s: String?) -> String? {
        guard let s, !s.isEmpty, !s.contains("missing_") else { return nil }
        return s
    }

    var relatedSectionTitle: String {
        relatedSource == .similar ? "Похожее" : "В том же жанре"
    }

    /// Next episode for the "Watch" button (userEpisodesWatched + 1, clamped).
    /// Skip a gap only when neither catalog offers that episode.
    var nextEpisodeToWatch: Int { translations.nextEpisode }

    /// Target episode for Home's one-action "Watch": resume an unfinished
    /// episode when a saved progress record belongs to this title, otherwise
    /// continue from the card's next episode.
    var homeWatchEpisode: Int {
        if let progress = session.progressStore.progress(shikimoriId: shikimoriId),
           progress.episode > userEpisodesWatched, !localMissedEpisodes.contains(progress.episode),
           progress.seconds > 1, isKnownEpisode(progress.episode) {
            return progress.episode
        }

        return catalogEpisode ?? 1
    }

    func canAutoWatch(_ request: HomeWatchRequest, activeUserId: Int?) -> Bool {
        guard request.shikimoriId == shikimoriId,
              request.userId == currentUserId, request.userId == activeUserId,
              detail != nil, !isAnons, userStatus?.lowercased() != "completed" else { return false }

        return homeWatchEpisode > userEpisodesWatched && isKnownEpisode(homeWatchEpisode)
    }

    /// Aligns availability with the Home target episode, falling back to the
    /// next playable episode when the saved one cannot be opened.
    func prepareHomeWatchEpisode() -> Int? {
        let episode = homeWatchEpisode
        translations.updateAvailability(for: episode)
        let target = translations.availability.canPlay(episode) ? episode : nextEpisodeToWatch
        guard target >= episode, target > userEpisodesWatched, isKnownEpisode(target),
              translations.availability.canPlay(target) else { return nil }

        if target != episode { translations.updateAvailability(for: target) }
        return target
    }

    private func isKnownEpisode(_ episode: Int) -> Bool {
        if detail?.ongoing == true || detail?.status == "ongoing", let aired = detail?.episodesAired {
            return episode <= aired
        }

        guard let total = detail?.episodes, total > 0 else { return true }
        return episode <= total
    }

    func canMarkWatched(upTo episode: Int) -> Bool {
        guard currentUserId != nil, !isUpdatingList, let detail, !isAnons, episode > userEpisodesWatched else { return false }

        let released = detail.ongoing != true && detail.status?.lowercased() == "released"
        let limit = released ? detail.episodeCountForPickerFallback : detail.episodesAired
        return episode <= (limit ?? 0)
    }

    func markEpisodesWatched(upTo episode: Int, from previous: Int, expectedUserId: Int?) async {
        guard expectedUserId == currentUserId, previous == userEpisodesWatched, canMarkWatched(upTo: episode) else { return }

        let outcome: EpisodeSaveOutcome
        if missedEpisodesEnabled, let userId = currentUserId {
            let pending = missedEpisodesStore.episodes(userId: userId, animeId: shikimoriId)
            let plan = LocalMissedEpisodesPolicy.manualPlan(
                upTo: episode, serverProgress: userEpisodesWatched, pending: pending
            )
            outcome = await persistWatchedEpisode(plan.target)
        } else {
            outcome = await persistWatchedEpisode(episode)
        }
        episodeMarkFailed = outcome == .failed
    }

    // MARK: - Load

    func load(forceRefresh: Bool = false) async {
        loadGeneration += 1
        refreshLocalMissedEpisodes()
        let generation = loadGeneration
        let loadStartedAt = Date()
        primaryResolved = false
        state = .loading
        do {
            // SWR: render any saved snapshot (even stale) immediately, then
            // refresh in the background through `loadSnapshot()` and replace the UI.
            if !forceRefresh, let cached = repository.cachedSnapshot(id: shikimoriId, allowStale: true) {
                applyPrimary(cached, loadStartedAt: loadStartedAt)
                applySecondary(cached)
                state = .content
            }

            let snapshot = try await repository.loadSnapshot(
                id: shikimoriId,
                configuration: configuration,
                kodikClient: kodikClient,
                forceRefresh: forceRefresh
            ) { [weak self] primary in
                guard let self, !Task.isCancelled, generation == self.loadGeneration else { return }
                self.applyPrimary(primary, loadStartedAt: loadStartedAt)
                self.state = .content
                self.primaryResolved = true
            }
            guard !Task.isCancelled, generation == loadGeneration else { return }
            applySecondary(snapshot)
            state = .content
        } catch {
            guard !Task.isCancelled, generation == loadGeneration else { return }
            // If we already rendered a cached snapshot, keep it on screen
            // instead of flipping into error — we only surface an error when
            // there is nothing to show.
            if detail == nil {
                state = .error(error.localizedDescription)
            }
            primaryResolved = true
        }
    }

    // A late response must preserve changes to the rating, favourites and translation.
    private func applySecondary(_ snapshot: AnimeDetailRepo.Snapshot) {
        stats = snapshot.stats
        allScreenshots = snapshot.screenshots
        allVideos = snapshot.videos
        related = snapshot.related
        relatedSource = snapshot.relatedSource
        franchiseItems = snapshot.franchiseItems
        franchiseRelations = snapshot.franchiseRelations
        relatedManga = snapshot.relatedManga
    }

}

// MARK: - User rate mutations

extension AnimeDetailsViewModel {
    func setStatus(_ status: String?) async {
        guard !isUpdatingList else { return }

        isUpdatingList = true
        defer { isUpdatingList = false }
        await applyUserRateMutation(status: status, score: userScore)
    }

    func setScore(_ score: Int?) async {
        guard !isUpdatingList else { return }

        isUpdatingList = true
        defer { isUpdatingList = false }
        await applyUserRateMutation(status: userStatus ?? "planned", score: score)
    }

    private func applyUserRateMutation(status: String?, score: Int?) async {
        guard let userId = currentUserId else { return }
        do {
            if let rateId = userRateId {
                // Convention: status == nil from setStatus(nil) means "remove
                // from list". A bare PATCH with status absent would preserve
                // the existing status server-side, so we DELETE explicitly.
                if status == nil {
                    try await mutations.deleteUserRate(
                        configuration: configuration,
                        animeId: shikimoriId,
                        userId: userId,
                        rateId: rateId
                    )
                    apply(mutationResult: nil)
                    return
                }
                let result = try await mutations.updateUserRate(
                    configuration: configuration,
                    animeId: shikimoriId,
                    userId: userId,
                    rateId: rateId,
                    changes: UserRatePatch(status: status, score: score)
                )
                apply(mutationResult: result)
            } else {
                guard let status else { return }
                let result = try await mutations.createUserRate(
                    configuration: configuration,
                    animeId: shikimoriId,
                    userId: userId,
                    status: status,
                    score: score,
                    episodesWatched: nil
                )
                apply(mutationResult: result)
            }
        } catch {
            NetworkLogStore.shared.logAppError("details_user_rate_mutation_failed \(error.localizedDescription)")
        }
    }

    func setRelatedStatus(
        animeId: Int,
        status: AnimeListViewModel.StatusTab,
        activeUserId: () -> Int?
    ) async {
        guard let userId = currentUserId, activeUserId() == userId,
              animeId > 0, animeId != shikimoriId,
              let apiStatus = status.apiStatus,
              !isUpdatingRelatedStatus,
              related.contains(where: { $0.id == animeId }) || franchiseItems.contains(where: { $0.id == animeId }) else { return }

        relatedStatusError = nil
        isUpdatingRelatedStatus = true
        defer { isUpdatingRelatedStatus = false }

        do {
            let result = try await mutations.setAnimeStatus(
                configuration: configuration,
                userId: userId,
                animeId: animeId,
                status: apiStatus,
                isCurrentUser: { activeUserId() == userId }
            )
            guard activeUserId() == userId else { return }
            guard result.rateId > 0, result.status == apiStatus else {
                throw UserRateStatusMutationError.invalidResponse
            }
            NetworkLogStore.shared.logUIEvent(
                "details_related_status_changed anime_id=\(animeId) status=\(apiStatus)"
            )
        } catch is CancellationError {
            return
        } catch let error as UserRateStatusMutationError {
            guard activeUserId() == userId else { return }
            relatedStatusError = error.errorDescription
            NetworkLogStore.shared.logAppError(
                "details_related_status_failed anime_id=\(animeId) reason=invalid_response"
            )
        } catch {
            guard activeUserId() == userId else { return }
            relatedStatusError = "Проверьте подключение и попробуйте ещё раз."
            NetworkLogStore.shared.logAppError(
                "details_related_status_failed anime_id=\(animeId) \(error.localizedDescription)"
            )
        }
    }

    var isDiscussingEpisode: Bool {
        episodeDiscussionLoadingEpisode != nil
    }

    func discussEpisode(_ episode: Int) async -> EpisodeDiscussionOutcome? {
        guard !Task.isCancelled, episode > 0, episodeDiscussionLoadingEpisode == nil else { return nil }
        let requestedAnimeId = shikimoriId
        episodeDiscussionGeneration += 1
        let generation = episodeDiscussionGeneration
        episodeDiscussionLoadingEpisode = episode
        defer {
            if generation == episodeDiscussionGeneration {
                episodeDiscussionLoadingEpisode = nil
            }
        }
        do {
            let topics = try await fetchEpisodeTopics(animeId: requestedAnimeId, episode: episode)
            guard !Task.isCancelled, generation == episodeDiscussionGeneration else { return nil }
            if let topicId = EpisodeDiscussionMatcher.episodeTopicId(
                in: topics, animeId: requestedAnimeId, episode: episode
            ) {
                return .found(topicId: topicId)
            }
            return .notFound(generalTopicId: detail?.topicId.flatMap { $0 > 0 ? $0 : nil })
        } catch is CancellationError {
            return nil
        } catch {
            guard !Task.isCancelled, generation == episodeDiscussionGeneration else { return nil }
            NetworkLogStore.shared.logAppError(
                "details_episode_discussion_failed anime_id=\(requestedAnimeId) episode=\(episode)"
            )
            return .failed
        }
    }

    func cancelEpisodeDiscussion() {
        episodeDiscussionGeneration += 1
        episodeDiscussionLoadingEpisode = nil
    }

    private func fetchEpisodeTopics(animeId: Int, episode: Int) async throws -> [EpisodeTopic] {
        #if DEBUG
        if let fixture = try await ShikicinemaFixture.loadEpisodeTopics(animeId: animeId, episode: episode) {
            return fixture
        }
        #endif
        let client = ShikimoriRESTClient(configuration: configuration, session: episodeTopicsSession)
        return try await client.animeTopics(id: animeId, episode: episode)
    }

    func makeRateEditor() -> UserRateEditorViewModel? {
        guard let currentUserId, let userRateId, !isUpdatingList else { return nil }

        return UserRateEditorViewModel(
            configuration: configuration,
            userId: currentUserId, animeId: shikimoriId, rateId: userRateId,
            title: title,
            episodeLimit: isAnons ? 0 : detail?.episodeCountForPickerFallback,
            mutations: mutations
        )
    }

    /// Mirrors a `UserRateMutationResult` (or its absence on delete) into
    /// the published view state. `nil` means the rate was removed.
    func apply(mutationResult result: UserRateMutationResult?, monotonicProgress: Bool = false) {
        let previousRateId = userRateId
        let previousProgress = userEpisodesWatched
        if let result {
            userRateId = result.rateId
            userStatus = result.status
            userScore = result.score
            userEpisodesWatched = monotonicProgress
                ? max(previousProgress, result.episodesWatched)
                : result.episodesWatched
        } else {
            userRateId = nil
            userStatus = nil
            userScore = nil
            userEpisodesWatched = 0
        }
        reconcileLocalMissedEpisodesAfterMutation(
            result: result,
            previousRateId: previousRateId,
            previousProgress: previousProgress,
            monotonicProgress: monotonicProgress
        )
        translations.updateAvailability(for: catalogEpisode ?? 1)
        clearAutoWatchFailureIfStateChanged()
        lastLocalUserRateMutationAt = Date()
        rateStateGeneration += 1
    }
}

extension AnimeDetailsViewModel {
    /// A manual edit can finish while the player waits. Check the current account
    /// and settings again before sending a second write.
    @discardableResult
    func markEpisodeWatched(_ episode: Int, activeUserId: () -> Int?) async -> Bool {
        let currentActiveUser = activeUserId()
        guard let userId = currentUserId, currentActiveUser == userId,
              episode > userEpisodesWatched else {
            clearStaleAutoWatchFailure(activeUserId: currentActiveUser)
            return false
        }
        guard AutoWatchSyncMode.load(from: settingsDefaults) != .manual else {
            autoWatchStatus.clear()
            return false
        }
        let rateIdBeforeEdit = userRateId
        while isUpdatingList {
            guard await $isUpdatingList.values.first(where: { !$0 }) != nil,
                  rateIdBeforeEdit == nil || rateIdBeforeEdit == userRateId,
                  episode > userEpisodesWatched else {
                clearStaleAutoWatchFailure(activeUserId: activeUserId())
                return false
            }
        }

        let mode = AutoWatchSyncMode.load(from: settingsDefaults)
        guard !Task.isCancelled, activeUserId() == userId,
              mode != .manual,
              mode.allowsAutoMark(hasExistingRate: userRateId != nil) else {
            if !Task.isCancelled { clearStaleAutoWatchFailure(activeUserId: activeUserId()) }
            return false
        }

        let usesLocalMissedEpisodes = missedEpisodesEnabled
        let failure = AutoWatchSyncFailure(
            userId: userId, animeId: shikimoriId, rateId: userRateId,
            episode: episode, previousEpisodesWatched: userEpisodesWatched,
            includesLocalMissedEpisodes: usesLocalMissedEpisodes
        )
        let outcome: EpisodeSaveOutcome
        if usesLocalMissedEpisodes {
            outcome = await persistAutomaticEpisodeWithLocalMissed(
                episode, userId: userId, activeUserId: activeUserId
            )
        } else {
            outcome = await persistWatchedEpisode(episode, isCurrentUser: { activeUserId() == userId })
        }
        switch outcome {
        case .saved:
            clearStaleAutoWatchFailure(activeUserId: activeUserId())
            return true
        case .skipped:
            return false
        case .failed:
            guard !Task.isCancelled, autoWatchFailureIsCurrent(failure, activeUserId: activeUserId()) else { return false }

            autoWatchStatus.report(failure)
            return false
        }
    }

    private enum EpisodeSaveOutcome {
        case saved
        case skipped
        case failed
    }

    private func persistAutomaticEpisodeWithLocalMissed(
        _ episode: Int,
        userId: Int,
        activeUserId: () -> Int?
    ) async -> EpisodeSaveOutcome {
        guard !isUpdatingList else { return .skipped }
        let progress = userEpisodesWatched
        let pending = missedEpisodesStore.episodes(userId: userId, animeId: shikimoriId)
        let plan = LocalMissedEpisodesPolicy.automaticPlan(
            episode: episode, serverProgress: progress, pending: pending
        )
        guard let target = plan.serverTarget else {
            guard !pending.contains(episode) else { return .skipped }
            guard activeUserId() == userId else { return .skipped }
            storeLocalMissedEpisodes(plan.remaining, userId: userId)
            NetworkLogStore.shared.logUIEvent(
                "details_episode_saved_locally shikimori_id=\(shikimoriId) episode=\(episode)"
            )
            return .saved
        }
        return await persistWatchedEpisode(target, isCurrentUser: { activeUserId() == userId })
    }

    private func persistWatchedEpisode(
        _ episode: Int,
        isCurrentUser: () -> Bool = { true }
    ) async -> EpisodeSaveOutcome {
        guard let userId = currentUserId, !isUpdatingList,
              episode > userEpisodesWatched else { return .skipped }
        guard isCurrentUser() else { return .skipped }

        let generation = rateStateGeneration
        isUpdatingList = true
        defer { isUpdatingList = false }

        let totalEpisodes = detail?.episodes ?? 0
        let reachesFinal = totalEpisodes > 0 && episode == totalEpisodes
        // Auto-flip to `completed` when the watched episode reaches the
        // title's last; otherwise keep the existing status by passing nil
        // (PATCH preserves missing fields server-side).
        let updateStatus: String? = reachesFinal && userStatus != "completed" ? "completed" : nil
        do {
            let result: UserRateMutationResult
            if let rateId = userRateId {
                result = try await mutations.updateUserRate(
                    configuration: configuration,
                    animeId: shikimoriId,
                    userId: userId,
                    rateId: rateId,
                    changes: UserRatePatch(status: updateStatus, episodesWatched: episode)
                )
            } else {
                result = try await mutations.createUserRate(
                    configuration: configuration,
                    animeId: shikimoriId,
                    userId: userId,
                    status: updateStatus ?? "watching",
                    score: nil,
                    episodesWatched: episode
                )
            }
            guard generation == rateStateGeneration,
                  currentUserId == userId,
                  isCurrentUser() else {
                return .skipped
            }
            let synced = UserRateMutationResult(
                rateId: result.rateId,
                status: result.status,
                score: result.score,
                episodesWatched: max(result.episodesWatched, episode),
                rewatches: result.rewatches,
                text: result.text
            )
            apply(mutationResult: synced, monotonicProgress: true)
            NetworkLogStore.shared.logUIEvent(
                "details_episode_synced shikimori_id=\(shikimoriId) episodes=\(episode) " +
                "auto_completed=\(reachesFinal && updateStatus == "completed")"
            )
            return .saved
        } catch {
            guard generation == rateStateGeneration else { return .skipped }
            NetworkLogStore.shared.logAppError(
                "details_episode_sync_failed id=\(shikimoriId) ep=\(episode) err=\(error.localizedDescription)"
            )
            return .failed
        }
    }

    // MARK: - Favorites

    func toggleFavorite() async {
        guard let userId = currentUserId else { return }
        isUpdatingFavorite = true
        defer { isUpdatingFavorite = false }
        do {
            isFavorite = try await mutations.toggleFavorite(
                configuration: configuration,
                animeId: shikimoriId,
                userId: userId,
                currentlyFavorite: isFavorite
            )
        } catch {
            NetworkLogStore.shared.logAppError("details_favorite_toggle_failed \(error.localizedDescription)")
        }
    }
}

// MARK: - Local missed episodes

fileprivate extension AnimeDetailsViewModel {
    var missedEpisodesStore: LocalMissedEpisodesStore {
        LocalMissedEpisodesStore(defaults: settingsDefaults)
    }

    var missedEpisodesEnabled: Bool {
        LocalMissedEpisodesStore.isEnabled(in: settingsDefaults)
    }
}

extension AnimeDetailsViewModel {
    func missedEpisodesSettingChanged() {
        refreshLocalMissedEpisodes()
        translations.updateAvailability(for: catalogEpisode ?? 1)
        clearAutoWatchFailureIfStateChanged()
    }

    private func refreshLocalMissedEpisodes() {
        guard missedEpisodesEnabled, let userId = currentUserId else {
            localMissedEpisodes = []
            return
        }
        localMissedEpisodes = missedEpisodesStore.episodes(userId: userId, animeId: shikimoriId)
            .filter { $0 > userEpisodesWatched }
    }

    fileprivate func storeLocalMissedEpisodes(_ episodes: Set<Int>, userId: Int) {
        let normalized = Set(episodes.filter { $0 > 0 })
        missedEpisodesStore.save(normalized, userId: userId, animeId: shikimoriId)
        guard userId == currentUserId else { return }
        localMissedEpisodes = missedEpisodesEnabled ? normalized : []
    }

    private func clearLocalMissedEpisodes(userId: Int) {
        missedEpisodesStore.clear(userId: userId, animeId: shikimoriId)
        guard userId == currentUserId else { return }
        localMissedEpisodes = []
    }

    fileprivate func reconcileLocalMissedEpisodesAfterMutation(
        result: UserRateMutationResult?,
        previousRateId: Int?,
        previousProgress: Int,
        monotonicProgress: Bool
    ) {
        guard let userId = currentUserId else {
            localMissedEpisodes = []
            return
        }
        guard let result else {
            clearLocalMissedEpisodes(userId: userId)
            return
        }
        let rateChanged = previousRateId != nil && previousRateId != result.rateId
        let reset = result.episodesWatched == 0
            || (!monotonicProgress && result.episodesWatched < previousProgress)
            || rateChanged
        if reset {
            clearLocalMissedEpisodes(userId: userId)
            return
        }
        let pending = missedEpisodesStore.episodes(userId: userId, animeId: shikimoriId)
            .filter { $0 > userEpisodesWatched }
        storeLocalMissedEpisodes(pending, userId: userId)
    }

    fileprivate func reconcileLocalMissedEpisodesAfterSnapshot(rate: UserRateREST?, previousRateId: Int?) {
        guard let userId = currentUserId else {
            localMissedEpisodes = []
            return
        }
        if let rate {
            if previousRateId != nil, previousRateId != rate.id {
                clearLocalMissedEpisodes(userId: userId)
                rateStateGeneration += 1
                return
            }
            let pending = missedEpisodesStore.episodes(userId: userId, animeId: shikimoriId)
                .filter { $0 > userEpisodesWatched }
            storeLocalMissedEpisodes(pending, userId: userId)
        } else if previousRateId != nil {
            clearLocalMissedEpisodes(userId: userId)
            rateStateGeneration += 1
        } else {
            refreshLocalMissedEpisodes()
        }
    }
}

fileprivate extension AnimeDetailsViewModel {
    func applyPrimary(_ snapshot: AnimeDetailRepo.Snapshot, loadStartedAt: Date) {
        let prevCount = catalogEntries.count
        let nextCount = snapshot.kodikCatalog.count
        let overwriteEmpty = prevCount > 0 && nextCount == 0
        NetworkLogStore.shared.logUIEvent(
            "details_vm_apply_snapshot id=\(shikimoriId)"
            + " prev_kodik=\(prevCount) next_kodik=\(nextCount)"
            + " overwrite_with_empty=\(overwriteEmpty)"
        )

        detail = snapshot.detail
        let previousRateId = userRateId
        let snapshotRate = snapshot.detail.userRate

        let recentLocalMutation = lastLocalUserRateMutationAt.map { mutatedAt in
            Date().timeIntervalSince(mutatedAt) < Self.localUserRateGuardWindow
                || mutatedAt >= loadStartedAt
        } ?? false

        if recentLocalMutation {
            // A user_rate PATCH/POST/DELETE just landed locally. The snapshot's
            // GET may have been issued before that mutation applied on the
            // server (the 85%-threshold PATCH and player-close
            // `load(forceRefresh:)` fire as concurrent Tasks), so taking the
            // snapshot's user_rate verbatim would visibly revert status /
            // score / episodes. Within the guard window, or when the fetch
            // started before the mutation, we trust local state.
            NetworkLogStore.shared.logUIEvent(
                "details_vm_snapshot_userrate_skipped id=\(shikimoriId) reason=fresh_local_mutation"
            )
        } else if let rate = snapshotRate {
            userRateId = rate.id
            userStatus = rate.status
            userScore = rate.score
            // Defense-in-depth: episode counters never regress (matches the
            // monotonic invariant in `markEpisodeWatched`), even if the
            // guard window above somehow expires before a slow snapshot.
            userEpisodesWatched = max(userEpisodesWatched, rate.episodes ?? 0)
        } else {
            userRateId = nil
            userStatus = nil
            userScore = nil
            userEpisodesWatched = 0
        }
        if !recentLocalMutation {
            reconcileLocalMissedEpisodesAfterSnapshot(rate: snapshotRate, previousRateId: previousRateId)
        }

        isFavorite = snapshot.detail.favoured ?? false
        clearAutoWatchFailureIfStateChanged()

        translations.update(
            title: title, titleRomaji: romajiTitle, kodik: snapshot.kodikCatalog,
            fallbackCount: snapshot.detail.episodeCountForPickerFallback ?? max(12, userEpisodesWatched + 4),
            episode: catalogEpisode ?? 1,
            kodikFailed: snapshot.kodikFailed
        )
    }
}

#if DEBUG
extension AnimeDetailsViewModel {
    func seedLocalMissedEpisodesForUITest(_ episodes: Set<Int>) {
        localMissedEpisodes = episodes
    }
}
#endif

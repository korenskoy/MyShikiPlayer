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
    let configuration: ShikimoriConfiguration
    let currentUserId: Int?
    private let kodikClient: KodikClient
    private let repository: AnimeDetailsRepository
    let mutations: UserRateMutating
    private let episodeTopicsSession: URLSession
    let settingsDefaults: UserDefaults

    /// Timestamp of the last successful local user_rate mutation. Used by
    /// `applyPrimary` to detect a stale-GET-after-PATCH race: when the
    /// snapshot's `user_rate` was fetched before our PATCH applied
    /// server-side, blindly overwriting would visibly revert status / score /
    /// episodes. Within the guard window we trust local state.
    private var lastLocalUserRateMutationAt: Date?
    private(set) var rateStateGeneration = 0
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

    func withListUpdate<Value>(_ operation: () async -> Value) async -> Value {
        isUpdatingList = true
        defer { isUpdatingList = false }

        return await operation()
    }

    func updateLocalMissedEpisodes(_ episodes: Set<Int>, invalidatesRate: Bool = false) {
        localMissedEpisodes = episodes
        if invalidatesRate { rateStateGeneration += 1 }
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

private extension AnimeDetailsViewModel {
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

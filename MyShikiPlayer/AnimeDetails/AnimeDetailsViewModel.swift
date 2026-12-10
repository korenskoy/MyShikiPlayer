//
//  AnimeDetailsViewModel.swift
//  MyShikiPlayer
//
//  Loads and mutates data for the new anime detail screen:
//  - AnimeDetail from Shikimori REST,
//  - scoresStats + statusesStats from Shikimori GraphQL (for the community block),
//  - Kodik catalog (for episode list and studio count),
//  - related (through REST by genre + franchise).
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
    @Published private(set) var detail: AnimeDetail?
    @Published private(set) var stats: GraphQLAnimeStatsEntry?
    @Published private(set) var catalogEntries: [KodikCatalogEntry] = []
    @Published private(set) var related: [AnimeListItem] = []
    @Published private(set) var franchiseItems: [AnimeListItem] = []
    @Published private(set) var allScreenshots: [AnimeScreenshotREST] = []
    @Published private(set) var allVideos: [AnimeVideoREST] = []
    @Published private(set) var selectedTranslationId: Int?
    @Published private(set) var userStatus: String?
    @Published private(set) var userScore: Int?
    @Published private(set) var userRateId: Int?
    @Published private(set) var userEpisodesWatched: Int = 0
    @Published private(set) var isFavorite: Bool = false
    @Published private(set) var isUpdatingList: Bool = false
    @Published private(set) var isUpdatingFavorite: Bool = false
    @Published private(set) var isPreparingPlayback: Bool = false

    let shikimoriId: Int
    let session: PlaybackSession
    private let configuration: ShikimoriConfiguration
    private let currentUserId: Int?
    private let kodikClient: KodikClient
    private let repository: AnimeDetailsRepository
    private let mutations: UserRateMutating

    /// Cross-title "remember last studio" memory + preferred-translation
    /// resolver lives here (Phase 4 split — keeps the picker rule in one place).
    private let studioPicker = StudioPickerVM()

    /// Timestamp of the last successful local user_rate mutation. Used by
    /// `apply(snapshot:)` to detect a stale-GET-after-PATCH race: when the
    /// snapshot's `user_rate` was fetched before our PATCH applied
    /// server-side, blindly overwriting would visibly revert status / score /
    /// episodes. Within the guard window we trust local state.
    private var lastLocalUserRateMutationAt: Date?
    private static let localUserRateGuardWindow: TimeInterval = 5

    init(
        shikimoriId: Int,
        configuration: ShikimoriConfiguration,
        currentUserId: Int?,
        session: PlaybackSession? = nil,
        kodikClient: KodikClient = .init(),
        repository: AnimeDetailsRepository = AnimeDetailRepo.shared,
        mutations: UserRateMutating = UserRateMutationService.shared
    ) {
        self.shikimoriId = shikimoriId
        self.configuration = configuration
        self.currentUserId = currentUserId
        self.session = session ?? PlaybackSession()
        self.kodikClient = kodikClient
        self.repository = repository
        self.mutations = mutations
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

    /// Max episodes for the grid. Taken from Kodik catalog if available, otherwise fallback.
    var episodeCount: Int {
        EpisodesLoader.episodeCount(
            catalogEntries: catalogEntries,
            selectedTranslationId: selectedTranslationId,
            detail: detail,
            userEpisodesWatched: userEpisodesWatched
        )
    }

    /// Episodes confirmed available in Kodik (for the "has/missing" grid markup).
    var episodesWithSources: Set<Int> {
        EpisodesLoader.episodesWithSources(
            catalogEntries: catalogEntries,
            selectedTranslationId: selectedTranslationId
        )
    }

    var uniqueStudiosCount: Int {
        EpisodesLoader.uniqueStudiosCount(catalogEntries: catalogEntries)
    }

    /// The catalog is "known" once a detail snapshot has been applied.
    /// An empty catalog from a failed Kodik fetch is indistinguishable from a
    /// genuinely empty one at this layer, so consumers stay optimistic before
    /// this point and treat an empty result as "nothing to watch" after it.
    var isCatalogKnown: Bool { detail != nil }

    var episodeAvailability: EpisodeAvailability {
        EpisodeAvailability(isKnown: isCatalogKnown, episodes: episodesWithSources)
    }

    /// False only when the catalog is known and no episode of the selected
    /// translation has a source. Stays optimistic while the catalog loads.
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

    /// Next episode for the "Watch" button (userEpisodesWatched + 1, clamped).
    /// Skips ahead to the next episode that actually has a source, and wraps
    /// to the earliest one when nothing later is available.
    var nextEpisodeToWatch: Int {
        let next = max(1, min(userEpisodesWatched + 1, episodeCount))
        let availability = episodeAvailability
        guard availability.isKnown, !availability.episodes.isEmpty else { return next }
        if availability.episodes.contains(next) { return next }
        return availability.episodes.filter { $0 >= next }.min()
            ?? availability.episodes.min()
            ?? next
    }

    // MARK: - Load

    func load(forceRefresh: Bool = false) async {
        state = .loading
        do {
            // SWR: render any saved snapshot (even stale) immediately, then
            // refresh in the background through `snapshot()` and replace the UI.
            if !forceRefresh, let cached = repository.cachedSnapshot(id: shikimoriId, allowStale: true) {
                apply(snapshot: cached)
                state = .content
            }

            let snapshot = try await repository.snapshot(
                id: shikimoriId,
                configuration: configuration,
                kodikClient: kodikClient,
                forceRefresh: forceRefresh
            )
            apply(snapshot: snapshot)
            state = .content
        } catch {
            // If we already rendered a cached snapshot, keep it on screen
            // instead of flipping into error — we only surface an error when
            // there is nothing to show.
            if detail == nil {
                state = .error(error.localizedDescription)
            }
        }
    }

    private func apply(snapshot: AnimeDetailRepo.Snapshot) {
        let prevCount = catalogEntries.count
        let nextCount = snapshot.kodikCatalog.count
        let overwriteEmpty = prevCount > 0 && nextCount == 0
        NetworkLogStore.shared.logUIEvent(
            "details_vm_apply_snapshot id=\(shikimoriId)"
            + " prev_kodik=\(prevCount) next_kodik=\(nextCount)"
            + " overwrite_with_empty=\(overwriteEmpty)"
        )

        detail = snapshot.detail
        stats = snapshot.stats
        catalogEntries = snapshot.kodikCatalog
        allScreenshots = snapshot.screenshots
        allVideos = snapshot.videos
        related = snapshot.related
        franchiseItems = snapshot.franchiseItems

        let recentLocalMutation = lastLocalUserRateMutationAt.map {
            Date().timeIntervalSince($0) < Self.localUserRateGuardWindow
        } ?? false

        if recentLocalMutation {
            // A user_rate PATCH/POST/DELETE just landed locally. The snapshot's
            // GET may have been issued before that mutation applied on the
            // server (the 85%-threshold PATCH and player-close
            // `load(forceRefresh:)` fire as concurrent Tasks), so taking the
            // snapshot's user_rate verbatim would visibly revert status /
            // score / episodes. Within the guard window we trust local state.
            NetworkLogStore.shared.logUIEvent(
                "details_vm_snapshot_userrate_skipped id=\(shikimoriId) reason=fresh_local_mutation"
            )
        } else if let rate = snapshot.detail.userRate {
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

        isFavorite = snapshot.detail.favoured ?? false

        selectedTranslationId = resolvePreferredTranslationId()
        persistStudioName(forTranslationId: selectedTranslationId)
    }

    // MARK: - User rate mutations

    func setStatus(_ status: String?) async {
        isUpdatingList = true
        defer { isUpdatingList = false }
        await applyUserRateMutation(status: status, score: userScore)
    }

    func setScore(_ score: Int?) async {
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
                    status: status,
                    score: score,
                    episodesWatched: nil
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

    /// Mirrors a `UserRateMutationResult` (or its absence on delete) into
    /// the published view state. `nil` means the rate was removed.
    private func apply(mutationResult result: UserRateMutationResult?) {
        if let result {
            userRateId = result.rateId
            userStatus = result.status
            userScore = result.score
            userEpisodesWatched = result.episodesWatched
        } else {
            userRateId = nil
            userStatus = nil
            userScore = nil
            userEpisodesWatched = 0
        }
        lastLocalUserRateMutationAt = Date()
    }

    /// Marks an episode as watched in user_rate. Never decreases the counter
    /// (rewatches do not roll back progress), idempotent (if already marked —
    /// no network call). If user_rate does not exist yet — creates one with
    /// status `watching`. Non-throwing: errors are logged, caller proceeds.
    /// When the total episode count is known and the watched episode matches
    /// it, the status flips to `completed` in the same request.
    func markEpisodeWatched(_ episode: Int) async {
        guard let userId = currentUserId else { return }
        let target = max(userEpisodesWatched, episode)
        guard target > userEpisodesWatched else { return }
        let totalEpisodes = detail?.episodes ?? 0
        let reachesFinal = totalEpisodes > 0 && episode == totalEpisodes
        // Auto-flip to `completed` when the watched episode reaches the
        // title's last; otherwise keep the existing status by passing nil
        // (PATCH preserves missing fields server-side).
        let updateStatus: String? = reachesFinal && userStatus != "completed" ? "completed" : nil
        do {
            if let rateId = userRateId {
                let result = try await mutations.updateUserRate(
                    configuration: configuration,
                    animeId: shikimoriId,
                    userId: userId,
                    rateId: rateId,
                    status: updateStatus,
                    score: nil,
                    episodesWatched: target
                )
                apply(mutationResult: result)
            } else {
                let result = try await mutations.createUserRate(
                    configuration: configuration,
                    animeId: shikimoriId,
                    userId: userId,
                    status: updateStatus ?? "watching",
                    score: nil,
                    episodesWatched: target
                )
                apply(mutationResult: result)
            }
            NetworkLogStore.shared.logUIEvent(
                "details_episode_synced shikimori_id=\(shikimoriId) episodes=\(target) " +
                "auto_completed=\(reachesFinal && updateStatus == "completed")"
            )
        } catch {
            NetworkLogStore.shared.logAppError(
                "details_episode_sync_failed id=\(shikimoriId) ep=\(target) err=\(error.localizedDescription)"
            )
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

    // MARK: - Translations / playback

    func selectTranslation(_ id: Int?) {
        selectedTranslationId = id
        persistStudioName(forTranslationId: id)
    }

    private func resolvePreferredTranslationId() -> Int? {
        studioPicker.resolvePreferredTranslationId(
            catalogEntries: catalogEntries,
            sessionPreferred: session.preferredTranslationId,
            currentlySelected: selectedTranslationId
        )
    }

    private func persistStudioName(forTranslationId id: Int?) {
        studioPicker.persistStudioName(forTranslationId: id, in: catalogEntries)
    }

    /// Prepares PlaybackSession for the given episode. Only calls prepare +
    /// select + load source. Opening the NSWindow is done by the caller
    /// (PlayerWindowCoordinator) — AppKit is not pulled in here.
    func preparePlayback(episode: Int) async {
        guard let detail, canPlay(episode: episode) else { return }
        isPreparingPlayback = true
        defer { isPreparingPlayback = false }
        await session.prepare(
            shikimoriId: shikimoriId,
            title: detail.russian?.nilIfEmpty ?? detail.name,
            episode: episode,
            preferredTranslationId: selectedTranslationId,
            availableEpisodes: Array(1...episodeCount)
        )
        _ = session.ensureSelectedSource()
        session.loadSelectedSource(autoPlay: false)
    }
}

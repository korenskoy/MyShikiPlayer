import Foundation

extension AnimeDetailsViewModel {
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
}

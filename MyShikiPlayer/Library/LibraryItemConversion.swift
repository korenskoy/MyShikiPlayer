//
//  LibraryItemConversion.swift
//  MyShikiPlayer
//
//  Bridge between AnimeListViewModel.Item (library model) and AnimeListItem
//  (REST model that Catalog cards are built around).
//  Library-specific fields like episodesWatched / updatedAt are rendered as
//  separate captions in LibraryView, not through AnimeListItem.
//

import Foundation

extension AnimeListViewModel {
    struct Item: Identifiable, Codable {
        let id: Int
        let shikimoriId: Int
        let title: String
        let kind: String
        let year: String
        let status: String
        let score: Int
        let episodesWatched: Int
        let posterURL: URL?
        let updatedAt: Date
        /// Anime production status (anons / ongoing / released / latest).
        let animeStatus: String?
        /// Raw Shikimori season string (e.g. "summer_2026", "2023_2024").
        let animeSeason: String?
        /// Global Shikimori score (0…10), nil when the title has no rating yet.
        let animeScore: Double?
        /// Planned episode count; 0 or nil while unannounced.
        let animeEpisodes: Int?
        /// Episodes out so far. Shikimori leaves it at 0 for many finished
        /// titles — see `progressBadge` for how that is handled.
        let animeEpisodesAired: Int?
        /// Romanized title kept alongside the Russian/fallback `title`.
        /// Optional for decoding library caches written before this field.
        var titleRomaji: String? = nil
    }
}

extension AnimeListViewModel.Item: BilingualTitleModel {
    var titleRussian: String? { title }
}

extension AnimeListViewModel.Item {
    var asAnimeListItem: AnimeListItem {
        AnimeListItem(
            id: shikimoriId,
            name: displayTitle(for: .romaji),
            russian: title,
            image: AnimeImageURLs(
                original: posterURL?.absoluteString,
                preview: posterURL?.absoluteString,
                x96: nil,
                x48: nil
            ),
            url: nil,
            kind: kind.lowercased(),
            // Show the global Shikimori rating on poster cards, not the
            // user's personal score. `CatalogPoster` and `CatalogRow` already
            // strip "0.0"/"0" placeholders, so emitting them is safe.
            score: animeScore.map { String(format: "%.2f", $0) },
            status: animeStatus,
            episodes: nil,
            episodesAired: nil,
            airedOn: Int(year) != nil ? "\(year)-01-01" : nil,
            releasedOn: nil
        )
    }

    /// Same title with the user-rate side replaced — the anime fields
    /// (title, poster, episode counters) don't change when a rate does.
    func updating(
        rateId: Int,
        status: String,
        score: Int,
        episodesWatched: Int,
        updatedAt: Date
    ) -> Self {
        Self(
            id: rateId,
            shikimoriId: shikimoriId,
            title: title,
            kind: kind,
            year: year,
            status: status,
            score: score,
            episodesWatched: episodesWatched,
            posterURL: posterURL,
            updatedAt: updatedAt,
            animeStatus: animeStatus,
            animeSeason: animeSeason,
            animeScore: animeScore,
            animeEpisodes: animeEpisodes,
            animeEpisodesAired: animeEpisodesAired,
            titleRomaji: titleRomaji
        )
    }

    var episodeLimit: Int? {
        let total = animeEpisodes.flatMap { $0 > 0 ? $0 : nil }
        switch animeStatus?.lowercased() {
        case "anons": return 0
        case "released": return total ?? animeEpisodesAired
        default:
            guard let aired = animeEpisodesAired else { return total }
            return min(aired, total ?? aired)
        }
    }

    var nextWatchedEpisode: Int? {
        let watched = max(0, episodesWatched)
        guard watched < (episodeLimit ?? Int.max) else { return nil }

        return watched + 1
    }

    func reachesKnownFinal(after episodes: Int) -> Bool {
        animeStatus?.lowercased() == "released" && episodes > 0 && episodes == animeEpisodes
    }

    /// Episode count available for local progress sorting. Reuses
    /// `episodeLimit` (announcements 0, ongoing capped by aired, released using
    /// the planned total when `animeEpisodesAired` is 0), except that unknown
    /// counts stay `nil` instead of falling back to the planned total or a
    /// placeholder zero.
    var sortableEpisodeCount: Int? {
        let status = animeStatus?.lowercased()
        if status == "ongoing", animeEpisodesAired == nil { return nil }
        if status == "released", (animeEpisodes ?? 0) <= 0, (animeEpisodesAired ?? 0) <= 0 {
            return nil
        }
        return episodeLimit
    }

    /// Episodes left to the known available length. Zero is a real value;
    /// nil only when the length is unknown.
    var sortRemainingEpisodes: Int? {
        sortableEpisodeCount.map { max(0, $0 - max(0, episodesWatched)) }
    }

    /// "watched / out so far" for the poster chip, flagged when episodes the
    /// user hasn't seen are already out. Nil when nothing is out yet.
    var progressBadge: PosterProgressBadge? {
        let aired = animeEpisodesAired ?? 0
        let total = animeEpisodes ?? 0
        // Shikimori often leaves episodesAired at 0 (or one short) once a
        // title has finished — then everything planned is out.
        let available = animeStatus == "released" ? max(aired, total) : aired
        guard available > 0 else { return nil }
        // Watching ahead of Shikimori's aired counter (it lags a few hours
        // behind the actual release) must not read as "7 / 6".
        let shown = max(available, episodesWatched)
        let isFollowing = status == MyListStatus.watching.rawValue
            || status == MyListStatus.rewatching.rawValue
        return PosterProgressBadge(
            text: "\(episodesWatched) / \(shown)",
            hasNew: isFollowing && episodesWatched < shown
        )
    }
}

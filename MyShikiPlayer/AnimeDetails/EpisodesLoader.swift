//
//  EpisodesLoader.swift
//  MyShikiPlayer
//
//  Pure helpers for the Episodes UI inside the Details screen:
//  episode label, translation availability and the
//  per-episode preview dictionary built from `/api/animes/{id}/videos`.
//
//  Stateless — input data comes from the snapshot already loaded by
//  `AnimeDetailsRepository`. Lives next to AnimeDetailsViewModel.
//

import Foundation

/// Which episodes of the selected translation can actually be played.
/// `isKnown` is false until a detail snapshot has been
/// applied — until then every episode stays optimistically playable.
struct EpisodeAvailability: Equatable {
    let isKnown: Bool
    let episodes: Set<Int>
    var unchecked: Set<Int> = []
    var alternatives: Set<Int> = []
    var selection: TranslationOption?

    func isUnchecked(_ episode: Int) -> Bool { unchecked.contains(episode) }

    func hasAlternative(_ episode: Int) -> Bool { alternatives.contains(episode) }

    func canPlay(_ episode: Int) -> Bool {
        !isKnown || episodes.contains(episode) || isUnchecked(episode) || hasAlternative(episode)
    }

    var hasPlayable: Bool {
        !isKnown || !episodes.isEmpty || !unchecked.isEmpty || !alternatives.isEmpty
    }
}

@MainActor
enum EpisodesLoader {
    static func episodeWord(_ count: Int) -> String {
        if (11...14).contains(count % 100) { return "эпизодов" }

        switch count % 10 {
        case 1: return "эпизод"
        case 2...4: return "эпизода"
        default: return "эпизодов"
        }
    }

    static func translationWord(_ count: Int) -> String {
        if (11...14).contains(count % 100) { return "переводов" }

        switch count % 10 {
        case 1: return "перевод"
        case 2...4: return "перевода"
        default: return "переводов"
        }
    }

    /// Episode previews from `/api/animes/{id}/videos`, filtered by
    /// `kind == "episode_preview"`. Key is episode number (from `name`,
    /// usually a zero-padded string like "07").
    static func episodePreviews(from videos: [AnimeVideoREST]) -> [Int: URL] {
        var result: [Int: URL] = [:]
        for video in videos where video.kind?.lowercased() == "episode_preview" {
            guard let name = video.name,
                  let episode = Int(name),
                  let raw = video.imageUrl,
                  let url = raw.upgradedToHTTPS
            else { continue }
            result[episode] = url
        }
        return result
    }

    /// Only "real" trailers/clips — without per-episode previews (those live
    /// in EpisodeGrid, not TrailersSection).
    static func trailerVideos(from videos: [AnimeVideoREST]) -> [AnimeVideoREST] {
        videos.filter { $0.kind?.lowercased() != "episode_preview" }
    }
}

//
//  ShikimoriGraphQLQueries.swift
//  MyShikiPlayer
//

import Foundation

enum ShikimoriGraphQLQueries {
    /// `currentUser` shapes tried in order until the server accepts one.
    /// Shikimori's `User` type exposes id / nickname / avatarUrl / lastOnlineAt
    /// / url — verified by introspection — so the avatar shape is the working
    /// one and the bare shape is the last resort that keeps sign-in alive if
    /// `avatarUrl` is ever dropped. Older variants asking for `avatar` or
    /// `image` were removed: those fields don't exist on the type, so every
    /// cold start paid a failing round-trip for each of them.
    static let currentUserCandidates: [String] = [currentUserWithAvatar, currentUserMinimal]

    static let currentUserWithAvatar = #"""
    query CurrentUser {
      currentUser {
        id
        nickname
        avatarUrl
      }
    }
    """#

    static let currentUserMinimal = #"""
    query CurrentUser {
      currentUser {
        id
        nickname
      }
    }
    """#

    /// Current genre vocabulary: ids are strings and `kind` separates
    /// genres, themes and demographics. Never mix these with legacy REST ids.
    static let genresV2 = #"""
    query GenresV2 {
      genres(entryType: Anime) {
        id
        name
        russian
        kind
      }
    }
    """#

    /// Fetch score + status distribution + the real poster URL by id.
    /// REST endpoint sometimes returns `/assets/globals/missing_preview.jpg`
    /// even when the title has a poster — we fetch it here.
    static let animeStats = #"""
    query AnimeStats($id: String!) {
      animes(ids: $id, limit: 1) {
        id
        poster { id originalUrl mainUrl }
        scoresStats { score count }
        statusesStats { status count }
        nextEpisodeAt
      }
    }
    """#

    /// Query anime metadata by explicit id list (ids as comma-separated string).
    /// The field set must cover enrichment for all lists: continue watching
    /// (needs episodesAired for the progress bar), home sections (score for
    /// the badge). If you add a new UI field — check here first.
    static let animesByIds = #"""
    query AnimesByIds($ids: String, $limit: Int) {
      animes(ids: $ids, limit: $limit) {
        id
        name
        russian
        kind
        score
        status
        season
        episodes
        episodesAired
        airedOn { date }
        releasedOn { date }
        poster { originalUrl mainUrl }
      }
    }
    """#
}

struct AnimesByIdsVariables: Encodable, Sendable {
    let ids: String
    let limit: Int
}

struct AnimeStatsVariables: Encodable, Sendable {
    let id: String
}

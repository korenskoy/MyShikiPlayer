//
//  AnimeREST.swift
//  MyShikiPlayer
//

import Foundation

struct AnimeImageURLs: Codable, Sendable, Equatable {
    let original: String?
    let preview: String?
    let x96: String?
    let x48: String?
}

struct AnimeListItem: Codable, Sendable, Equatable {
    let id: Int
    let name: String
    let russian: String?
    let image: AnimeImageURLs?
    let url: String?
    let kind: String?
    let score: String?
    let status: String?
    let episodes: Int?
    let episodesAired: Int?
    let airedOn: String?
    let releasedOn: String?
}

extension AnimeListItem: BilingualTitleModel {
    var titleRussian: String? { russian }
    var titleRomaji: String? { name }

    /// "12 / 24" — aired episodes over the planned total, for the card badge.
    /// Falls back to the aired count alone when the total is unknown, and to
    /// nil when even that is missing. Shikimori sends 0 rather than null for
    /// both fields, hence the `> 0` checks.
    var episodesBadgeText: String? {
        let aired = episodesAired ?? 0
        let total = episodes ?? 0
        guard aired > 0 else { return nil }
        return total > 0 ? "\(aired) / \(total)" : "\(aired)"
    }

    // Compact release-status label (Анонс / Онгоинг / Вышло) for card meta lines.
    var statusShortLabel: String? {
        guard let status, let parsed = AnimeStatus(rawValue: status) else { return nil }
        return parsed.shortLabel
    }
}

struct AnimeRelatedREST: Codable, Sendable, Equatable {
    let relation: String?
    let relationRussian: String?
    let anime: AnimeListItem?
    let manga: AnimeRelatedMangaREST?
}

struct AnimeRelatedMangaREST: Codable, Sendable, Equatable {
    let url: String?
    let id: Int
    let name: String?
    let russian: String?
    let kind: String?
}

struct AnimeExternalLinkREST: Codable, Sendable, Equatable {
    let id: Int?
    let kind: String?
    let url: String?
    let entryId: Int?
    let entryType: String?
}

struct RelatedMangaItem: Codable, Sendable, Equatable, Identifiable {
    let id: Int
    let displayTitle: String
    let relationLabel: String
    let kind: String?
    let sourcePath: String?

    init(id: Int, displayTitle: String, relationLabel: String, kind: String? = nil, source: String? = nil) {
        self.id = id
        self.displayTitle = displayTitle
        self.relationLabel = relationLabel
        self.kind = kind
        self.sourcePath = ShikimoriMangaKind.path(kind: kind, id: id, source: source)
    }

    var isRanobe: Bool { ShikimoriMangaKind.isRanobe(kind) }
    var typeLabel: String { ShikimoriMangaKind.displayName(kind: kind, fallback: "Манга") }

    func publicURL(configuration: ShikimoriConfiguration) -> URL? {
        guard let path = ShikimoriMangaKind.path(kind: kind, id: id, source: sourcePath) else { return nil }
        return ShikimoriURL.publicWeb(path: path, configuration: configuration)
    }
}

extension AnimeRelatedREST {
    func label(source: String?, mangaKind: String?) -> String {
        switch normalized(relation) {
        case "prequel":
            return "Предыстория"
        case "sequel":
            return "Продолжение"
        case "side story", "spin off":
            return "Ответвление"
        case "source":
            return "Первоисточник"
        case "adaptation":
            if let mangaKind, !normalized(source).isEmpty, normalized(source) == normalized(mangaKind) {
                return "Первоисточник"
            }
            return "Адаптация"
        case "parent story":
            return "Основная история"
        case "alternative version":
            return "Альтернативная версия"
        case "alternative setting":
            return "Альтернативный мир"
        case "character":
            return "Общие персонажи"
        case "summary":
            return "Краткое содержание"
        case "full story":
            return "Полная история"
        case "music":
            return "Музыка"
        default:
            if let russian = relationRussian?.trimmingCharacters(in: .whitespacesAndNewlines),
               !russian.isEmpty {
                return russian
            }
            return "Связано"
        }
    }

    private func normalized(_ value: String?) -> String {
        guard let value else { return "" }
        return value
            .lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }
}

struct AnimeDetail: Codable, Sendable, Equatable {
    let id: Int
    let name: String
    let russian: String?
    let image: AnimeImageURLs?
    let url: String?
    let kind: String?
    let score: String?
    let status: String?
    let episodes: Int?
    let episodesAired: Int?
    let airedOn: String?
    let releasedOn: String?
    let rating: String?
    let english: [String?]?
    let japanese: [String?]?
    let synonyms: [String]?
    let licenseNameRu: String?
    let duration: Int?
    let description: String?
    let descriptionHtml: String?
    let descriptionSource: String?
    let franchise: String?
    let favoured: Bool?
    let anons: Bool?
    let ongoing: Bool?
    let threadId: Int?
    let topicId: Int?
    let myanimelistId: Int?
    let updatedAt: Date?
    let nextEpisodeAt: Date?
    let fansubbers: [String]?
    let fandubbers: [String]?
    let licensors: [String]?
    let genres: [AnimeGenreREST]?
    let studios: [AnimeStudioREST]?
    let videos: [AnimeVideoREST]?
    let screenshots: [AnimeScreenshotREST]?
    let userRate: UserRateREST?
    var source: String? = nil
}

extension AnimeDetail {
    /// Anons on Shikimori — there are no episodes yet, the player and sources are not connected.
    var blocksPlaybackBecauseAnon: Bool {
        if anons == true { return true }
        guard let status else { return false }
        return status.caseInsensitiveCompare("anons") == .orderedSame
    }

    /// Upper bound of episode number for the selector when the Kodik episode list is unavailable (as in the "Episodes" block on Shikimori).
    var episodeCountForPickerFallback: Int? {
        let planned = episodes ?? 0
        let aired = episodesAired ?? 0
        if ongoing == true {
            if aired > 0 { return aired }
            if planned > 0 { return planned }
            return nil
        }
        if planned > 0 { return planned }
        if aired > 0 { return aired }
        return nil
    }
}

struct AnimeGenreREST: Codable, Sendable, Equatable {
    let id: Int?
    let name: String?
    let russian: String?
    let kind: String?
}

struct AnimeStudioREST: Codable, Sendable, Equatable {
    let id: Int?
    let name: String?
    let image: String?
    let imageUrl: String?
}

struct AnimeVideoREST: Codable, Sendable, Equatable {
    let id: Int?
    let url: String?
    /// Thumbnail for the video (YouTube `hqdefault.jpg`, etc.). Returned via HTTP —
    /// when used, we force https.
    let imageUrl: String?
    let playerUrl: String?
    let name: String?
    /// "pv", "op", "ed", "cm", "trailer", "promo", **"episode_preview"**, etc.
    let kind: String?
    let hosting: String?
}

struct AnimeScreenshotREST: Codable, Sendable, Equatable {
    let original: String?
    let preview: String?
}

/// Embedded in anime detail when authorized (snake_case `user_rate` from API).
struct UserRateREST: Codable, Sendable, Equatable {
    let id: Int?
    let score: Int?
    let status: String?
    let episodes: Int?
    let rewatches: Int?
}

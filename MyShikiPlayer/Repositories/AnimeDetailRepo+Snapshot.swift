import Foundation

extension AnimeDetailRepo {
    enum RelatedSource: String, Codable, Sendable {
        case similar
        case genre
    }

    struct Snapshot: Codable {
        let detail: AnimeDetail
        let stats: GraphQLAnimeStatsEntry?
        private(set) var kodikCatalog: [KodikCatalogEntry]
        let screenshots: [AnimeScreenshotREST]
        let videos: [AnimeVideoREST]
        let related: [AnimeListItem]
        /// Other titles from the same Shikimori franchise, ordered by aired_on.
        /// Distinct from `related` (recommendations or genre fallback) and
        /// rendered as its own section in the details view.
        let franchiseItems: [AnimeListItem]
        /// Localized relation labels for direct anime links from `/related`.
        let franchiseRelations: [Int: String]
        /// Related manga entries shown as public Shikimori links.
        let relatedManga: [RelatedMangaItem]
        let relatedSource: RelatedSource
        /// True when the last Kodik catalog load failed (network, token, etc.)
        /// as opposed to a successful response with zero entries.
        private(set) var kodikFailed: Bool

        init(
            detail: AnimeDetail,
            stats: GraphQLAnimeStatsEntry?,
            kodikCatalog: [KodikCatalogEntry],
            screenshots: [AnimeScreenshotREST],
            videos: [AnimeVideoREST],
            related: [AnimeListItem],
            franchiseItems: [AnimeListItem],
            relatedSource: RelatedSource = .genre,
            kodikFailed: Bool = false,
            franchiseRelations: [Int: String] = [:],
            relatedManga: [RelatedMangaItem] = []
        ) {
            self.detail = detail
            self.stats = stats
            self.kodikCatalog = kodikCatalog
            self.screenshots = screenshots
            self.videos = videos
            self.related = related
            self.franchiseItems = franchiseItems
            self.franchiseRelations = franchiseRelations
            self.relatedManga = relatedManga
            self.relatedSource = relatedSource
            self.kodikFailed = kodikFailed
        }

        // Older on-disk snapshots predate `franchiseItems`, `relatedSource` and
        // `kodikFailed` — decode them with safe defaults instead of failing.
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            detail = try c.decode(AnimeDetail.self, forKey: .detail)
            stats = try c.decodeIfPresent(GraphQLAnimeStatsEntry.self, forKey: .stats)
            kodikCatalog = try c.decode([KodikCatalogEntry].self, forKey: .kodikCatalog)
            screenshots = try c.decode([AnimeScreenshotREST].self, forKey: .screenshots)
            videos = try c.decode([AnimeVideoREST].self, forKey: .videos)
            franchiseItems = try c.decodeIfPresent([AnimeListItem].self, forKey: .franchiseItems) ?? []
            franchiseRelations = try c.decodeIfPresent([Int: String].self, forKey: .franchiseRelations) ?? [:]
            relatedManga = try c.decodeIfPresent([RelatedMangaItem].self, forKey: .relatedManga) ?? []
            let cached = try c.decode([AnimeListItem].self, forKey: .related)
            related = AnimeDetailRepo.deduplicated(cached, excluding: Set(franchiseItems.map(\.id)).union([detail.id]))
            relatedSource = try c.decodeIfPresent(RelatedSource.self, forKey: .relatedSource) ?? .genre
            kodikFailed = try c.decodeIfPresent(Bool.self, forKey: .kodikFailed) ?? false
        }

        mutating func updateKodik(_ result: KodikCatalogResult) {
            if !result.failed || !result.entries.isEmpty { kodikCatalog = result.entries }
            kodikFailed = result.failed
        }
    }
}

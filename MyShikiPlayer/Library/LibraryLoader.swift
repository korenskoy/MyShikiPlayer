//
//  LibraryLoader.swift
//  MyShikiPlayer
//
//  Owns the "fetch the user's whole library" pipeline: paginate
//  `/user_rates`, hydrate via Shikimori GraphQL in chunks, map into
//  `AnimeListViewModel.Item`s. Per-page and per-chunk retries live
//  inside via `RetryPolicy.withRateLimitRetry` — wrapping the whole
//  pipeline in another retry would multiply attempts and re-fetch
//  already-loaded chunks.

import Foundation

@MainActor
struct LibraryLoader {
    private let rest: ShikimoriRESTClient
    private let graphql: ShikimoriGraphQLClient

    init(configuration: ShikimoriConfiguration) {
        self.rest = ShikimoriRESTClient(configuration: configuration)
        self.graphql = ShikimoriGraphQLClient(configuration: configuration)
    }

    func reload(userId: Int) async throws -> [AnimeListViewModel.Item] {
        let rates = try await fetchAllRates(userId: userId)
        let animeById = try await fetchAnimeMap(ids: Set(rates.map(\.targetId)).sorted())

        return rates.map { rate in
            let anime = animeById[rate.targetId]
            let titles = Self.titles(
                russian: anime?.russian,
                romaji: anime?.name,
                fallbackId: rate.targetId
            )
            let kind = (anime?.kind ?? "").uppercased()
            let year = Self.extractYear(from: anime?.releasedOn?.date ?? anime?.airedOn?.date)
            return AnimeListViewModel.Item(
                id: rate.id,
                shikimoriId: rate.targetId,
                title: titles.title,
                kind: kind.isEmpty ? "ANIME" : kind,
                year: year,
                status: rate.status,
                score: rate.score,
                episodesWatched: rate.episodes,
                posterURL: anime.flatMap(Self.posterURL(from:)),
                updatedAt: rate.updatedAt,
                animeStatus: anime?.status?.lowercased(),
                animeSeason: anime?.season,
                animeScore: anime?.score,
                animeEpisodes: anime?.episodes,
                animeEpisodesAired: anime?.episodesAired,
                titleRomaji: titles.titleRomaji
            )
        }
        .sorted { $0.updatedAt > $1.updatedAt }
    }

    // MARK: - Internal pagination

    private func fetchAllRates(userId: Int) async throws -> [UserRateV2] {
        var page = 1
        let limit = 100
        let maxPages = 300
        var result: [UserRateV2] = []
        var seenRateIds = Set<Int>()

        while page <= maxPages {
            var query = UserRatesListQuery()
            query.userId = userId
            query.targetType = "Anime"
            query.page = page
            query.limit = limit
            // Retry per-page so a single 429/5xx does not blow up the whole list.
            let chunk = try await Self.withRetry {
                try await self.rest.userRates(query: query)
            }

            // The API can ignore pagination and return the whole list on page one.
            let previousCount = result.count
            for rate in chunk where seenRateIds.insert(rate.id).inserted {
                result.append(rate)
            }
            guard chunk.count == limit, result.count > previousCount else { break }

            page += 1
        }

        return result
    }

    private func fetchAnimeMap(ids: [Int]) async throws -> [Int: GraphQLAnimeSummary] {
        var map: [Int: GraphQLAnimeSummary] = [:]
        let size = 40
        for start in stride(from: 0, to: ids.count, by: size) {
            let chunk = Array(ids[start...].prefix(size))
            let animes = try await Self.withRetry {
                try await self.graphql.animes(ids: chunk)
            }

            for anime in animes {
                map[anime.id] = anime
            }
        }

        return map
    }

    // MARK: - Static helpers

    static func titles(
        russian: String?,
        romaji: String?,
        fallbackId: Int
    ) -> (title: String, titleRomaji: String?) {
        let russianTitle = russian?.trimmingCharacters(in: .whitespacesAndNewlines)
        let romajiTitle = romaji?.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedRussian = russianTitle.flatMap { $0.isEmpty ? nil : $0 }
        let normalizedRomaji = romajiTitle.flatMap { $0.isEmpty ? nil : $0 }
        return (
            title: normalizedRussian ?? normalizedRomaji ?? "Anime #\(fallbackId)",
            titleRomaji: normalizedRomaji
        )
    }

    private static func extractYear(from dateString: String?) -> String {
        guard let dateString, dateString.count >= 4 else { return "—" }
        return String(dateString.prefix(4))
    }

    private static func posterURL(from anime: GraphQLAnimeSummary) -> URL? {
        let path = anime.poster?.mainUrl ?? anime.poster?.originalUrl
        guard let path, !path.isEmpty else { return nil }
        return URL(string: path)
    }

    /// Thin wrapper kept for call-site readability. All retry logic lives in
    /// `RetryPolicy.withRateLimitRetry` so the schedule is uniform across
    /// repositories. We pass `isTransient` to keep the previous broader net
    /// (429, 5xx, 522, common URLError drops) — Shikimori-only call-sites use
    /// the default `isRateLimited` predicate instead.
    private static func withRetry<T>(_ operation: @escaping () async throws -> T) async throws -> T {
        try await RetryPolicy.withRateLimitRetry(
            delays: RetryPolicy.exponentialBackoff,
            shouldRetry: RetryPolicy.isTransient
        ) {
            try await operation()
        }
    }
}

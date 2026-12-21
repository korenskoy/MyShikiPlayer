//
//  HomeSectionsRepo.swift
//  MyShikiPlayer
//
//  Cache for the five home blocks (hero + trending + newEpisodes +
//  recommendations + continueWatching). TTL 20 minutes per-userId.
//
//  Enrichment strategy: REST sections run in parallel, but GraphQL is a
//  SINGLE request for all missing posters + all targetIds from
//  continueWatching. Previously there were 4 parallel GraphQL requests →
//  rate-limit 429. Now it is a single request with retry on 429.
//

import Foundation

/// Abstraction over the home-screen snapshot store. Enables tests to
/// inject a fake without touching the live singleton, network, or disk
/// cache.
@MainActor
protocol HomeRepository: AnyObject {
    func cachedSnapshot(userId: Int?, allowStale: Bool) -> HomeSectionsRepo.Snapshot?
    func snapshot(
        configuration: ShikimoriConfiguration,
        userId: Int?,
        forceRefresh: Bool
    ) async throws -> HomeSectionsRepo.Snapshot
}

@MainActor
final class HomeSectionsRepo: HomeRepository {
    static let shared = HomeSectionsRepo()

    private let diskFilename: String

    private let session: URLSession
    /// Instances other than `shared` are short-lived (tests), so the
    /// cache-event subscriptions have to go away with them.
    private let cacheObservers = CacheObserverBag()

    init(session: URLSession = .shared, diskFilename: String = "home-sections.json") {
        self.session = session
        self.diskFilename = diskFilename
        let loaded = DiskBackup.load(into: cache, filename: diskFilename)
        if loaded > 0 {
            NetworkLogStore.shared.logUIEvent("home_repo_disk_loaded users=\(loaded)")
        }
        // user-rate / favorite — invalidate by userId ("Continue watching"
        // and trending depend on user-state).
        cacheObservers.add(CacheEvents.observeAnimeMutation { [weak self] _, userId in
            self?.invalidate(userId: userId)
        })
        cacheObservers.add(CacheEvents.observeClearAll { [weak self] in
            self?.invalidateAll()
        })
    }

    struct Snapshot: Codable {
        let featuredHero: AnimeListItem?
        let trending: [AnimeListItem]
        let newEpisodes: [AnimeListItem]
        let recommendations: [AnimeListItem]
        let continueWatching: [HomeContinueItem]
    }

    private let cache = TTLCache<String, Snapshot>(ttl: 20 * 60)
    private let pending = TaskDeduplicator<String, Snapshot>()

    private func key(userId: Int?) -> String { userId.map(String.init) ?? "anon" }

    func cachedSnapshot(userId: Int?, allowStale: Bool = false) -> Snapshot? {
        let k = key(userId: userId)
        return allowStale ? cache.getStale(k) : cache.get(k)
    }

    func snapshot(
        configuration: ShikimoriConfiguration,
        userId: Int?,
        forceRefresh: Bool = false
    ) async throws -> Snapshot {
        let key = self.key(userId: userId)
        if !forceRefresh, let cached = cache.get(key) {
            NetworkLogStore.shared.logUIEvent("home_repo_hit user=\(key)")
            return cached
        }

        let session = self.session
        return try await pending.run(for: key) { [weak self] in
            // Step 1: REST (all in parallel — they are fast and not rate-limited).
            let loaded = await Self.loadSections(
                configuration, session: session, userId: userId
            )
            try Task.checkCancellation()

            let sections = [loaded.trending, loaded.newEpisodes, loaded.recommendations]
            var ids = Set(sections.joined().lazy.filter(\.needsPosterEnrichment).map(\.id))
            let watched = try? loaded.rates.get()
            if let watched { ids.formUnion(watched.map(\.targetId)) }

            let summariesById = await Self.fetchSummaries(configuration, session: session, ids: Array(ids))
            try Task.checkCancellation()

            let tEnriched = Self.applyPosters(to: loaded.trending, summaries: summariesById, label: "trending")
            let nEnriched = Self.applyPosters(to: loaded.newEpisodes, summaries: summariesById, label: "new_episodes")
            let rEnriched = Self.applyPosters(to: loaded.recommendations, summaries: summariesById, label: "recommendations")
            let continueItems = Self.buildContinueItems(rates: watched ?? [], summaries: summariesById)
            let snap = Snapshot(
                featuredHero: tEnriched.first,
                trending: tEnriched,
                newEpisodes: nEnriched,
                recommendations: rEnriched,
                continueWatching: continueItems
            )

            // Don't cache a failed continue section or an empty trending list for 20 minutes.
            let shouldCache = watched != nil && !tEnriched.isEmpty
            if shouldCache, let self {
                cache.set(snap, for: key)
                DiskBackup.save(cache: cache, filename: diskFilename)
            }

            NetworkLogStore.shared.logUIEvent(
                "home_repo_loaded user=\(key) trending=\(tEnriched.count) new=\(nEnriched.count) " +
                "reco=\(rEnriched.count) cw=\(continueItems.count) cw_ok=\(watched != nil) " +
                "cached=\(shouldCache) summaries=\(summariesById.count)"
            )
            return snap
        }
    }

    func invalidate(userId: Int?) {
        let key = key(userId: userId)
        cache.invalidate(key)
        pending.cancel(for: key)
    }

    func invalidateAll() {
        cache.invalidateAll()
        pending.cancelAll()
        DiskBackup.remove(filename: diskFilename)
    }
}

private extension HomeSectionsRepo {
    // MARK: - Queries

    private static func trendingQuery() -> AnimeListQuery {
        var q = AnimeListQuery()
        q.status = "ongoing"
        q.order = "popularity"
        q.limit = 6
        return q
    }

    private static func newEpisodesQuery() -> AnimeListQuery {
        var q = AnimeListQuery()
        q.status = "ongoing"
        q.order = "aired_on"
        q.limit = 6
        return q
    }

    private static func recommendationsQuery() -> AnimeListQuery {
        var q = AnimeListQuery()
        q.order = "ranked"
        q.limit = 5
        return q
    }

    // MARK: - REST loaders

    private struct Sections {
        let trending: [AnimeListItem]
        let newEpisodes: [AnimeListItem]
        let recommendations: [AnimeListItem]
        let rates: Result<[UserRateV2], Error>
    }

    private static func loadSections(
        _ configuration: ShikimoriConfiguration, session: URLSession, userId: Int?
    ) async -> Sections {
        async let trendingRaw = Self.fetchSectionRaw(
            configuration,
            session: session,
            query: Self.trendingQuery(),
            label: "trending"
        )
        async let newEpisodesRaw = Self.fetchSectionRaw(
            configuration,
            session: session,
            query: Self.newEpisodesQuery(),
            label: "new_episodes"
        )
        async let recommendationsRaw = Self.fetchSectionRaw(
            configuration,
            session: session,
            query: Self.recommendationsQuery(),
            label: "recommendations"
        )
        async let ratesResult = Self.fetchRates(configuration, session: session, userId: userId)
        return await Sections(
            trending: trendingRaw, newEpisodes: newEpisodesRaw,
            recommendations: recommendationsRaw, rates: ratesResult
        )
    }

    private static func fetchSectionRaw(
        _ config: ShikimoriConfiguration,
        session: URLSession,
        query: AnimeListQuery,
        label: String
    ) async -> [AnimeListItem] {
        let rest = ShikimoriRESTClient(configuration: config, session: session)
        do {
            return try await rest.animes(query: query)
        } catch {
            NetworkLogStore.shared.logAppError(
                "home_repo_section_failed \(label) \(error.localizedDescription)"
            )
            return []
        }
    }

    private static func fetchRates(
        _ config: ShikimoriConfiguration,
        session: URLSession,
        userId: Int?
    ) async -> Result<[UserRateV2], Error> {
        guard let userId else { return .success([]) }
        let rest = ShikimoriRESTClient(configuration: config, session: session)
        var q = UserRatesListQuery()
        q.userId = userId
        q.status = "watching"
        q.limit = 8
        do {
            let rates = try await rest.userRates(query: q)
            let sorted = rates.sorted { $0.updatedAt > $1.updatedAt }
            return .success(Array(sorted.prefix(4)))
        } catch {
            NetworkLogStore.shared.logAppError(
                "home_repo_continue_rates_failed \(error.localizedDescription)"
            )
            return .failure(error)
        }
    }

    // MARK: - Single GraphQL with retry on 429

    /// Single GraphQL fetch over all IDs with exponential backoff on 429.
    /// Returns id → summary map; empty dict means all attempts failed.
    private static func fetchSummaries(
        _ config: ShikimoriConfiguration,
        session: URLSession,
        ids: [Int]
    ) async -> [Int: GraphQLAnimeSummary] {
        guard !ids.isEmpty else { return [:] }
        let gql = ShikimoriGraphQLClient(configuration: config, session: session)
        var retryCount = 0
        do {
            let summaries = try await RetryPolicy.withRateLimitRetry(
                onRetry: { attempt, willRetry in
                    retryCount = attempt + 1
                    NetworkLogStore.shared.logUIEvent(
                        "home_enrich_429 attempt=\(attempt) will_retry=\(willRetry)"
                    )
                },
                { try await gql.animes(ids: ids) }
            )
            if retryCount > 0 {
                NetworkLogStore.shared.logUIEvent(
                    "home_enrich_retry_success attempt=\(retryCount) got=\(summaries.count)"
                )
            }
            return Dictionary(summaries.map { ($0.id, $0) }, uniquingKeysWith: { _, latest in latest })
        } catch {
            NetworkLogStore.shared.logAppError(
                "home_enrich_summaries_failed ids=\(ids.count) " +
                "err=\(error.localizedDescription)"
            )
            return [:]
        }
    }

    // MARK: - Enrichment + continue builder

    private static func applyPosters(
        to items: [AnimeListItem],
        summaries: [Int: GraphQLAnimeSummary],
        label: String
    ) -> [AnimeListItem] {
        var resolved = 0
        var missingCount = 0
        let result = items.map { item -> AnimeListItem in
            guard item.needsPosterEnrichment else { return item }
            missingCount += 1
            guard let url = PosterEnricher.preferredPoster(summaries[item.id]?.poster) else { return item }

            resolved += 1
            return item.withPoster(url: url)
        }

        if missingCount > 0 {
            NetworkLogStore.shared.logUIEvent(
                "home_enrich \(label) missing=\(missingCount) resolved=\(resolved)"
            )
        }
        return result
    }

    private static func buildContinueItems(
        rates: [UserRateV2],
        summaries: [Int: GraphQLAnimeSummary]
    ) -> [HomeContinueItem] {
        rates.compactMap { rate in
            guard let summary = summaries[rate.targetId] else { return nil }
            let listItem = AnimeListItem(
                id: summary.id,
                name: summary.name ?? "—",
                russian: summary.russian,
                image: AnimeImageURLs(
                    original: summary.poster?.originalUrl,
                    preview: summary.poster?.mainUrl ?? summary.poster?.originalUrl,
                    x96: nil,
                    x48: nil
                ),
                url: summary.url,
                kind: summary.kind,
                score: summary.score.map { String($0) },
                status: summary.status,
                episodes: summary.episodes,
                episodesAired: summary.episodesAired,
                airedOn: summary.airedOn?.date,
                releasedOn: summary.releasedOn?.date
            )
            return HomeContinueItem(
                id: rate.targetId,
                anime: listItem,
                episodesWatched: rate.episodes,
                episodesAired: summary.episodesAired,
                totalEpisodes: summary.episodes,
                note: formatRelativeDate(rate.updatedAt)
            )
        }
    }

    private static func formatRelativeDate(_ date: Date) -> String {
        AppFormatters.relativeRu.localizedString(for: date, relativeTo: Date())
    }
}

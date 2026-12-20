//
//  AnimeDetailRepo.swift
//  MyShikiPlayer
//
//  Bundles detail + stats + Kodik catalog + screenshots + videos + related
//  into a single Snapshot, cached for 30 minutes per id.
//  - Request deduplication: three screens asking for the same id share one HTTP.
//  - Manual invalidation on mutations (like / status / episode watched).
//

import Foundation

struct KodikCatalogResult {
    let entries: [KodikCatalogEntry]
    let failed: Bool
}

/// Abstraction over the per-anime snapshot store. Lets `AnimeDetailsViewModel`
/// be tested without touching the live singleton, network, or disk cache.
@MainActor
protocol AnimeDetailsRepository: AnyObject {
    func cachedSnapshot(id: Int, allowStale: Bool) -> AnimeDetailRepo.Snapshot?
    func snapshot(
        id: Int,
        configuration: ShikimoriConfiguration,
        kodikClient: KodikClient,
        forceRefresh: Bool
    ) async throws -> AnimeDetailRepo.Snapshot
    /// Call onPrimary once before returning a successful snapshot.
    func loadSnapshot(
        id: Int,
        configuration: ShikimoriConfiguration,
        kodikClient: KodikClient,
        forceRefresh: Bool,
        onPrimary: @escaping (AnimeDetailRepo.Snapshot) -> Void
    ) async throws -> AnimeDetailRepo.Snapshot
    func reloadKodikCatalog(id: Int, kodikClient: KodikClient) async -> KodikCatalogResult
}

extension AnimeDetailsRepository {
    /// Progressive counterpart to `snapshot(...)`. Conformers without an early
    /// primary part fall back to one full snapshot call.
    @MainActor
    func loadSnapshot(
        id: Int,
        configuration: ShikimoriConfiguration,
        kodikClient: KodikClient,
        forceRefresh: Bool,
        onPrimary: @escaping (AnimeDetailRepo.Snapshot) -> Void
    ) async throws -> AnimeDetailRepo.Snapshot {
        let snapshot = try await snapshot(
            id: id, configuration: configuration, kodikClient: kodikClient, forceRefresh: forceRefresh
        )
        if !Task.isCancelled { onPrimary(snapshot) }
        return snapshot
    }
}

@MainActor
final class AnimeDetailRepo: AnimeDetailsRepository {
    static let shared = AnimeDetailRepo()

    private let session: URLSession
    private let diskFilename: String
    private let kodikRepo: KodikCatalogRepository
    private let kodikToken: () -> String?
    /// Instances other than `shared` are short-lived (tests), so the
    /// cache-event subscriptions have to go away with them.
    private let cacheObservers = CacheObserverBag()

    /// `session` and `diskFilename` are injectable so a test can drive the repo
    /// through a stubbed `URLProtocol` and its own throwaway backup file.
    /// Production keeps using `shared`.
    init(
        session: URLSession = .shared,
        diskFilename: String = "anime-detail.json",
        kodikRepo: KodikCatalogRepository? = nil,
        kodikToken: @escaping () -> String? = { KodikTokenManager.resolveToken() }
    ) {
        self.kodikRepo = kodikRepo ?? KodikCatalogRepo.shared
        self.kodikToken = kodikToken
        self.session = session
        self.diskFilename = diskFilename
        let loaded = DiskBackup.load(into: cache, filename: diskFilename)
        if loaded > 0 {
            NetworkLogStore.shared.logUIEvent("anime_detail_repo_disk_loaded count=\(loaded)")
        }
        subscribeToCacheEvents()
    }

    enum RelatedSource: String, Codable, Sendable {
        case similar
        case genre
    }

    struct Snapshot: Codable {
        let detail: AnimeDetail
        let stats: GraphQLAnimeStatsEntry?
        fileprivate(set) var kodikCatalog: [KodikCatalogEntry]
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
        fileprivate(set) var kodikFailed: Bool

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
    }

    // A snapshot bundles detail + screenshots + videos + related + up to 100
    // franchise items, so it is by far the heaviest thing we persist — hence
    // a tighter bound than the TTLCache default.
    private let cache = TTLCache<Int, Snapshot>(ttl: 30 * 60, maxEntries: 80)
    private var pending: [Int: PendingLoad] = [:]

    /// Instant synchronous access to the cache — no network.
    /// `allowStale: true` also returns expired values (for SWR rendering of
    /// "what we had" while a fresh fetch is in flight in the background).
    /// Mirrors the kodikCatalog SWR done by `snapshot(...)` so the first
    /// fast-path render of detail screen never shows an empty dub picker
    /// when KodikCatalogRepo already has data.
    func cachedSnapshot(id: Int, allowStale: Bool = false) -> Snapshot? {
        let raw = allowStale ? cache.getStale(id) : cache.get(id)
        guard var cached = raw else { return nil }
        guard cached.kodikCatalog.isEmpty,
              let entries = kodikRepo.cachedCatalog(shikimoriId: id, allowStale: true),
              !entries.isEmpty else { return cached }

        cached.kodikCatalog = entries
        if kodikRepo.cachedCatalog(shikimoriId: id, allowStale: false) != nil {
            cached.kodikFailed = false
        }

        cache.replaceKeepingTimestamp(cached, for: id)
        DiskBackup.save(cache: cache, filename: diskFilename)

        return cached
    }

    /// Main entry point: returns cached value (if TTL is valid) or makes a
    /// fresh request. All concurrent calls with the same id are coalesced.
    func snapshot(
        id: Int,
        configuration: ShikimoriConfiguration,
        kodikClient: KodikClient = KodikClient(),
        forceRefresh: Bool = false
    ) async throws -> Snapshot {
        try await load(
            id: id, configuration: configuration, kodikClient: kodikClient,
            forceRefresh: forceRefresh, onPrimary: nil
        )
    }

    func loadSnapshot(
        id: Int,
        configuration: ShikimoriConfiguration,
        kodikClient: KodikClient,
        forceRefresh: Bool,
        onPrimary: @escaping (Snapshot) -> Void
    ) async throws -> Snapshot {
        try await load(
            id: id, configuration: configuration, kodikClient: kodikClient,
            forceRefresh: forceRefresh, onPrimary: onPrimary
        )
    }

    private func load(
        id: Int,
        configuration: ShikimoriConfiguration,
        kodikClient: KodikClient,
        forceRefresh: Bool,
        onPrimary: ((Snapshot) -> Void)?
    ) async throws -> Snapshot {
        if !forceRefresh, let cached = cachedSnapshot(id: id) {
            NetworkLogStore.shared.logUIEvent(
                "anime_detail_repo_hit id=\(id) kodik_count=\(cached.kodikCatalog.count)"
            )
            if let onPrimary, !Task.isCancelled { onPrimary(cached) }
            return cached
        }

        let pendingLoad: PendingLoad
        if let existing = pending[id] {
            NetworkLogStore.shared.logUIEvent("anime_detail_repo_join_pending id=\(id)")
            pendingLoad = existing
        } else {
            NetworkLogStore.shared.logUIEvent(
                "anime_detail_repo_fetch_start id=\(id) force_refresh=\(forceRefresh)"
            )
            pendingLoad = startLoad(id: id, configuration: configuration, kodikClient: kodikClient)
            pending[id] = pendingLoad
        }

        let primary = try await pendingLoad.primary.value
        if let onPrimary {
            try Task.checkCancellation()
            onPrimary(primary)
        }
        return try await pendingLoad.full.value
    }

    func reloadKodikCatalog(id: Int, kodikClient: KodikClient) async -> KodikCatalogResult {
        let result = await Self.loadKodikCatalog(
            id: id, client: kodikClient, token: kodikToken(), catalogRepo: kodikRepo, forceRefresh: true
        )
        guard !Task.isCancelled, var cached = cache.getStale(id), cached.kodikFailed else { return result }

        if !result.failed || !result.entries.isEmpty { cached.kodikCatalog = result.entries }
        cached.kodikFailed = result.failed
        cache.replaceKeepingTimestamp(cached, for: id)
        DiskBackup.save(cache: cache, filename: diskFilename)

        return KodikCatalogResult(entries: cached.kodikCatalog, failed: result.failed)
    }

    /// Drop the cache for a specific title. Call after user-rate / favorite
    /// mutations / after the player closes (so the next load returns a fresh
    /// userRate.episodes).
    func invalidate(id: Int) {
        cache.invalidate(id)
        if let load = pending[id] {
            load.primary.cancel()
            load.full.cancel()
            pending.removeValue(forKey: id)
        }
        DiskBackup.save(cache: cache, filename: diskFilename)
    }

    func invalidateAll() {
        cache.invalidateAll()
        pending.values.forEach {
            $0.primary.cancel()
            $0.full.cancel()
        }
        pending.removeAll()
        DiskBackup.remove(filename: diskFilename)
    }

    // MARK: - Event subscriptions (Iter 4)

    private func subscribeToCacheEvents() {
        // user-rate / favorite — partial invalidate by animeId.
        cacheObservers.add(CacheEvents.observeAnimeMutation { [weak self] animeId, _ in
            self?.invalidate(id: animeId)
        })
        cacheObservers.add(CacheEvents.observeClearAll { [weak self] in
            self?.invalidateAll()
        })
    }
}

extension AnimeDetailRepo {
    private static func loadKodikCatalog(
        id: Int,
        client: KodikClient,
        token: String?,
        catalogRepo: KodikCatalogRepository,
        forceRefresh: Bool = false
    ) async -> KodikCatalogResult {
        NetworkLogStore.shared.logUIEvent("anime_detail_repo_kodik_load_start id=\(id)")

        guard let token else {
            NetworkLogStore.shared.logUIEvent("anime_detail_repo_kodik_skip id=\(id) reason=no_token")
            let stale = staleKodikFallback(id: id, reason: "no_token", catalogRepo: catalogRepo)
            return KodikCatalogResult(entries: stale ?? [], failed: true)
        }

        do {
            let result = try await catalogRepo.catalog(
                shikimoriId: id,
                token: token,
                client: client,
                forceRefresh: forceRefresh
            )
            NetworkLogStore.shared.logUIEvent(
                "anime_detail_repo_kodik_load_ok id=\(id) entries=\(result.count)"
            )
            return KodikCatalogResult(entries: result, failed: false)
        } catch {
            NetworkLogStore.shared.logAppError(
                "anime_detail_repo_kodik_failed id=\(id) \(error.localizedDescription)"
            )
            let stale = staleKodikFallback(id: id, reason: "load_error", catalogRepo: catalogRepo)
            return KodikCatalogResult(entries: stale ?? [], failed: true)
        }
    }

    /// Returns the stale Kodik catalog if KodikCatalogRepo still has data for
    /// the given id, otherwise nil. Used as a last-resort fallback so a
    /// failed load does not wipe the dub picker.
    private static func staleKodikFallback(
        id: Int,
        reason: String,
        catalogRepo: KodikCatalogRepository
    ) -> [KodikCatalogEntry]? {
        let stale = catalogRepo.cachedCatalog(shikimoriId: id, allowStale: true)
        guard let stale, !stale.isEmpty else { return nil }
        NetworkLogStore.shared.logUIEvent(
            "anime_detail_repo_kodik_fallback_stale id=\(id) entries=\(stale.count) reason=\(reason)"
        )
        return stale
    }

    private struct FranchiseLinks {
        var items: [AnimeListItem]
        var labels: [Int: String] = [:]
        var manga: [RelatedMangaItem] = []
    }

    private static func franchiseLinks(
        detail: AnimeDetail, rest: ShikimoriRESTClient, previous: Snapshot?
    ) async -> FranchiseLinks {
        async let direct = rest.animeRelated(id: detail.id)
        let items = await loadFranchise(detail: detail, rest: rest)
        let entries: [AnimeRelatedREST]
        do {
            entries = try await direct
        } catch {
            NetworkLogStore.shared.logAppError("anime_detail_repo_related_failed id=\(detail.id) \(error.localizedDescription)")
            guard let previous, !previous.franchiseItems.isEmpty || !previous.relatedManga.isEmpty else {
                return FranchiseLinks(items: items)
            }

            return FranchiseLinks(items: previous.franchiseItems, labels: previous.franchiseRelations, manga: previous.relatedManga)
        }

        var links = FranchiseLinks(items: items)
        var animeIDs = Set(items.map(\.id))
        var mangaIDs = Set<Int>()

        for entry in entries {
            if let anime = entry.anime, anime.id > 0, anime.id != detail.id, links.labels[anime.id] == nil {
                if animeIDs.insert(anime.id).inserted { links.items.append(anime) }
                links.labels[anime.id] = entry.label(source: detail.source, mangaKind: nil)
            }

            if let manga = entry.manga, manga.id > 0, mangaIDs.insert(manga.id).inserted {
                let title = [manga.russian, manga.name]
                    .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .first { !$0.isEmpty }
                let fallback = ShikimoriMangaKind.isRanobe(manga.kind)
                    ? "Ранобэ #\(manga.id)"
                    : "Манга #\(manga.id)"
                links.manga.append(RelatedMangaItem(
                    id: manga.id,
                    displayTitle: title ?? fallback,
                    relationLabel: entry.label(source: detail.source, mangaKind: manga.kind),
                    kind: manga.kind,
                    source: manga.url
                ))
            }
        }

        return links
    }

    private struct RelatedResult {
        let items: [AnimeListItem]
        let source: RelatedSource
    }

    private static func loadRelated(
        detail: AnimeDetail,
        rest: ShikimoriRESTClient,
        excluding franchiseIds: Set<Int>
    ) async -> RelatedResult {
        let excluded = franchiseIds.union([detail.id])
        if let similar = try? await rest.animeSimilar(id: detail.id) {
            let items = deduplicated(similar, excluding: excluded)
            if !items.isEmpty {
                return RelatedResult(items: items, source: .similar)
            }
        }

        guard !Task.isCancelled, let firstGenre = detail.genres?.compactMap(\.id).first else {
            return RelatedResult(items: [], source: .genre)
        }

        var q = AnimeListQuery()
        q.limit = 12
        q.genre = String(firstGenre)
        q.kind = detail.kind
        q.excludeIds = String(detail.id)
        let genreItems = (try? await rest.animes(query: q)) ?? []
        return RelatedResult(items: deduplicated(genreItems, excluding: excluded), source: .genre)
    }

    nonisolated static let relatedLimit = 10

    nonisolated private static func deduplicated(
        _ items: [AnimeListItem],
        excluding excluded: Set<Int>
    ) -> [AnimeListItem] {
        var seen = excluded
        var result: [AnimeListItem] = []

        for item in items where seen.insert(item.id).inserted {
            result.append(item)
            if result.count == relatedLimit { break }
        }

        return result
    }

    /// Other titles from the same franchise, ordered by air date. Distinct
    /// from `loadRelated` — this powers the dedicated "Другие части" section.
    /// Returns empty if the title has no franchise id.
    /// Shikimori caps `/api/animes` at 50 items per page, so we paginate up
    /// to `desiredTotal` items.
    private static func loadFranchise(
        detail: AnimeDetail,
        rest: ShikimoriRESTClient,
        desiredTotal: Int = 100,
        pageSize: Int = 50
    ) async -> [AnimeListItem] {
        guard let franchise = detail.franchise, !franchise.isEmpty else { return [] }
        var collected: [AnimeListItem] = []
        var seen = Set<Int>([detail.id])
        var page = 1
        let maxPages = max(1, (desiredTotal + pageSize - 1) / pageSize)

        while collected.count < desiredTotal && page <= maxPages {
            var q = AnimeListQuery()
            q.limit = pageSize
            q.page = page
            q.franchise = franchise
            q.order = AnimeOrder.airedOn.rawValue
            q.excludeIds = String(detail.id)
            guard let batch = try? await rest.animes(query: q), !batch.isEmpty else { break }
            for item in batch where !seen.contains(item.id) {
                seen.insert(item.id)
                collected.append(item)
                if collected.count >= desiredTotal { break }
            }
            // Shikimori sometimes echoes the same page when there's no next —
            // stop early if the batch was short.
            if batch.count < pageSize { break }
            page += 1
        }
        // Strict chronological ascending order — Shikimori's `aired_on=desc`
        // sometimes interleaves specials and movies out of date order, so we
        // resort client-side. ISO date strings compare correctly. Items with
        // no date at all go to the end.
        return collected.sorted { lhs, rhs in
            let l = airedOnKey(lhs)
            let r = airedOnKey(rhs)
            switch (l, r) {
            case let (l?, r?):     return l < r
            case (.some, .none):   return true
            case (.none, .some):   return false
            case (.none, .none):   return false
            }
        }
    }

    /// Best-effort date key for franchise ordering: prefer `airedOn`, fall
    /// back to `releasedOn`. Empty strings count as missing.
    private static func airedOnKey(_ item: AnimeListItem) -> String? {
        if let s = item.airedOn, !s.isEmpty { return s }
        if let s = item.releasedOn, !s.isEmpty { return s }
        return nil
    }
}

private struct PendingLoad {
    let token: UUID
    let primary: Task<AnimeDetailRepo.Snapshot, Error>
    let full: Task<AnimeDetailRepo.Snapshot, Error>
}

extension AnimeDetailRepo {
    private func startLoad(
        id: Int,
        configuration: ShikimoriConfiguration,
        kodikClient: KodikClient
    ) -> PendingLoad {
        let token = UUID()
        let session = self.session
        let kodikRepo = self.kodikRepo
        let kodikToken = self.kodikToken

        let primaryTask = Task<Snapshot, Error> { [weak self, kodikRepo, kodikToken] in
            let rest = ShikimoriRESTClient(configuration: configuration, session: session)
            async let detailAsync: AnimeDetail = rest.anime(id: id)
            let token = kodikToken()
            async let kodikAsync = Self.loadKodikCatalog(
                id: id, client: kodikClient, token: token, catalogRepo: kodikRepo
            )
            let detail = try await detailAsync
            let kodik = await kodikAsync
            try Task.checkCancellation()

            let previous = self?.cache.getStale(id)
            let kodikEntries = kodik.failed && kodik.entries.isEmpty
                ? previous?.kodikCatalog ?? []
                : kodik.entries
            return Snapshot(
                detail: detail, stats: nil, kodikCatalog: kodikEntries,
                screenshots: [], videos: [], related: [], franchiseItems: [],
                kodikFailed: kodik.failed
            )
        }

        let fullTask = Task<Snapshot, Error> { [weak self] in
            defer {
                if let self, self.pending[id]?.token == token {
                    self.pending.removeValue(forKey: id)
                }
            }

            let rest = ShikimoriRESTClient(configuration: configuration, session: session)
            let gql = ShikimoriGraphQLClient(configuration: configuration, session: session)
            async let statsAsync: GraphQLAnimeStatsEntry? = try? await gql.animeStats(id: id)
            async let screenshotsAsync: [AnimeScreenshotREST] = (
                try? await rest.animeScreenshots(id: id)
            ) ?? []
            async let videosAsync: [AnimeVideoREST] = (
                try? await rest.animeVideos(id: id)
            ) ?? []

            let primary = try await primaryTask.value
            let detail = primary.detail
            let stats = await statsAsync
            let shots = await screenshotsAsync
            let videos = await videosAsync
            try Task.checkCancellation()

            let statsLabel = stats == nil ? "nil" : "ok"
            NetworkLogStore.shared.logUIEvent(
                "anime_detail_repo_fetch_pieces id=\(id)"
                + " kodik=\(primary.kodikCatalog.count) failed=\(primary.kodikFailed)"
                + " shots=\(shots.count) videos=\(videos.count) stats=\(statsLabel)"
            )

            let previous = self?.cache.getStale(id)
            let franchise = await Self.franchiseLinks(detail: detail, rest: rest, previous: previous)
            let relatedResult = await Self.loadRelated(
                detail: detail, rest: rest, excluding: Set(franchise.items.map(\.id))
            )
            let related = await PosterEnricher.shared.enriched(
                configuration: configuration,
                items: relatedResult.items
            )
            let franchiseItems = await PosterEnricher.shared.enriched(
                configuration: configuration,
                items: franchise.items
            )
            try Task.checkCancellation()

            let snapshot = Snapshot(
                detail: detail,
                stats: stats,
                kodikCatalog: primary.kodikCatalog,
                screenshots: shots,
                videos: videos,
                related: related,
                franchiseItems: franchiseItems,
                relatedSource: relatedResult.source,
                kodikFailed: primary.kodikFailed,
                franchiseRelations: franchise.labels,
                relatedManga: franchise.manga
            )
            self?.cache.set(snapshot, for: id)
            if let strongSelf = self {
                DiskBackup.save(cache: strongSelf.cache, filename: strongSelf.diskFilename)
            }
            NetworkLogStore.shared.logUIEvent(
                "anime_detail_repo_cached id=\(id) shots=\(shots.count) videos=\(videos.count)"
            )
            return snapshot
        }

        return PendingLoad(token: token, primary: primaryTask, full: fullTask)
    }
}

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

        let isFresh = kodikRepo.cachedCatalog(shikimoriId: id, allowStale: false) != nil
        cached.updateKodik(KodikCatalogResult(entries: entries, failed: !isFresh && cached.kodikFailed))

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

        cached.updateKodik(result)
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

            let snapshot = try await Self.loadExtras(
                id: id, configuration: configuration, session: session, primaryTask: primaryTask,
                cached: { [weak self] in self?.cache.getStale(id) }
            )
            try Task.checkCancellation()
            self?.cache.set(snapshot, for: id)
            if let strongSelf = self {
                DiskBackup.save(cache: strongSelf.cache, filename: strongSelf.diskFilename)
            }
            NetworkLogStore.shared.logUIEvent(
                "anime_detail_repo_cached id=\(id) shots=\(snapshot.screenshots.count) videos=\(snapshot.videos.count)"
            )
            return snapshot
        }

        return PendingLoad(token: token, primary: primaryTask, full: fullTask)
    }

    private static func loadExtras(
        id: Int, configuration: ShikimoriConfiguration, session: URLSession,
        primaryTask: Task<Snapshot, Error>, cached: () -> Snapshot?
    ) async throws -> Snapshot {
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

        let previous = cached()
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

        return Snapshot(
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
    }
}

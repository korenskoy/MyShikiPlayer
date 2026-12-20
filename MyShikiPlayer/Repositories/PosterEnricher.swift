//
//  PosterEnricher.swift
//  MyShikiPlayer
//
//  For many titles Shikimori REST returns `missing_preview.jpg` — a placeholder,
//  even though GraphQL has the real poster. This service batches "give me
//  posters for these ids" into one GraphQL request, pauses after
//  repeated HTTP 429, and keeps an id→poster URL cache (1 hour TTL).
//
//  Used by catalog, calendar, "Similar" in details, favorites, history — anywhere
//  REST returns a placeholder.
//

import Combine
import Foundation

@MainActor
final class PosterEnricher: ObservableObject {
    static let shared = PosterEnricher()

    /// Bumped whenever cached poster URLs change so visible cards can redraw
    /// without forcing the user to reopen the screen.
    @Published private(set) var revision = 0

    private let session: URLSession
    private let throttler: RequestThrottler
    private let diskFilename: String
    private let maxBatchSize: Int
    private let cooldownNanoseconds: UInt64
    private let maxDeferredRetries: Int
    private let retryDelays: [UInt64]
    private let sleep: @MainActor (UInt64) async -> Void
    /// Instances other than `shared` are short-lived (tests), so the
    /// cache-event subscription has to go away with them.
    private let cacheObservers = CacheObserverBag()

    init(
        session: URLSession = .shared,
        throttler: RequestThrottler = .shared,
        diskFilename: String = "poster-enricher.json",
        maxBatchSize: Int = 50,
        cooldownNanoseconds: UInt64 = 30_000_000_000,
        maxDeferredRetries: Int = 2,
        retryDelays: [UInt64] = RetryPolicy.defaultBackoff,
        sleep: @escaping @MainActor (UInt64) async -> Void = { try? await Task.sleep(nanoseconds: $0) }
    ) {
        self.session = session
        self.throttler = throttler
        self.diskFilename = diskFilename
        self.maxBatchSize = max(1, maxBatchSize)
        self.cooldownNanoseconds = cooldownNanoseconds
        self.maxDeferredRetries = max(0, maxDeferredRetries)
        self.retryDelays = retryDelays.isEmpty ? [0] : retryDelays
        self.sleep = sleep
        let loaded = DiskBackup.load(into: cache, filename: diskFilename)
        if loaded > 0 {
            NetworkLogStore.shared.logUIEvent("poster_enricher_disk_loaded count=\(loaded)")
        }
        // Posters are independent of user-state — only listen for wipe.
        cacheObservers.add(CacheEvents.observeClearAll { [weak self] in
            self?.invalidateAll()
        })
    }

    /// id → real poster URL cache. 1 hour — posters do not change often.
    /// Entries are a single short string, so the bound is generous: evicting
    /// early would send us back to GraphQL for posters we already resolved.
    private let cache = TTLCache<Int, String>(ttl: 60 * 60, maxEntries: 2000)
    /// Active background drain. Concurrent callers join it instead of starting
    /// their own request.
    private var pending: Task<Void, Never>?
    private var pendingToken: UUID?
    private var deferredRetryTask: Task<Void, Never>?
    /// Missing ids collected while a batch is running or while paused.
    private var queuedIDs: Set<Int> = []
    private var isPaused: Bool { deferredRetryTask != nil }
    private var deferredRetriesUsed = 0

    /// Synchronous read: if a cached URL exists — return it, otherwise nil.
    /// `allowStale: true` — also returns expired entries (for immediate render).
    func cachedURL(id: Int, allowStale: Bool = true) -> String? {
        allowStale ? cache.getStale(id) : cache.get(id)
    }

    /// Asynchronously populates the cache with posters for the given ids.
    /// Idempotent: ids already in cache are skipped. While the 429 cooldown is
    /// active, missing ids are queued and the call returns immediately.
    func enrich(configuration: ShikimoriConfiguration, ids: [Int]) async {
        guard !Task.isCancelled else { return }
        let missing = ids.filter { $0 > 0 && cache.getStale($0) == nil }
        guard !missing.isEmpty else { return }

        queuedIDs.formUnion(missing)
        guard !isPaused else { return }

        if let pending {
            await pending.value
            return
        }
        deferredRetriesUsed = 0
        await startDrain(configuration: configuration, retryDelays: retryDelays)
    }

    /// Enriches a list of AnimeListItem-s: for items with a placeholder
    /// poster whose real URL is now in the cache — swaps `image`. Other
    /// fields are untouched.
    func enriched(
        configuration: ShikimoriConfiguration,
        items: [AnimeListItem]
    ) async -> [AnimeListItem] {
        let missingIds = items.filter(\.needsPosterEnrichment).map(\.id)
        if !missingIds.isEmpty {
            await enrich(configuration: configuration, ids: missingIds)
        }
        return items.map { item in
            guard item.needsPosterEnrichment, let url = cachedURL(id: item.id) else { return item }
            return item.withPoster(url: url)
        }
    }

    func invalidateAll() {
        cache.invalidateAll()
        pending?.cancel()
        pending = nil
        pendingToken = nil
        deferredRetryTask?.cancel()
        deferredRetryTask = nil
        queuedIDs.removeAll()
        deferredRetriesUsed = 0
        revision &+= 1
        DiskBackup.remove(filename: diskFilename)
    }

    // MARK: - Private

    private func startDrain(
        configuration: ShikimoriConfiguration,
        retryDelays: [UInt64]
    ) async {
        let token = UUID()
        pendingToken = token
        let task = Task<Void, Never> { [weak self] in
            guard let self else { return }
            await self.drain(configuration: configuration, retryDelays: retryDelays)
            if self.pendingToken == token {
                self.pending = nil
                self.pendingToken = nil
            }
        }
        pending = task
        await task.value
    }

    private func drain(
        configuration: ShikimoriConfiguration,
        retryDelays: [UInt64]
    ) async {
        while !Task.isCancelled, !isPaused {
            let ids = nextBatchIDs()
            guard !ids.isEmpty else { return }
            let result = await fetchBatch(
                configuration: configuration, ids: ids, retryDelays: retryDelays
            )
            guard !Task.isCancelled else { return }
            switch result {
            case .success(let summaries):
                apply(summaries: summaries, requestedIds: ids)
                queuedIDs.subtract(ids)
            case .failure(let error):
                if RetryPolicy.isRateLimited(error) {
                    queuedIDs.formUnion(ids)
                    enterPause(configuration: configuration)
                    return
                }
            }
        }
    }

    private func nextBatchIDs() -> [Int] {
        let batch = queuedIDs.sorted().prefix(maxBatchSize)
        queuedIDs.subtract(batch)
        return Array(batch)
    }

    private func fetchBatch(
        configuration: ShikimoriConfiguration,
        ids: [Int],
        retryDelays: [UInt64]
    ) async -> Result<[GraphQLAnimeSummary], Error> {
        let gql = ShikimoriGraphQLClient(
            configuration: configuration, session: session, throttler: throttler
        )
        do {
            let summaries = try await RetryPolicy.withRateLimitRetry(
                delays: retryDelays,
                onRetry: { attempt, willRetry in
                    NetworkLogStore.shared.logUIEvent(
                        "poster_enricher_429 attempt=\(attempt) will_retry=\(willRetry)"
                    )
                },
                {
                    try Task.checkCancellation()
                    return try await gql.animes(ids: ids, limit: ids.count)
                }
            )
            return .success(summaries)
        } catch {
            NetworkLogStore.shared.logAppError(
                "poster_enricher_failed ids=\(ids.count) err=\(error.localizedDescription)"
            )
            return .failure(error)
        }
    }

    private func apply(summaries: [GraphQLAnimeSummary], requestedIds: [Int]) {
        var changed = false
        let requested = Set(requestedIds)
        for summary in summaries where requested.contains(summary.id) {
            guard let url = Self.preferredPoster(summary.poster) else { continue }
            if cache.getStale(summary.id) != url {
                cache.set(url, for: summary.id)
                changed = true
            }
        }
        NetworkLogStore.shared.logUIEvent(
            "poster_enricher_batch requested=\(requestedIds.count) received=\(summaries.count)"
        )
        guard changed else { return }

        revision &+= 1
        DiskBackup.save(cache: cache, filename: diskFilename)
    }

    private func enterPause(configuration: ShikimoriConfiguration) {
        guard deferredRetriesUsed < maxDeferredRetries else {
            queuedIDs.removeAll()
            return
        }

        deferredRetriesUsed += 1
        let delay = cooldownNanoseconds
        let sleep = self.sleep
        deferredRetryTask?.cancel()
        deferredRetryTask = Task { [weak self] in
            await sleep(delay)
            guard let self, !Task.isCancelled else { return }
            await self.resumeAfterPause(configuration: configuration)
        }
    }

    private func resumeAfterPause(configuration: ShikimoriConfiguration) async {
        deferredRetryTask = nil
        await startDrain(configuration: configuration, retryDelays: [0])
    }

    private static func preferredPoster(_ poster: GraphQLPoster?) -> String? {
        let candidates = [poster?.originalUrl, poster?.mainUrl]
        for raw in candidates {
            guard let raw, !raw.isEmpty, !raw.contains("missing_") else { continue }
            return raw
        }
        return nil
    }
}

// MARK: - AnimeListItem helpers

extension AnimeListItem {
    /// True if REST returned missing_*.jpg or an empty string.
    var needsPosterEnrichment: Bool {
        let raw = image?.preview
            ?? image?.original
            ?? image?.x96
            ?? image?.x48
            ?? ""
        return raw.isEmpty || raw.contains("missing_")
    }

    /// Returns a copy with the poster replaced across all image fields.
    func withPoster(url: String) -> AnimeListItem {
        AnimeListItem(
            id: id,
            name: name,
            russian: russian,
            image: AnimeImageURLs(original: url, preview: url, x96: nil, x48: nil),
            url: self.url,
            kind: kind,
            score: score,
            status: status,
            episodes: episodes,
            episodesAired: episodesAired,
            airedOn: airedOn,
            releasedOn: releasedOn
        )
    }
}

import Foundation

extension AnimeDetailRepo {
    static func loadKodikCatalog(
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

    struct FranchiseLinks {
        var items: [AnimeListItem]
        var labels: [Int: String] = [:]
        var manga: [RelatedMangaItem] = []
    }

    static func franchiseLinks(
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

    struct RelatedResult {
        let items: [AnimeListItem]
        let source: RelatedSource
    }

    static func loadRelated(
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

    nonisolated static func deduplicated(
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

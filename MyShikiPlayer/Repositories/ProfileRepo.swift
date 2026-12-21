//
//  ProfileRepo.swift
//  MyShikiPlayer
//
//  Profile cache: profile + favorites by userId. TTL 10 minutes — stats
//  shift after each userRate change, so there is no point in caching
//  aggressively.
//
//  Favourite anime are stored as `[AnimeListItem]` — exactly the shape the
//  catalog uses. The pipeline is also the same: REST `/api/animes?ids=…`
//  with `censored=false` (favourites are an explicit user choice, no
//  filtering) followed by `PosterEnricher.enriched(...)` for any
//  `missing_*` items. Cards render through the same `CatalogPoster` and
//  fall back to the same striped placeholder.
//

import Foundation

/// Abstraction over the profile (+ favourites) cache. Lets `ProfileViewModel`
/// be tested without going through the network or disk.
@MainActor
protocol ProfileRepository: AnyObject {
    func cachedSnapshot(userId: Int, allowStale: Bool) -> ProfileRepo.Snapshot?
    func snapshot(
        configuration: ShikimoriConfiguration,
        userId: Int,
        forceRefresh: Bool
    ) async throws -> ProfileRepo.Snapshot
}

@MainActor
final class ProfileRepo: ProfileRepository {
    static let shared = ProfileRepo()

    // Bumped from `profile.json` to discard snapshots saved by older
    // versions whose favourites were the lighter UserFavouriteAnime shape.
    private static let diskFilename = "profile-v2.json"

    private let session: URLSession
    private let publicOnly: Bool
    /// Instances other than `shared` are short-lived (tests), so the
    /// cache-event subscriptions have to go away with them.
    private let cacheObservers = CacheObserverBag()

    init(session: URLSession = .shared, publicOnly: Bool = false) {
        self.session = session
        self.publicOnly = publicOnly
        guard !publicOnly else { return }

        let loaded = DiskBackup.load(into: cache, filename: Self.diskFilename)
        if loaded > 0 {
            NetworkLogStore.shared.logUIEvent("profile_repo_disk_loaded users=\(loaded)")
        }
        // Best-effort cleanup of the previous-format dump.
        DiskBackup.remove(filename: "profile.json")
        subscribeToCacheEvents()
    }

    struct Snapshot: Equatable, Codable {
        let profile: UserProfile
        let favourites: [AnimeListItem]
        let favouriteCharacters: [UserFavouriteEntity]
        let favouritePeople: [UserFavouriteEntity]
        let watchedEpisodes: Int?

        init(
            profile: UserProfile,
            favourites: [AnimeListItem],
            favouriteCharacters: [UserFavouriteEntity] = [],
            favouritePeople: [UserFavouriteEntity] = [],
            watchedEpisodes: Int? = nil
        ) {
            self.profile = profile
            self.favourites = favourites
            self.favouriteCharacters = favouriteCharacters
            self.favouritePeople = favouritePeople
            self.watchedEpisodes = watchedEpisodes
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            watchedEpisodes = try c.decodeIfPresent(Int.self, forKey: .watchedEpisodes)
            profile = try c.decode(UserProfile.self, forKey: .profile)
            favourites = try c.decode([AnimeListItem].self, forKey: .favourites)
            favouriteCharacters = try c.decodeIfPresent([UserFavouriteEntity].self, forKey: .favouriteCharacters) ?? []
            favouritePeople = try c.decodeIfPresent([UserFavouriteEntity].self, forKey: .favouritePeople) ?? []
        }
    }

    private let cache = TTLCache<Int, Snapshot>(ttl: 10 * 60)
    private let pending = TaskDeduplicator<Int, Snapshot>()

    func cachedSnapshot(userId: Int, allowStale: Bool = false) -> Snapshot? {
        allowStale ? cache.getStale(userId) : cache.get(userId)
    }

    func snapshot(
        configuration: ShikimoriConfiguration,
        userId: Int,
        forceRefresh: Bool = false
    ) async throws -> Snapshot {
        if !forceRefresh, let cached = cache.get(userId) {
            NetworkLogStore.shared.logUIEvent("profile_repo_hit id=\(userId)")
            return cached
        }

        let configuration = publicOnly ? configuration.withAccessToken(nil) : configuration
        let publicOnly = self.publicOnly
        let session = self.session
        return try await pending.run(for: userId) { [weak self] in
            let rest = ShikimoriRESTClient(configuration: configuration, session: session)
            async let profile = rest.userProfile(id: userId)
            async let favourites = rest.userFavourites(id: userId)
            let loadedProfile = try await profile
            guard loadedProfile.id == userId else { throw URLError(.badServerResponse) }

            async let progress = publicOnly ? (try? rest.animeRates(userId: userId)) : nil
            let loadedFavourites = try? await favourites
            let rawFavs = loadedFavourites?.animes ?? []
            let favs = await Self.loadFavouriteListItems(
                rest: rest,
                configuration: configuration,
                rawFavs: rawFavs,
                publicOnly: publicOnly
            )
            let episodes = await progress.flatMap { UserRateV2.episodeTotal($0.values.lazy.map(\.episodes)) }
            try Task.checkCancellation()

            let snap = Snapshot(
                profile: loadedProfile,
                favourites: favs,
                favouriteCharacters: loadedFavourites?.favouriteCharacters ?? [],
                favouritePeople: loadedFavourites?.favouritePeople ?? [],
                watchedEpisodes: episodes
            )
            self?.cache.set(snap, for: userId)
            if let strongSelf = self, !publicOnly {
                DiskBackup.save(cache: strongSelf.cache, filename: Self.diskFilename)
            }
            NetworkLogStore.shared.logUIEvent(
                "profile_repo_loaded id=\(userId) fav=\(snap.favourites.count)"
            )
            return snap
        }
    }

    func invalidate(userId: Int) {
        cache.invalidate(userId)
        pending.cancel(for: userId)
        if !publicOnly { DiskBackup.save(cache: cache, filename: Self.diskFilename) }
    }

    func invalidateAll() {
        cache.invalidateAll()
        pending.cancelAll()
        if !publicOnly { DiskBackup.remove(filename: Self.diskFilename) }
    }

    // MARK: - Favourites loader

    /// Re-fetches favourites as `AnimeListItem`s through the same pipeline
    /// the catalog uses: REST `/api/animes?ids=…&censored=false` for the
    /// fields, then `PosterEnricher.enriched(...)` for any `missing_*`
    /// posters. Order matches the original favourites list.
    private static func loadFavouriteListItems(
        rest: ShikimoriRESTClient,
        configuration: ShikimoriConfiguration,
        rawFavs: [UserFavouriteEntity],
        publicOnly: Bool
    ) async -> [AnimeListItem] {
        guard !rawFavs.isEmpty else { return [] }
        let orderedIds = rawFavs.map(\.id)

        let batchSize = 50
        var fetchedById: [Int: AnimeListItem] = [:]
        let chunks = stride(from: 0, to: orderedIds.count, by: batchSize).map { offset -> [Int] in
            Array(orderedIds[offset..<min(offset + batchSize, orderedIds.count)])
        }
        for chunk in chunks {
            var query = AnimeListQuery()
            query.ids = chunk.map(String.init).joined(separator: ",")
            query.limit = chunk.count
            if !publicOnly { query.censored = false }
            do {
                let items = try await rest.animes(query: query)
                for item in items {
                    fetchedById[item.id] = item
                }
            } catch {
                NetworkLogStore.shared.logAppError(
                    "profile_repo_favs_fetch_failed ids=\(chunk.count) err=\(error.localizedDescription)"
                )
            }
        }

        // Preserve favourites order; drop anything REST didn't return (rare —
        // happens for deleted titles).
        let inOrder = orderedIds.compactMap { fetchedById[$0] }
        // Same poster enrichment path the catalog uses.
        return await PosterEnricher.shared.enriched(configuration: configuration, items: inOrder)
    }

    // MARK: - Event subscriptions (Iter 4)

    private func subscribeToCacheEvents() {
        // user-rate stats / favorites shift — invalidate by userId.
        cacheObservers.add(CacheEvents.observeAnimeMutation { [weak self] _, userId in
            self?.invalidate(userId: userId)
        })
        cacheObservers.add(CacheEvents.observeClearAll { [weak self] in
            self?.invalidateAll()
        })
    }
}

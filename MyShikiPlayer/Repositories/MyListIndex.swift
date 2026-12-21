//
//  MyListIndex.swift
//  MyShikiPlayer
//
//  The signed-in user's list as `animeId → status`, shared app-wide. Catalog
//  and calendar endpoints return nothing about the user, so this is where the
//  cards learn a title's list status, and where the "not in my list" filter
//  learns what to hide (Shikimori's `mylist` param cannot express absence).
//

import Combine
import Foundation

@MainActor
final class MyListIndex: ObservableObject {
    static let shared = MyListIndex()

    /// Meaningful only once `isReady` is set — before that it is simply empty.
    @Published private(set) var statuses: [Int: MyListStatus] = [:]
    /// Stays true across refreshes: once the list is known, a later reload
    /// must not switch the filter off and flash hidden titles back in.
    @Published private(set) var isReady: Bool = false
    /// Set when a load attempt fails so screens can stop waiting and offer
    /// a retry instead of showing a permanent spinner.
    @Published private(set) var loadFailed: Bool = false
    /// Bumped on every wipe so open screens can refetch the index themselves.
    @Published private(set) var resetGeneration: Int = 0

    private var episodeTotal: Int?
    private var episodesByTitle: [Int: Int] = [:] {
        didSet { episodeTotal = nil }
    }
    private var ownerUserId: Int?
    private var loadTask: Task<Void, Never>?
    private var loadGeneration = 0
    private var deletedDuringLoad: Set<Int> = []
    private let cacheObservers = CacheObserverBag()
    private let session: URLSession

    /// Internal rather than private so tests can use an isolated instance.
    init(session: URLSession = .shared) {
        self.session = session
        // A status change lands right away — cards and the filter must not
        // wait for a refetch. The implicit `.didChange` that follows a removal
        // carries no payload, so it is ignored here and the removal observer
        // below handles it.
        cacheObservers.add(CacheEvents.observeUserRateChanged { [weak self] animeId, userId, payload in
            guard let payload, let status = MyListStatus(rawValue: payload.status) else { return }
            self?.applyLocal(status, episodes: payload.episodes, animeId: animeId, userId: userId)
        })
        cacheObservers.add(CacheEvents.observeUserRateRemoved { [weak self] animeId, userId in
            self?.applyLocal(nil, animeId: animeId, userId: userId)
        })
        cacheObservers.add(CacheEvents.observeClearAll { [weak self] in
            self?.reset()
        })
    }

    func status(for animeId: Int) -> MyListStatus? {
        statuses[animeId]
    }

    func watchedEpisodes(for userId: Int) -> Int? {
        guard isReady, ownerUserId == userId else { return nil }

        if let episodeTotal { return episodeTotal }

        episodeTotal = UserRateV2.episodeTotal(episodesByTitle.values)
        return episodeTotal
    }

    func contains(_ animeId: Int) -> Bool {
        statuses[animeId] != nil
    }

    func loadIfNeeded(configuration: ShikimoriConfiguration, userId: Int) {
        if let ownerUserId, ownerUserId != userId {
            // Another account's statuses must never bleed into this one.
            reset()
        }
        guard !isReady || ownerUserId != userId else { return }
        guard loadTask == nil else { return }
        ownerUserId = userId
        loadFailed = false
        loadGeneration += 1
        deletedDuringLoad.removeAll()
        let generation = loadGeneration
        loadTask = Task { [weak self] in
            await self?.load(configuration: configuration, userId: userId, generation: generation)
        }
    }

    /// `/api/v2/user_rates` answers with the whole list in one response — it
    /// ignores `limit` and `page` — so there is nothing to paginate here.
    private func load(configuration: ShikimoriConfiguration, userId: Int, generation: Int) async {
        defer {
            if loadGeneration == generation {
                loadTask = nil
                deletedDuringLoad.removeAll()
            }
        }

        do {
            let client = ShikimoriRESTClient(configuration: configuration, session: session)
            let rates = try await client.animeRates(userId: userId)
            guard !Task.isCancelled, loadGeneration == generation else { return }

            let loaded = rates.compactMapValues { MyListStatus(rawValue: $0.status) }
            episodesByTitle = rates.mapValues(\.episodes).merging(episodesByTitle) { _, local in local }
            // Local changes are newer than what the response carries — keep
            // them, and drop titles removed while the request was in flight.
            var merged = loaded.merging(statuses) { _, local in local }
            for animeId in deletedDuringLoad {
                merged[animeId] = nil
                episodesByTitle[animeId] = nil
            }
            statuses = merged
            isReady = true
            loadFailed = false
            NetworkLogStore.shared.logUIEvent("mylist_index_loaded user=\(userId) ids=\(statuses.count)")
        } catch {
            guard !Task.isCancelled, loadGeneration == generation else { return }
            loadFailed = true
            // Keep the previous map: stale statuses beat dropping the filter
            // and showing the user titles they already track.
            NetworkLogStore.shared.logAppError("mylist_index_failed \(error.localizedDescription)")
        }
    }

    private func applyLocal(_ status: MyListStatus?, episodes: Int? = nil, animeId: Int, userId: Int) {
        if let ownerUserId, ownerUserId != userId { return }
        ownerUserId = userId
        episodesByTitle[animeId] = episodes
        statuses[animeId] = status
        if loadTask != nil {
            if status == nil {
                deletedDuringLoad.insert(animeId)
            } else {
                deletedDuringLoad.remove(animeId)
            }
        }
    }

    private func reset() {
        loadTask?.cancel()
        loadTask = nil
        loadGeneration += 1
        deletedDuringLoad.removeAll()
        ownerUserId = nil
        episodesByTitle.removeAll()
        statuses = [:]
        isReady = false
        loadFailed = false
        resetGeneration += 1
    }
}

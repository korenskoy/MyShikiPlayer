//
//  AnimeListViewModel.swift
//  MyShikiPlayer
//

import SwiftUI
import Combine

@MainActor
final class AnimeListViewModel: ObservableObject {
    /// Persistence keys live in `LibraryFilterPersistence.Key` (Phase 4 split).
    /// Local typealias keeps the `didSet` lines short.
    private typealias PersistedKey = LibraryFilterPersistence.Key

    enum StatusTab: String, CaseIterable {
        case all
        case planned
        case watching
        case rewatching
        case completed
        case onHold = "on_hold"
        case dropped

        var title: String {
            switch self {
            case .all: return "Все"
            case .planned: return "Запланировано"
            case .watching: return "Смотрю"
            case .rewatching: return "Пересматриваю"
            case .completed: return "Просмотрено"
            case .onHold: return "Отложено"
            case .dropped: return "Брошено"
            }
        }

        var apiStatus: String? {
            self == .all ? nil : rawValue
        }
    }

    @Published private(set) var allItems: [Item] = []
    @Published var libraryPins: [StatusTab: [Int]]
    private(set) var pinDragScope = UUID()
    @Published var selectedTab: StatusTab = .all {
        didSet { defaults.set(selectedTab.rawValue, forKey: PersistedKey.selectedTab) }
    }
    @Published var searchText: String = "" {
        didSet { defaults.set(searchText, forKey: PersistedKey.searchText) }
    }
    @Published var selectedKind: String = "ALL" {
        didSet { defaults.set(selectedKind, forKey: PersistedKey.selectedKind) }
    }
    @Published var selectedRating: String = "ALL" {
        didSet { defaults.set(selectedRating, forKey: PersistedKey.selectedRating) }
    }
    @Published var selectedSeason: String = "" {
        didSet { defaults.set(selectedSeason, forKey: PersistedKey.selectedSeason) }
    }
    @Published var selectedStatuses: Set<String> = [] {
        didSet {
            defaults.set(Array(selectedStatuses).sorted(), forKey: PersistedKey.selectedStatuses)
        }
    }
    @Published private(set) var isLoading = false
    @Published private(set) var isUpdating = false
    @Published private(set) var errorMessage: String?
    @Published private(set) var kindOptions: [String] = ["ALL", "tv", "movie", "ova", "ona", "special", "music", "tv_13", "tv_24", "tv_48"]
    @Published private(set) var ratingOptions: [String] = ["ALL"]
    private var didLoadFilterEnums = false

    private let saveRate: LibraryRateChange.Save
    let defaults: UserDefaults
    private(set) var activeUserId: Int?
    private var accountGeneration = 0
    private var listLoadedAt: Date?
    @Published private var pendingMutation: LibraryRateChange?

    var mutationError: String? {
        guard let pendingMutation else { return nil }
        return "Не удалось сохранить изменения для «\(pendingMutation.item.title)»."
    }

    /// `LibraryView` owns this model through `@StateObject`, and `AppShellView`
    /// rebuilds its tab branches through a `switch`, so SwiftUI tears the model
    /// down and recreates it on every tab switch. Without the bag, each visit
    /// would leave two more permanent block observers behind.
    private let cacheObservers = CacheObserverBag()

    init(
        saveRate: @escaping LibraryRateChange.Save = { change, config, userId in
            try await change.save(using: UserRateMutationService.shared, configuration: config, userId: userId)
        },
        items: [Item] = [],
        userId: Int? = nil,
        defaults: UserDefaults = .standard
    ) {
        self.saveRate = saveRate
        self.defaults = defaults
        self.activeUserId = userId
        libraryPins = LibraryPins.loadAll(userId: userId, defaults: defaults)

        let snapshot = LibraryFilterPersistence.loadSnapshot(defaults: defaults)
        selectedTab = snapshot.selectedTab
        searchText = snapshot.searchText
        selectedKind = snapshot.selectedKind
        selectedRating = snapshot.selectedRating
        selectedSeason = snapshot.selectedSeason
        selectedStatuses = snapshot.selectedStatuses
        allItems = items
        if !items.isEmpty { listLoadedAt = Date() }

        cacheObservers.add(CacheEvents.observeUserRateRemoved { [weak self] animeId, userId in
            guard let self, activeUserId == userId else { return }

            // postUserRateRemoved also emits a change without a payload, which expires the owner's cache.
            if pendingMutation?.item.shikimoriId == animeId { pendingMutation = nil }
            allItems.removeAll { $0.shikimoriId == animeId }
            removePins(for: animeId)
        })

        cacheObservers.add(CacheEvents.observeUserRateChanged { [weak self] animeId, userId, payload in
            guard let self else { return }

            guard activeUserId == userId, let payload else {
                invalidateListCache(userId: userId)
                return
            }

            apply(payload, animeId: animeId, userId: userId)
        })
    }

    private func apply(_ payload: CacheEvents.UserRatePayload, animeId: Int, userId: Int) {
        guard let index = allItems.firstIndex(where: { $0.shikimoriId == animeId }) else {
            // New titles need metadata that the notification does not carry.
            invalidateListCache(userId: userId)
            return
        }

        let old = allItems[index]
        // The service also broadcasts our own successful PATCH.
        guard old.id != payload.rateId || old.status != payload.status || old.score != payload.score
            || old.episodesWatched != payload.episodes else { return }

        if pendingMutation?.item.shikimoriId == animeId { pendingMutation = nil }

        allItems[index] = old.updating(
            rateId: payload.rateId,
            status: payload.status,
            score: payload.score,
            episodesWatched: payload.episodes,
            updatedAt: payload.updatedAt ?? Date()
        )
        removePinFromStatusTab(animeId: animeId, oldStatus: old.status, newStatus: payload.status)
        saveCachedItems(allItems, userId: userId)
    }

    var visibleItems: [Item] {
        if !selectedStatuses.isEmpty {
            return allItems.filter { selectedStatuses.contains($0.status) }
        }
        if selectedTab == .all {
            return allItems
        }
        return allItems.filter { $0.status == selectedTab.rawValue }
    }

    var availableKinds: [String] {
        kindOptions
    }

    func loadFilterEnumsIfNeeded(configuration: ShikimoriConfiguration) async {
        guard !didLoadFilterEnums else { return }
        didLoadFilterEnums = true

        do {
            let graphql = ShikimoriGraphQLClient(configuration: configuration)
            async let kindsLoad = LibraryLoader.withRetry { try await graphql.enumValues(typeName: "AnimeKindString") }
            async let ratingsLoad = LibraryLoader.withRetry { try await graphql.enumValues(typeName: "AnimeRatingString") }
            let (kinds, ratings) = try await (kindsLoad, ratingsLoad)
            if !kinds.isEmpty {
                kindOptions = ["ALL"] + kinds.map { $0.lowercased() }
                if selectedKind != "ALL", !kindOptions.contains(selectedKind.lowercased()) {
                    selectedKind = "ALL"
                }
            }
            if !ratings.isEmpty {
                ratingOptions = ["ALL"] + ratings
                if selectedRating != "ALL", !ratingOptions.contains(selectedRating) {
                    selectedRating = "ALL"
                }
            }
        } catch {
            NetworkLogStore.shared.logAppError("filter_enum_load_failed \(error.localizedDescription)")
        }
    }

    func count(for tab: StatusTab) -> Int {
        if tab == .all { return allItems.count }
        return allItems.reduce(into: 0) { acc, item in
            if item.status == tab.rawValue { acc += 1 }
        }
    }

    func switchAccount(to userId: Int?) {
        guard activeUserId != userId else { return }

        activeUserId = userId
        accountGeneration += 1
        pinDragScope = UUID()
        listLoadedAt = nil
        pendingMutation = nil
        isUpdating = false
        isLoading = false
        errorMessage = nil
        allItems = []
        libraryPins = LibraryPins.loadAll(userId: userId, defaults: defaults)
    }

    func reload(configuration: ShikimoriConfiguration, currentUserId: Int, forceRemote: Bool = false) async {
        switchAccount(to: currentUserId)
        let generation = accountGeneration
        isLoading = true
        errorMessage = nil
        defer { if generation == accountGeneration { isLoading = false } }

        if !forceRemote, let cached = loadCachedItems(userId: currentUserId) {
            allItems = cached
            reconcilePinsWithLoadedItems()
            NetworkLogStore.shared.logUIEvent("anime_list_cache_hit user_id=\(currentUserId) items=\(cached.count)")
            return
        }

        do {
            // Per-page / per-chunk retry happens inside LibraryLoader; wrapping
            // the whole thing in another withRetry would multiply attempts and
            // re-fetch already-loaded chunks.
            let loader = LibraryLoader(configuration: configuration)
            let result = try await loader.reload(
                userId: currentUserId,
                criteria: .init(
                    selectedKind: self.selectedKind,
                    selectedRating: self.selectedRating,
                    selectedSeason: self.selectedSeason,
                    searchText: self.searchText
                )
            )
            guard accountGeneration == generation, activeUserId == currentUserId else { return }
            allItems = result.items
            reconcilePinsWithLoadedItems()
            listLoadedAt = Date()
            saveCachedItems(allItems, userId: currentUserId)
            NetworkLogStore.shared.logUIEvent("anime_list_cache_store user_id=\(currentUserId) items=\(allItems.count)")

        } catch {
            guard accountGeneration == generation, activeUserId == currentUserId else { return }
            errorMessage = error.localizedDescription
            NetworkLogStore.shared.logAppError("anime_list_reload_failed \(error.localizedDescription)")
        }
    }
}

extension AnimeListViewModel {
    func incrementEpisode(for item: Item, configuration: ShikimoriConfiguration, userId: Int) async {
        guard let next = item.nextWatchedEpisode else { return }

        await setEpisodesWatched(for: item, episodes: next, configuration: configuration, userId: userId)
    }

    func setStatus(for item: Item, status: StatusTab, configuration: ShikimoriConfiguration, userId: Int) async {
        guard let status = status.apiStatus, status != item.status else { return }

        await perform(LibraryRateChange(item: item, status: status), configuration: configuration, userId: userId)
    }

    func setScore(for item: Item, score: Int, configuration: ShikimoriConfiguration, userId: Int) async {
        let score = min(10, max(0, score))
        guard score != item.score else { return }

        await perform(LibraryRateChange(item: item, score: score), configuration: configuration, userId: userId)
    }

    func setEpisodesWatched(for item: Item, episodes: Int, configuration: ShikimoriConfiguration, userId: Int) async {
        let episodes = max(0, episodes)
        guard episodes != item.episodesWatched, episodes <= (item.episodeLimit ?? Int.max) else { return }

        let completes = item.reachesKnownFinal(after: episodes) && item.status != "completed"
        let change = LibraryRateChange(item: item, episodesWatched: episodes, status: completes ? "completed" : nil)
        await perform(change, configuration: configuration, userId: userId)
    }

    func retryLastMutation(configuration: ShikimoriConfiguration, userId: Int) async {
        guard let pendingMutation else { return }

        await perform(pendingMutation, configuration: configuration, userId: userId)
    }

    func applyEditedRate(animeId: Int, result: UserRateMutationResult, userId: Int) {
        guard activeUserId == userId else { return }

        let score = result.score ?? allItems.first { $0.shikimoriId == animeId }?.score ?? 0
        apply(result.cachePayload(fallbackScore: score), animeId: animeId, userId: userId)
    }

    private func perform(_ change: LibraryRateChange, configuration: ShikimoriConfiguration, userId: Int) async {
        guard activeUserId == userId, !isUpdating, !isLoading else { return }

        let item = change.item
        if pendingMutation?.item.id == item.id { pendingMutation = nil }
        guard allItems.contains(where: change.isCurrent) else { return }

        let generation = accountGeneration
        isUpdating = true
        defer { if accountGeneration == generation { isUpdating = false } }

        do {
            let result = try await saveRate(change, configuration, userId)
            guard accountGeneration == generation else {
                invalidateListCache(userId: userId)
                return
            }

            applyEditedRate(animeId: item.shikimoriId, result: result, userId: userId)
        } catch {
            guard accountGeneration == generation else { return }

            pendingMutation = change
            NetworkLogStore.shared.logAppError("user_rate_update_failed \(error.localizedDescription)")
        }
    }
}

private extension AnimeListViewModel {
    struct ListCacheEnvelope: Codable {
        let savedAt: Date
        let items: [Item]
    }

    enum CacheConfig {
        // v4 invalidates v3 caches whose `animeScore` was never populated:
        // the dynamic GraphQL query used by LibraryLoader did not select the
        // `score` field, so every cached Item had animeScore == nil.
        // v5 adds animeEpisodes / animeEpisodesAired for the progress chip;
        // v4 items would decode them as nil until the TTL ran out.
        static let keyPrefix = "animeList.cache.v5."
        static let ttl: TimeInterval = 15 * 60
    }

    func cacheKey(userId: Int) -> String {
        let normalizedKind = selectedKind.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let normalizedRating = selectedRating.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let normalizedSeason = selectedSeason.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let normalizedSearch = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let parts = [
            "u=\(userId)",
            "k=\(normalizedKind)",
            "r=\(normalizedRating)",
            "s=\(normalizedSeason)",
            "q=\(normalizedSearch)"
        ]
        return CacheConfig.keyPrefix + parts.joined(separator: "|")
    }

    func loadCachedItems(userId: Int) -> [Item]? {
        let key = cacheKey(userId: userId)
        guard let data = defaults.data(forKey: key) else { return nil }
        guard let envelope = try? JSONDecoder().decode(ListCacheEnvelope.self, from: data) else {
            defaults.removeObject(forKey: key)
            return nil
        }
        let age = Date().timeIntervalSince(envelope.savedAt)
        guard age <= CacheConfig.ttl else {
            defaults.removeObject(forKey: key)
            return nil
        }
        listLoadedAt = envelope.savedAt
        return envelope.items
    }

    func saveCachedItems(_ items: [Item], userId: Int) {
        // A single rate update does not refresh the rest of the library.
        guard let listLoadedAt else { return }

        let key = cacheKey(userId: userId)
        let envelope = ListCacheEnvelope(savedAt: listLoadedAt, items: items)
        guard let data = try? JSONEncoder().encode(envelope) else { return }
        defaults.set(data, forKey: key)
    }

    func invalidateListCache(userId: Int) {
        if activeUserId == userId { listLoadedAt = nil }

        let prefix = CacheConfig.keyPrefix + "u=\(userId)|"
        for key in defaults.dictionaryRepresentation().keys where key.hasPrefix(prefix) {
            defaults.removeObject(forKey: key)
        }
    }
}

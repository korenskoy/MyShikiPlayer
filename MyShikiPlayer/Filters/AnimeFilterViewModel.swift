//
//  AnimeFilterViewModel.swift
//  MyShikiPlayer
//

import Foundation
import Combine

/// Holds user-selected filter facets. Builds an `AnimeListQuery` for the catalog endpoint
/// and exposes individual fields for client-side filtering against cached items.
@MainActor
final class AnimeFilterViewModel: ObservableObject {
    private enum PersistedKey {
        static let prefix = "animeFilter.v1."
        static func forScope(_ scope: String) -> String { prefix + scope }
    }

    let scope: String

    @Published var selectedKinds: Set<AnimeKind> {
        didSet {
            let overlap = selectedKinds.intersection(excludedKinds)
            if !overlap.isEmpty { excludedKinds.subtract(overlap) }
        }
    }
    @Published var excludedKinds: Set<AnimeKind> {
        didSet {
            let overlap = excludedKinds.intersection(selectedKinds)
            if !overlap.isEmpty { selectedKinds.subtract(overlap) }
        }
    }
    @Published var selectedStatuses: Set<AnimeStatus>
    @Published var selectedRatings: Set<AnimeRating>
    @Published var selectedDurations: Set<AnimeDuration>
    @Published var selectedSeasons: Set<AnimeSeasonPreset>
    /// User-entered ranges and season-of-year expressions, kept apart from
    /// the fixed presets and year checkboxes so they can coexist.
    @Published var selectedSeasonExpressions: Set<AnimeSeasonExpression>
    /// Specific years (2024, 2023, …) — Shikimori accepts a 4-digit year
    /// in the same `season` query param as the quarterly presets. We keep
    /// them separate to avoid inflating the enum with one case per year.
    @Published var selectedYears: Set<Int>
    @Published var selectedOrigins: Set<AnimeOrigin>
    @Published var selectedGenreIds: Set<Int> {
        didSet {
            let overlap = selectedGenreIds.intersection(excludedGenreIds)
            if !overlap.isEmpty { excludedGenreIds.subtract(overlap) }
        }
    }
    @Published var excludedGenreIds: Set<Int> {
        didSet {
            let overlap = excludedGenreIds.intersection(selectedGenreIds)
            if !overlap.isEmpty { selectedGenreIds.subtract(overlap) }
        }
    }
    /// GraphQL V2 genre/theme/demographic ids. Kept separate from the legacy
    /// REST ids because equal numbers mean different things in the two vocabularies.
    @Published var selectedGenreV2Ids: Set<String> {
        didSet {
            let overlap = selectedGenreV2Ids.intersection(excludedGenreV2Ids)
            if !overlap.isEmpty { excludedGenreV2Ids.subtract(overlap) }
        }
    }
    @Published var excludedGenreV2Ids: Set<String> {
        didSet {
            let overlap = excludedGenreV2Ids.intersection(selectedGenreV2Ids)
            if !overlap.isEmpty { selectedGenreV2Ids.subtract(overlap) }
        }
    }
    @Published var selectedStudioIds: Set<Int>
    @Published var selectedMyListStatuses: Set<MyListStatus> {
        didSet { savedListStatuses = nil }
    }
    private var savedListStatuses: Set<MyListStatus>?
    /// "Not in my list". Client-side only — `mylist` selects statuses and has
    /// no way to ask for titles the user never touched.
    @Published var excludeMyList: Bool
    @Published private var orderRawValue: String?
    /// Sort direction. `false` — descending (default; matches Shikimori
    /// REST/GraphQL natural order for ranked/popularity/aired_on); `true` —
    /// client-side reversed view. Persists per scope.
    @Published var selectedAscending: Bool
    @Published var licensedOnly: Bool
    @Published var excludeCensored: Bool
    @Published var minScore: Int?
    @Published var searchText: String

    private var subscriptions: Set<AnyCancellable> = []
    private var persistTask: Task<Void, Never>?
    private let persists: Bool

    init(scope: String = "default", persists: Bool = true) {
        self.scope = scope
        self.persists = persists
        let persisted = persists ? Self.loadPersisted(scope: scope) : LoadedState()

        selectedKinds = persisted.kinds
        excludedKinds = persisted.excludedKinds
        selectedStatuses = persisted.statuses
        selectedRatings = persisted.ratings
        selectedDurations = persisted.durations
        selectedSeasons = persisted.seasons
        selectedSeasonExpressions = persisted.seasonExpressions
        selectedYears = persisted.years
        selectedOrigins = persisted.origins
        selectedGenreIds = persisted.genreIds
        excludedGenreIds = persisted.excludedGenreIds
        selectedGenreV2Ids = persisted.genreV2Ids
        excludedGenreV2Ids = persisted.excludedGenreV2Ids
        selectedStudioIds = persisted.studioIds
        selectedMyListStatuses = persisted.mylistStatuses
        excludeMyList = persisted.excludeMyList
        orderRawValue = persisted.order
        selectedAscending = persisted.ascending
        licensedOnly = persisted.licensedOnly
        excludeCensored = persisted.excludeCensored
        minScore = persisted.minScore
        searchText = persisted.searchText

        if persists { observeChanges() }
    }

    // MARK: - Public API

    // Each screen stores one order. Only API orders can reach buildQuery.
    var selectedOrder: AnimeOrder? {
        get { orderRawValue.flatMap(AnimeOrder.init(rawValue:)) }
        set { orderRawValue = newValue?.rawValue }
    }

    var selectedLibrarySort: LibrarySort {
        get { orderRawValue.flatMap(LibrarySort.init(rawValue:)) ?? .updated }
        set { orderRawValue = newValue == .updated ? nil : newValue.rawValue }
    }

    /// Builds an `AnimeListQuery` suitable for `GET /api/animes`.
    /// Multi-selection is comma-joined; Shikimori supports that for kind/status/rating/season/duration/genre/studio/mylist/origin.
    func buildQuery(limit: Int = 50, page: Int = 1) -> AnimeListQuery {
        var query = AnimeListQuery()
        query.page = page
        query.limit = limit

        let kindTokens = selectedKinds.map(\.rawValue).sorted()
            + excludedKinds.map(\.rawValue).sorted().map { "!\($0)" }
        if !kindTokens.isEmpty {
            query.kind = kindTokens.joined(separator: ",")
        }
        if !selectedStatuses.isEmpty {
            query.status = selectedStatuses.map(\.rawValue).sorted().joined(separator: ",")
        }
        if !selectedRatings.isEmpty {
            query.rating = selectedRatings.map(\.rawValue).sorted().joined(separator: ",")
        }
        if !selectedDurations.isEmpty {
            query.duration = selectedDurations.map(\.rawValue).sorted().joined(separator: ",")
        }
        // Shikimori's season param is universal: it accepts a comma-separated
        // mix of quarterly presets, years, ranges and decades.
        var seasonTokens: [String] = []
        seasonTokens.append(contentsOf: selectedSeasons.map(\.rawValue))
        seasonTokens.append(contentsOf: selectedSeasonExpressions.map(\.rawValue))
        seasonTokens.append(contentsOf: selectedYears.map(String.init))
        if !seasonTokens.isEmpty {
            query.season = Set(seasonTokens).sorted().joined(separator: ",")
        }
        if !selectedOrigins.isEmpty {
            query.origin = selectedOrigins.map(\.rawValue).sorted().joined(separator: ",")
        }
        // Legacy REST `/api/genres` ids use `genre`; GraphQL V2 ids use
        // `genre_v2`. The two vocabularies are independent and can coexist.
        let genreTokens = selectedGenreIds.sorted().map(String.init)
            + excludedGenreIds.sorted().map { "!\($0)" }
        if !genreTokens.isEmpty {
            query.genre = genreTokens.joined(separator: ",")
        }
        let genreV2Tokens = selectedGenreV2Ids.sorted()
            + excludedGenreV2Ids.sorted().map { "!\($0)" }
        if !genreV2Tokens.isEmpty {
            query.genreV2 = genreV2Tokens.joined(separator: ",")
        }
        if !selectedStudioIds.isEmpty {
            query.studio = selectedStudioIds.sorted().map(String.init).joined(separator: ",")
        }
        if !selectedMyListStatuses.isEmpty {
            query.mylist = selectedMyListStatuses.map(\.rawValue).sorted().joined(separator: ",")
        }
        if let selectedOrder {
            query.order = selectedOrder.rawValue
        }
        if licensedOnly { query.licensed = true }
        if excludeCensored { query.censored = false }
        if let minScore, minScore > 0 { query.score = minScore }

        let trimmedSearch = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedSearch.isEmpty { query.search = trimmedSearch }

        return query
    }

    /// Returns true when the facet set is empty (i.e. no filters applied).
    var isEmpty: Bool {
        selectedKinds.isEmpty &&
        excludedKinds.isEmpty &&
        selectedStatuses.isEmpty &&
        selectedRatings.isEmpty &&
        selectedDurations.isEmpty &&
        selectedSeasons.isEmpty &&
        selectedSeasonExpressions.isEmpty &&
        selectedYears.isEmpty &&
        selectedOrigins.isEmpty &&
        selectedGenreIds.isEmpty &&
        excludedGenreIds.isEmpty &&
        selectedGenreV2Ids.isEmpty &&
        excludedGenreV2Ids.isEmpty &&
        selectedStudioIds.isEmpty &&
        selectedMyListStatuses.isEmpty &&
        !excludeMyList &&
        orderRawValue == nil &&
        !licensedOnly &&
        !excludeCensored &&
        (minScore ?? 0) == 0 &&
        searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Total number of active facets (used for badge count in UI).
    var activeFacetCount: Int {
        var count = 0
        count += selectedKinds.count
        count += excludedKinds.count
        count += selectedStatuses.count
        count += selectedRatings.count
        count += selectedDurations.count
        count += selectedSeasons.count
        count += selectedSeasonExpressions.count
        count += selectedYears.count
        count += selectedOrigins.count
        count += selectedGenreIds.count
        count += excludedGenreIds.count
        count += selectedGenreV2Ids.count
        count += excludedGenreV2Ids.count
        count += selectedStudioIds.count
        count += selectedMyListStatuses.count
        if excludeMyList { count += 1 }
        if orderRawValue != nil { count += 1 }
        if licensedOnly { count += 1 }
        if excludeCensored { count += 1 }
        if (minScore ?? 0) > 0 { count += 1 }
        if !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { count += 1 }
        return count
    }

    func reset() {
        clearFacets()
        searchText = ""
    }

    func clearFacets() {
        selectedKinds = []
        excludedKinds = []
        selectedStatuses = []
        selectedRatings = []
        selectedDurations = []
        selectedSeasons = []
        selectedSeasonExpressions = []
        selectedYears = []
        selectedOrigins = []
        selectedGenreIds = []
        excludedGenreIds = []
        selectedGenreV2Ids = []
        excludedGenreV2Ids = []
        selectedStudioIds = []
        selectedMyListStatuses = []
        excludeMyList = false
        selectedOrder = nil
        selectedAscending = false
        licensedOnly = false
        excludeCensored = false
        minScore = nil
    }

    /// A profile shortcut temporarily replaces the list filter until the user picks a status.
    func suspendListStatuses() {
        guard !selectedMyListStatuses.isEmpty else { return }

        let saved = selectedMyListStatuses
        selectedMyListStatuses = []
        savedListStatuses = saved
    }

    /// Writes the current state without waiting for the debounce, keeping the
    /// change observation intact.
    func flushPersistence() {
        persistTask?.cancel()
        persistTask = nil
        persist()
    }

    // MARK: - Toggling helpers

    func addSeasonExpression(_ expression: AnimeSeasonExpression) -> Bool {
        if let preset = AnimeSeasonPreset(rawValue: expression.rawValue) {
            return selectedSeasons.insert(preset).inserted
        }

        return selectedSeasonExpressions.insert(expression).inserted
    }

    func toggle<T: Hashable>(_ value: T, in set: inout Set<T>) {
        if set.contains(value) { set.remove(value) } else { set.insert(value) }
    }

    /// Applies the filter to a list of GraphQL anime summaries in-memory (used by user-list mode).
    func applyClientSide<Summary>(to items: [Summary], summary: (Summary) -> FilterableAnime?) -> [Summary] {
        items.filter { item in
            guard let anime = summary(item) else { return true }
            return matchesClientSide(anime)
        }
    }

    private func matchesClientSide(_ anime: FilterableAnime) -> Bool {
        if !selectedKinds.isEmpty {
            guard let raw = anime.kind, let k = AnimeKind(rawValue: raw), selectedKinds.contains(k) else { return false }
        }
        if !excludedKinds.isEmpty,
           let raw = anime.kind,
           let k = AnimeKind(rawValue: raw),
           excludedKinds.contains(k) {
            return false
        }
        if !selectedStatuses.isEmpty {
            guard let raw = anime.status, let s = AnimeStatus(rawValue: raw), selectedStatuses.contains(s) else { return false }
        }
        if !selectedRatings.isEmpty {
            guard let raw = anime.rating, let r = AnimeRating(rawValue: raw), selectedRatings.contains(r) else { return false }
        }
        if !selectedDurations.isEmpty {
            guard let minutes = anime.durationMinutes else { return false }
            let bucket: AnimeDuration = minutes < 10 ? .short : (minutes <= 30 ? .medium : .long)
            if !selectedDurations.contains(bucket) { return false }
        }
        if !selectedOrigins.isEmpty {
            guard let raw = anime.origin, let o = AnimeOrigin(rawValue: raw), selectedOrigins.contains(o) else { return false }
        }
        if !selectedGenreIds.isEmpty {
            let ids = Set(anime.genreIds)
            if ids.isDisjoint(with: selectedGenreIds) { return false }
        }
        if !excludedGenreIds.isEmpty, !Set(anime.genreIds).isDisjoint(with: excludedGenreIds) {
            return false
        }
        if !selectedStudioIds.isEmpty {
            let ids = Set(anime.studioIds)
            if ids.isDisjoint(with: selectedStudioIds) { return false }
        }
        if let minScore, minScore > 0 {
            let score = Int(anime.score ?? 0)
            if score < minScore { return false }
        }
        let trimmedSearch = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if !trimmedSearch.isEmpty {
            let haystack = [anime.title, anime.titleRussian, anime.titleEnglish]
                .compactMap { $0?.lowercased() }
                .joined(separator: " ")
            if !haystack.contains(trimmedSearch) { return false }
        }
        return true
    }
}

// MARK: - Persistence

extension AnimeFilterViewModel {
    private func observeChanges() {
        objectWillChange
            .sink { [weak self] _ in
                self?.schedulePersist()
            }
            .store(in: &subscriptions)
    }

    private func schedulePersist() {
        persistTask?.cancel()
        persistTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
            self?.persist()
        }
    }

    private func persist() {
        guard persists else { return }

        let snapshot = Snapshot(
            kinds: selectedKinds.map(\.rawValue).sorted(),
            excludedKinds: excludedKinds.map(\.rawValue).sorted(),
            statuses: selectedStatuses.map(\.rawValue),
            ratings: selectedRatings.map(\.rawValue),
            durations: selectedDurations.map(\.rawValue),
            seasons: selectedSeasons.map(\.rawValue),
            seasonExpressions: selectedSeasonExpressions.map(\.rawValue).sorted(),
            years: Array(selectedYears),
            origins: selectedOrigins.map(\.rawValue),
            genreIds: selectedGenreIds.sorted(),
            excludedGenreIds: excludedGenreIds.sorted(),
            genreV2Ids: selectedGenreV2Ids.sorted(),
            excludedGenreV2Ids: excludedGenreV2Ids.sorted(),
            studioIds: Array(selectedStudioIds),
            mylistStatuses: (savedListStatuses ?? selectedMyListStatuses).map(\.rawValue),
            excludeMyList: excludeMyList,
            order: orderRawValue,
            ascending: selectedAscending,
            licensedOnly: licensedOnly,
            excludeCensored: excludeCensored,
            minScore: minScore,
            searchText: searchText
        )
        guard let data = try? JSONEncoder().encode(snapshot) else { return }
        UserDefaults.standard.set(data, forKey: PersistedKey.forScope(scope))
    }

    private static func loadPersisted(scope: String) -> LoadedState {
        guard let data = UserDefaults.standard.data(forKey: PersistedKey.forScope(scope)),
              let snap = try? JSONDecoder().decode(Snapshot.self, from: data) else {
            return LoadedState()
        }
        let kinds = Set(snap.kinds.compactMap(AnimeKind.init(rawValue:)))
        let genreIds = Set(snap.genreIds)
        let genreV2Ids = Set(snap.genreV2Ids ?? [])
        return LoadedState(
            kinds: kinds,
            excludedKinds: Set((snap.excludedKinds ?? []).compactMap(AnimeKind.init(rawValue:)))
                .subtracting(kinds),
            statuses: Set(snap.statuses.compactMap(AnimeStatus.init(rawValue:))),
            ratings: Set(snap.ratings.compactMap(AnimeRating.init(rawValue:))),
            durations: Set(snap.durations.compactMap(AnimeDuration.init(rawValue:))),
            seasons: Set(snap.seasons.compactMap(AnimeSeasonPreset.init(rawValue:))),
            seasonExpressions: Set((snap.seasonExpressions ?? []).compactMap(AnimeSeasonExpression.init(rawValue:))),
            years: Set(snap.years ?? []),
            origins: Set(snap.origins.compactMap(AnimeOrigin.init(rawValue:))),
            genreIds: genreIds,
            excludedGenreIds: Set(snap.excludedGenreIds ?? []).subtracting(genreIds),
            genreV2Ids: genreV2Ids,
            excludedGenreV2Ids: Set(snap.excludedGenreV2Ids ?? []).subtracting(genreV2Ids),
            studioIds: Set(snap.studioIds),
            mylistStatuses: Set(snap.mylistStatuses.compactMap(MyListStatus.init(rawValue:))),
            excludeMyList: snap.excludeMyList ?? false,
            order: snap.order.flatMap { raw in
                AnimeOrder(rawValue: raw) != nil || LibrarySort(rawValue: raw) != nil ? raw : nil
            },
            ascending: snap.ascending ?? false,
            licensedOnly: snap.licensedOnly,
            excludeCensored: snap.excludeCensored,
            minScore: snap.minScore,
            searchText: snap.searchText
        )
    }

    private struct LoadedState {
        var kinds: Set<AnimeKind> = []
        var excludedKinds: Set<AnimeKind> = []
        var statuses: Set<AnimeStatus> = []
        var ratings: Set<AnimeRating> = []
        var durations: Set<AnimeDuration> = []
        var seasons: Set<AnimeSeasonPreset> = []
        var seasonExpressions: Set<AnimeSeasonExpression> = []
        var years: Set<Int> = []
        var origins: Set<AnimeOrigin> = []
        var genreIds: Set<Int> = []
        var excludedGenreIds: Set<Int> = []
        var genreV2Ids: Set<String> = []
        var excludedGenreV2Ids: Set<String> = []
        var studioIds: Set<Int> = []
        var mylistStatuses: Set<MyListStatus> = []
        var excludeMyList: Bool = false
        var order: String? = nil
        var ascending: Bool = false
        var licensedOnly: Bool = false
        var excludeCensored: Bool = false
        var minScore: Int? = nil
        var searchText: String = ""
    }

    private struct Snapshot: Codable {
        let kinds: [String]
        /// Optional for backwards compatibility with older snapshots.
        let excludedKinds: [String]?
        let statuses: [String]
        let ratings: [String]
        let durations: [String]
        let seasons: [String]
        /// Optional for backwards compatibility with older snapshots.
        let seasonExpressions: [String]?
        /// Optional for backwards compatibility with older snapshots.
        let years: [Int]?
        let origins: [String]
        let genreIds: [Int]
        /// Optional for backwards compatibility with older snapshots.
        let excludedGenreIds: [Int]?
        /// Optional for backwards compatibility with older snapshots.
        let genreV2Ids: [String]?
        /// Optional for backwards compatibility with older snapshots.
        let excludedGenreV2Ids: [String]?
        let studioIds: [Int]
        let mylistStatuses: [String]
        /// Optional for backwards compatibility with older snapshots.
        let excludeMyList: Bool?
        let order: String?
        /// Optional for backwards compatibility — older snapshots default to desc.
        let ascending: Bool?
        let licensedOnly: Bool
        let excludeCensored: Bool
        let minScore: Int?
        let searchText: String
    }
}

/// Projection of an anime used by `AnimeFilterViewModel.applyClientSide` — lets the filter
/// match cached user-list items (or anything else) without depending on a concrete model.
struct FilterableAnime {
    let kind: String?
    let status: String?
    let rating: String?
    let durationMinutes: Int?
    let origin: String?
    let genreIds: [Int]
    let studioIds: [Int]
    let score: Double?
    let title: String?
    let titleRussian: String?
    let titleEnglish: String?
}

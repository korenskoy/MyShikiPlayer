//
//  LibraryFiltering.swift
//  MyShikiPlayer
//
//  Client-side filtering for "Мои списки". Only facets backed by fields on
//  `AnimeListViewModel.Item` are exposed; legacy persisted facets that have no
//  visible control are cleared so they cannot filter the list invisibly.
//

import Foundation

/// Local sort options for "Мои списки". Shared legacy options keep their
/// persisted AnimeOrder meaning; the rest are computed from the loaded list.
enum LibrarySort: String, CaseIterable {
    case updated
    case ranked
    case airedOn = "aired_on"
    case myScore = "my_score"
    case watched
    case remaining
    case title

    var title: String {
        switch self {
        case .updated: return "По обновлению"
        case .ranked: return "По рейтингу"
        case .airedOn: return "По году"
        case .myScore: return "Моя оценка"
        case .watched: return "Просмотрено"
        case .remaining: return "Осталось"
        case .title: return "Название"
        }
    }
}

enum LibraryFiltering {
    struct Criteria: Equatable {
        var years: Set<Int> = []
        var statuses: Set<AnimeStatus> = []
        var kinds: Set<AnimeKind> = []
        var excludedKinds: Set<AnimeKind> = []
        var myListStatuses: Set<MyListStatus> = []
        var selectedTab: AnimeListViewModel.StatusTab = .all
    }

    static let sections: [CatalogFilterSidebar.Section] = [.year, .status, .kind, .myList]
    static let animeStatuses: [AnimeStatus] = [.anons, .ongoing, .released]
    static let sidebarShowsExcludeMyList = false

    @MainActor
    static func sanitize(_ filter: AnimeFilterViewModel, referenceDate: Date = Date()) {
        filter.selectedKinds.formIntersection(CatalogFilterSidebar.shortKinds)
        filter.excludedKinds.formIntersection(CatalogFilterSidebar.shortKinds)
        filter.selectedStatuses.formIntersection(animeStatuses)
        filter.selectedYears.formIntersection(CatalogFilterSidebar.yearOptions(referenceDate: referenceDate))
        filter.selectedRatings = []
        filter.selectedDurations = []
        filter.selectedSeasons = []
        filter.selectedSeasonExpressions = []
        filter.selectedOrigins = []
        filter.selectedGenreIds = []
        filter.excludedGenreIds = []
        filter.selectedGenreV2Ids = []
        filter.excludedGenreV2Ids = []
        filter.selectedStudioIds = []
        filter.excludeMyList = false
        filter.licensedOnly = false
        filter.excludeCensored = false
        filter.minScore = nil
        filter.searchText = ""
    }

    static func filter(
        _ items: [AnimeListViewModel.Item],
        criteria: Criteria
    ) -> [AnimeListViewModel.Item] {
        let allowedKinds = Set(criteria.kinds.map(\.rawValue))
        let excludedKinds = Set(criteria.excludedKinds.map(\.rawValue))
        let allowedAnimeStatuses = Set(criteria.statuses.map(\.rawValue))
        let allowedMyListStatuses = Set(criteria.myListStatuses.map(\.rawValue))
        return items.filter { item in
            if !allowedKinds.isEmpty, !allowedKinds.contains(item.kind.lowercased()) { return false }
            if excludedKinds.contains(item.kind.lowercased()) { return false }
            if !allowedAnimeStatuses.isEmpty {
                guard let raw = item.animeStatus?.lowercased(), allowedAnimeStatuses.contains(raw) else { return false }
            }
            if !criteria.years.isEmpty {
                guard let year = Int(item.year), criteria.years.contains(year) else { return false }
            }
            if !allowedMyListStatuses.isEmpty {
                if !allowedMyListStatuses.contains(item.status) { return false }
            } else if criteria.selectedTab != .all, item.status != criteria.selectedTab.rawValue {
                return false
            }
            return true
        }
    }

    static func sort(
        _ items: [AnimeListViewModel.Item],
        by order: LibrarySort,
        ascending: Bool,
        titleLanguage: TitleLanguage = .russian
    ) -> [AnimeListViewModel.Item] {
        func byTitle(_ lhs: AnimeListViewModel.Item, _ rhs: AnimeListViewModel.Item) -> Bool {
            let comparison = lhs.displayTitle(for: titleLanguage)
                .localizedStandardCompare(rhs.displayTitle(for: titleLanguage))
            if comparison == .orderedSame { return lhs.id < rhs.id }

            // Titles used as a tie-breaker always run from A to Z.
            return comparison == (order == .title && !ascending ? .orderedDescending : .orderedAscending)
        }

        func sortedBy<Value: Comparable>(_ value: (AnimeListViewModel.Item) -> Value?) -> [AnimeListViewModel.Item] {
            items.sorted { lhs, rhs in
                switch (value(lhs), value(rhs)) {
                case let (left?, right?):
                    if left != right { return ascending ? left < right : left > right }
                case (.some, .none): return true
                case (.none, .some): return false
                case (.none, .none): break
                }

                return order == .ranked ? lhs.updatedAt > rhs.updatedAt : byTitle(lhs, rhs)
            }
        }

        switch order {
        case .updated: return items.sorted { ascending ? $0.updatedAt < $1.updatedAt : $0.updatedAt > $1.updatedAt }
        case .ranked: return sortedBy { $0.animeScore }
        case .airedOn: return sortedBy { Int($0.year) }
        case .myScore: return sortedBy { $0.score > 0 ? $0.score : nil }
        case .watched: return sortedBy { max(0, $0.episodesWatched) }
        case .remaining: return sortedBy { $0.sortRemainingEpisodes }
        case .title: return items.sorted(by: byTitle)
        }
    }

    static func displayedItems(
        from items: [AnimeListViewModel.Item],
        criteria: Criteria,
        sort: LibrarySort,
        ascending: Bool,
        pinnedIds: [Int] = [],
        titleLanguage: TitleLanguage = .russian
    ) -> [AnimeListViewModel.Item] {
        let filtered = filter(items, criteria: criteria)
        let sorted = Self.sort(filtered, by: sort, ascending: ascending, titleLanguage: titleLanguage)
        return LibraryPins.ordered(sorted, pinnedIds: pinnedIds)
    }

    /// Picks a random title from the already filtered and sorted Library result.
    static func randomAnimeId(from items: [AnimeListViewModel.Item]) -> Int? {
        items.randomElement()?.shikimoriId
    }

    /// Per-tab counts that respect the sidebar's (non-list) filters, so each
    /// tab badge matches what the grid shows when that tab is selected.
    static func counts(
        for items: [AnimeListViewModel.Item],
        criteria: Criteria
    ) -> [AnimeListViewModel.StatusTab: Int] {
        var baseCriteria = criteria
        baseCriteria.myListStatuses = []
        baseCriteria.selectedTab = .all
        let base = filter(items, criteria: baseCriteria)

        var result = Dictionary(uniqueKeysWithValues: AnimeListViewModel.StatusTab.allCases.map { ($0, 0) })
        for item in base {
            result[.all, default: 0] += 1
            if let tab = AnimeListViewModel.StatusTab(rawValue: item.status) {
                result[tab, default: 0] += 1
            }
        }
        return result
    }

    static func hiddenByFiltersNotice(
        shown: Int,
        total: Int,
        labels: [String]
    ) -> String? {
        guard !labels.isEmpty, shown < total else { return nil }
        return "Показано \(shown) из \(total) · Фильтры — " + labels.joined(separator: ", ")
    }

    /// Keeps the active tab and the sidebar list-statuses coherent. Checking
    /// the last status syncs the tab to it; unchecking the last one resets to
    /// "Все" instead of leaving the previous status tab active.
    static func resolvedTab(
        current: AnimeListViewModel.StatusTab,
        previousStatuses: Set<MyListStatus>,
        newStatuses: Set<MyListStatus>
    ) -> AnimeListViewModel.StatusTab {
        if newStatuses.count == 1,
           let only = newStatuses.first,
           let tab = AnimeListViewModel.StatusTab(rawValue: only.rawValue) {
            return tab
        }
        if !newStatuses.isEmpty { return .all }
        if !previousStatuses.isEmpty { return .all }
        return current
    }
}

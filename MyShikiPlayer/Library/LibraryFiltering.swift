//
//  LibraryFiltering.swift
//  MyShikiPlayer
//
//  Client-side filtering for "Мои списки". Only facets backed by fields on
//  `AnimeListViewModel.Item` are exposed; legacy persisted facets that have no
//  visible control are cleared so they cannot filter the list invisibly.
//

import Foundation

enum LibraryFiltering {
    struct Criteria: Equatable {
        var years: Set<Int> = []
        var statuses: Set<AnimeStatus> = []
        var kinds: Set<AnimeKind> = []
        var myListStatuses: Set<MyListStatus> = []
        var selectedTab: AnimeListViewModel.StatusTab = .all
    }

    static let sections: [CatalogFilterSidebar.Section] = [.year, .status, .kind, .myList]
    static let animeStatuses: [AnimeStatus] = [.anons, .ongoing, .released]
    static let sidebarShowsExcludeMyList = false

    @MainActor
    static func sanitize(_ filter: AnimeFilterViewModel, referenceDate: Date = Date()) {
        filter.selectedKinds.formIntersection(CatalogFilterSidebar.shortKinds)
        filter.selectedStatuses.formIntersection(animeStatuses)
        filter.selectedYears.formIntersection(CatalogFilterSidebar.yearOptions(referenceDate: referenceDate))
        filter.selectedRatings = []
        filter.selectedDurations = []
        filter.selectedSeasons = []
        filter.selectedOrigins = []
        filter.selectedGenreIds = []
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
        let allowedAnimeStatuses = Set(criteria.statuses.map(\.rawValue))
        let allowedMyListStatuses = Set(criteria.myListStatuses.map(\.rawValue))
        return items.filter { item in
            if !allowedKinds.isEmpty, !allowedKinds.contains(item.kind.lowercased()) { return false }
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
        order: AnimeOrder?,
        ascending: Bool
    ) -> [AnimeListViewModel.Item] {
        func compare<T: Comparable>(_ l: T, _ r: T) -> Bool {
            ascending ? l < r : l > r
        }

        switch order {
        case .ranked:
            return items.sorted { lhs, rhs in
                switch (lhs.animeScore, rhs.animeScore) {
                case let (l?, r?):
                    if l != r { return compare(l, r) }
                    return lhs.updatedAt > rhs.updatedAt
                case (.some, .none): return true
                case (.none, .some): return false
                case (.none, .none): return lhs.updatedAt > rhs.updatedAt
                }
            }
        case .airedOn:
            return items.sorted { lhs, rhs in
                let l = Int(lhs.year)
                let r = Int(rhs.year)
                switch (l, r) {
                case let (l?, r?):
                    if l != r { return compare(l, r) }
                    return lhs.title.localizedStandardCompare(rhs.title) == .orderedAscending
                case (.some, .none): return true
                case (.none, .some): return false
                case (.none, .none):
                    return lhs.title.localizedStandardCompare(rhs.title) == .orderedAscending
                }
            }
        default:
            return items.sorted { compare($0.updatedAt, $1.updatedAt) }
        }
    }

    static func displayedItems(
        from items: [AnimeListViewModel.Item],
        criteria: Criteria,
        order: AnimeOrder?,
        ascending: Bool
    ) -> [AnimeListViewModel.Item] {
        let filtered = filter(items, criteria: criteria)
        return sort(filtered, order: order, ascending: ascending)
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

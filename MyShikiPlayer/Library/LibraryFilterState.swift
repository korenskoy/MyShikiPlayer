//
//  LibraryFilterState.swift
//  MyShikiPlayer
//
//  Helpers around the Library filter state — `UserDefaults` keys + the
//  load-from-defaults bootstrap. Phase 4 split: state itself stays as
//  `@Published` properties on `AnimeListViewModel` (so SwiftUI bindings
//  do not break), but the persistence wiring lives here in one place.
//

import Foundation

enum LibraryFilterPersistence {
    enum Key {
        static let selectedTab = "animeList.selectedTab"
        static let searchText = "animeList.searchText"
        static let selectedKind = "animeList.selectedKind"
        static let selectedRating = "animeList.selectedRating"
        static let selectedSeason = "animeList.selectedSeason"
        static let selectedStatuses = "animeList.selectedStatuses"
    }

    /// Snapshot loaded from UserDefaults at VM init time. All values fall
    /// back to the same defaults the original code used inline.
    struct Snapshot {
        var selectedTab: AnimeListViewModel.StatusTab
        var searchText: String
        var selectedKind: String
        var selectedRating: String
        var selectedSeason: String
        var selectedStatuses: Set<String>
    }

    static func loadSnapshot(defaults: UserDefaults = .standard) -> Snapshot {
        // These legacy filters had no controls in the library. Drop them so
        // stale values cannot constrain the loader or cache key invisibly.
        defaults.removeObject(forKey: Key.searchText)
        defaults.removeObject(forKey: Key.selectedKind)
        defaults.removeObject(forKey: Key.selectedRating)
        defaults.removeObject(forKey: Key.selectedSeason)

        var snapshot = Snapshot(
            selectedTab: .all,
            searchText: "",
            selectedKind: "ALL",
            selectedRating: "ALL",
            selectedSeason: "",
            selectedStatuses: []
        )
        if let rawTab = defaults.string(forKey: Key.selectedTab),
           let tab = AnimeListViewModel.StatusTab(rawValue: rawTab) {
            snapshot.selectedTab = tab
        }
        let validStatuses = Set(MyListStatus.allCases.map(\.rawValue))
        if let statuses = defaults.stringArray(forKey: Key.selectedStatuses) {
            snapshot.selectedStatuses = Set(statuses).intersection(validStatuses)
        }
        return snapshot
    }
}

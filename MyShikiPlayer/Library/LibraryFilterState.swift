//
//  LibraryFilterState.swift
//  MyShikiPlayer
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
        var selectedStatuses: Set<String>
    }

    static func loadSnapshot(defaults: UserDefaults = .standard) -> Snapshot {
        // These legacy filters had no controls in the library. Drop them so
        // stale values cannot constrain the library invisibly.
        defaults.removeObject(forKey: Key.searchText)
        defaults.removeObject(forKey: Key.selectedKind)
        defaults.removeObject(forKey: Key.selectedRating)
        defaults.removeObject(forKey: Key.selectedSeason)

        var snapshot = Snapshot(
            selectedTab: .all,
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

extension AnimeListViewModel {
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
}

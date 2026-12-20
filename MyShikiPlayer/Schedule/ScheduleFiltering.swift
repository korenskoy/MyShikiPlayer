//
//  ScheduleFiltering.swift
//  MyShikiPlayer
//
//  Pure local filtering for the ongoings calendar: title search plus the
//  All / Watching / In lists scope backed by MyListIndex. Order is preserved
//  and days that lose every entry are dropped.
//

import Foundation

enum ScheduleListFilter: String, CaseIterable, Identifiable {
    case all
    case watching
    case inLists

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: return "Все"
        case .watching: return "Смотрю"
        case .inLists: return "В списках"
        }
    }

    var needsMyList: Bool {
        self != .all
    }

    func matches(status: MyListStatus?) -> Bool {
        switch self {
        case .all: return true
        case .watching: return status == .watching
        case .inLists: return status != nil
        }
    }
}

enum ScheduleFiltering {
    static func apply(
        query: String,
        filter: ScheduleListFilter,
        statuses: [Int: MyListStatus],
        to sections: [ScheduleDaySection]
    ) -> [ScheduleDaySection] {
        let needle = normalized(query)
        return sections.compactMap { section in
            let entries = section.entries.filter { entry in
                filter.matches(status: statuses[entry.anime.id])
                    && matches(entry.anime, needle: needle)
            }
            guard !entries.isEmpty else { return nil }
            return ScheduleDaySection(day: section.day, entries: entries)
        }
    }

    private static func matches(_ anime: AnimeListItem, needle: String) -> Bool {
        guard !needle.isEmpty else { return true }
        return [anime.russian, anime.name].contains { title in
            guard let title else { return false }
            let normalizedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            return normalizedTitle.contains(needle)
        }
    }

    private static func normalized(_ query: String) -> String {
        query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }
}

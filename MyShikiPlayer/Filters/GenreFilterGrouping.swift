//
//  GenreFilterGrouping.swift
//  MyShikiPlayer
//
//  Shared grouping and selection helpers for the legacy REST genre list and
//  the GraphQL V2 genre/theme/demographic vocabulary.
//

import Foundation

enum GenreFilterSource: Hashable, Sendable {
    case legacy(Int)
    case v2(String)

    var id: String {
        switch self {
        case .legacy(let id): return "legacy.\(id)"
        case .v2(let id): return "v2.\(id)"
        }
    }
}

struct GenreFilterOption: Identifiable, Hashable, Sendable {
    let source: GenreFilterSource
    let name: String
    let originalName: String
    let category: GenreV2Category

    var id: GenreFilterSource { source }

    func matches(_ query: String) -> Bool {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { return true }
        return name.localizedCaseInsensitiveContains(needle)
            || originalName.localizedCaseInsensitiveContains(needle)
    }
}

struct GenreFilterGroup: Identifiable, Equatable, Sendable {
    enum Kind: String, Hashable, Sendable {
        case selected
        case genre
        case theme
        case demographic

        init(category: GenreV2Category) {
            switch category {
            case .genre: self = .genre
            case .theme: self = .theme
            case .demographic: self = .demographic
            }
        }

        var title: String {
            switch self {
            case .selected: return "Выбрано"
            case .genre: return "Жанры"
            case .theme: return "Темы"
            case .demographic: return "Аудитория"
            }
        }
    }

    let kind: Kind
    let options: [GenreFilterOption]

    var id: String { kind.rawValue }
    var title: String { kind.title }
}

enum GenreFilterGrouping {
    static func groups(
        legacyGenres: [Genre] = [],
        v2Genres: [GenreV2] = [],
        selectedLegacyIds: Set<Int> = [],
        excludedLegacyIds: Set<Int> = [],
        selectedV2Ids: Set<String> = [],
        excludedV2Ids: Set<String> = [],
        query: String = ""
    ) -> [GenreFilterGroup] {
        let legacyOptions = legacyGenres.map { option(from: $0) }
        let v2Options = v2Genres.map { option(from: $0) }
        let activeOptions = v2Options.isEmpty ? legacyOptions : v2Options
        let selected = Set(selectedLegacyIds.union(excludedLegacyIds).map(GenreFilterSource.legacy))
            .union(selectedV2Ids.union(excludedV2Ids).map(GenreFilterSource.v2))
        let bySource = Dictionary((legacyOptions + v2Options).map { ($0.source, $0) }, uniquingKeysWith: { first, _ in first })
        let visibleSelected = selected.map { source in
            if let option = bySource[source] { return option }

            let name: String
            switch source {
            case .legacy(let id): name = "Жанр #\(id)"
            case .v2(let id): name = "Фильтр №\(id)"
            }

            return GenreFilterOption(source: source, name: name, originalName: name, category: .genre)
        }
            .filter { $0.matches(query) }
            .sorted(by: isOrderedBefore)

        var result: [GenreFilterGroup] = []
        if !visibleSelected.isEmpty {
            result.append(GenreFilterGroup(kind: .selected, options: visibleSelected))
        }

        for category in GenreV2Category.allCases {
            let options = activeOptions
                .filter { $0.category == category && !selected.contains($0.source) && $0.matches(query) }
                .sorted(by: isOrderedBefore)
            guard !options.isEmpty else { continue }
            result.append(GenreFilterGroup(kind: .init(category: category), options: options))
        }
        return result
    }

    static func options(
        legacyGenres: [Genre],
        v2Genres: [GenreV2]
    ) -> [GenreFilterOption] {
        let options = v2Genres.isEmpty
            ? legacyGenres.map { option(from: $0) }
            : v2Genres.map { option(from: $0) }
        return options.sorted(by: isOrderedBefore)
    }

    static func option(from genre: Genre) -> GenreFilterOption {
        GenreFilterOption(
            source: .legacy(genre.id),
            name: genre.displayName,
            originalName: genre.name,
            category: .genre
        )
    }

    static func option(from genre: GenreV2) -> GenreFilterOption {
        GenreFilterOption(
            source: .v2(genre.id),
            name: genre.displayName,
            originalName: genre.name,
            category: genre.category
        )
    }

    private static func isOrderedBefore(_ lhs: GenreFilterOption, _ rhs: GenreFilterOption) -> Bool {
        let comparison = lhs.name.localizedStandardCompare(rhs.name)
        if comparison == .orderedSame { return lhs.source.id < rhs.source.id }
        return comparison == .orderedAscending
    }

    @MainActor
    static func groups(
        catalog: FilterCatalog,
        filter: AnimeFilterViewModel,
        query: String = ""
    ) -> [GenreFilterGroup] {
        groups(
            legacyGenres: catalog.genres,
            v2Genres: catalog.genresV2,
            selectedLegacyIds: filter.selectedGenreIds,
            excludedLegacyIds: filter.excludedGenreIds,
            selectedV2Ids: filter.selectedGenreV2Ids,
            excludedV2Ids: filter.excludedGenreV2Ids,
            query: query
        )
    }

    @MainActor
    static func options(catalog: FilterCatalog) -> [GenreFilterOption] {
        options(legacyGenres: catalog.genres, v2Genres: catalog.genresV2)
    }
}

extension AnimeFilterViewModel {
    var activeGenreFilterCount: Int {
        selectedGenreIds.count + excludedGenreIds.count
            + selectedGenreV2Ids.count + excludedGenreV2Ids.count
    }

    func isGenreFilterSelected(_ source: GenreFilterSource) -> Bool {
        switch source {
        case .legacy(let id): return selectedGenreIds.contains(id)
        case .v2(let id): return selectedGenreV2Ids.contains(id)
        }
    }

    func isGenreFilterExcluded(_ source: GenreFilterSource) -> Bool {
        switch source {
        case .legacy(let id): return excludedGenreIds.contains(id)
        case .v2(let id): return excludedGenreV2Ids.contains(id)
        }
    }

    func toggleGenreFilter(_ source: GenreFilterSource) {
        if isGenreFilterSelected(source) {
            removeGenreFilter(source)
        } else if isGenreFilterExcluded(source) {
            removeGenreFilterExclusion(source)
        } else {
            insertGenreFilterSelection(source)
        }
    }

    func selectGenreFilter(_ source: GenreFilterSource) {
        removeGenreFilterExclusion(source)
        insertGenreFilterSelection(source)
    }

    func excludeGenreFilter(_ source: GenreFilterSource) {
        switch source {
        case .legacy(let id): excludedGenreIds.insert(id)
        case .v2(let id): excludedGenreV2Ids.insert(id)
        }
    }

    func removeGenreFilterExclusion(_ source: GenreFilterSource) {
        switch source {
        case .legacy(let id): excludedGenreIds.remove(id)
        case .v2(let id): excludedGenreV2Ids.remove(id)
        }
    }

    private func insertGenreFilterSelection(_ source: GenreFilterSource) {
        switch source {
        case .legacy(let id): selectedGenreIds.insert(id)
        case .v2(let id): selectedGenreV2Ids.insert(id)
        }
    }

    private func removeGenreFilter(_ source: GenreFilterSource) {
        switch source {
        case .legacy(let id): selectedGenreIds.remove(id)
        case .v2(let id): selectedGenreV2Ids.remove(id)
        }
    }
}

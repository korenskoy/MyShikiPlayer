//
//  FilterFacetLabels.swift
//  MyShikiPlayer
//
//  Human-readable labels for the active facets, shown as chips under the
//  screen header. Shared by Catalog and Ongoings so the two can't drift.
//

import Foundation

struct ActiveFilterFacet: Identifiable, Equatable {
    enum Target: Hashable {
        case kind(AnimeKind, excluded: Bool)
        case status(AnimeStatus)
        case duration(AnimeDuration)
        case rating(AnimeRating)
        case origin(AnimeOrigin)
        case year(Int)
        case season(AnimeSeasonPreset)
        case seasonExpression(AnimeSeasonExpression)
        case myList(MyListStatus)
        case genre(id: Int, excluded: Bool)
        case genreV2(id: String, excluded: Bool)
        case studio(id: Int)
        case excludeMyList
        case excludeCensored
        case licensedOnly
        case minScore
    }

    let target: Target
    let label: String

    var id: Target { target }

    var isExclusion: Bool {
        switch target {
        case .kind(_, let excluded), .genre(_, let excluded), .genreV2(_, let excluded):
            return excluded
        default: return false
        }
    }
}

extension AnimeKind {
    var exclusionLabel: String {
        switch self {
        case .tv: return "Без сериалов"
        case .movie: return "Без фильмов"
        case .special: return "Без спецвыпусков"
        case .tvSpecial: return "Без ТВ-спецвыпусков"
        case .music: return "Без клипов"
        case .pv: return "Без промороликов"
        case .cm: return "Без рекламы"
        case .ova, .ona: return "Без \(displayName)"
        default: return "Без формата «\(displayName)»"
        }
    }
}

extension AnimeFilterViewModel {
    /// Labels and removable targets for every applied facet. Genre and studio
    /// names come from the reference catalog — ids alone would mean nothing to
    /// the reader, so an entry that isn't loaded yet is skipped unless the
    /// screen needs an ID fallback.
    func activeFacetItems(catalog: FilterCatalog, showUnknownIDs: Bool = false) -> [ActiveFilterFacet] {
        var items: [ActiveFilterFacet] = []
        if let minScore, minScore > 0 {
            items.append(ActiveFilterFacet(target: .minScore, label: "Рейтинг \(minScore)+"))
        }
        items.append(contentsOf: selectedKinds.sorted { $0.rawValue < $1.rawValue }.map {
            ActiveFilterFacet(target: .kind($0, excluded: false), label: $0.displayName)
        })
        items.append(contentsOf: excludedKinds.sorted { $0.rawValue < $1.rawValue }.map {
            ActiveFilterFacet(target: .kind($0, excluded: true), label: $0.exclusionLabel)
        })
        items.append(contentsOf: selectedStatuses.map {
            ActiveFilterFacet(target: .status($0), label: $0.displayName)
        })
        items.append(contentsOf: selectedDurations.map {
            ActiveFilterFacet(target: .duration($0), label: $0.displayName)
        })
        items.append(contentsOf: selectedRatings.map {
            ActiveFilterFacet(target: .rating($0), label: $0.displayName)
        })
        items.append(contentsOf: selectedOrigins.map {
            ActiveFilterFacet(target: .origin($0), label: $0.displayName)
        })
        items.append(contentsOf: selectedYears.sorted(by: >).map {
            ActiveFilterFacet(target: .year($0), label: String($0))
        })
        items.append(contentsOf: selectedSeasons.map {
            ActiveFilterFacet(target: .season($0), label: $0.displayName)
        })
        items.append(contentsOf: selectedSeasonExpressions.sorted { $0.rawValue < $1.rawValue }.map {
            ActiveFilterFacet(target: .seasonExpression($0), label: $0.displayName)
        })
        items.append(contentsOf: selectedMyListStatuses.map {
            ActiveFilterFacet(target: .myList($0), label: $0.displayName)
        })
        items.append(contentsOf: catalogFacets(catalog, showUnknownIDs: showUnknownIDs))

        if excludeMyList {
            items.append(ActiveFilterFacet(target: .excludeMyList, label: "Нет в моём списке"))
        }
        if excludeCensored {
            items.append(ActiveFilterFacet(target: .excludeCensored, label: "Без цензурируемого"))
        }
        if licensedOnly {
            items.append(ActiveFilterFacet(target: .licensedOnly, label: "Лицензировано"))
        }
        return items
    }

    private func catalogFacets(_ catalog: FilterCatalog, showUnknownIDs: Bool) -> [ActiveFilterFacet] {
        var items: [ActiveFilterFacet] = []
        items.append(contentsOf: selectedGenreIds.sorted().compactMap { id in
            guard let name = catalog.genres.first(where: { $0.id == id })?.displayName
                ?? (showUnknownIDs ? "Жанр #\(id)" : nil) else { return nil }
            return ActiveFilterFacet(target: .genre(id: id, excluded: false), label: name)
        })
        items.append(contentsOf: excludedGenreIds.sorted().map { id in
            let name = catalog.genres.first(where: { $0.id == id })?.displayName
            let label = name.map { "Без жанра «\($0)»" } ?? "Без жанра №\(id)"
            return ActiveFilterFacet(target: .genre(id: id, excluded: true), label: label)
        })
        items.append(contentsOf: selectedGenreV2Ids.sorted().compactMap { id in
            guard let name = catalog.genresV2.first(where: { $0.id == id })?.displayName
                ?? (showUnknownIDs ? "Фильтр №\(id)" : nil) else { return nil }
            return ActiveFilterFacet(target: .genreV2(id: id, excluded: false), label: name)
        })
        items.append(contentsOf: excludedGenreV2Ids.sorted().map { id in
            let item = catalog.genresV2.first(where: { $0.id == id })
            let label = item.map(\.exclusionLabel) ?? "Исключено №\(id)"
            return ActiveFilterFacet(target: .genreV2(id: id, excluded: true), label: label)
        })
        items.append(contentsOf: selectedStudioIds.compactMap { id in
            guard let name = catalog.studios.first(where: { $0.id == id })?.displayName
                ?? (showUnknownIDs ? "Студия #\(id)" : nil) else { return nil }
            return ActiveFilterFacet(target: .studio(id: id), label: name)
        })

        return items
    }

    func activeFacetLabels(catalog: FilterCatalog, showUnknownIDs: Bool = false) -> [String] {
        activeFacetItems(catalog: catalog, showUnknownIDs: showUnknownIDs).map(\.label)
    }

    func remove(_ facet: ActiveFilterFacet) {
        switch facet.target {
        case .minScore:
            minScore = nil
        case .kind(let kind, let excluded):
            if excluded { excludedKinds.remove(kind) } else { selectedKinds.remove(kind) }
        case .status(let status):
            selectedStatuses.remove(status)
        case .duration(let duration):
            selectedDurations.remove(duration)
        case .rating(let rating):
            selectedRatings.remove(rating)
        case .origin(let origin):
            selectedOrigins.remove(origin)
        case .year(let year):
            selectedYears.remove(year)
        case .season(let season):
            selectedSeasons.remove(season)
        case .seasonExpression(let expression):
            selectedSeasonExpressions.remove(expression)
        case .myList(let status):
            selectedMyListStatuses.remove(status)
        case .genre(let id, let excluded):
            if excluded { excludedGenreIds.remove(id) } else { selectedGenreIds.remove(id) }
        case .genreV2(let id, let excluded):
            if excluded { excludedGenreV2Ids.remove(id) } else { selectedGenreV2Ids.remove(id) }
        case .studio(let id):
            selectedStudioIds.remove(id)
        case .excludeMyList:
            excludeMyList = false
        case .excludeCensored:
            excludeCensored = false
        case .licensedOnly:
            licensedOnly = false
        }
    }
}

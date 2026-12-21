import Foundation

extension AnimeFilterViewModel {
    /// Builds an `AnimeListQuery` suitable for `GET /api/animes`.
    /// Multi-selection is comma-joined; Shikimori supports that for kind/status/rating/season/duration/genre/studio/mylist/origin.
    func buildQuery(limit: Int = 50, page: Int = 1) -> AnimeListQuery {
        var query = AnimeListQuery()
        query.page = page
        query.limit = limit

        let kinds = selectedKinds.map(\.rawValue).sorted() + excludedKinds.map(\.rawValue).sorted().map { "!\($0)" }
        let genres = selectedGenreIds.sorted().map(String.init) + excludedGenreIds.sorted().map { "!\($0)" }
        let genresV2 = selectedGenreV2Ids.sorted() + excludedGenreV2Ids.sorted().map { "!\($0)" }
        let seasons = selectedSeasons.map(\.rawValue) + selectedSeasonExpressions.map(\.rawValue) + selectedYears.map(String.init)

        query.kind = kinds.joinedFilter
        query.status = selectedStatuses.map(\.rawValue).sorted().joinedFilter
        query.rating = selectedRatings.map(\.rawValue).sorted().joinedFilter
        query.duration = selectedDurations.map(\.rawValue).sorted().joinedFilter
        query.season = Set(seasons).sorted().joinedFilter
        query.origin = selectedOrigins.map(\.rawValue).sorted().joinedFilter
        query.genre = genres.joinedFilter
        query.genreV2 = genresV2.joinedFilter
        query.studio = selectedStudioIds.sorted().map(String.init).joinedFilter
        query.mylist = selectedMyListStatuses.map(\.rawValue).sorted().joinedFilter
        query.order = selectedOrder?.rawValue
        if licensedOnly { query.licensed = true }
        if excludeCensored { query.censored = false }
        if let minScore, minScore > 0 { query.score = minScore }

        let trimmedSearch = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedSearch.isEmpty { query.search = trimmedSearch }

        return query
    }
}

private extension Array where Element == String {
    var joinedFilter: String? { isEmpty ? nil : joined(separator: ",") }
}

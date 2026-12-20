#if DEBUG
import SwiftUI

/// Local UI-test host for the V2 genre/theme/demographic groups. Uses a
/// preloaded in-memory catalog and never calls FilterCatalog.loadIfNeeded.
enum GenreFilterFixture {
    static let enabled = ProcessInfo.processInfo.arguments.contains("-genre-filter-ui-test")

    static let genresV2: [GenreV2] = [
        GenreV2(id: "1", name: "Action", russian: "Экшен", kind: "genre"),
        GenreV2(id: "2", name: "Comedy", russian: "Комедия", kind: "genre"),
        GenreV2(id: "3", name: "Drama", russian: "Драма", kind: "genre"),
        GenreV2(id: "14", name: "Horror", russian: "Ужасы", kind: "theme"),
        GenreV2(id: "15", name: "Music", russian: "Музыка", kind: "theme"),
        GenreV2(id: "16", name: "School", russian: "Школа", kind: "theme"),
        GenreV2(id: "17", name: "Romance", russian: "Романтика", kind: "theme"),
        GenreV2(id: "18", name: "Sci-Fi", russian: "Фантастика", kind: "theme"),
        GenreV2(id: "19", name: "Slice of Life", russian: "Повседневность", kind: "theme"),
        GenreV2(id: "20", name: "Kids", russian: "Детское", kind: "demographic"),
        GenreV2(id: "21", name: "Seinen", russian: "Сэйнэн", kind: "demographic"),
    ]
}

@MainActor
struct GenreFilterFixtureHost: View {
    @Environment(\.appTheme) private var theme
    @StateObject private var filter: AnimeFilterViewModel
    @StateObject private var catalog: FilterCatalog

    init() {
        _filter = StateObject(wrappedValue: AnimeFilterViewModel(scope: "genre-filter-ui-test", persists: false))
        _catalog = StateObject(wrappedValue: FilterCatalog.fixture(genresV2: GenreFilterFixture.genresV2))
    }

    var body: some View {
        HStack(alignment: .top, spacing: 24) {
            CatalogFilterSidebar(
                filter: filter,
                catalog: catalog,
                sections: [.genres],
                onChange: {}
            )
            .frame(width: 260)

            CatalogHeader(
                title: "Жанры",
                totalCount: 0,
                order: .constant(nil),
                ascending: .constant(false),
                orderOptions: nil,
                activeFacets: filter.activeFacetItems(catalog: catalog, showUnknownIDs: true),
                onRemoveFacet: { filter.remove($0) },
                onResetFilters: { filter.clearFacets() }
            )
            Spacer(minLength: 0)
        }
        .padding(24)
        .frame(minWidth: 760, minHeight: 620)
        .background(theme.bg)
    }
}
#endif

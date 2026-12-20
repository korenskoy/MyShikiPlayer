#if DEBUG
import SwiftUI

/// Local UI-test host for the custom season range and season-of-year inputs.
/// Uses no network: the sidebar never calls FilterCatalog.loadIfNeeded.
enum SeasonFilterFixture {
    static let enabled = ProcessInfo.processInfo.arguments.contains("-season-filter-ui-test")
}

@MainActor
struct SeasonFilterFixtureHost: View {
    @Environment(\.appTheme) private var theme
    @StateObject private var filter: AnimeFilterViewModel
    @StateObject private var catalog: FilterCatalog

    init() {
        _filter = StateObject(wrappedValue: AnimeFilterViewModel(scope: "season-filter-ui-test", persists: false))
        _catalog = StateObject(wrappedValue: FilterCatalog())
    }

    var body: some View {
        HStack(alignment: .top, spacing: 24) {
            CatalogFilterSidebar(
                filter: filter,
                catalog: catalog,
                sections: [.customSeason, .year],
                onChange: {}
            )
            .frame(width: 260)

            CatalogHeader(
                title: "Сезон",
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
        .frame(minWidth: 760, minHeight: 520)
        .background(theme.bg)
    }
}
#endif

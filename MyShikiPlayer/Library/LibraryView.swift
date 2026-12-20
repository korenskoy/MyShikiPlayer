//
//  LibraryView.swift
//  MyShikiPlayer
//
//  "Мои списки" screen. Left filter column (shared with Catalog), main area
//  with kicker + heading + the same sort chips Catalog has + variant toggle
//  + status tab bar + card grid (A/B/C).
//
//  Uses the existing AnimeListViewModel — its logic (paginated user_rates
//  loading, caching, GraphQL enrichment) is left intact. Sort state lives on
//  the shared AnimeFilterViewModel (`selectedOrder` + `selectedAscending`)
//  so it persists per scope alongside the rest of the filter set.
//

import SwiftUI

struct LibraryView: View {
    @Environment(\.appTheme) private var theme
    @ObservedObject var auth: ShikimoriAuthController

    @StateObject private var model = AnimeListViewModel()
    @StateObject private var filter = AnimeFilterViewModel(scope: "library")
    @StateObject private var filterCatalog = FilterCatalog()

    @AppStorage("library.variant") private var variantRaw: String = CatalogVariant.grid.rawValue

    let onOpenDetails: (Int) -> Void

    /// Sort options Library supports. `.popularity` is intentionally absent —
    /// Shikimori GraphQL does not expose a per-item popularity field, so the
    /// chip would have no data to act on.
    private let sortOptions: [AnimeOrder] = [.ranked, .airedOn]

    private var variant: Binding<CatalogVariant> {
        CatalogVariant.binding(raw: $variantRaw)
    }

    private var order: Binding<AnimeOrder?> {
        Binding(
            get: { filter.selectedOrder },
            set: { filter.selectedOrder = $0 }
        )
    }

    private var ascending: Binding<Bool> {
        Binding(
            get: { filter.selectedAscending },
            set: { filter.selectedAscending = $0 }
        )
    }

    private var selectedTab: Binding<AnimeListViewModel.StatusTab> {
        Binding(
            get: { model.selectedTab },
            set: { newTab in
                model.selectedTab = newTab
                // Tab click is a coarse shortcut — clear the finer-grained
                // sidebar status selection so the grid reflects exactly what
                // the user just tapped instead of being silently overridden
                // by `model.selectedStatuses` (which has priority in
                // `visibleItems` and persists across launches).
                model.selectedStatuses = []
                if !filter.selectedMyListStatuses.isEmpty {
                    filter.selectedMyListStatuses = []
                }
            }
        )
    }

    var body: some View {
        let items = displayedItems
        let counts = tabCounts

        HStack(alignment: .top, spacing: 28) {
            CatalogFilterSidebar(
                filter: filter,
                catalog: filterCatalog,
                sections: LibraryFiltering.sections,
                statusOptions: LibraryFiltering.animeStatuses,
                showsExcludeMyList: LibraryFiltering.sidebarShowsExcludeMyList,
                onChange: syncFilterToModel
            )
            .frame(width: 240)

            VStack(alignment: .leading, spacing: 20) {
                header(count: items.count)
                LibraryStatusTabs(
                    selected: selectedTab,
                    counts: { counts[$0] ?? 0 }
                )
                content(items: items)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(theme.bg)
        .task(id: auth.profile?.id) {
            reconcileInitialFilter()
            guard let config = auth.configuration, let userId = auth.profile?.id else { return }
            await model.reload(configuration: config, currentUserId: userId)
        }
    }

    // MARK: - Header

    private func header(count: Int) -> some View {
        HStack(alignment: .bottom, spacing: 16) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("Моя библиотека")
                    .font(.dsDisplay(28, weight: .bold))
                    .tracking(-0.5)
                    .foregroundStyle(theme.fg)
                Text("· \(count)")
                    .font(.dsTitle(24))
                    .foregroundStyle(theme.fg3)
            }
            Spacer(minLength: 12)
            HStack(spacing: 8) {
                if model.isLoading {
                    ProgressView().controlSize(.small)
                }
                CatalogSortChips(
                    order: order,
                    ascending: ascending,
                    options: sortOptions
                )

                Rectangle()
                    .fill(theme.line)
                    .frame(width: 1, height: 20)
                    .padding(.horizontal, 4)

                CatalogVariantToggle(selection: variant)
            }
        }
    }

    // MARK: - Content

    @ViewBuilder
    private func content(items: [AnimeListViewModel.Item]) -> some View {
        if model.isLoading && model.allItems.isEmpty {
            centered(label: "Загружаем список…")
        } else if let error = model.errorMessage, model.allItems.isEmpty {
            errorState(message: error)
        } else if model.allItems.isEmpty {
            emptyState
        } else if items.isEmpty {
            noMatchesState
        } else {
            grid(items: items)
        }
    }

    private var criteria: LibraryFiltering.Criteria {
        LibraryFiltering.Criteria(
            years: filter.selectedYears,
            statuses: filter.selectedStatuses,
            kinds: filter.selectedKinds,
            myListStatuses: filter.selectedMyListStatuses,
            selectedTab: model.selectedTab
        )
    }

    private var displayedItems: [AnimeListViewModel.Item] {
        LibraryFiltering.displayedItems(
            from: model.allItems,
            criteria: criteria,
            order: filter.selectedOrder,
            ascending: filter.selectedAscending
        )
    }

    private var tabCounts: [AnimeListViewModel.StatusTab: Int] {
        LibraryFiltering.counts(for: model.allItems, criteria: criteria)
    }

    @ViewBuilder
    private func grid(items: [AnimeListViewModel.Item]) -> some View {
        ScrollView(showsIndicators: true) {
            switch variant.wrappedValue {
            case .grid:
                LazyVGrid(columns: cols(5), alignment: .leading, spacing: 14) {
                    ForEach(items) { item in
                        CatalogCard(item: item.asAnimeListItem, progress: item.progressBadge) { onOpenDetails(item.shikimoriId) }
                    }
                }
            case .dense:
                LazyVGrid(columns: cols(8), alignment: .leading, spacing: 10) {
                    ForEach(items) { item in
                        DensePosterCard(item: item.asAnimeListItem, progress: item.progressBadge) { onOpenDetails(item.shikimoriId) }
                    }
                }
            case .rows:
                LazyVStack(alignment: .leading, spacing: 10) {
                    ForEach(items) { item in
                        CatalogRow(item: item.asAnimeListItem, progress: item.progressBadge) { onOpenDetails(item.shikimoriId) }
                    }
                }
            }
        }
    }

    // MARK: - Helpers

    private func cols(_ count: Int) -> [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: count >= 8 ? 10 : 14, alignment: .top), count: count)
    }

    private func centered(label: String) -> some View {
        VStack(spacing: 10) {
            ProgressView().controlSize(.small)
            Text(label).font(.dsBody(13)).foregroundStyle(theme.fg3)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func errorState(message: String) -> some View {
        VStack(spacing: 10) {
            Text("Ошибка загрузки")
                .font(.dsTitle(16))
                .foregroundStyle(theme.fg)
            Text(message)
                .font(.dsBody(13))
                .foregroundStyle(theme.fg2)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 480)
            DSButton("Повторить", variant: .secondary) {
                guard let config = auth.configuration, let userId = auth.profile?.id else { return }
                Task { await model.reload(configuration: config, currentUserId: userId, forceRemote: true) }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Text("Пока пусто")
                .font(.dsTitle(16))
                .foregroundStyle(theme.fg)
            Text("Открой каталог и добавляй тайтлы в списки — они появятся здесь.")
                .font(.dsBody(13))
                .foregroundStyle(theme.fg2)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 420)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var noMatchesState: some View {
        VStack(spacing: 10) {
            Text("Ничего не найдено")
                .font(.dsTitle(16))
                .foregroundStyle(theme.fg)
            Text("Выбери другую вкладку или измени фильтры слева.")
                .font(.dsBody(13))
                .foregroundStyle(theme.fg2)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 420)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Filter sidebar sync

    private func reconcileInitialFilter() {
        LibraryFiltering.sanitize(filter)
        filter.flushPersistence()

        let statuses = filter.selectedMyListStatuses
        model.selectedStatuses = Set(statuses.map(\.rawValue))
        model.selectedTab = LibraryFiltering.resolvedTab(
            current: model.selectedTab,
            previousStatuses: statuses,
            newStatuses: statuses
        )
    }

    private func syncFilterToModel() {
        let previous = Set(model.selectedStatuses.compactMap(MyListStatus.init(rawValue:)))
        let statuses = filter.selectedMyListStatuses
        model.selectedStatuses = Set(statuses.map(\.rawValue))
        model.selectedTab = LibraryFiltering.resolvedTab(
            current: model.selectedTab,
            previousStatuses: previous,
            newStatuses: statuses
        )
    }
}

//
//  LibraryView.swift
//  MyShikiPlayer
//
//  "Мои списки" screen. Left filter column (shared with Catalog), main area
//  with kicker + heading + compact sort menu + variant toggle + status tab
//  bar + card grid (A/B/C).
//

import SwiftUI

struct LibraryView: View {
    @Environment(\.appTheme) private var theme
    @ObservedObject var auth: ShikimoriAuthController

    @StateObject private var model: AnimeListViewModel
    @StateObject private var filter: AnimeFilterViewModel
    @StateObject private var filterCatalog = FilterCatalog()
    @State private var editor: UserRateEditorViewModel?

    @AppStorage("library.variant") private var variantRaw: String = CatalogVariant.grid.rawValue
    @AppStorage(SettingsKeys.titleLanguage) private var titleLanguage: TitleLanguage = .russian

    @State private var profileTab: AnimeListViewModel.StatusTab?
    let requestedTab: AnimeListViewModel.StatusTab?
    let onRequestedTabConsumed: () -> Void
    let onOpenDetails: (Int) -> Void

    init(
        auth: ShikimoriAuthController,
        requestedTab: AnimeListViewModel.StatusTab? = nil,
        onRequestedTabConsumed: @escaping () -> Void = {},
        onOpenDetails: @escaping (Int) -> Void
    ) {
        self.auth = auth
        self.requestedTab = requestedTab
        self.onRequestedTabConsumed = onRequestedTabConsumed
        self.onOpenDetails = onOpenDetails

        #if DEBUG
        if LibraryFixture.enabled {
            _model = StateObject(wrappedValue: LibraryFixture.makeModel())
            _filter = StateObject(wrappedValue: LibraryFixture.makeFilter())
            return
        }
        #endif

        _model = StateObject(wrappedValue: AnimeListViewModel(isCurrentAccount: { [weak auth] userId in
            auth?.profile?.id == userId
        }))
        _filter = StateObject(wrappedValue: AnimeFilterViewModel(scope: "library"))
    }

    private var account: (configuration: ShikimoriConfiguration, userId: Int)? {
        #if DEBUG
        if LibraryFixture.enabled { return (.testing(), LibraryFixture.userId) }
        #endif

        guard let config = auth.configuration, let userId = auth.profile?.id else { return nil }
        return (config, userId)
    }

    private var variant: Binding<CatalogVariant> {
        CatalogVariant.binding(raw: $variantRaw)
    }

    private var activeTab: AnimeListViewModel.StatusTab { profileTab ?? model.selectedTab }

    private var selectedTab: Binding<AnimeListViewModel.StatusTab> {
        Binding(
            get: { activeTab },
            set: { newTab in
                selectTab(newTab)
            }
        )
    }

    var body: some View {
        let items = displayedItems
        let counts = tabCounts
        let filterNotice = filter.activeFacetCount == 0 ? nil : LibraryFiltering.hiddenByFiltersNotice(
            shown: items.count,
            total: model.count(for: activeTab),
            labels: filter.activeFacetLabels(catalog: filterCatalog).sorted()
        )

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
                header(items: items)
                LibraryStatusTabs(
                    selected: selectedTab,
                    counts: { counts[$0] ?? 0 }
                )
                if let filterNotice {
                    Text(filterNotice)
                        .font(.dsBody(12, weight: .medium))
                        .foregroundStyle(theme.fg2)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(theme.chipBg)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .stroke(theme.chipBr, lineWidth: 1)
                        )
                        .accessibilityIdentifier("library.filterNotice")
                }
                if let message = model.mutationMessage(for: titleLanguage) {
                    mutationErrorBanner(message)
                }
                content(items: items)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(theme.bg)
        .userRateEditor($editor, currentUserId: account?.userId) { request, result in
            model.applyEditedRate(animeId: request.animeId, result: result, userId: request.userId)
        }
        .task(id: requestedTab) {
            guard let requestedTab, !Task.isCancelled else { return }

            profileTab = requestedTab
            filter.suspendListStatuses()
            onRequestedTabConsumed()
        }
        .task(id: auth.profile?.id) {
            #if DEBUG
            if LibraryFixture.enabled { return }
            #endif
            reconcileInitialFilter()
            guard let account else {
                model.switchAccount(to: nil)
                return
            }

            await model.reload(configuration: account.configuration, currentUserId: account.userId)
        }
        .onDisappear {
            if account?.userId != model.activeUserId {
                model.switchAccount(to: nil)
            } else {
                model.flushPendingEpisodeChanges()
            }
            filter.flushPersistence()
        }
    }

    // MARK: - Header

    private func header(items: [AnimeListViewModel.Item]) -> some View {
        HStack(alignment: .bottom, spacing: 16) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("Моя библиотека")
                    .font(.dsDisplay(28, weight: .bold))
                    .tracking(-0.5)
                    .foregroundStyle(theme.fg)
                Text("· \(items.count)")
                    .font(.dsTitle(24))
                    .foregroundStyle(theme.fg3)
            }
            .fixedSize()
            Spacer(minLength: 12)
            HStack(spacing: 8) {
                if model.isLoading {
                    ProgressView().controlSize(.small)
                }
                whatToWatchButton(items: items)
                LibrarySortMenu(sort: $filter.selectedLibrarySort, ascending: $filter.selectedAscending)

                Rectangle()
                    .fill(theme.line)
                    .frame(width: 1, height: 20)
                    .padding(.horizontal, 4)

                CatalogVariantToggle(selection: variant)
            }
        }
    }

    private func whatToWatchButton(items: [AnimeListViewModel.Item]) -> some View {
        DSButton(variant: .secondary, size: .small) {
            guard let animeId = LibraryFiltering.randomAnimeId(from: items) else { return }
            onOpenDetails(animeId)
        } label: {
            ViewThatFits(in: .horizontal) {
                Label("Что посмотреть?", systemImage: "shuffle").fixedSize()
                Image(systemName: "shuffle")
            }
        }
        .disabled(items.isEmpty)
        .help("Открыть случайный тайтл из подборки")
        .accessibilityLabel("Что посмотреть?")
        .accessibilityHint("Открывает случайный тайтл из подборки")
        .accessibilityIdentifier("library.whatToWatch")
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
            excludedKinds: filter.excludedKinds,
            myListStatuses: filter.selectedMyListStatuses,
            selectedTab: activeTab
        )
    }

    private var displayedItems: [AnimeListViewModel.Item] {
        LibraryFiltering.displayedItems(
            from: model.allItems,
            criteria: criteria,
            sort: filter.selectedLibrarySort,
            ascending: filter.selectedAscending,
            pinnedIds: model.pinnedIds(in: activeTab),
            titleLanguage: titleLanguage
        )
    }

    private var tabCounts: [AnimeListViewModel.StatusTab: Int] {
        LibraryFiltering.counts(for: model.allItems, criteria: criteria)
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

    private func selectTab(_ newTab: AnimeListViewModel.StatusTab) {
        profileTab = nil
        model.selectedTab = newTab
        // Tab selection is a coarse shortcut — clear the finer-grained sidebar
        // status selection so the grid reflects exactly what the user tapped.
        model.selectedStatuses = []
        filter.selectedMyListStatuses = []
    }

    private func reconcileInitialFilter() {
        LibraryFiltering.sanitize(filter)
        filter.flushPersistence()
        guard profileTab == nil && requestedTab == nil else { return }

        let statuses = filter.selectedMyListStatuses
        model.selectedStatuses = Set(statuses.map(\.rawValue))
        model.selectedTab = LibraryFiltering.resolvedTab(
            current: model.selectedTab,
            previousStatuses: statuses,
            newStatuses: statuses
        )
    }

    private func syncFilterToModel() {
        if profileTab != nil && filter.selectedMyListStatuses.isEmpty { return }

        profileTab = nil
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

private extension LibraryView {
    func mutationErrorBanner(_ message: String) -> some View {
        HStack(spacing: 12) {
            Text(message)
                .font(.dsBody(12))
                .foregroundStyle(theme.fg)
            Spacer()
            if model.isUpdating {
                ProgressView().controlSize(.mini)
            }
            DSButton("Повторить", variant: .secondary, size: .small) {
                guard let account else { return }

                Task { await model.retryLastMutation(configuration: account.configuration, userId: account.userId) }
            }
            .disabled(model.isUpdating || model.hasPendingEpisodes)
            .accessibilityIdentifier("library.mutationRetry")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(theme.card, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(theme.line, lineWidth: 1)
        )
    }

    func grid(items: [AnimeListViewModel.Item]) -> some View {
        let layout = variant.wrappedValue
        let pinTab = activeTab
        let pinnedSet = Set(model.pinnedIds(in: pinTab))
        let visiblePins = items.prefix { pinnedSet.contains($0.shikimoriId) }.map(\.shikimoriId)
        let scope = model.pinDragScope

        let cards = ForEach(items) { item in
            let payload = pinnedSet.contains(item.shikimoriId)
                ? LibraryPinDragPayload(scope: scope, tab: pinTab.rawValue, animeId: item.shikimoriId)
                : nil

            LibraryPinnedCard(
                item: item,
                layout: layout,
                dragPayload: payload,
                onDrop: { payload in
                    model.reorderPinnedItem(payload: payload, targetAnimeId: item.shikimoriId, visiblePinnedIds: visiblePins)
                },
                onTogglePin: { model.togglePin(for: item) },
                onOpen: { onOpenDetails(item.shikimoriId) },
                contextMenu: {
                    if let account {
                        LibraryRateMenu(
                            model: model, item: item, configuration: account.configuration, userId: account.userId, editor: $editor
                        )
                    }
                }
            )
        }

        return ScrollView(showsIndicators: true) {
            switch layout {
            case .grid: LazyVGrid(columns: cols(5), alignment: .leading, spacing: 14) { cards }
            case .dense: LazyVGrid(columns: cols(8), alignment: .leading, spacing: 10) { cards }
            case .rows: LazyVStack(alignment: .leading, spacing: 10) { cards }
            }
        }
    }
}

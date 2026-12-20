import SwiftUI

struct SearchView: View {
  private enum Constants {
    static let sidebarSections: [CatalogFilterSidebar.Section] = [
      .genres, .year, .customSeason, .earlier, .status, .kind, .score, .studios,
    ]
  }

  @Environment(\.appTheme) private var theme
  @ObservedObject var auth: ShikimoriAuthController
  @Binding var focusRequested: Bool
  let isDetailVisible: Bool
  let onOpenDetails: (Int) -> Void

  @StateObject private var filter = AnimeFilterViewModel(scope: "search")
  @StateObject private var model = ExploreViewModel(pinQueryFields: SearchQueryPolicy.apply)
  @StateObject private var filterCatalog = FilterCatalog()
  @StateObject private var recents = SearchHistoryStore()
  @FocusState private var fieldFocused: Bool
  @State private var filtersOpen = false
  @State private var recentHighlight: Int?
  @AppStorage("search.variant") private var variantRaw = CatalogVariant.grid.rawValue

  private var query: AnimeListQuery { model.makeQuery(from: filter) }

  private var textQuery: String {
    filter.searchText.trimmingCharacters(in: .whitespacesAndNewlines)
  }

  private var facetCount: Int { filter.activeFacetCount - (textQuery.isEmpty ? 0 : 1) }
  private var hasQuery: Bool { !textQuery.isEmpty || facetCount > 0 }
  private var isPending: Bool { model.activeQuery != query }
  private var isSearching: Bool { hasQuery && (isPending || model.isLoading) }
  /// Filters only make sense once there is text to narrow down.
  private var filtersEditable: Bool { !textQuery.isEmpty }

  private var variant: Binding<CatalogVariant> {
    CatalogVariant.binding(raw: $variantRaw)
  }

  /// Recent queries matching what is already typed. The exact match is
  /// dropped: once the user typed the whole query the suggestion is noise.
  private var recentMatches: [String] {
    let needle = filter.searchText.trimmingCharacters(in: .whitespacesAndNewlines)
    let matches = recents.queries
      .filter { needle.isEmpty || $0.localizedCaseInsensitiveContains(needle) }
      .filter { $0.caseInsensitiveCompare(needle) != .orderedSame }
    return Array(matches.prefix(6))
  }

  private var showsRecentAutocomplete: Bool {
    fieldFocused && !isDetailVisible && !recentMatches.isEmpty
  }

  var body: some View {
    let request = query

    VStack(alignment: .leading, spacing: 16) {
      controls
      HStack(alignment: .top, spacing: 24) {
        if filtersOpen && filtersEditable {
          CatalogFilterSidebar(
            filter: filter,
            catalog: filterCatalog,
            sections: Constants.sidebarSections,
            onChange: {}
          )
          .frame(width: 240)
        }

        VStack(alignment: .leading, spacing: 16) {
          header
          content
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
      }
    }
    .padding(.horizontal, 28)
    .padding(.vertical, 16)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .background(theme.bg)
    .task(id: auth.configuration?.apiBaseURL) {
      guard let configuration = auth.configuration else { return }
      filterCatalog.loadIfNeeded(configuration: configuration)
    }
    .task(id: request) {
      await runSearch(for: request)
    }
    .task(id: focusRequested) {
      guard focusRequested else { return }

      await Task.yield()
      guard !Task.isCancelled, focusRequested else { return }

      focusRequested = false
      fieldFocused = !isDetailVisible
    }
    .onChange(of: isDetailVisible) { _, visible in
      if visible { fieldFocused = false }
    }
    .onChange(of: textQuery.isEmpty) { _, empty in
      if empty { filtersOpen = false }
    }
    .onChange(of: filter.searchText) { _, _ in
      recentHighlight = nil
    }
    .onChange(of: fieldFocused) { _, _ in
      recentHighlight = nil
    }
    .onExitCommand {
      guard !isDetailVisible else { return }
      if filter.searchText.isEmpty {
        fieldFocused = false
      } else {
        clearText()
      }
    }
    .onDisappear {
      model.clear()
      filter.flushPersistence()
    }
  }

  private var controls: some View {
    HStack(spacing: 12) {
      SearchField(
        text: $filter.searchText,
        focused: $fieldFocused,
        isLoading: isSearching,
        onClear: clearText,
        onSubmit: submit
      )
      .overlay(alignment: .topLeading) {
        if showsRecentAutocomplete {
          SearchAutocomplete(
            queries: recentMatches,
            highlighted: recentHighlight,
            onPick: { query in
              filter.searchText = query
              recentHighlight = nil
            },
            onRemove: { query in
              recents.remove(query)
              recentHighlight = nil
            },
            onClearAll: {
              recents.clear()
              recentHighlight = nil
            }
          )
          .offset(y: 48)
        }
      }
      .onKeyPress(.downArrow) {
        guard showsRecentAutocomplete else { return .ignored }
        recentHighlight = min(recentMatches.count - 1, (recentHighlight ?? -1) + 1)
        return .handled
      }
      .onKeyPress(.upArrow) {
        guard showsRecentAutocomplete else { return .ignored }
        recentHighlight = max(0, (recentHighlight ?? recentMatches.count) - 1)
        return .handled
      }

      if filtersEditable {
        SearchFilterButton(selectedFacets: facetCount, isActive: filtersOpen) {
          filtersOpen.toggle()
        }
        .help(filtersOpen ? "Скрыть фильтры" : "Показать фильтры")
      }
    }
    .zIndex(1)
  }

  private var header: some View {
    let facets = filter.activeFacetItems(catalog: filterCatalog, showUnknownIDs: true)

    return CatalogHeader(
      title: "Поиск",
      totalCount: model.items.count,
      order: .constant(nil),
      ascending: .constant(false),
      variant: variant,
      orderOptions: nil,
      activeFacets: facets,
      onRemoveFacet: { facet in filter.remove(facet) },
      onResetFilters: filter.clearFacets
    )
  }

  private var content: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 16) {
        if hasQuery && textQuery.isEmpty {
          Text("Результаты по фильтрам без названия")
            .font(.dsBody(13))
            .foregroundStyle(theme.fg2)
        }

        if !hasQuery || !textQuery.isEmpty {
          suggestions
        }

        if hasQuery {
          SearchResultsView(
            model: model,
            variant: variant.wrappedValue,
            isSearching: isSearching,
            isDetailVisible: isDetailVisible,
            configuration: auth.configuration,
            onOpen: open,
            onReload: reload
          )
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
  }

  private var suggestions: some View {
    SearchSuggestions(
      query: textQuery,
      catalog: filterCatalog,
      onSelectGenre: { id in
        filter.excludedGenreIds.remove(id)
        filter.selectedGenreIds.insert(id)
        filter.searchText = ""
      },
      onSelectStudio: { id in
        filter.selectedStudioIds.insert(id)
        filter.searchText = ""
      }
    )
  }
}

// MARK: - Search lifecycle

private extension SearchView {
  func runSearch(for request: AnimeListQuery) async {
    guard !Task.isCancelled, request == query else { return }
    model.clear()
    guard hasQuery else { return }

    try? await Task.sleep(for: .milliseconds(300))
    guard !Task.isCancelled, request == query else { return }
    reload()
  }

  func reload() {
    guard hasQuery, let configuration = auth.configuration else { return }
    model.reload(configuration: configuration, filter: filter)
    NetworkLogStore.shared.logUIEvent("search_reload facets=\(facetCount) text_length=\(textQuery.count)")
  }

  func clearText() {
    filter.searchText = ""
    filtersOpen = false
    NetworkLogStore.shared.logUIEvent("search_clear")
  }

  func submit() {
    if showsRecentAutocomplete,
       let index = recentHighlight,
       recentMatches.indices.contains(index) {
      filter.searchText = recentMatches[index]
      recentHighlight = nil
      return
    }
    if let first = model.items.first { open(first) }
  }

  func open(_ item: AnimeListItem) {
    guard !isSearching, hasQuery, !isDetailVisible else { return }
    fieldFocused = false
    recents.record(textQuery)
    NetworkLogStore.shared.logUIEvent("search_open_result id=\(item.id)")
    onOpenDetails(item.id)
  }

}

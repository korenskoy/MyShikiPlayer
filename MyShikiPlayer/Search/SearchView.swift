import SwiftUI

struct SearchView: View {
  private enum Constants {
    static let sidebarSections: [CatalogFilterSidebar.Section] = [
      .genres, .year, .customSeason, .earlier, .status, .kind, .score, .studios,
    ]
  }

  @Environment(\.appTheme) private var theme
  @Environment(\.openURL) private var openURL
  @ObservedObject var auth: ShikimoriAuthController
  @Binding var focusRequested: Bool
  let isDetailVisible: Bool
  let onOpenDetails: (Int) -> Void

  @StateObject private var filter = AnimeFilterViewModel(scope: "search")
  @StateObject private var model = ExploreViewModel(pinQueryFields: SearchQueryPolicy.apply)
  @StateObject private var filterCatalog = FilterCatalog()
  @StateObject private var recents = SearchHistoryStore()
  @StateObject private var entityModel = SearchEntityViewModel()
  @FocusState private var fieldFocused: Bool
  @State private var filtersOpen = false
  @State private var recentHighlight: Int?
  @State private var mode: SearchMode = .anime
  @State private var entityQuery = ""
  @State private var retryCount = 0
  @State private var entityHighlight: Int?
  @State private var entityPresentation: ShikimoriEntityPresentation?
  @AppStorage("search.variant") private var variantRaw = CatalogVariant.grid.rawValue

  private var query: AnimeListQuery { model.makeQuery(from: filter) }

  private var animeTextQuery: String {
    filter.searchText.trimmingCharacters(in: .whitespacesAndNewlines)
  }

  private var entityTextQuery: String {
    entityQuery.trimmingCharacters(in: .whitespacesAndNewlines)
  }

  private var facetCount: Int { filter.activeFacetCount - (animeTextQuery.isEmpty ? 0 : 1) }
  private var hasAnimeQuery: Bool { !animeTextQuery.isEmpty || facetCount > 0 }
  private var hasQuery: Bool {
    mode == .anime ? hasAnimeQuery : !entityTextQuery.isEmpty
  }
  private var isPending: Bool { model.activeQuery != query }
  private var isSearching: Bool {
    if mode == .anime { return hasAnimeQuery && (isPending || model.isLoading) }
    return !entityTextQuery.isEmpty && entityModel.state == .loading
  }
  /// Filters only make sense once there is anime text to narrow down.
  private var filtersEditable: Bool { mode == .anime && !animeTextQuery.isEmpty }

  private var searchFieldText: Binding<String> {
    Binding(
      get: { mode == .anime ? filter.searchText : entityQuery },
      set: { newValue in
        if mode == .anime {
          filter.searchText = newValue
        } else {
          entityQuery = newValue
        }
      }
    )
  }

  private var activeConfiguration: ShikimoriConfiguration? {
    #if DEBUG
    if SearchFixture.enabled { return .testing() }
    #endif
    return auth.configuration
  }

  private var searchTaskKey: SearchTaskKey {
    SearchTaskKey(mode: mode, animeRequest: query, entityQuery: entityTextQuery, retry: retryCount)
  }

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
    mode == .anime && fieldFocused && !isDetailVisible && !recentMatches.isEmpty
  }

  var body: some View {
    let request = query

    VStack(alignment: .leading, spacing: 16) {
      controls
      HStack(alignment: .top, spacing: 24) {
        if mode == .anime && filtersOpen && filtersEditable {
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
      #if DEBUG
      if SearchFixture.enabled { return }
      #endif
      guard let configuration = auth.configuration else { return }
      filterCatalog.loadIfNeeded(configuration: configuration)
    }
    .task(id: searchTaskKey) {
      switch mode {
      case .anime:
        await runSearch(for: request)
      case .characters, .people, .manga, .ranobe:
        await entityModel.search(
          mode: mode,
          query: entityTextQuery,
          configuration: activeConfiguration
        )
      }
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
    .onChange(of: mode) { _, newMode in
      filtersOpen = false
      recentHighlight = nil
      entityHighlight = nil
      fieldFocused = !isDetailVisible
      if newMode == .anime { entityModel.clear() } else { model.clear() }
    }
    .onChange(of: animeTextQuery.isEmpty) { _, empty in
      if empty { filtersOpen = false }
    }
    .onChange(of: entityTextQuery) { _, _ in
      entityHighlight = nil
    }
    .onChange(of: filter.searchText) { _, _ in
      recentHighlight = nil
    }
    .onChange(of: fieldFocused) { _, _ in
      recentHighlight = nil
    }
    .onExitCommand {
      guard !isDetailVisible else { return }
      let empty = mode == .anime ? filter.searchText.isEmpty : entityQuery.isEmpty
      if empty {
        fieldFocused = false
      } else {
        clearText()
      }
    }
    .onDisappear {
      model.clear()
      entityModel.clear()
      filter.flushPersistence()
    }
    .sheet(item: $entityPresentation) { presentation in
      entitySheet(for: presentation)
    }
  }
}

private extension SearchView {
  private var controls: some View {
    VStack(alignment: .leading, spacing: 10) {
      SearchModePicker(selected: $mode)
      HStack(spacing: 12) {
        SearchField(
          text: searchFieldText,
          focused: $fieldFocused,
          isLoading: isSearching,
          placeholder: searchPlaceholder,
          accessibilityLabel: searchAccessibilityLabel,
          accessibilityHint: searchAccessibilityHint,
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
          if mode == .anime {
            guard showsRecentAutocomplete else { return .ignored }
            recentHighlight = min(recentMatches.count - 1, (recentHighlight ?? -1) + 1)
            return .handled
          }
          guard !entityModel.items.isEmpty else { return .ignored }
          entityHighlight = min(entityModel.items.count - 1, (entityHighlight ?? -1) + 1)
          return .handled
        }
        .onKeyPress(.upArrow) {
          if mode == .anime {
            guard showsRecentAutocomplete else { return .ignored }
            recentHighlight = max(0, (recentHighlight ?? recentMatches.count) - 1)
            return .handled
          }
          guard !entityModel.items.isEmpty else { return .ignored }
          entityHighlight = max(0, (entityHighlight ?? entityModel.items.count) - 1)
          return .handled
        }

        if filtersEditable {
          SearchFilterButton(selectedFacets: facetCount, isActive: filtersOpen) {
            filtersOpen.toggle()
          }
          .help(filtersOpen ? "Скрыть фильтры" : "Показать фильтры")
        }
      }
    }
    .zIndex(1)
  }

  @ViewBuilder
  private var header: some View {
    if mode == .anime {
      let facets = filter.activeFacetItems(catalog: filterCatalog, showUnknownIDs: true)
      CatalogHeader(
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
    } else {
      HStack(alignment: .lastTextBaseline) {
        Text("Поиск")
          .font(.dsTitle(28, weight: .bold))
          .tracking(-0.4)
          .foregroundStyle(theme.fg)
        Spacer()
        if entityModel.state == .loaded, !entityModel.items.isEmpty {
          Text("\(entityModel.items.count)")
            .font(.dsMono(12, weight: .semibold))
            .foregroundStyle(theme.fg3)
        }
      }
      .accessibilityIdentifier("search.entity.header")
    }
  }

  private var content: some View {
    ScrollViewReader { proxy in
      ScrollView {
        VStack(alignment: .leading, spacing: 16) {
          if mode == .anime {
            animeContent
          } else {
            entityContent
          }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
      }
      .onChange(of: entityHighlight) { _, index in
        guard let index, entityModel.items.indices.contains(index) else { return }
        proxy.scrollTo(entityModel.items[index].id)
      }
    }
  }

  @ViewBuilder
  private var animeContent: some View {
    if hasAnimeQuery && animeTextQuery.isEmpty {
      Text("Результаты по фильтрам без названия")
        .font(.dsBody(13))
        .foregroundStyle(theme.fg2)
    }

    if !hasAnimeQuery || !animeTextQuery.isEmpty {
      suggestions
    }

    if hasAnimeQuery {
      SearchResultsView(
        model: model,
        variant: variant.wrappedValue,
        isSearching: isSearching,
        isDetailVisible: isDetailVisible,
        configuration: activeConfiguration,
        onOpen: open,
        onReload: reload
      )
    }
  }

  @ViewBuilder
  private var entityContent: some View {
    if entityTextQuery.isEmpty {
      Text(mode.prompt)
        .font(.dsBody(13))
        .foregroundStyle(theme.fg3)
        .padding(.vertical, 12)
        .accessibilityIdentifier("search.entity.prompt")
    } else {
      SearchEntityResultsView(
        model: entityModel,
        mode: mode,
        highlightedIndex: entityHighlight,
        onOpen: openEntity,
        onRetry: reloadEntity
      )
    }
  }

  private var suggestions: some View {
    SearchSuggestions(
      query: animeTextQuery,
      catalog: filterCatalog,
      onSelectGenre: { source in
        filter.selectGenreFilter(source)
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
  var searchPlaceholder: String {
    switch mode {
    case .anime:      return "Найти аниме…"
    case .characters: return "Найти персонажа…"
    case .people:     return "Найти человека…"
    case .manga:      return "Найти мангу…"
    case .ranobe:     return "Найти ранобэ…"
    }
  }

  var searchAccessibilityLabel: String {
    switch mode {
    case .anime:      return "Название аниме"
    case .characters: return "Имя персонажа"
    case .people:     return "Имя человека"
    case .manga:      return "Название манги"
    case .ranobe:     return "Название ранобэ"
    }
  }

  var searchAccessibilityHint: String {
    switch mode {
    case .anime:      return "Введите название. Нажмите Return, чтобы открыть первый результат."
    case .characters: return "Введите имя персонажа. Нажмите Return, чтобы открыть первый результат."
    case .people:     return "Введите имя человека. Нажмите Return, чтобы открыть первый результат."
    case .manga:      return "Введите название манги. Нажмите Return, чтобы открыть карточку на Shikimori."
    case .ranobe:     return "Введите название ранобэ. Нажмите Return, чтобы открыть карточку на Shikimori."
    }
  }

  func runSearch(for request: AnimeListQuery) async {
    guard !Task.isCancelled, request == query else { return }
    model.clear()
    guard hasAnimeQuery else { return }

    try? await Task.sleep(for: .milliseconds(300))
    guard !Task.isCancelled, request == query else { return }
    reload()
  }

  func reload() {
    #if DEBUG
    if SearchFixture.enabled { return }
    #endif
    guard mode == .anime, hasAnimeQuery, let configuration = activeConfiguration else { return }
    model.reload(configuration: configuration, filter: filter)
    NetworkLogStore.shared.logUIEvent("search_reload facets=\(facetCount) text_length=\(animeTextQuery.count)")
  }

  func clearText() {
    switch mode {
    case .anime:
      filter.searchText = ""
      filtersOpen = false
    case .characters, .people, .manga, .ranobe:
      entityQuery = ""
      entityModel.clear()
      entityHighlight = nil
    }
    NetworkLogStore.shared.logUIEvent("search_clear mode=\(mode.rawValue)")
  }

  func submit() {
    if mode == .anime {
      if showsRecentAutocomplete,
         let index = recentHighlight,
         recentMatches.indices.contains(index) {
        filter.searchText = recentMatches[index]
        recentHighlight = nil
        return
      }
      if let first = model.items.first { open(first) }
      return
    }
    if let index = entityHighlight,
       entityModel.items.indices.contains(index) {
      openEntity(entityModel.items[index])
    } else if let first = entityModel.items.first {
      openEntity(first)
    }
  }

  func open(_ item: AnimeListItem) {
    guard !isSearching, hasAnimeQuery, !isDetailVisible else { return }
    fieldFocused = false
    recents.record(animeTextQuery)
    NetworkLogStore.shared.logUIEvent("search_open_result id=\(item.id)")
    onOpenDetails(item.id)
  }

  func openEntity(_ item: SearchEntityItem) {
    guard mode != .anime, entityModel.state != .loading, hasQuery, !isDetailVisible,
          let configuration = activeConfiguration, item.id > 0 else { return }
    switch item {
    case .person(let person):
      guard mode == .characters || mode == .people else { return }
      fieldFocused = false
      let route: ShikimoriEntityRoute = mode == .people
        ? .person(id: person.id)
        : .character(id: person.id)
      entityPresentation = ShikimoriEntityPresentation(route: route, seed: person)
      NetworkLogStore.shared.logUIEvent("search_open_entity kind=\(mode.rawValue) id=\(person.id)")
    case .manga(let manga):
      guard mode == .manga || mode == .ranobe,
            let url = manga.publicURL(
              configuration: configuration,
              fallbackIsRanobe: mode == .ranobe
            ) else { return }
      fieldFocused = false
      openURL(url)
      NetworkLogStore.shared.logUIEvent("search_open_work kind=\(mode.rawValue) id=\(manga.id)")
    }
  }

  func reloadEntity() {
    retryCount += 1
  }

  @ViewBuilder
  func entitySheet(for presentation: ShikimoriEntityPresentation) -> some View {
    if let configuration = activeConfiguration {
      ShikimoriEntitySheet(
        route: presentation.route,
        initialSeed: presentation.seed,
        configuration: configuration,
        onOpenAnime: { item in
          entityPresentation = nil
          onOpenDetails(item.id)
        },
        onClose: { entityPresentation = nil }
      )
      .appTheme(theme)
    }
  }
}

private struct SearchTaskKey: Equatable {
  let mode: SearchMode
  let animeRequest: AnimeListQuery
  let entityQuery: String
  let retry: Int
}

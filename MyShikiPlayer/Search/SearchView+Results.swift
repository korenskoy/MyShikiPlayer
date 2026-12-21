import SwiftUI

extension SearchView {
  @ViewBuilder
  var header: some View {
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

  var content: some View {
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

extension SearchMode {
  var searchPlaceholder: String {
    switch self {
    case .anime:      return "Найти аниме…"
    case .characters: return "Найти персонажа…"
    case .people:     return "Найти человека…"
    case .manga:      return "Найти мангу…"
    case .ranobe:     return "Найти ранобэ…"
    }
  }

  var searchAccessibilityLabel: String {
    switch self {
    case .anime:      return "Название аниме"
    case .characters: return "Имя персонажа"
    case .people:     return "Имя человека"
    case .manga:      return "Название манги"
    case .ranobe:     return "Название ранобэ"
    }
  }

  var searchAccessibilityHint: String {
    switch self {
    case .anime:      return "Введите название. Нажмите Return, чтобы открыть первый результат."
    case .characters: return "Введите имя персонажа. Нажмите Return, чтобы открыть первый результат."
    case .people:     return "Введите имя человека. Нажмите Return, чтобы открыть первый результат."
    case .manga:      return "Введите название манги. Нажмите Return, чтобы открыть карточку на Shikimori."
    case .ranobe:     return "Введите название ранобэ. Нажмите Return, чтобы открыть карточку на Shikimori."
    }
  }
}

import SwiftUI

/// Result grid, pagination and error states of the Search section.
/// Separate from SearchView so the screen stays a thin composition of
/// field, header and this results area.
struct SearchResultsView: View {
  @Environment(\.appTheme) private var theme
  @ObservedObject var model: ExploreViewModel
  let variant: CatalogVariant
  let isSearching: Bool
  let isDetailVisible: Bool
  /// Current auth configuration, not the one captured when the query started:
  /// a token refresh between pages must reach the retry request.
  let configuration: ShikimoriConfiguration?
  let onOpen: (AnimeListItem) -> Void
  let onReload: () -> Void

  var body: some View {
    if isSearching {
      statusLine("Ищем аниме…")
    } else {
      if let error = model.errorMessage {
        errorBanner(error)
      }

      if !model.items.isEmpty {
        cards
        pagination
      } else if model.errorMessage == nil {
        statusLine("Ничего не найдено")
      }
    }
  }

  @ViewBuilder
  private var cards: some View {
    switch variant {
    case .rows:
      LazyVStack(alignment: .leading, spacing: 10) {
        ForEach(model.items, id: \.id) { item in
          CatalogRow(item: item) { onOpen(item) }
            .onAppear { prefetch(after: item) }
        }
      }
    case .grid, .dense:
      let dense = variant == .dense
      let spacing: CGFloat = dense ? 10 : 14
      let columns = [GridItem(.adaptive(minimum: dense ? 86 : 132), spacing: spacing, alignment: .top)]

      LazyVGrid(columns: columns, alignment: .leading, spacing: spacing) {
        ForEach(model.items, id: \.id) { item in
          Group {
            if dense {
              DensePosterCard(item: item) { onOpen(item) }
            } else {
              CatalogCard(item: item) { onOpen(item) }
            }
          }
          .onAppear { prefetch(after: item) }
        }
      }
    }
  }

  @ViewBuilder
  private var pagination: some View {
    if model.isLoadingMore {
      ProgressView().controlSize(.small)
        .frame(maxWidth: .infinity)
    } else if model.reachedEnd {
      statusLine("Конец списка")
    } else if model.errorMessage == nil {
      DSButton("Загрузить ещё", variant: .ghost, size: .small) {
        loadMore()
      }
      .help("Загрузить следующую страницу")
      .frame(maxWidth: .infinity)
    }
  }

  private func errorBanner(_ message: String) -> some View {
    HStack(spacing: 16) {
      VStack(alignment: .leading, spacing: 4) {
        Text(model.items.isEmpty ? "Не удалось загрузить результаты" : "Не удалось загрузить следующую страницу")
          .font(.dsBody(14, weight: .semibold))
          .foregroundStyle(theme.fg)
        Text(message)
          .font(.dsBody(12))
          .foregroundStyle(theme.fg2)
          .fixedSize(horizontal: false, vertical: true)
      }

      Spacer(minLength: 0)
      DSButton("Повторить", variant: .secondary, size: .small) {
        retry()
      }
      .help("Повторить запрос")
    }
    .padding(12)
    .background(theme.chipBg, in: RoundedRectangle(cornerRadius: 8))
  }

  private func statusLine(_ title: String) -> some View {
    Text(title)
      .font(.dsBody(13))
      .foregroundStyle(theme.fg3)
      .frame(maxWidth: .infinity)
      .padding(.vertical, 12)
  }

  private func prefetch(after item: AnimeListItem) {
    guard !isSearching, !isDetailVisible, model.errorMessage == nil, item.id == model.items.last?.id else { return }
    loadMore()
  }

  private func loadMore() {
    guard let configuration else { return }
    model.loadMoreIfNeeded(configuration: configuration)
  }

  private func retry() {
    if model.items.isEmpty {
      onReload()
    } else {
      loadMore()
    }
  }
}

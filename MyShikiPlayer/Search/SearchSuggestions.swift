import SwiftUI

struct SearchSuggestions: View {
  @Environment(\.appTheme) private var theme
  let query: String
  @ObservedObject var catalog: FilterCatalog
  let onSelectGenre: (Int) -> Void
  let onSelectStudio: (Int) -> Void

  var body: some View {
    // Stop after the eight visible matches: the studio catalog is large and
    // this runs on every keystroke.
    let genres = query.isEmpty
      ? Array(catalog.genres.prefix(8))
      : Array(catalog.genres.lazy.filter { matches($0.name) || matches($0.displayName) }.prefix(8))
    let studios = query.isEmpty
      ? Array(catalog.studios.prefix(8))
      : Array(catalog.studios.lazy.filter { matches($0.name) || matches($0.displayName) }.prefix(8))

    VStack(alignment: .leading, spacing: 14) {
      if query.isEmpty {
        Text("Введите название аниме или выберите жанр или студию. ⌘K переводит фокус в поле поиска.")
          .font(.dsBody(13))
          .foregroundStyle(theme.fg3)
      }

      if !genres.isEmpty {
        section("Жанры") {
          ForEach(genres) { genre in
            DSChip(title: genre.displayName, size: .small) { onSelectGenre(genre.id) }
              .help("Искать по жанру «\(genre.displayName)»")
          }
        }
      }

      if !studios.isEmpty {
        section("Студии") {
          ForEach(studios) { studio in
            DSChip(title: studio.displayName, size: .small) { onSelectStudio(studio.id) }
              .help("Искать по студии «\(studio.displayName)»")
          }
        }
      }
    }
  }

  private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
    VStack(alignment: .leading, spacing: 6) {
      heading(title)
      FlowLayout(spacing: 6) { content() }
    }
  }

  private func heading(_ title: String) -> some View {
    Text(title)
      .font(.dsLabel(11))
      .foregroundStyle(theme.fg2)
      .accessibilityAddTraits(.isHeader)
  }

  private func matches(_ name: String) -> Bool {
    query.isEmpty || name.localizedCaseInsensitiveContains(query)
  }
}

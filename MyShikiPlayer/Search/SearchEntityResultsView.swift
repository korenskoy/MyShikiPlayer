import SwiftUI

struct SearchModePicker: View {
  @Environment(\.appTheme) private var theme
  @Binding var selected: SearchMode

  var body: some View {
    HStack(spacing: 4) {
      ForEach(SearchMode.allCases) { mode in
        let active = mode == selected
        Button {
          selected = mode
        } label: {
          Text(mode.title)
            .font(.dsBody(12, weight: active ? .semibold : .medium))
            .foregroundStyle(active ? activeForeground : theme.fg2)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(
              RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(active ? theme.accent : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("search.mode.\(mode.rawValue)")
        .accessibilityLabel("Тип поиска: \(mode.title)")
        .accessibilityAddTraits(active ? .isSelected : [])
      }
    }
    .padding(3)
    .background(
      RoundedRectangle(cornerRadius: 10, style: .continuous)
        .fill(theme.chipBg)
    )
    .overlay(
      RoundedRectangle(cornerRadius: 10, style: .continuous)
        .strokeBorder(theme.line, lineWidth: 1)
    )
    .accessibilityElement(children: .contain)
    .accessibilityLabel("Тип поиска")
  }

  private var activeForeground: Color {
    theme.mode == .dark ? Color(hex: 0x0B0A0D) : .white
  }
}

struct SearchEntityResultsView: View {
  @Environment(\.appTheme) private var theme
  @ObservedObject var model: SearchEntityViewModel
  let mode: SearchMode
  let highlightedIndex: Int?
  let onOpen: (SearchEntityItem) -> Void
  let onRetry: () -> Void

  var body: some View {
    switch model.state {
    case .idle:
      EmptyView()
    case .loading:
      statusLine(mode.searchingStatus)
        .accessibilityIdentifier("search.entity.loading")
    case .failed(let message):
      errorBanner(message)
    case .loaded:
      if model.items.isEmpty {
        statusLine(mode.emptyResult)
          .accessibilityIdentifier("search.entity.empty")
      } else {
        LazyVStack(alignment: .leading, spacing: 8) {
          ForEach(Array(model.items.enumerated()), id: \.offset) { index, item in
            row(for: item, index: index)
          }
        }
      }
    }
  }

  @ViewBuilder
  private func row(for item: SearchEntityItem, index: Int) -> some View {
    switch item {
    case .person(let person):
      SearchEntityRow(
        person: person,
        isHighlighted: highlightedIndex == index
      ) {
        onOpen(item)
      }
      .id(item.id)
    case .manga(let manga):
      SearchWorkRow(
        manga: manga,
        fallbackType: mode.workTypeLabel,
        isHighlighted: highlightedIndex == index
      ) {
        onOpen(item)
      }
      .id(item.id)
    }
  }

  private func errorBanner(_ message: String) -> some View {
    HStack(spacing: 16) {
      VStack(alignment: .leading, spacing: 4) {
        Text("Не удалось выполнить поиск")
          .font(.dsBody(14, weight: .semibold))
          .foregroundStyle(theme.fg)
        Text(message)
          .font(.dsBody(12))
          .foregroundStyle(theme.fg2)
          .fixedSize(horizontal: false, vertical: true)
      }
      Spacer(minLength: 0)
      DSButton("Повторить", variant: .secondary, size: .small) { onRetry() }
        .help("Повторить запрос")
        .accessibilityIdentifier("search.entity.retry")
    }
    .padding(12)
    .background(theme.chipBg, in: RoundedRectangle(cornerRadius: 8))
    .accessibilityIdentifier("search.entity.error")
  }

  private func statusLine(_ title: String) -> some View {
    Text(title)
      .font(.dsBody(13))
      .foregroundStyle(theme.fg3)
      .frame(maxWidth: .infinity)
      .padding(.vertical, 12)
  }
}

private struct SearchEntityRow: View {
  @Environment(\.appTheme) private var theme
  let person: AnimeRolePersonREST
  let isHighlighted: Bool
  let onOpen: () -> Void

  var body: some View {
    Button(action: onOpen) {
      HStack(spacing: 10) {
        AnimeRoleAvatar(person: person, size: 36)
        VStack(alignment: .leading, spacing: 2) {
          Text(person.displayName)
            .font(.dsBody(13, weight: .semibold))
            .foregroundStyle(theme.fg)
          if person.name != person.displayName {
            Text(person.name)
              .font(.dsMono(10))
              .foregroundStyle(theme.fg3)
          }
        }
        Spacer(minLength: 8)
        Image(systemName: "chevron.right")
          .font(.system(size: 9, weight: .semibold))
          .foregroundStyle(theme.fg3)
      }
      .padding(.horizontal, 10)
      .padding(.vertical, 8)
      .background(
        RoundedRectangle(cornerRadius: 10, style: .continuous)
          .fill(isHighlighted ? theme.chipBg : theme.card)
      )
      .overlay(
        RoundedRectangle(cornerRadius: 10, style: .continuous)
          .stroke(isHighlighted ? theme.accent.opacity(0.7) : theme.line, lineWidth: 1)
      )
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityIdentifier("search.entity.row.\(person.id)")
    .accessibilityLabel(
      person.name != person.displayName ? "\(person.displayName), \(person.name)" : person.displayName
    )
  }
}

private struct SearchWorkRow: View {
  @Environment(\.appTheme) private var theme
  @AppStorage(SettingsKeys.titleLanguage) private var language: TitleLanguage = .russian
  let manga: MangaREST
  let fallbackType: String
  let isHighlighted: Bool
  let onOpen: () -> Void

  var body: some View {
    Button(action: onOpen) {
      HStack(spacing: 10) {
        Image(systemName: "book.closed")
          .font(.system(size: 15, weight: .semibold))
          .foregroundStyle(theme.accent)
          .frame(width: 36, height: 36)
          .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
              .fill(theme.chipBg)
          )
        VStack(alignment: .leading, spacing: 2) {
          Text(manga.displayTitle(for: language))
            .font(.dsBody(13, weight: .semibold))
            .foregroundStyle(theme.fg)
          if let alternate = manga.alternateTitle(for: language) {
            Text(alternate)
              .font(.dsMono(10))
              .foregroundStyle(theme.fg3)
          }
          Text(manga.metaText(fallbackType: fallbackType))
            .font(.dsMono(10))
            .foregroundStyle(theme.fg3)
        }
        Spacer(minLength: 8)
        HStack(spacing: 4) {
          Text("Shikimori")
            .font(.dsMono(10, weight: .semibold))
          Image(systemName: "arrow.up.right")
            .font(.system(size: 9, weight: .semibold))
        }
        .foregroundStyle(theme.fg3)
      }
      .padding(.horizontal, 10)
      .padding(.vertical, 8)
      .background(
        RoundedRectangle(cornerRadius: 10, style: .continuous)
          .fill(isHighlighted ? theme.chipBg : theme.card)
      )
      .overlay(
        RoundedRectangle(cornerRadius: 10, style: .continuous)
          .stroke(isHighlighted ? theme.accent.opacity(0.7) : theme.line, lineWidth: 1)
      )
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityIdentifier("search.entity.row.\(manga.id)")
    .accessibilityLabel(accessibilityText)
    .accessibilityHint("Открыть карточку на Shikimori")
  }

  private var accessibilityText: String {
    let title = [manga.displayTitle(for: language), manga.alternateTitle(for: language)]
      .compactMap { $0 }
      .joined(separator: ", ")
    return "\(title), \(manga.metaText(fallbackType: fallbackType)), Shikimori"
  }
}

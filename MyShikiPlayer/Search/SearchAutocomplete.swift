import SwiftUI

/// Recent-query autocomplete attached to the search field. Rendered as an
/// overlay under the field, so it never reflows the page.
struct SearchAutocomplete: View {
  @Environment(\.appTheme) private var theme
  let queries: [String]
  let highlighted: Int?
  let onPick: (String) -> Void
  let onRemove: (String) -> Void
  let onClearAll: () -> Void

  @State private var hovered: String?

  var body: some View {
    VStack(spacing: 0) {
      ForEach(Array(queries.enumerated()), id: \.element) { index, query in
        row(query, index: index)
      }

      Divider()
        .overlay(theme.line)

      HStack(spacing: 8) {
        Text("Недавние запросы")
          .font(.dsLabel(10))
          .tracking(1.2)
          .foregroundStyle(theme.fg3)
        Spacer()
        Button("Очистить", action: onClearAll)
          .buttonStyle(.plain)
          .font(.dsBody(11))
          .foregroundStyle(theme.fg3)
          .help("Удалить все недавние запросы")
      }
      .padding(.horizontal, 10)
      .padding(.vertical, 7)
    }
    .padding(5)
    .background(
      RoundedRectangle(cornerRadius: 10, style: .continuous)
        .fill(theme.card)
    )
    .overlay(
      RoundedRectangle(cornerRadius: 10, style: .continuous)
        .stroke(theme.line2, lineWidth: 1)
    )
    .shadow(
      color: Color.black.opacity(theme.mode == .dark ? 0.45 : 0.14),
      radius: 18,
      x: 0,
      y: 10
    )
  }

  private func row(_ query: String, index: Int) -> some View {
    let isSelected = highlighted == index
    let showsRemove = isSelected || hovered == query

    return HStack(spacing: 0) {
      Button {
        onPick(query)
      } label: {
        HStack(spacing: 8) {
          DSIcon(name: .clock, size: 12, weight: .medium)
            .foregroundStyle(theme.fg3)
          Text(query)
            .font(.dsBody(13))
            .foregroundStyle(theme.fg)
            .lineLimit(1)
          Spacer(minLength: 8)
        }
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)

      Button {
        onRemove(query)
      } label: {
        DSIcon(name: .xmark, size: 9, weight: .semibold)
          .foregroundStyle(theme.fg3)
          .frame(width: 20, height: 20)
          .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .opacity(showsRemove ? 1 : 0)
      .accessibilityHidden(!showsRemove)
      .accessibilityLabel("Удалить запрос «\(query)»")
      .help("Удалить запрос из истории")
    }
    .padding(.horizontal, 8)
    .padding(.vertical, 6)
    .background(
      RoundedRectangle(cornerRadius: 6, style: .continuous)
        .fill(isSelected ? theme.chipBg : Color.clear)
    )
    .contentShape(Rectangle())
    .onHover { inside in
      if inside {
        hovered = query
      } else if hovered == query {
        hovered = nil
      }
    }
  }
}

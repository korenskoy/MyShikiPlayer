import SwiftUI

/// Filter toggle for the Search screen, sized to match `SearchField` (44pt)
/// so the field and the button read as one control row.
struct SearchFilterButton: View {
  @Environment(\.appTheme) private var theme
  let selectedFacets: Int
  let isActive: Bool
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      HStack(spacing: 6) {
        Text("Фильтры")
        if selectedFacets > 0 {
          Text("· \(selectedFacets)")
            .foregroundStyle(isActive ? activeForeground : theme.fg3)
        }
      }
      .font(.dsBody(13, weight: .semibold))
      .foregroundStyle(isActive ? activeForeground : theme.fg2)
      .padding(.horizontal, 14)
      .frame(height: 44)
      .background(
        RoundedRectangle(cornerRadius: 10, style: .continuous)
          .fill(isActive ? theme.accent : theme.chipBg)
      )
      .overlay(
        RoundedRectangle(cornerRadius: 10, style: .continuous)
          .strokeBorder(isActive ? theme.accent : theme.line, lineWidth: 1)
      )
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityIdentifier("search.filters")
    .accessibilityLabel(selectedFacets > 0 ? "Фильтры, выбрано \(selectedFacets)" : "Фильтры")
  }

  private var activeForeground: Color {
    theme.mode == .dark ? Color(hex: 0x0B0A0D) : .white
  }
}

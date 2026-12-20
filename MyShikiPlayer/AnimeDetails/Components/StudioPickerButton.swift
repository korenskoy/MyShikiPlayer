import SwiftUI

struct StudioPickerButton: View {
  @Environment(\.appTheme) private var theme
  @State private var showing = false

  let options: [TranslationOption]
  let selected: TranslationOption?
  let loading: Bool
  let failed: Bool
  let kodikLoading: Bool
  let kodikFailed: Bool
  let onRetry: () -> Void
  let onRetryKodik: () -> Void
  let onSelect: (TranslationOption) -> Void

  private var title: String {
    if let selected { return selected.title }
    if (loading || kodikLoading) && options.isEmpty { return "Поиск…" }
    if kodikFailed && options.isEmpty { return "Kodik недоступен" }
    return "Выбрать перевод"
  }

  private var summary: String { selected?.fullTitle ?? title }

  var body: some View {
    Button {
      showing.toggle()
    } label: {
      HStack(spacing: 8) {
        DSIcon(name: .mic, size: 14, weight: .semibold)
        VStack(alignment: .leading, spacing: 2) {
          HStack(spacing: 6) {
            Text("ПЕРЕВОД")
              .dsMonoLabel(size: 9, tracking: 1.2)
            if let selected {
              Text(selected.sourceTitle)
                .font(.dsBody(10, weight: .semibold))
            }
          }
          .fixedSize()
          .foregroundStyle(theme.fg2)

          Text(title)
            .font(.dsBody(12, weight: .semibold))
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(width: 188, alignment: .leading)

        if loading || kodikLoading {
          ProgressView().controlSize(.mini)
        } else {
          DSIcon(name: .chevD, size: 11, weight: .regular)
        }
      }
      .foregroundStyle(theme.fg)
      .padding(.horizontal, 12)
      .padding(.vertical, 6)
      .background(theme.chipBg, in: RoundedRectangle(cornerRadius: 8))
      .overlay(RoundedRectangle(cornerRadius: 8).stroke(theme.chipBr, lineWidth: 1))
    }
    .buttonStyle(.plain)
    .accessibilityLabel("Перевод")
    .accessibilityValue(summary)
    .accessibilityIdentifier("translation.picker")
    .help(summary)
    .popover(isPresented: $showing, arrowEdge: .top) {
      TranslationChoiceList(
        options: options, selected: selected, loading: loading, failed: failed,
        kodikLoading: kodikLoading, kodikFailed: kodikFailed,
        onRetry: onRetry, onRetryKodik: onRetryKodik,
        onSelect: { option in
          showing = false
          onSelect(option)
        }
      )
    }
  }
}

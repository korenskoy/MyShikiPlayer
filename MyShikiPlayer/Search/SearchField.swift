import SwiftUI

struct SearchField: View {
  @Environment(\.appTheme) private var theme
  @Binding var text: String
  @FocusState.Binding var focused: Bool
  let isLoading: Bool
  var placeholder: String = "Найти аниме…"
  var accessibilityLabel: String = "Название аниме"
  var accessibilityHint: String = "Введите название. Нажмите Return, чтобы открыть первый результат."
  let onClear: () -> Void
  let onSubmit: () -> Void

  var body: some View {
    HStack(spacing: 12) {
      DSIcon(name: .search, size: 18, weight: .semibold)
        .foregroundStyle(theme.fg2)

      // Our own placeholder instead of TextField's prompt: the native prompt
      // can shift when the field editor takes focus, which reads as flicker.
      ZStack(alignment: .leading) {
        if text.isEmpty {
          Text(placeholder)
            .font(.dsBody(16))
            .foregroundStyle(theme.fg3)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }

        TextField("", text: $text)
          .textFieldStyle(.plain)
          .font(.dsBody(16))
          .foregroundStyle(theme.fg)
          .focused($focused)
          .onSubmit(of: .text, onSubmit)
          .accessibilityLabel(accessibilityLabel)
          .accessibilityIdentifier("searchQuery")
          .accessibilityHint(accessibilityHint)
      }
      .frame(maxWidth: .infinity, alignment: .leading)

      // Fixed slots: the text area must not resize when these appear.
      ZStack {
        if isLoading {
          ProgressView()
            .controlSize(.small)
            .accessibilityLabel("Поиск")
        }
      }
      .frame(width: 16, height: 16)

      Button(action: onClear) {
        DSIcon(name: .xmark, size: 12, weight: .semibold)
          .foregroundStyle(theme.fg2)
          .frame(width: 24, height: 24)
          .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .opacity(text.isEmpty ? 0 : 1)
      .disabled(text.isEmpty)
      .accessibilityHidden(text.isEmpty)
      .accessibilityLabel("Очистить запрос")
      .help("Очистить запрос (Esc)")
    }
    .padding(.horizontal, 14)
    .frame(height: 44)
    .background(theme.chipBg, in: RoundedRectangle(cornerRadius: 10))
    .overlay {
      RoundedRectangle(cornerRadius: 10)
        .strokeBorder(focused ? theme.accent : theme.line, lineWidth: 1)
        .allowsHitTesting(false)
    }
  }
}

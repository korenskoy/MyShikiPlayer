//
//  ScheduleSearchField.swift
//  MyShikiPlayer
//

import SwiftUI

struct ScheduleSearchField: View {
    @Environment(\.appTheme) private var theme
    @Binding var text: String
    @FocusState.Binding var focused: Bool

    var body: some View {
        HStack(spacing: 8) {
            DSIcon(name: .search, size: 14, weight: .semibold)
                .foregroundStyle(theme.fg2)

            ZStack(alignment: .leading) {
                if text.isEmpty {
                    Text("Поиск по названию…")
                        .font(.dsBody(13))
                        .foregroundStyle(theme.fg3)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
                TextField("", text: $text)
                    .textFieldStyle(.plain)
                    .font(.dsBody(13))
                    .foregroundStyle(theme.fg)
                    .focused($focused)
                    .onExitCommand { text = "" }
                    .accessibilityLabel("Поиск по расписанию")
                    .accessibilityIdentifier("schedule.search")
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Button {
                text = ""
            } label: {
                DSIcon(name: .xmark, size: 10, weight: .semibold)
                    .foregroundStyle(theme.fg2)
                    .frame(width: 22, height: 22)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .opacity(text.isEmpty ? 0 : 1)
            .disabled(text.isEmpty)
            .accessibilityHidden(text.isEmpty)
            .accessibilityLabel("Очистить поиск")
            .accessibilityIdentifier("schedule.clearSearch")
        }
        .padding(.horizontal, 10)
        .frame(height: 34)
        .background(theme.chipBg, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(focused ? theme.accent : theme.line, lineWidth: 1)
                .allowsHitTesting(false)
        }
    }
}

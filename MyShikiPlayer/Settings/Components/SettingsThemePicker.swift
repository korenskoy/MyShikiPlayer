//
//  SettingsThemePicker.swift
//  MyShikiPlayer
//
//  Two-mode theme picker:
//      • "Системная тема" toggle ON — choose light and dark palettes
//        independently; the active palette follows macOS ColorScheme.
//        Stored as a pair id under `app.theme`.
//      • Toggle OFF — pick one of the four fixed palettes via radio rows.
//        Stored as the palette id directly.
//
//  ContentView / AppShellView read the same `app.theme` key and resolve
//  ids via AppTheme.resolve(id:systemScheme:).
//

import SwiftUI

struct SettingsThemePicker: View {
    @Environment(\.appTheme) private var theme
    @Environment(\.colorScheme) private var systemScheme
    @AppStorage("app.theme") private var themeId: String = AppTheme.autoOtakuId

    private var effectiveId: String { AppTheme.normalizedId(themeId) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            systemToggleRow
            if let pair = AppTheme.autoPair(for: effectiveId) {
                autoPairPickers(pair)
            } else {
                fixedRadioGroup
            }
        }
    }

    // MARK: - System toggle

    private var systemToggleRow: some View {
        Toggle(isOn: Binding(
            get: { AppTheme.autoPair(for: effectiveId) != nil },
            set: { newValue in
                themeId = newValue
                    ? autoIdFor(currentFixed: effectiveId)
                    : AppTheme.resolve(id: effectiveId, systemScheme: systemScheme).id
            }
        )) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Системная тема")
                    .font(.dsBody(13, weight: .medium))
                    .foregroundStyle(theme.fg)
                Text(systemStatus)
                    .font(.dsLabel(10))
                    .foregroundStyle(theme.fg3)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .toggleStyle(.switch)
        .tint(theme.accent)
        .accessibilityIdentifier("settings.theme.system")
    }

    private var systemStatus: String {
        if AppTheme.autoPair(for: effectiveId) != nil {
            let current = AppTheme.resolve(id: effectiveId, systemScheme: systemScheme).name
            return "Как в macOS. Сейчас выбрана \(current)."
        }
        return "Тема не зависит от системного оформления."
    }

    // MARK: - Custom auto pair (toggle ON)

    private func autoPairPickers(_ pair: AppTheme.AutoPair) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            autoPicker(
                title: "Дневная тема",
                themes: AppTheme.allLight,
                selection: Binding(
                    get: { pair.light.id },
                    set: { newValue in
                        themeId = AppTheme.autoId(darkId: pair.dark.id, lightId: newValue)
                    }
                ),
                identifier: "settings.theme.light"
            )
            autoPicker(
                title: "Ночная тема",
                themes: AppTheme.allDark,
                selection: Binding(
                    get: { pair.dark.id },
                    set: { newValue in
                        themeId = AppTheme.autoId(darkId: newValue, lightId: pair.light.id)
                    }
                ),
                identifier: "settings.theme.dark"
            )
        }
    }

    private func autoPicker(
        title: String,
        themes: [AppTheme],
        selection: Binding<String>,
        identifier: String
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.dsBody(13, weight: .medium))
                .foregroundStyle(theme.fg)
            HStack(spacing: 8) {
                ForEach(themes, id: \.id) { candidate in
                    let selected = selection.wrappedValue == candidate.id
                    rowShell(isSelected: selected, onTap: { selection.wrappedValue = candidate.id }, content: {
                        HStack(spacing: 8) {
                            swatch(for: candidate)
                            Text(candidate.name)
                                .font(.dsBody(13, weight: .medium))
                                .foregroundStyle(theme.fg)
                                .lineLimit(1)
                            Spacer(minLength: 0)
                            selectionDot(isSelected: selected)
                        }
                    })
                    .accessibilityLabel(candidate.name)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                    .accessibilityIdentifier("\(identifier).\(candidate.id)")
                }
            }
        }
    }

    // MARK: - Fixed radio group (toggle OFF)

    private var fixedRadioGroup: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(AppTheme.allFixed, id: \.id) { candidate in
                fixedRow(for: candidate)
            }
        }
    }

    private func fixedRow(for candidate: AppTheme) -> some View {
        let isSelected = effectiveId == candidate.id
        return rowShell(
            isSelected: isSelected,
            onTap: { themeId = candidate.id },
            content: {
                HStack(spacing: 12) {
                    swatch(for: candidate)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(candidate.name)
                            .font(.dsBody(13, weight: .medium))
                            .foregroundStyle(theme.fg)
                        Text(Self.fixedSubtitle(for: candidate))
                            .font(.dsLabel(10))
                            .foregroundStyle(theme.fg3)
                    }
                    Spacer()
                    selectionDot(isSelected: isSelected)
                }
            }
        )
    }

    // MARK: - Building blocks

    private func rowShell<Content: View>(
        isSelected: Bool,
        onTap: @escaping () -> Void,
        @ViewBuilder content: () -> Content
    ) -> some View {
        Button(action: onTap) {
            content()
                .padding(10)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(isSelected ? theme.accent.opacity(0.07) : Color.clear)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .stroke(isSelected ? theme.accent : theme.line, lineWidth: 1)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func selectionDot(isSelected: Bool) -> some View {
        ZStack {
            Circle()
                .stroke(isSelected ? theme.accent : theme.line2, lineWidth: 1.5)
                .frame(width: 16, height: 16)
            if isSelected {
                Circle()
                    .fill(theme.accent)
                    .frame(width: 8, height: 8)
            }
        }
    }

    private func swatch(for candidate: AppTheme) -> some View {
        HStack(spacing: 0) {
            candidate.bg.frame(width: 16, height: 28)
            candidate.card.frame(width: 16, height: 28)
            candidate.accent.frame(width: 16, height: 28)
        }
        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .stroke(theme.line, lineWidth: 1)
        )
    }

    // MARK: - Mode transitions

    /// When the user switches the system-toggle ON: pick the auto-pair that
    /// matches the currently-selected fixed palette.
    private func autoIdFor(currentFixed id: String) -> String {
        switch id {
        case AppTheme.plum.id, AppTheme.slate.id: return AppTheme.autoPlumId
        default: return AppTheme.autoOtakuId
        }
    }

    private static func fixedSubtitle(for candidate: AppTheme) -> String {
        switch candidate.id {
        case "midnight": return "Тёмная · красный акцент"
        case "plum":     return "Тёмная · циан"
        case "paper":    return "Светлая · красный акцент"
        case "slate":    return "Светлая · циан"
        default:         return ""
        }
    }
}

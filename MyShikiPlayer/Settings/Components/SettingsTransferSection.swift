//
//  SettingsTransferSection.swift
//  MyShikiPlayer
//
//  Compact export/import controls for selected settings, with a review sheet
//  showing old and new values before anything is applied.
//

import SwiftUI

@MainActor
struct SettingsTransferSection: View {
    @Environment(\.appTheme) private var theme
    @State private var isBusy = false
    @State private var pendingImport: SettingsTransferPreview?
    @State private var notice: SettingsTransferNotice?

    private let defaults: UserDefaults
    private let subtitleSettings: SubtitleSettings
    private let chooseExportURL: (@MainActor () async -> URL?)?
    private let chooseImportURL: (@MainActor () async -> URL?)?

    init(
        defaults: UserDefaults,
        subtitleSettings: SubtitleSettings,
        chooseExportURL: (@MainActor () async -> URL?)? = nil,
        chooseImportURL: (@MainActor () async -> URL?)? = nil
    ) {
        self.defaults = defaults
        self.subtitleSettings = subtitleSettings
        self.chooseExportURL = chooseExportURL
        self.chooseImportURL = chooseImportURL
    }

    var body: some View {
        SettingsSection(
            title: "Перенос настроек",
            description: "Сохраните тему, язык названий, настройки плеера и субтитров для переноса на другой Mac."
        ) {
            controls
        }
    }

    private var controls: some View {
        HStack(spacing: 10) {
            if isBusy {
                ProgressView()
                    .controlSize(.small)
            }
            Button("Экспортировать…") {
                Task { await exportSettings() }
            }
            .buttonStyle(.bordered)
            .disabled(isBusy)
            .accessibilityIdentifier("settings.transfer.export")

            Button("Импортировать…") {
                Task { await importSettings() }
            }
            .buttonStyle(.bordered)
            .disabled(isBusy)
            .accessibilityIdentifier("settings.transfer.import")
        }
        .sheet(item: $pendingImport) { preview in
            SettingsTransferPreviewSheet(
                changes: preview.changes,
                onCancel: { pendingImport = nil },
                onApply: { apply(preview) }
            )
            .appTheme(theme)
        }
        .alert(
            notice?.title ?? "",
            isPresented: Binding(
                get: { notice != nil },
                set: { if !$0 { notice = nil } }
            )
        ) {
            Button("Закрыть", role: .cancel) { notice = nil }
        } message: {
            Text(notice?.message ?? "")
        }
    }

    private func exportSettings() async {
        guard !isBusy else { return }
        isBusy = true
        defer { isBusy = false }

        let destination: URL?
        if let chooseExportURL {
            destination = await chooseExportURL()
        } else {
            destination = await SettingsTransferPanels.chooseExportURL()
        }
        guard let destination else { return }

        do {
            let document = SettingsTransfer.current(
                defaults: defaults,
                subtitleSettings: subtitleSettings
            )
            try SettingsTransfer.write(document, to: destination)
            notice = SettingsTransferNotice(
                title: "Экспорт завершён",
                message: "Файл настроек сохранён."
            )
        } catch {
            notice = SettingsTransferNotice(
                title: "Не удалось экспортировать",
                message: error.localizedDescription
            )
        }
    }

    private func importSettings() async {
        guard !isBusy else { return }
        isBusy = true
        defer { isBusy = false }

        let source: URL?
        if let chooseImportURL {
            source = await chooseImportURL()
        } else {
            source = await SettingsTransferPanels.chooseImportURL()
        }
        guard let source else { return }

        do {
            let document = try SettingsTransfer.read(from: source)
            let current = SettingsTransfer.current(
                defaults: defaults,
                subtitleSettings: subtitleSettings
            )
            let changes = SettingsTransfer.changes(from: current, to: document)
            if changes.isEmpty {
                notice = SettingsTransferNotice(
                    title: "Изменений нет",
                    message: "Настройки в файле совпадают с текущими."
                )
            } else {
                pendingImport = SettingsTransferPreview(document: document, changes: changes)
            }
        } catch {
            notice = SettingsTransferNotice(
                title: "Не удалось импортировать",
                message: error.localizedDescription
            )
        }
    }

    private func apply(_ preview: SettingsTransferPreview) {
        pendingImport = nil
        do {
            try SettingsTransfer.apply(
                preview.document,
                defaults: defaults,
                subtitleSettings: subtitleSettings
            )
            notice = SettingsTransferNotice(
                title: "Настройки применены",
                message: "Новые параметры уже действуют."
            )
        } catch {
            notice = SettingsTransferNotice(
                title: "Не удалось применить настройки",
                message: error.localizedDescription
            )
        }
    }
}

private struct SettingsTransferPreview: Identifiable {
    let id = UUID()
    let document: SettingsTransferDocument
    let changes: [SettingsTransferChange]
}

private struct SettingsTransferNotice {
    let title: String
    let message: String
}

struct SettingsTransferPreviewSheet: View {
    @Environment(\.appTheme) private var theme
    let changes: [SettingsTransferChange]
    let onCancel: () -> Void
    let onApply: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Импорт настроек")
                    .font(.dsTitle(18, weight: .bold))
                    .foregroundStyle(theme.fg)
                    .accessibilityIdentifier("settings.transfer.preview.title")
                Text("Проверьте изменения перед применением.")
                    .font(.dsBody(12))
                    .foregroundStyle(theme.fg2)
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 16)

            Divider().overlay(theme.line)

            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(changes) { change in
                        changeRow(change)
                    }
                }
                .padding(22)
            }

            Divider().overlay(theme.line)

            HStack(spacing: 10) {
                Spacer()
                Button("Отмена", action: onCancel)
                    .keyboardShortcut(.cancelAction)
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("settings.transfer.cancel")
                Button("Применить", action: onApply)
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
                    .tint(theme.accent)
                    .accessibilityIdentifier("settings.transfer.apply")
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 14)
        }
        .frame(width: 472, height: 420)
        .background(theme.bg)
    }

    private func changeRow(_ change: SettingsTransferChange) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(change.title)
                .font(.dsBody(13, weight: .semibold))
                .foregroundStyle(theme.fg)
                .accessibilityIdentifier("settings.transfer.change.\(change.id).title")
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("Сейчас: \(change.currentValue)")
                    .font(.dsBody(12))
                    .foregroundStyle(theme.fg2)
                    .accessibilityIdentifier("settings.transfer.change.\(change.id).current")
                Image(systemName: "arrow.right")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(theme.fg3)
                Text("Станет: \(change.importedValue)")
                    .font(.dsBody(12, weight: .medium))
                    .foregroundStyle(theme.fg)
                    .accessibilityIdentifier("settings.transfer.change.\(change.id).imported")
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(theme.chipBg)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(theme.line, lineWidth: 1)
        )
    }
}

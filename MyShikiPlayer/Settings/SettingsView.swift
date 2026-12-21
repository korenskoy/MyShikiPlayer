//
//  SettingsView.swift
//  MyShikiPlayer
//
//  Sheet-style settings: theme, Kodik token, cache (images + repo), account.
//

import SwiftUI

struct SettingsView: View {
    @Environment(\.appTheme) private var theme
    @Environment(\.openURL) private var openURL
    @ObservedObject var auth: ShikimoriAuthController
    @StateObject private var cacheModel = ImageCacheSettingsModel()
    @StateObject private var hostsModel = SettingsHostsModel()
    @AppStorage("settings.networkLogsEnabled") private var networkLogsEnabled: Bool = false
    @AppStorage(SettingsKeys.autoSkipChapters) private var autoSkipChapters: Bool = false
    @AppStorage("settings.hostsSectionCollapsed") private var hostsSectionCollapsed: Bool = true
    @AppStorage("settings.subtitlesSectionCollapsed") private var subtitlesSectionCollapsed: Bool = true
    @State private var repoCacheFlash = false
    @State private var isCheckingUpdates = false
    @State private var updateCheckCompleted = false
    @State private var notesUpdate: AvailableUpdate?

    let onSignOut: () -> Void
    let onClose: () -> Void
    var onAnime365Connected: (() -> Void)?
    @ObservedObject var updateService = UpdateCheckService.shared

    var body: some View {
        VStack(spacing: 0) {
            header
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 22) {
                        appearanceSection
                        hostsSection
                        playerSection
                        Anime365SettingsSection(onConnected: onAnime365Connected)
                            .id("anime365")
                        subtitlesSection
                        SettingsTransferSection(defaults: .standard, subtitleSettings: .shared)
                        diagnosticsSection
                        updatesSection
                        cacheSection
                        accountSection
                    }
                    .padding(24)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .onAppear {
                    if onAnime365Connected != nil {
                        proxy.scrollTo("anime365", anchor: UnitPoint(x: 0.5, y: 0.08))
                    }
                }
            }
        }
        .frame(minWidth: 520, minHeight: 560)
        .background(theme.bg)
        .task {
            hostsModel.reloadFromDefaults()
            await cacheModel.refreshSize()
        }
        .sheet(item: $notesUpdate) { info in
            ReleaseNotesView(update: info)
        }
    }

    // MARK: - Header

    private var header: some View {
        HStack(alignment: .center) {
            Text("Настройки")
                .font(.dsTitle(20, weight: .bold))
                .foregroundStyle(theme.fg)
            Spacer()
            Button(action: onClose) {
                DSIcon(name: .xmark, size: 14, weight: .semibold)
                    .foregroundStyle(theme.fg2)
                    .frame(width: 30, height: 30)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(theme.chipBg)
                    )
            }
            .buttonStyle(.plain)
            .keyboardShortcut(.escape, modifiers: [])
            .help("Закрыть (Esc)")
            .accessibilityIdentifier("settings.close")
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 16)
        .overlay(alignment: .bottom) {
            Rectangle().fill(theme.line).frame(height: 1)
        }
    }

    // MARK: - Appearance

    private var appearanceSection: some View {
        SettingsSection(
            title: "Оформление",
            description: "Тема интерфейса и язык названий. Плеер всегда остаётся в тёмной палитре независимо от выбора."
        ) {
            VStack(alignment: .leading, spacing: 14) {
                SettingsThemePicker()
                Divider()
                TitleLanguagePicker()
            }
        }
    }

    // MARK: - Hosts

    private var hostsSection: some View {
        SettingsSection(
            title: "Домены",
            description: "Свои хосты для Shikimori и Kodik + API-токен Kodik. Изменения применятся при следующем запросе. Учётка не сбрасывается.",
            isCollapsed: $hostsSectionCollapsed
        ) {
            VStack(alignment: .leading, spacing: 12) {
                hostField(
                    title: "Shikimori API",
                    placeholder: hostsModel.placeholder(.shikimoriAPI),
                    text: $hostsModel.shikimoriAPIDraft,
                    isValid: hostsModel.isValid(.shikimoriAPI),
                    onCommit: { hostsModel.commit(.shikimoriAPI) }
                )
                hostField(
                    title: "Shikimori OAuth",
                    placeholder: hostsModel.placeholder(.shikimoriOAuth),
                    text: $hostsModel.shikimoriOAuthDraft,
                    isValid: hostsModel.isValid(.shikimoriOAuth),
                    onCommit: { hostsModel.commit(.shikimoriOAuth) }
                )
                kodikAPIField
                hostField(
                    title: "Kodik Referer",
                    placeholder: hostsModel.placeholder(.kodikReferer),
                    text: $hostsModel.kodikRefererDraft,
                    isValid: hostsModel.isValid(.kodikReferer),
                    onCommit: { hostsModel.commit(.kodikReferer) }
                )

                // Reserve a constant-height row for the autosave feedback so
                // the section never reflows when a field is committed.
                HStack(spacing: 6) {
                    if hostsModel.savedFlash {
                        Label("Сохранено", systemImage: "checkmark.circle.fill")
                            .font(.footnote)
                            .foregroundStyle(.green)
                    }
                }
                .frame(height: 18, alignment: .leading)

                Divider()
                    .padding(.vertical, 4)

                SettingsKodikTokenField()
            }
        }
    }

    private var kodikAPIField: some View {
        VStack(alignment: .leading, spacing: 4) {
            hostField(
                title: "Kodik API",
                placeholder: hostsModel.placeholder(.kodikAPI),
                text: $hostsModel.kodikAPIDraft,
                isValid: hostsModel.isValid(.kodikAPI),
                onCommit: { hostsModel.commit(.kodikAPI) }
            )
            HStack(spacing: 8) {
                ForEach(SettingsHostsModel.kodikAPIPresets, id: \.self) { host in
                    Button(host) { hostsModel.selectKodikAPIHost(host) }
                }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
    }

    @ViewBuilder
    private func hostField(
        title: String,
        placeholder: String,
        text: Binding<String>,
        isValid: Bool,
        onCommit: @escaping () -> Void
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.dsLabel(11, weight: .semibold))
                .foregroundStyle(theme.fg2)
            TextField(placeholder, text: text)
                .accessibilityLabel(title)
                .textFieldStyle(.roundedBorder)
                .disableAutocorrection(true)
                .onSubmit(onCommit)
                .overlay(
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .stroke(isValid ? Color.clear : Color.red, lineWidth: 1)
                )
                .overlay(alignment: .trailing) {
                    if !text.wrappedValue.isEmpty {
                        Button {
                            text.wrappedValue = ""
                            onCommit()
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 14, weight: .regular))
                                .foregroundStyle(theme.fg3)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .padding(.trailing, 6)
                        .help("Сбросить к значению по умолчанию")
                    }
                }
            // Reserve a constant-height row for the validation label so the
            // section never reflows when the user mistypes a host.
            Text(isValid ? " " : "Невалидный домен")
                .font(.footnote)
                .foregroundStyle(isValid ? Color.clear : .red)
                .frame(height: 14, alignment: .leading)
        }
    }

    // MARK: - Player

    private var playerSection: some View {
        SettingsSection(title: "Плеер") {
            Toggle(isOn: $autoSkipChapters) {
                Text("Автопропуск опенинга и эндинга")
                    .font(.dsBody(13))
                    .foregroundStyle(theme.fg)
            }
            .toggleStyle(.switch)

            Divider()
            AutoWatchSyncPicker()
        }
    }

    // MARK: - Subtitles

    private var subtitlesSection: some View {
        SettingsSection(
            title: "Субтитры",
            description: "Язык и оформление субтитров.",
            isCollapsed: $subtitlesSectionCollapsed
        ) {
            SubtitleSettingsView(settings: SubtitleSettings.shared)
        }
    }

    // MARK: - Diagnostics

    private var diagnosticsSection: some View {
        SettingsSection(
            title: "Диагностика",
            description: "Панель сетевых логов в нижней части окна. По умолчанию выключена."
        ) {
            Toggle(isOn: $networkLogsEnabled) {
                Text("Показывать панель сетевых логов")
                    .font(.dsBody(13))
                    .foregroundStyle(theme.fg)
            }
            .toggleStyle(.switch)
        }
    }

    // MARK: - Updates

    private var updatesSection: some View {
        SettingsSection(
            title: "Обновления",
            description: "Текущая версия: \(updateService.currentVersion). Автоматическая проверка GitHub Releases раз в 6 часов; кнопка ниже игнорирует ограничение."
        ) {
            VStack(alignment: .leading, spacing: 10) {
                if let info = updateService.availableUpdate {
                    HStack(spacing: 8) {
                        Image(systemName: "arrow.down.circle.fill")
                            .foregroundStyle(theme.accent)
                        Text("Доступна версия \(info.version)")
                            .font(.dsBody(13, weight: .semibold))
                            .foregroundStyle(theme.fg)
                        Spacer()
                        if info.releaseNotes != nil {
                            Button("Что нового") {
                                notesUpdate = info
                            }
                            .buttonStyle(.bordered)
                            .accessibilityIdentifier("update.settings.whatsNew")
                        }
                        Button("Открыть релиз") {
                            openURL(info.releaseURL)
                            NetworkLogStore.shared.logUIEvent("update_open_release \(info.version)")
                        }
                        .buttonStyle(.bordered)
                    }
                }

                HStack(spacing: 10) {
                    Button("Проверить обновления") {
                        runUpdateCheck()
                    }
                    .buttonStyle(.bordered)
                    .disabled(isCheckingUpdates)

                    if isCheckingUpdates {
                        ProgressView().controlSize(.small)
                    } else if updateCheckCompleted, updateService.availableUpdate == nil {
                        Label("Актуальная версия", systemImage: "checkmark.circle.fill")
                            .font(.footnote)
                            .foregroundStyle(.green)
                    }
                }
            }
        }
    }

    // MARK: - Cache

    private var cacheSection: some View {
        SettingsSection(
            title: "Кэш",
            description: "Картинки на диске и in-memory кэш данных."
        ) {
            HStack {
                Text("Картинки на диске")
                    .font(.dsBody(13))
                    .foregroundStyle(theme.fg)
                Spacer()
                Text(cacheModel.formattedSize)
                    .font(.dsTechMono(12, weight: .semibold))
                    .foregroundStyle(theme.fg2)
            }

            HStack(spacing: 10) {
                Button("Обновить размер") {
                    Task { await cacheModel.refreshSize() }
                }
                .buttonStyle(.bordered)

                Button("Очистить диск", role: .destructive) {
                    Task { await cacheModel.clearCache() }
                }
                .buttonStyle(.bordered)
                .disabled(cacheModel.isClearing)
            }

            Divider()

            HStack {
                Text("Кэш данных (Profile / Home / Schedule / Details)")
                    .font(.dsBody(12))
                    .foregroundStyle(theme.fg2)
                Spacer()
                if repoCacheFlash {
                    Label("Сброшено", systemImage: "checkmark.circle.fill")
                        .font(.footnote)
                        .foregroundStyle(.green)
                }
            }
            Button("Сбросить кэш (in-memory + диск)") {
                CacheEvents.postClearAllCaches()
                NetworkLogStore.shared.logUIEvent("repo_cache_cleared")
                repoCacheFlash = true
                Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 1_400_000_000)
                    repoCacheFlash = false
                }
            }
            .buttonStyle(.bordered)
        }
    }

    // MARK: - Account

    private var accountSection: some View {
        SettingsSection(
            title: "Аккаунт",
            description: auth.profile.map { "Авторизован как \($0.nickname)." }
        ) {
            Button("Выйти из Shikimori", role: .destructive, action: onSignOut)
                .buttonStyle(.bordered)
                .disabled(auth.isBusy)
        }
    }

    // MARK: - Helpers

    private func runUpdateCheck() {
        guard !isCheckingUpdates else { return }
        isCheckingUpdates = true
        updateCheckCompleted = false
        NetworkLogStore.shared.logUIEvent("update_force_check_requested")
        Task { @MainActor in
            await updateService.checkInBackground(force: true)
            isCheckingUpdates = false
            updateCheckCompleted = true
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            updateCheckCompleted = false
        }
    }

}

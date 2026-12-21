//
//  PlayerEpisodeDownload.swift
//  MyShikiPlayer
//
//  Save-panel flow, progress/cancel state and the compact player banner.
//

import AppKit
import Combine
import Foundation
import SwiftUI
import UniformTypeIdentifiers

@MainActor
final class PlayerEpisodeDownloadModel: ObservableObject {
    enum Phase: Equatable {
        case idle
        case preparing
        case downloading
        case finished(URL)
        case failed(String)
    }

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var progress: Double?
    @Published private(set) var externalPlayers: [ExternalVideoPlayer] = []
    @Published private(set) var openError: String?

    private let service: EpisodeDownloadService
    private let chooseDestination: ((String) async -> URL?)?
    private let revealAction: (URL) -> Void
    private let playersProvider: (URL) -> [ExternalVideoPlayer]
    private let openInPlayer: (URL, ExternalVideoPlayer) async -> Bool
    private var attempt = 0
    private var task: Task<Void, Never>?
    private weak var sourceSession: PlaybackSession?
    private weak var finishedSession: PlaybackSession?
    private var savedSource: EpisodeDownloadSource?
    private var activePanel: NSSavePanel?

    init(
        service: EpisodeDownloadService = EpisodeDownloadService(),
        chooseDestination: ((String) async -> URL?)? = nil,
        revealInFinder: ((URL) -> Void)? = nil,
        playersProvider: ((URL) -> [ExternalVideoPlayer])? = nil,
        openInPlayer: ((URL, ExternalVideoPlayer) async -> Bool)? = nil
    ) {
        self.service = service
        self.chooseDestination = chooseDestination
        self.revealAction = revealInFinder ?? { url in
            NSWorkspace.shared.activateFileViewerSelecting([url])
        }
        self.playersProvider = playersProvider ?? { url in
            EpisodeExternalPlayerLauncher.availablePlayers(for: url)
        }
        self.openInPlayer = openInPlayer ?? { fileURL, player in
            await EpisodeExternalPlayerLauncher.open(fileURL, with: player)
        }
    }

    var isActive: Bool {
        switch phase {
        case .preparing, .downloading: return true
        case .idle, .finished, .failed: return false
        }
    }

    func save(from session: PlaybackSession) {
        guard !isActive else { return }
        guard let source = EpisodeDownloadSource.current(in: session) else {
            phase = .failed(EpisodeDownloadError.unsupportedSource.userMessage)
            return
        }

        attempt += 1
        let currentAttempt = attempt
        task?.cancel()
        activePanel?.cancel(nil)
        activePanel = nil
        sourceSession = session
        savedSource = nil
        finishedSession = nil
        externalPlayers = []
        openError = nil
        progress = nil
        phase = .preparing

        task = Task { @MainActor [weak self, weak session] in
            guard let self, let session else { return }
            let name = EpisodeDownloadPolicy.safeFilename(
                title: source.title, episode: source.episode, qualityLabel: source.qualityLabel
            )

            guard let destination = await self.presentSavePanel(defaultName: name),
                  self.attempt == currentAttempt, !Task.isCancelled,
                  EpisodeDownloadSource.current(in: session) == source else {
                if self.attempt == currentAttempt { self.finishAttempt(.idle) }
                return
            }

            await self.download(source, to: destination, session: session, currentAttempt: currentAttempt)
        }
    }

    private func download(
        _ source: EpisodeDownloadSource, to destination: URL, session: PlaybackSession, currentAttempt: Int
    ) async {
        self.phase = .downloading
        self.progress = 0
        do {
            let saved = try await self.service.download(
                source,
                to: destination,
                progress: { [weak self] value in
                    Task { @MainActor [weak self] in
                        guard let self, self.attempt == currentAttempt, self.phase == .downloading else { return }
                        self.progress = value
                    }
                },
                isStillCurrent: { [weak self] in
                    guard let self else { return false }
                    return self.isStillCurrent(source)
                }
            )
            guard self.attempt == currentAttempt, !Task.isCancelled else { return }
            self.progress = 1
            self.finishAttempt(.finished(saved))
            self.savedSource = source
            self.finishedSession = session
            self.externalPlayers = SavedEpisodeFilePolicy.isValid(saved) ? self.playersProvider(saved) : []
            self.openError = nil
        } catch is CancellationError {
            if self.attempt == currentAttempt { self.finishAttempt(.idle) }
        } catch let error as EpisodeDownloadError {
            guard self.attempt == currentAttempt, !Task.isCancelled else { return }
            self.finishAttempt(error == .stale ? .idle : .failed(error.userMessage))
        } catch {
            guard self.attempt == currentAttempt, !Task.isCancelled else { return }
            self.finishAttempt(.failed(EpisodeDownloadError.writeFailed.userMessage))
        }
    }

    func cancel() {
        reset()
    }

    func dismiss() {
        guard !isActive else { return }
        clearFinishedState()
        phase = .idle
        progress = nil
    }

    func reset() {
        attempt += 1
        task?.cancel()
        task = nil
        activePanel?.cancel(nil)
        activePanel = nil
        sourceSession = nil
        clearFinishedState()
        progress = nil
        phase = .idle
    }

    func revealSavedFile() {
        guard case .finished(let url) = phase, SavedEpisodeFilePolicy.isValid(url) else {
            openError = "Сохранённый файл недоступен."
            return
        }
        openError = nil
        revealAction(url)
    }

    func openSavedFile(with player: ExternalVideoPlayer) async {
        guard case .finished(let url) = phase,
              let source = savedSource,
              let session = finishedSession,
              EpisodeDownloadSource.current(in: session) == source,
              externalPlayers.contains(player) else {
            openError = "Сохранённый файл недоступен."
            return
        }
        guard SavedEpisodeFilePolicy.isValid(url) else {
            openError = "Сохранённый файл недоступен."
            return
        }
        openError = nil
        let currentAttempt = attempt
        let opened = await openInPlayer(url, player)
        guard attempt == currentAttempt, case .finished(let currentURL) = phase,
              currentURL == url,
              savedSource == source, finishedSession === session,
              EpisodeDownloadSource.current(in: session) == source else { return }
        guard opened else {
            openError = "Не удалось открыть файл во внешнем плеере."
            return
        }
        session.engine.pause()
    }

    private func clearFinishedState() {
        finishedSession = nil
        savedSource = nil
        externalPlayers = []
        openError = nil
    }

    private func isStillCurrent(_ source: EpisodeDownloadSource) -> Bool {
        guard let sourceSession else { return false }
        return EpisodeDownloadSource.current(in: sourceSession) == source
    }

    private func finishAttempt(_ phase: Phase) {
        self.phase = phase
        progress = nil
        task = nil
        sourceSession = nil
        activePanel = nil
        if case .finished = phase { return }
        clearFinishedState()
    }

    private func presentSavePanel(defaultName: String) async -> URL? {
        if let chooseDestination { return await chooseDestination(defaultName) }
        let panel = NSSavePanel()
        panel.title = "Сохранить серию…"
        panel.prompt = "Сохранить"
        panel.allowedContentTypes = [.mpeg4Movie]
        panel.nameFieldStringValue = defaultName
        panel.isExtensionHidden = false
        panel.canCreateDirectories = true
        activePanel = panel
        defer { activePanel = nil }
        let response = await withCheckedContinuation { continuation in
            panel.begin { response in
                continuation.resume(returning: response)
            }
        }
        return response == .OK ? panel.url : nil
    }
}

struct PlayerEpisodeDownloadBanner: View {
    @Environment(\.appTheme) private var theme
    @ObservedObject var model: PlayerEpisodeDownloadModel
    var isCompact = false

    var body: some View {
        if model.phase != .idle {
            Group { content }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(theme.card, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .stroke(theme.line, lineWidth: 1)
                )
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("player.save.banner")
        }
    }

    @ViewBuilder
    private var content: some View {
        switch model.phase {
        case .idle:
            EmptyView()
        case .preparing, .downloading:
            activeContent
        case .finished:
            finishedContent
        case .failed(let message):
            HStack(spacing: 10) {
                Text(message)
                    .font(.dsBody(12))
                    .foregroundStyle(theme.fg)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("player.save.error")
                Spacer(minLength: 8)
                DSButton("Закрыть", variant: .secondary, size: .small) { model.dismiss() }
                    .accessibilityIdentifier("player.save.close")
            }
        }
    }

    @ViewBuilder
    private var finishedContent: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text("Серия сохранена")
                    .font(.dsBody(12, weight: .semibold))
                    .foregroundStyle(theme.fg)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                Spacer(minLength: 4)
                if !isCompact {
                    DSButton("Показать в Finder", variant: .secondary, size: .small) {
                        model.revealSavedFile()
                    }
                    .accessibilityIdentifier("player.save.reveal")
                }
                externalOpenMenu
                if isCompact {
                    compactMoreMenu
                } else {
                    DSButton("Закрыть", variant: .ghost, size: .small) { model.dismiss() }
                        .accessibilityIdentifier("player.save.close")
                }
            }
            if let message = model.openError {
                Text(message)
                    .font(.dsBody(11))
                    .foregroundStyle(theme.fg2)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("player.save.openError")
            }
            Text("Внешние субтитры и автосинхронизация недоступны. Отметьте просмотр вручную в сетке серий.")
                .font(.dsBody(11))
                .foregroundStyle(theme.fg3)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("player.save.hint")
        }
    }

    private var externalOpenMenu: some View {
        Menu {
            if model.externalPlayers.isEmpty {
                Button("Нет доступных плееров") {}.disabled(true)
            } else {
                ForEach(model.externalPlayers) { player in
                    Button(player.name) {
                        Task { await model.openSavedFile(with: player) }
                    }
                }
            }
        } label: {
            Text("Открыть в…")
                .font(.dsBody(12, weight: .semibold))
                .foregroundStyle(theme.fg2)
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(theme.chipBg, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Открыть сохранённый файл во внешнем плеере")
        .accessibilityLabel("Открыть в…")
        .accessibilityIdentifier("player.save.openIn")
    }

    private var compactMoreMenu: some View {
        Menu {
            Button("Показать в Finder") { model.revealSavedFile() }
                .accessibilityIdentifier("player.save.reveal")
            Divider()
            Button("Закрыть") { model.dismiss() }
                .accessibilityIdentifier("player.save.close")
        } label: {
            Image(systemName: "ellipsis.circle")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(theme.fg2)
                .frame(width: 26, height: 24)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Действия с файлом")
        .accessibilityLabel("Действия с файлом")
        .accessibilityIdentifier("player.save.more")
    }

    private var activeContent: some View {
        HStack(spacing: 10) {
            if model.phase == .downloading, let progress = model.progress {
                ProgressView(value: progress)
                    .frame(width: 90)
            } else {
                ProgressView().controlSize(.small)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(model.phase == .preparing ? "Выбор места…" : "Сохранение серии…")
                    .font(.dsBody(12, weight: .semibold))
                    .foregroundStyle(theme.fg)
                if model.phase == .downloading, let progress = model.progress {
                    Text("\(Int((progress * 100).rounded()))%")
                        .font(.dsMono(10))
                        .foregroundStyle(theme.fg3)
                        .accessibilityIdentifier("player.save.percent")
                }
            }
            Spacer(minLength: 8)
            DSButton("Отменить", variant: .secondary, size: .small) { model.cancel() }
                .accessibilityIdentifier("player.save.cancel")
        }
    }
}

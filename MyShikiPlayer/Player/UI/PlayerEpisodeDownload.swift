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

    private let service: EpisodeDownloadService
    private let chooseDestination: ((String) async -> URL?)?
    private let revealAction: (URL) -> Void
    private var attempt = 0
    private var task: Task<Void, Never>?
    private weak var sourceSession: PlaybackSession?
    private var activePanel: NSSavePanel?

    init(
        service: EpisodeDownloadService = EpisodeDownloadService(),
        chooseDestination: ((String) async -> URL?)? = nil,
        revealInFinder: ((URL) -> Void)? = nil
    ) {
        self.service = service
        self.chooseDestination = chooseDestination
        self.revealAction = revealInFinder ?? { url in
            NSWorkspace.shared.activateFileViewerSelecting([url])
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
        progress = nil
        phase = .preparing

        task = Task { @MainActor [weak self, weak session] in
            guard let self, let session else { return }
            let name = EpisodeDownloadPolicy.safeFilename(
                title: source.title, episode: source.episode, qualityLabel: source.qualityLabel
            )
            let destination = await self.presentSavePanel(defaultName: name)
            guard let destination else {
                if self.attempt == currentAttempt {
                    self.finishAttempt(.idle)
                }
                return
            }
            guard self.attempt == currentAttempt, !Task.isCancelled,
                  EpisodeDownloadSource.current(in: session) == source else {
                if self.attempt == currentAttempt { self.finishAttempt(.idle) }
                return
            }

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
    }

    func cancel() {
        reset()
    }

    func dismiss() {
        guard !isActive else { return }
        phase = .idle
        progress = nil
        sourceSession = nil
    }

    func reset() {
        attempt += 1
        task?.cancel()
        task = nil
        activePanel?.cancel(nil)
        activePanel = nil
        sourceSession = nil
        progress = nil
        phase = .idle
    }

    func revealSavedFile() {
        guard case .finished(let url) = phase else { return }
        revealAction(url)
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
            HStack(spacing: 10) {
                Text("Серия сохранена")
                    .font(.dsBody(12, weight: .semibold))
                    .foregroundStyle(theme.fg)
                Spacer(minLength: 8)
                DSButton("Показать в Finder", variant: .secondary, size: .small) {
                    model.revealSavedFile()
                }
                .accessibilityIdentifier("player.save.reveal")
                DSButton("Закрыть", variant: .ghost, size: .small) { model.dismiss() }
                    .accessibilityIdentifier("player.save.close")
            }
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

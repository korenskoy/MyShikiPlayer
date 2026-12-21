//
//  PlayerView.swift
//
//  Root view of the player window. A thin layer on top of ClassicPlayerOverlay:
//  - keeps AVPlayerView in the background,
//  - manages overlay visibility (hover + opacity-based auto-hide),
//  - autoplay after the app/window becomes active,
//  - keyboard shortcuts via PlayerShortcuts,
//  - PlayerHostWindowObserver to bind the NSWindow to the engine.
//

import AppKit
import Combine
import SwiftUI

struct PlayerView: View {
    @ObservedObject var session: PlaybackSession
    @ObservedObject var windowMode: PlayerWindowModeController
    @StateObject private var downloadModel: PlayerEpisodeDownloadModel
    @State private var translations: PlaybackTranslations
    let auth: ShikimoriAuthController
    @ObservedObject var autoWatchStatus: AutoWatchSyncStatus
    let onRetryAutoWatch: () -> Void
    @Environment(\.dismiss) private var dismiss
    let onRequestClose: (() -> Void)?

    @State private var isOverlayVisible = true
    @State private var autoHideTask: Task<Void, Never>?
    @State private var playerWindowIsKey = false
    @State private var appIsActive = NSApp.isActive
    @State private var didInitialAutostart = false
    @State private var subtitlesAssembly = SubtitlesAssembly()
    @State private var subtitlesCancellable: AnyCancellable?
    @State private var seekFeedback: PlayerSeekFeedback?
    @State private var seekFeedbackTask: Task<Void, Never>?
    @AppStorage("player.alwaysOnTop") private var alwaysOnTop: Bool = false

    init(
        session: PlaybackSession,
        catalog: TranslationCatalog,
        auth: ShikimoriAuthController,
        autoWatchStatus: AutoWatchSyncStatus,
        onRetryAutoWatch: @escaping () -> Void,
        onRequestClose: (() -> Void)? = nil,
        windowMode: PlayerWindowModeController,
        downloadModel: PlayerEpisodeDownloadModel? = nil
    ) {
        self.auth = auth
        _translations = State(initialValue: PlaybackTranslations(catalog: catalog, session: session, inPlayer: true))
        _downloadModel = StateObject(wrappedValue: downloadModel ?? PlayerEpisodeDownloadModel())
        self.session = session
        self.windowMode = windowMode
        self.autoWatchStatus = autoWatchStatus
        self.onRetryAutoWatch = onRetryAutoWatch
        self.onRequestClose = onRequestClose
    }

    var body: some View {
        ZStack {
            videoLayer

            SubtitleOverlayView(
                engine: session.engine,
                store: subtitlesAssembly.store,
                settings: subtitlesAssembly.settings
            )
            .minimumScaleFactor(windowMode.isCompact ? 0.6 : 1)

            if windowMode.isCompact {
                CompactPlayerOverlay(
                    engine: session.engine,
                    isVisible: isOverlayVisible,
                    canSaveEpisode: downloadSourceIdentity != nil && !downloadModel.isActive,
                    onSaveEpisode: { downloadModel.save(from: session) },
                    onTogglePlay: togglePlayback,
                    onExitCompact: { windowMode.exitCompact() }
                )
                .ignoresSafeArea()
            } else {
                ClassicPlayerOverlay(
                    session: session,
                    engine: session.engine,
                    isVisible: isOverlayVisible,
                    isAlwaysOnTop: alwaysOnTop,
                    shareContent: PlayerShareContent(
                        shikimoriId: session.currentShikimoriId,
                        episode: session.selectedSource?.episode,
                        configuration: auth.configuration
                    ),
                    canSaveEpisode: downloadSourceIdentity != nil,
                    isSavingEpisode: downloadModel.isActive,
                    onSaveEpisode: { downloadModel.save(from: session) },
                    onRequestClose: requestClose,
                    onToggleAlwaysOnTop: { alwaysOnTop.toggle() },
                    onToggleCompact: { windowMode.enterCompact() }
                )
                // Match videoLayer: extend under the (transparent) title bar so
                // the top gradient hugs the window edge instead of leaving a
                // bright video strip above it.
                .ignoresSafeArea()
            }

            if session.isPreparing || session.engine.isBuffering {
                ProgressView()
                    .controlSize(.large)
                    .tint(.white)
            }
        }
        .environment(\.subtitlesAssembly, subtitlesAssembly)
        .environment(translations)
        .modifier(TranslationPrompts(playback: translations, auth: auth, onSignOut: requestClose))
        .task(id: translations.catalog.includesAnime365 ? session.currentEpisode : nil) {
            await translations.catalog.load(session.currentEpisode)
        }
        .onChange(of: translations.catalog.availableEpisodes, initial: true) { _, episodes in
            session.updateAvailableEpisodes(episodes)
        }
        .playerShortcuts(
            session: session,
            onSeekFeedback: showSeekFeedback(target:delta:),
            dismiss: requestClose,
            isCompact: windowMode.isCompact
        )
        .background(
            PlayerHostWindowObserver(
                onWindow: { window in
                    session.engine.setHostWindow(window)
                    syncWindowLevel()
                },
                onKeyStatus: { playerWindowIsKey = $0 }
            )
        )
        .onChange(of: alwaysOnTop) { _, _ in
            syncWindowLevel()
        }
        .onChange(of: windowMode.isCompact) { _, _ in
            syncWindowLevel()
            revealOverlayAndScheduleHide()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didExitFullScreenNotification)) { note in
            // macOS forces .normal level when entering fullscreen and does
            // NOT restore custom levels on exit — reapply the user's choice.
            guard let window = note.object as? NSWindow,
                  window === session.engine.playerHostWindow else { return }
            syncWindowLevel()
        }
        .onAppear {
            session.onEpisodeFailure = { [weak catalog = translations] episode, error in
                catalog?.handleEpisodeFailure(episode, error)
            }
            appIsActive = NSApp.isActive
            revealOverlayAndScheduleHide()
            subtitlesCancellable = subtitlesAssembly.store.attach(to: session)
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            appIsActive = true
            attemptAutostartWhenForeground()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in
            appIsActive = false
        }
        .onChange(of: playerWindowIsKey) { _, isKey in
            if isKey {
                attemptAutostartWhenForeground()
            }
        }
        .onChange(of: session.engine.canStartPlayback) { _, ready in
            if ready {
                attemptAutostartWhenForeground()
            }
        }
        .onChange(of: session.engine.isPlaying) { _, isPlaying in
            // Pin only while playing — pausing drops the window back to .normal.
            syncWindowLevel()
            if isPlaying {
                scheduleAutoHideIfNeeded()
            } else {
                cancelAutoHide()
                revealOverlay()
            }
        }
        .onChange(of: session.engine.isBuffering) { _, isBuffering in
            if isBuffering {
                cancelAutoHide()
            } else {
                scheduleAutoHideIfNeeded()
            }
        }
        .onChange(of: isOverlayVisible) { _, visible in
            setTrafficLightsVisible(visible)
        }
        .onChange(of: downloadSourceIdentity) { old, new in
            if old != new { downloadModel.reset() }
        }
        .onDisappear {
            downloadModel.reset()
            cancelAutoHide()
            seekFeedbackTask?.cancel()
            seekFeedbackTask = nil
            subtitlesCancellable = nil
            session.onEpisodeFailure = nil
            // Save the position BEFORE stopAndUnload: it zeroes
            // engine.currentTime, and the last seconds watched since the
            // periodic flush would be lost (persistProgress itself refuses to
            // write a zero position over a valid resume point).
            session.saveProgressSnapshot()
            session.engine.stopAndUnload()
        }
        .frame(
            minWidth: windowMode.minimumContentSize.width,
            minHeight: windowMode.minimumContentSize.height
        )
        .onChange(of: autoWatchStatus.failure) { _, failure in
            if failure != nil { revealOverlayAndScheduleHide() }
        }
        .overlay(alignment: .top) {
            VStack(spacing: 8) {
                if !windowMode.isCompact, isOverlayVisible, let failure = autoWatchStatus.failure {
                    AutoWatchSyncBanner(
                        failure: failure,
                        accessibilityPrefix: "player.autoWatch",
                        onRetry: onRetryAutoWatch
                    )
                    .frame(maxWidth: 560)
                    .appTheme(.midnight)
                }
                if downloadModel.phase != .idle {
                    PlayerEpisodeDownloadBanner(model: downloadModel, isCompact: windowMode.isCompact)
                        .frame(maxWidth: 560)
                        .appTheme(.midnight)
                }
            }
            .padding(.top, 56)
            .padding(.horizontal, 20)
        }
        .overlay(alignment: .topTrailing) {
            if !windowMode.isCompact, let seekFeedback {
                PlayerSeekHUD(feedback: seekFeedback)
                    .padding(.top, 88)
                    .padding(.trailing, 28)
                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
                    .appTheme(.midnight)
            }
        }
    }

    /// Background layer: video + tap for pause/play + hover trigger.
    private var videoLayer: some View {
        PlayerContainerView(player: session.engine.player)
            .background(Color.black)
            .ignoresSafeArea()
            .overlay {
                // AVPlayerView handles mouse events before a gesture attached to it can fire.
                Button(action: togglePlayback) {
                    Color.clear.contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .focusable(false)
                .accessibilityLabel("Воспроизведение или пауза")
                .accessibilityIdentifier("player.video.playPause")
            }
            .onHover { hovering in
                guard hovering else { return }
                revealOverlayAndScheduleHide()
            }
            .onContinuousHover { phase in
                if case .active = phase {
                    revealOverlayAndScheduleHide()
                }
            }
    }

    private var downloadSourceIdentity: EpisodeDownloadSource? {
        EpisodeDownloadSource.current(in: session)
    }

    private func togglePlayback() {
        session.engine.playOrPause()
        revealOverlayAndScheduleHide()
    }
}

// MARK: - Window and overlay actions

private extension PlayerView {
    private func requestClose() {
        downloadModel.reset()
        if let onRequestClose {
            // Do not call stopAndUnload before the window closes: windowWillClose
            // invokes saveProgressSnapshot, which needs the live currentTime/duration.
            onRequestClose()
        } else {
            session.engine.stopAndUnload()
            dismiss()
        }
    }

    private func attemptAutostartWhenForeground() {
        guard appIsActive, playerWindowIsKey else { return }
        guard !didInitialAutostart else { return }
        session.engine.tryFulfillPendingAutoplay()
        if session.engine.isPlaying {
            didInitialAutostart = true
            return
        }
        guard session.engine.canStartPlayback else { return }
        session.engine.play()
        didInitialAutostart = true
    }

    private func revealOverlay() {
        withAnimation(.easeInOut(duration: 0.25)) {
            isOverlayVisible = true
        }
    }

    private func revealOverlayAndScheduleHide() {
        revealOverlay()
        scheduleAutoHideIfNeeded()
    }

    private func scheduleAutoHideIfNeeded() {
        cancelAutoHide()
        guard session.engine.isPlaying, !session.engine.isBuffering, !session.isPreparing else { return }
        autoHideTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            guard !Task.isCancelled, session.engine.isPlaying else { return }
            withAnimation(.easeInOut(duration: 0.25)) {
                isOverlayVisible = false
            }
        }
    }

    private func cancelAutoHide() {
        autoHideTask?.cancel()
        autoHideTask = nil
    }

    /// Pin the player window above other apps — but only while it is actually
    /// playing. `player.alwaysOnTop` expresses intent; pausing drops the window
    /// back to `.normal` so an idle player stops covering other apps.
    /// Uses `.floating` (not `.modalPanel` / `.popUpMenu`) so the window can
    /// still be moved, resized, focus other windows, and enter fullscreen.
    private func syncWindowLevel() {
        windowMode.syncWindowLevel(alwaysOnTop: alwaysOnTop, isPlaying: session.engine.isPlaying)
    }

    /// In cinema mode the traffic-light buttons float over the video. Fade them
    /// in/out together with the overlay so they don't sit on top of the picture
    /// during playback.
    private func setTrafficLightsVisible(_ visible: Bool) {
        guard let window = session.engine.playerHostWindow else { return }
        let buttons = [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton]
            .compactMap { window.standardWindowButton($0) }
        guard !buttons.isEmpty else { return }
        if visible {
            buttons.forEach { $0.isHidden = false }
        }
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.25
            buttons.forEach { $0.animator().alphaValue = visible ? 1 : 0 }
        }, completionHandler: {
            // Hide (not just alpha 0) so an invisible close button can't be
            // clicked. Guard against a reveal that interrupted this fade-out:
            // if a later show set alphaValue back to 1, leave them interactive.
            buttons.forEach { if $0.alphaValue == 0 { $0.isHidden = true } }
        })
    }
}

private extension PlayerView {
    func showSeekFeedback(target: Double, delta: Double) {
        seekFeedbackTask?.cancel()
        withAnimation(.easeInOut(duration: 0.12)) {
            seekFeedback = PlayerSeekFeedback(target: target, delta: delta)
        }
        seekFeedbackTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(.easeInOut(duration: 0.2)) {
                seekFeedback = nil
            }
            seekFeedbackTask = nil
        }
    }
}

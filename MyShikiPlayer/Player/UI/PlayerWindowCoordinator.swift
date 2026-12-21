//
//  PlayerWindowCoordinator.swift
//  MyShikiPlayer
//

import AppKit
import Combine
import SwiftUI

@MainActor
final class PlayerWindowCoordinator: NSObject {
    private var playerWindow: NSWindow?
    private var windowMode: PlayerWindowModeController?
    private var currentSession: PlaybackSession?
    private var onClose: (() -> Void)?
    private var sessionObserver: AnyCancellable?
    private var downloadModel: PlayerEpisodeDownloadModel?

    /// Opens the player. `windowWillClose` drops `playerWindow`, so every open
    /// after a close builds a fresh NSWindow — the reuse branch below only
    /// covers picking another episode / title while the window is still up
    /// (the SwiftUI root view is swapped in place, so PlayerView is updated,
    /// not re-created).
    func open(
        session: PlaybackSession,
        catalog: TranslationCatalog,
        auth: ShikimoriAuthController,
        autoWatch: (status: AutoWatchSyncStatus, retry: () -> Void),
        downloadModel: PlayerEpisodeDownloadModel? = nil,
        onClose: @escaping () -> Void
    ) {
        if playerWindow != nil && (currentSession !== session || windowMode == nil) {
            closeWindow()
        }

        self.onClose = onClose
        self.downloadModel = downloadModel
        currentSession = session
        let mode = windowMode ?? PlayerWindowModeController()
        windowMode = mode
        let rootView = PlayerView(
            session: session, catalog: catalog, auth: auth,
            autoWatchStatus: autoWatch.status, onRetryAutoWatch: autoWatch.retry,
            onRequestClose: { [weak self] in self?.closeWindow() },
            windowMode: mode,
            downloadModel: downloadModel
        )

        let window: NSWindow
        if let playerWindow {
            window = playerWindow
            let hosting = playerWindow.contentViewController as? NSHostingController<PlayerView>
            hosting?.rootView = rootView
        } else {
            window = makeWindow(rootView: rootView, mode: mode)
            playerWindow = window
        }

        bindWindowTitle(to: session)
        window.title = makeWindowTitle(for: session)
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func makeWindow(rootView: PlayerView, mode: PlayerWindowModeController) -> NSWindow {
        let hosting = NSHostingController(rootView: rootView)

        let window = NSWindow(contentViewController: hosting)
        window.minSize = PlayerWindowModeController.normalMinSize
        window.setContentSize(NSSize(width: 1280, height: 800))
        window.styleMask.insert(.resizable)
        window.styleMask.insert(.miniaturizable)
        window.styleMask.insert(.closable)
        // Cinema look: video fills under the title bar so there is no grey /
        // accent strip at the top. Traffic-light buttons keep floating over the
        // video; the overlay draws its own back/pin controls and title.
        window.styleMask.insert(.fullSizeContentView)
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        // The coordinator holds the window strongly, so AppKit must not release
        // it on close as well — that is an over-release under ARC, not a reuse
        // mechanism. The reference is dropped in `windowWillClose`.
        window.isReleasedWhenClosed = false
        window.delegate = self
        mode.attach(to: window)
        window.center()

        return window
    }

    private func closeWindow() {
        playerWindow?.close()
    }
}

extension PlayerWindowCoordinator: NSWindowDelegate {
    func windowWillClose(_ notification: Notification) {
        if let window = notification.object as? NSWindow {
            windowMode?.detach(from: window)
        }
        downloadModel?.reset()
        downloadModel = nil
        currentSession?.closePlayback()
        onClose?()
        sessionObserver?.cancel()
        sessionObserver = nil
        windowMode = nil
        playerWindow = nil
        currentSession = nil
    }
}

private extension PlayerWindowCoordinator {
    func bindWindowTitle(to session: PlaybackSession) {
        sessionObserver?.cancel()
        sessionObserver = session.$selectedSource
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self, let playerWindow = self.playerWindow else { return }
                playerWindow.title = self.makeWindowTitle(for: session)
            }
    }

    func makeWindowTitle(for session: PlaybackSession) -> String {
        if let selectedSource = session.selectedSource {
            return "\(selectedSource.title) - серия \(selectedSource.episode)"
        }
        return "Плеер"
    }
}

import Combine
import Foundation

extension PlaybackSession {
    func observeEngine() -> Set<AnyCancellable> {
        var cancellables = Set<AnyCancellable>()
        engine.$canStartPlayback
            .sink { [weak self] ready in
                if ready { self?.confirmTranslation() }
            }
            .store(in: &cancellables)
        engine.$lastLoadError
            .compactMap { $0 }
            .sink { [weak self] error in
                self?.handleEngineLoadFailure(error)
            }
            .store(in: &cancellables)
        engine.$currentTime
            .sink { [weak self] time in
                guard let self else { return }
                // `@Published` publishes in `willSet`, so `engine.currentTime`
                // still holds the PREVIOUS tick inside this closure. Every
                // handler here takes the value the publisher carries instead —
                // reading the property made the auto-skip see the old episode's
                // end position while the ranges were already the new one's.
                self.maybeTriggerPrefetch(now: time)
                self.maybeAutoSkipSection(now: time)
                self.persistProgressIfDue(position: time, duration: self.engine.duration)
            }
            .store(in: &cancellables)

        return cancellables
    }

    func loadSelectedSource(autoPlay: Bool) {
        guard let source = selectedSource else { return }
        if source.provider == .anime365, loadedEpisode == source.episode, engine.lastLoadError != nil {
            retryCurrentSource()
            return
        }

        load(source, autoPlay: autoPlay)
    }

    func load(_ source: MediaSource, autoPlay: Bool) {
        let position = beginLoading(source)
        engine.load(url: source.streamURL, autoPlay: autoPlay)
        if position > 1 {
            engine.seek(seconds: position)
            return
        }

        // Resume: if the last saved position for the title belongs to this same
        // episode — continue from it. The seek is queued in pendingSeekSeconds
        // inside the engine and applied automatically after readyToPlay.
        if let id = currentShikimoriId,
           let seconds = resumeCoordinator.resumeSeconds(shikimoriId: id, episode: currentEpisode),
           seconds > 1 {
            engine.seek(seconds: seconds)
            NetworkLogStore.shared.logUIEvent(
                "watch_resume shikimori_id=\(id) episode=\(currentEpisode) seconds=\(Int(seconds))"
            )
        }
        diagnostics.log("loaded \(source.provider.rawValue) \(source.qualityLabel)")
    }

    /// Increasing delay between consecutive retries of the same source. With
    /// a deterministic-fail URL (e.g. expired CDN signature) the original
    /// no-backoff loop was hammering the player engine ~30× per second,
    /// pinning a CPU core for the maxLoadRetries window. 200ms / 500ms is
    /// long enough to let the engine's own state settle and short enough
    /// not to feel like a stall to the user.
    private static let loadRetryBackoffNanos: [UInt64] = [200_000_000, 500_000_000]

    private func handleEngineLoadFailure(_ message: String) {
        diagnostics.log("engine load failure: \(message)")
        if selectedSource?.provider == .anime365 {
            reportStreamFailure(message)
            showHint("Видео недоступно. Для повторной загрузки выберите качество.")
            return
        }

        if let current = selectedSource, let loadRetryCount = nextRetry(limit: Self.loadRetryBackoffNanos.count) {
            diagnostics.log("retry \(loadRetryCount) for \(current.provider.rawValue) \(current.qualityLabel)")
            let delay = Self.loadRetryBackoffNanos[loadRetryCount - 1]
            let retryURL = current.streamURL
            let attempt = generation
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: delay)
                guard let self else { return }
                // Source may have been swapped while we were sleeping (user
                // picked another studio). Skip the retry in that case so we
                // don't load a URL the user already moved past.
                guard attempt == self.generation, self.selectedSource?.streamURL == retryURL else { return }
                self.engine.load(url: retryURL, autoPlay: true)
            }
            return
        }
        if let current = selectedSource,
           let idx = availableSources.firstIndex(of: current),
           idx + 1 < availableSources.count {
            let fallback = availableSources[idx + 1]
            applySource(fallback)
            diagnostics.log("switching to fallback \(fallback.provider.rawValue) \(fallback.qualityLabel)")
            engine.load(url: fallback.streamURL, autoPlay: true)
            return
        }
        reportStreamFailure(message)
    }
}

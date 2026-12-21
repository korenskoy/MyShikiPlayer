import Foundation

extension PlaybackSession {
    func selectNextSourceAndLoad() {
        guard let current = selectedSource,
              let idx = availableSources.firstIndex(of: current),
              idx + 1 < availableSources.count else { return }
        let next = availableSources[idx + 1]
        applySource(next)
        load(next, autoPlay: true)
        diagnostics.log("fallback next source \(next.provider.rawValue) \(next.qualityLabel)")
    }

    func retryCurrentSource() {
        guard let current = selectedSource else { return }
        if current.provider == .anime365 {
            let attempt = generation
            Task { [weak self] in
                guard let self, self.generation == attempt else { return }
                await self.reloadCurrentTranslation()
            }
            return
        }

        load(current, autoPlay: true)
        diagnostics.log("retry current source \(current.provider.rawValue) \(current.qualityLabel)")
    }

    func selectPreviousEpisodeAndLoad() async {
        guard currentEpisode > 1 else { return }
        let targetEpisode = currentEpisode - 1
        await selectEpisodeAndLoad(targetEpisode)
    }

    func selectNextEpisodeAndLoad() async {
        let targetEpisode = currentEpisode + 1
        // Guard against direct calls bypassing canSelectNextEpisode
        // (shortcuts, callbacks): do not try to resolve a non-existent
        // episode — providers would only return noStreamFound anyway.
        if !availableEpisodes.isEmpty, !availableEpisodes.contains(targetEpisode) { return }
        await selectEpisodeAndLoad(targetEpisode)
    }

    @discardableResult
    func ensureSelectedSource() -> Bool {
        if let selectedSource,
           availableSources.contains(where: { $0.streamURL == selectedSource.streamURL }) {
            NetworkLogStore.shared.logUIEvent("watch_ensure_selected keep quality=\(selectedSource.qualityLabel)")
            return true
        }
        guard let first = availableSources.first else { return false }
        applySource(first)
        NetworkLogStore.shared.logUIEvent("watch_ensure_selected auto quality=\(first.qualityLabel)")
        return true
    }

    var canSelectPreviousEpisode: Bool {
        currentEpisode > 1 && currentShikimoriId != nil && !isPreparing
    }

    var canSelectNextEpisode: Bool {
        guard currentShikimoriId != nil, !isPreparing else { return false }
        // If the episode list has not arrived yet — optimistically allow it
        // (like prefetch does). Otherwise strictly check that the next one exists.
        if availableEpisodes.isEmpty { return true }
        return availableEpisodes.contains(currentEpisode + 1)
    }

    func selectEpisodeAndLoad(_ episode: Int) async {
        let normalized = max(1, episode)
        guard normalized != currentEpisode else { return }
        await resolveAndLoad(episode: normalized)
    }

    func reloadCurrentTranslation() async {
        guard !isPreparing, selectedSource != nil else { return }
        await resolveAndLoad(episode: currentEpisode)
    }

    func resolvedTitleRomaji(incoming: String, sameTitle: Bool) -> String? {
        let trimmed = incoming.trimmingCharacters(in: .whitespacesAndNewlines)
        if sameTitle, trimmed.isEmpty { return currentTitleRomaji }
        return trimmed.isEmpty ? nil : trimmed
    }

    private func resolveAndLoad(episode: Int) async {
        guard let shikimoriId = currentShikimoriId else { return }
        let title = selectedSource?.title ?? "Плеер"
        let attempt = generation + 1
        guard await prepare(
            shikimoriId: shikimoriId,
            title: title,
            titleRomaji: currentTitleRomaji ?? "",
            episode: episode,
            preferredTranslationId: preferredTranslationId
        ) else {
            guard generation == attempt, !Task.isCancelled, let lastError else { return }
            if let onEpisodeFailure {
                onEpisodeFailure(episode, lastError)
            } else {
                showHint(lastError.localizedDescription)
            }
            return
        }

        if let selectedSource { load(selectedSource, autoPlay: true) }
    }
}

// MARK: - Prefetch (N+1)

extension PlaybackSession {
    /// Forwards the engine tick into PrefetchCoordinator with all the context
    /// it needs. Once the current episode is watched past the trigger ratio,
    /// the coordinator kicks off a background resolve of N+1.
    func maybeTriggerPrefetch(now: Double) {
        guard !isPreparing, selectedSource?.provider == .kodik else { return }
        prefetchCoordinator.evaluateTick(
            currentShikimoriId: currentShikimoriId,
            currentEpisode: currentEpisode,
            playback: (now, engine.duration),
            availableEpisodes: availableEpisodes,
            preferredTranslationId: preferredTranslationId,
            provider: pinnedAdapter?.provider
        )
    }

    /// Direct entry point used by tests / explicit callers — bypasses the
    /// trigger heuristic and asks the coordinator to resolve an episode now.
    func prefetchEpisode(_ episode: Int) async {
        guard selectedSource?.provider == .kodik, let shikimoriId = currentShikimoriId else { return }
        await prefetchCoordinator.prefetchEpisode(
            episode,
            shikimoriId: shikimoriId,
            preferredTranslationId: preferredTranslationId,
            provider: pinnedAdapter?.provider
        )
    }
}

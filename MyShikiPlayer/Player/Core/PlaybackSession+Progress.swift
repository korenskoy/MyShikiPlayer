import Foundation

extension PlaybackSession {
    /// Immediate flush of the live position. Called when the player window
    /// closes; regular playback is covered by `persistProgressIfDue`.
    func saveProgressSnapshot() {
        guard engine.currentTime != resumeCoordinator.lastSavedPosition else { return }
        persistProgress(position: engine.currentTime, duration: engine.duration)
    }

    /// Throttled flush driven by the engine clock, so a crash or force-quit
    /// mid-episode costs at most `progressSaveInterval` of progress instead of
    /// the whole session.
    ///
    /// Internal rather than private because tests cannot fake the engine clock:
    /// `PlayerEngine.currentTime` is `private(set)` and only a live AVPlayer
    /// moves it.
    func persistProgressIfDue(position: Double, duration: Double) {
        guard duration > 0, position > 1 else { return }
        guard !isPreparing else { return }
        // Paused or stalled playback keeps the same position; rewriting an
        // identical record buys nothing.
        guard resumeCoordinator.shouldSave(position: position, at: now(), interval: progressSaveInterval) else { return }

        persistProgress(position: position, duration: duration)
    }

    /// Single writer for playback progress: resume cache, history feed and the
    /// watched report. Position and duration are parameters because the
    /// periodic path receives them from the publisher, not from the engine.
    private func persistProgress(position: Double, duration: Double) {
        guard let id = currentShikimoriId else { return }
        // `stopAndUnload` zeroes the engine clock, and PlayerView.onDisappear
        // fires after windowWillClose already saved — without this guard the
        // second pass would overwrite a valid resume point with 0.
        guard duration > 0, position > 1 else { return }
        resumeCoordinator.lastSavedPosition = position
        // Past the threshold `markCompleted` drops the resume point on purpose.
        // Writing the position again on the next tick would resurrect it and
        // make reopening the episode jump straight to the credits.
        if !resumeCoordinator.wasReported(currentEpisode) {
            resumeCoordinator.recordProgress(
                shikimoriId: id,
                episode: currentEpisode,
                title: selectedSource?.title ?? "",
                titleRomaji: currentTitleRomaji,
                position: position,
                duration: duration
            )
        }
        reportWatchedIfSufficient(
            episode: currentEpisode,
            position: position,
            duration: duration
        )
    }

    /// If `position / duration >= watchedThreshold` — calls `onEpisodeWatched(episode)` exactly once.
    /// Invoked from every progress flush (periodic tick and player close) and
    /// when switching between episodes (from `selectEpisodeAndLoad`).
    func reportWatchedIfSufficient(episode: Int, position: Double, duration: Double) {
        guard duration > 0, position > 0, episode >= 1 else { return }
        let ratio = position / duration
        guard ratio >= watchedThreshold else { return }
        guard resumeCoordinator.beginReporting(episode) else { return }
        NetworkLogStore.shared.logUIEvent(
            "watch_episode_reported episode=\(episode) ratio=\(String(format: "%.2f", ratio))"
        )
        if let id = currentShikimoriId {
            resumeCoordinator.markCompleted(
                shikimoriId: id,
                episode: episode,
                title: selectedSource?.title ?? "",
                titleRomaji: currentTitleRomaji,
                position: position,
                duration: duration
            )
        }
        onEpisodeWatched?(episode)
    }
}

//
//  ResumeCoordinator.swift
//  MyShikiPlayer
//
//  Owns persistence of playback progress: `WatchProgressStore` for the
//  resume-position cache and `WatchHistoryStore` for the user-facing
//  history feed. PlaybackSession delegates to it so the facade stays
//  focused on state and orchestration.
//
//  Phase 4 split. Public surface intentionally tiny — anything that
//  needs to mutate engine / @Published state stays in PlaybackSession.
//

import Foundation

@MainActor
final class ResumeCoordinator {
    let progressStore: WatchProgressStore
    private let historyStore: WatchHistoryStore
    private var lastProgressSaveAt: Date?
    var lastSavedPosition: Double?
    private var reportedWatchedEpisodes: Set<Int> = []

    func shouldSave(position: Double, at timestamp: Date, interval: TimeInterval) -> Bool {
        if let lastSavedPosition, abs(position - lastSavedPosition) < 0.5 { return false }
        if let lastProgressSaveAt, timestamp.timeIntervalSince(lastProgressSaveAt) < interval { return false }

        lastProgressSaveAt = timestamp
        return true
    }

    func resetProgressSaveThrottle() {
        lastProgressSaveAt = nil
        lastSavedPosition = nil
    }

    func wasReported(_ episode: Int) -> Bool {
        reportedWatchedEpisodes.contains(episode)
    }

    func beginReporting(_ episode: Int) -> Bool {
        reportedWatchedEpisodes.insert(episode).inserted
    }

    func resetWatchedEpisodes() {
        reportedWatchedEpisodes.removeAll()
    }

    init(
        progressStore: WatchProgressStore,
        historyStore: WatchHistoryStore? = nil
    ) {
        self.progressStore = progressStore
        self.historyStore = historyStore ?? .shared
    }

    /// Returns the saved resume position for the given title+episode, if any.
    /// Callers (PlaybackSession.loadSelectedSource) check it after `load(url:)`
    /// and feed the engine via `engine.seek(seconds:)`.
    func resumeSeconds(shikimoriId: Int, episode: Int) -> TimeInterval? {
        progressStore.resumeSeconds(shikimoriId: shikimoriId, episode: episode)
    }

    /// Records that the user just opened an episode (used by the history
    /// feed to surface "watch in progress" entries even before any
    /// position update).
    func recordStarted(shikimoriId: Int, episode: Int, title: String, titleRomaji: String? = nil) {
        historyStore.record(
            .started,
            shikimoriId: shikimoriId,
            episode: episode,
            title: title,
            titleRomaji: titleRomaji,
            playback: (0, 0)
        )
    }

    /// Persists the live position both to the resume cache and the history
    /// feed. Called from PlaybackSession on the throttled playback tick
    /// (`persistProgressIfDue`, every ~15s) and once more on player close.
    /// The history store applies a second, coarser throttle of its own.
    func recordProgress(
        shikimoriId: Int,
        episode: Int,
        title: String,
        titleRomaji: String? = nil,
        position: Double,
        duration: Double
    ) {
        progressStore.save(
            shikimoriId: shikimoriId,
            episode: episode,
            seconds: position
        )
        historyStore.record(
            .progress,
            shikimoriId: shikimoriId,
            episode: episode,
            title: title,
            titleRomaji: titleRomaji,
            playback: (position, duration)
        )
    }

    /// Saves only the resume position (without touching the history feed).
    /// Used during episode-jumps where the leaving episode's position must
    /// survive even though the user did not "watch" it.
    func saveResumePoint(
        shikimoriId: Int,
        episode: Int,
        position: Double
    ) {
        guard position > 1 else { return }
        progressStore.save(
            shikimoriId: shikimoriId,
            episode: episode,
            seconds: position
        )
    }

    /// Marks the episode as completed in the history feed and clears the
    /// resume cache so reopening the episode starts from the beginning
    /// (otherwise it would resume at ~90% and skip the intro).
    func markCompleted(
        shikimoriId: Int,
        episode: Int,
        title: String,
        titleRomaji: String? = nil,
        position: Double,
        duration: Double
    ) {
        historyStore.record(
            .completed,
            shikimoriId: shikimoriId,
            episode: episode,
            title: title,
            titleRomaji: titleRomaji,
            playback: (position, duration)
        )
        progressStore.clearIfMatches(shikimoriId: shikimoriId, episode: episode)
    }
}

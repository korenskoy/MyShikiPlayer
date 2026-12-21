import Combine
import Foundation

@MainActor
final class PlaybackAutoSkip {
    private var fired = Set<PlayerSegmentKind>()
    private var observer: AnyCancellable?
    private(set) var enabled = UserDefaults.standard.bool(forKey: SettingsKeys.autoSkipChapters)

    init() {
        observer = NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification, object: UserDefaults.standard)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.enabled = UserDefaults.standard.bool(forKey: SettingsKeys.autoSkipChapters)
            }
    }

    func reset() {
        fired.removeAll()
    }

    func shouldSkip(_ kind: PlayerSegmentKind, range: ClosedRange<Double>, now: Double) -> Bool {
        guard now >= range.lowerBound, now <= max(range.upperBound - 0.5, range.lowerBound) else { return false }

        return fired.insert(kind).inserted
    }
}

extension PlaybackSession {
    var currentOpeningRangeSeconds: ClosedRange<Double>? {
        selectedSource?.openingRangeSeconds
    }

    var currentEndingRangeSeconds: ClosedRange<Double>? {
        selectedSource?.endingRangeSeconds
    }

    /// Periodic-tick handler that fires from the same `engine.$currentTime`
    /// publisher used by prefetch. When the user has enabled the toggle in
    /// Settings, jumps to the end of the active opening / ending range exactly
    /// once per episode per kind. Manual rewinds back into an already-skipped
    /// range will not trigger another skip.
    @discardableResult
    func maybeAutoSkipSection(now: Double) -> Bool {
        guard autoSkip.enabled, !isPreparing else { return false }
        // Nothing may be skipped while the engine is between items: the ranges
        // already describe the incoming episode, and a seek issued now would be
        // queued and applied to it once it becomes ready.
        guard engine.canStartPlayback else { return false }
        guard now.isFinite, now >= 0 else { return false }
        let duration = engine.duration
        guard duration > 0 else { return false }
        let episode = currentEpisode
        // Opening first — both ranges should never overlap in practice but if
        // they do, opening wins (matches the manual-skip button precedence).
        if let opening = currentOpeningRangeSeconds,
           autoSkip.shouldSkip(.opening, range: opening, now: now) {
            performAutoSkip(toUpperBoundOf: opening, from: now, kind: .opening, episode: episode)
            return true
        }
        if let ending = currentEndingRangeSeconds,
           autoSkip.shouldSkip(.ending, range: ending, now: now) {
            performAutoSkip(toUpperBoundOf: ending, from: now, kind: .ending, episode: episode)
            return true
        }
        return false
    }

    private func performAutoSkip(
        toUpperBoundOf range: ClosedRange<Double>,
        from position: Double,
        kind: PlayerSegmentKind,
        episode: Int
    ) {
        let target = min(range.upperBound, max(engine.duration - 1, 0))
        engine.seek(seconds: target)
        NetworkLogStore.shared.logUIEvent(
            "watch_auto_skip kind=\(kind.rawValue) episode=\(episode)"
            + " from=\(Int(position)) to=\(Int(target))"
        )
    }
}

//
//  PrefetchCoordinator.swift
//  MyShikiPlayer
//
//  Background pre-resolve of the next episode's streams. Once the user
//  has watched `triggerRatio` of the current episode, we kick off a
//  resolve of N+1 so a tap on it (or auto-advance) is instant.
//
//  Owns its own Task / cancellation / per-episode dedup. PlaybackSession
//  hands it everything it needs through `prepareForNewTitle` /
//  `evaluateTick` and consumes prefetched streams via `take(forEpisode:)`.
//
//  Phase 4 split. Behaviour preserved 1:1 — the original logic moved
//  here, the facade only wires it up.
//

import Foundation

@MainActor
final class PrefetchCoordinator {
    struct PrefetchedEpisode {
        let sources: [PlaybackSession.MediaSource]
        let request: SourceResolutionRequest

        func matches(_ other: SourceResolutionRequest) -> Bool {
            request.shikimoriId == other.shikimoriId && request.provider == other.provider
                && request.preferredTranslationId == other.preferredTranslationId
        }
    }

    private let sourceRegistry: SourceRegistry
    private let diagnostics: PlayerDiagnostics
    /// Watched-ratio after which prefetch of N+1 kicks in.
    private let triggerRatio: Double

    /// Ready `MediaSource`s for episodes resolved ahead of time.
    /// Key is the episode number. When the user actually switches
    /// to that episode, `take(forEpisode:)` removes & returns the entry.
    private var prefetchedSources: [Int: PrefetchedEpisode] = [:]
    /// Episode for which prefetch already started (or finished) — so the
    /// timer observer does not spawn parallel tasks on every tick.
    private var prefetchTriggeredForEpisode: Int?
    private var prefetchTask: Task<Void, Never>?

    init(
        sourceRegistry: SourceRegistry,
        diagnostics: PlayerDiagnostics,
        triggerRatio: Double = 0.7
    ) {
        self.sourceRegistry = sourceRegistry
        self.diagnostics = diagnostics
        self.triggerRatio = triggerRatio
    }

    // MARK: - Lifecycle

    /// Reset everything when the user opens a different title — old prefetches
    /// belong to a different shikimoriId and would never be consumed.
    func resetForNewTitle() {
        prefetchedSources.removeAll()
        prefetchTask?.cancel()
        prefetchTask = nil
        prefetchTriggeredForEpisode = nil
    }

    /// Called from `prepare` — the next episode starts fresh, so the
    /// trigger flag for the previous one no longer applies.
    func resetTriggerFlag() {
        prefetchTriggeredForEpisode = nil
    }

    /// Pull the prefetched entry for the episode (if any) and remove it from
    /// the cache. Returns nil if nothing was prefetched.
    func take(for request: SourceResolutionRequest) -> PrefetchedEpisode? {
        guard let entry = prefetchedSources.removeValue(forKey: request.episode), entry.matches(request) else { return nil }
        return entry
    }

    // MARK: - Trigger

    /// Inspect the current playback position and, if past `triggerRatio` of
    /// the running episode, kick off background prefetch of N+1.
    func evaluateTick(
        currentShikimoriId: Int?,
        currentEpisode: Int,
        position: Double,
        duration: Double,
        availableEpisodes: [Int],
        title: String,
        preferredTranslationId: Int?,
        provider: SourceProvider? = nil
    ) {
        guard provider == nil || provider == .kodik, sourceRegistry.adapters[.kodik] != nil else { return }
        guard prefetchTriggeredForEpisode != currentEpisode else { return }
        guard let shikimoriId = currentShikimoriId else { return }
        guard duration > 0 else { return }
        guard position / duration >= triggerRatio else { return }
        let nextEpisode = currentEpisode + 1
        // Skip prefetch if the episode is not present in the catalog at all.
        if !availableEpisodes.isEmpty, !availableEpisodes.contains(nextEpisode) { return }
        prefetchTriggeredForEpisode = currentEpisode
        prefetchTask?.cancel()
        prefetchTask = Task { [weak self] in
            await self?.prefetchEpisode(
                nextEpisode,
                shikimoriId: shikimoriId,
                title: title,
                preferredTranslationId: preferredTranslationId,
                provider: provider
            )
        }
    }

    // MARK: - Internal

    func prefetchEpisode(
        _ episode: Int,
        shikimoriId: Int,
        title: String,
        preferredTranslationId: Int?,
        provider: SourceProvider? = nil
    ) async {
        guard provider == nil || provider == .kodik, sourceRegistry.adapters[.kodik] != nil else { return }
        let request = SourceResolutionRequest(
            shikimoriId: shikimoriId,
            episode: episode,
            preferredTranslationId: preferredTranslationId,
            provider: provider
        )
        if prefetchedSources[episode]?.matches(request) == true { return }

        NetworkLogStore.shared.logUIEvent("watch_prefetch_start episode=\(episode)")
        let result: SourceResolutionResult
        do {
            result = try await sourceRegistry.resolve(provider: .kodik, request: request)
        } catch {
            diagnostics.log("prefetch ep=\(episode) failed: \(error.localizedDescription)")
            return
        }

        let loaded = result.streams.map {
            PlaybackSession.MediaSource(stream: $0, provider: .kodik, episode: episode, title: title)
        }
        if Task.isCancelled { return }
        guard !loaded.isEmpty else {
            NetworkLogStore.shared.logUIEvent("watch_prefetch_empty episode=\(episode)")
            return
        }
        prefetchedSources[episode] = PrefetchedEpisode(sources: loaded, request: request)
        NetworkLogStore.shared.logUIEvent(
            "watch_prefetch_done episode=\(episode) sources=\(loaded.count)"
        )
    }
}

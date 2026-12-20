//
//  PlaybackSession.swift
//  MyShikiPlayer
//
//  Facade for one playback "session": current title + episode, the engine,
//  and the selected source. Heavy lifting is delegated to coordinators:
//
//  - PrefetchCoordinator     — background pre-resolve of N+1.
//  - ResumeCoordinator       — WatchProgressStore + WatchHistoryStore I/O.
//  - StreamSelector          — pure helpers for picking among MediaSources.
//
import Foundation
import Combine

@MainActor
final class PlaybackSession: ObservableObject {
    struct MediaSource: Identifiable, Hashable {
        let provider: SourceProvider
        let streamURL: URL
        /// Pure quality: "720p", "480p". No studio prefixes.
        let qualityLabel: String
        /// Dub studio name (if the source provides it). Used as the DUB label.
        let studioLabel: String?
        /// Studio identifier on the source side (Kodik translation.id, etc.).
        let studioId: Int?
        let openingRangeSeconds: ClosedRange<Double>?
        let endingRangeSeconds: ClosedRange<Double>?
        let episode: Int
        let title: String
        var anime365Subtitle: SubtitleTrack?

        /// Identity is content-derived so SwiftUI's diff doesn't treat every
        /// remap of `availableSources` as "row inserted" — that was firing
        /// the picker's animation on every `prepare`. Stream URL alone is
        /// almost unique; the provider prefix protects against the rare case
        /// where two adapters resolve to the same CDN edge.
        var id: String { "\(provider.rawValue)#\(streamURL.absoluteString)" }
    }

    @Published private(set) var availableSources: [MediaSource] = []
    @Published private(set) var selectedSource: MediaSource?
    @Published private(set) var lastError: PlayerError?
    @Published var isPreparing = false
    /// Short notice shown when playback fell back from the primary source to
    /// a backup adapter. Auto-clears after `fallbackHintAutoDismissSeconds`.
    /// Read by the player overlay; never set from a SwiftUI body
    /// (see feedback_no_side_effects_in_body).
    @Published private(set) var fallbackHint: String?
    /// Full list of episodes for the title, propagated from Details. An empty array
    /// means the data is not loaded yet (UI should provide its own fallback).
    @Published private(set) var availableEpisodes: [Int] = []

    private var switchingTranslation = false
    private var resolution: Task<ResolutionOutcome, Never>?
    let videoClient = ShikicinemaClient()
    let engine = PlayerEngine()
    let diagnostics = PlayerDiagnostics()
    /// Exposed for callers that read the persisted resume position directly
    /// (kept for source compatibility with pre-Phase-4 code).
    var progressStore: WatchProgressStore { resumeCoordinator.progressStore }

    private let sourceRegistry: SourceRegistry
    private var pinnedAdapter: SourceAdapter?
    private var pendingTranslation: TranslationOption?
    var onTranslationChange: ((TranslationOption) -> Void)?
    var onEpisodeFailure: ((Int, PlayerError) -> Void)?
    private let resumeCoordinator: ResumeCoordinator
    private let prefetchCoordinator: PrefetchCoordinator
    private var cancellables: Set<AnyCancellable> = []
    private var loadRetryCount = 0
    private(set) var generation = 0
    private var loadedEpisode: Int?
    private let maxLoadRetries = 2
    /// How long the fallback banner stays visible before fading out.
    /// 3.5s matches the UI rule of brief, calm hints (feedback_ui_stability).
    private let fallbackHintAutoDismissSeconds: UInt64 = 3_500_000_000
    private var fallbackHintDismissTask: Task<Void, Never>?
    @Published private(set) var currentShikimoriId: Int?
    @Published private(set) var currentEpisode: Int = 1
    private var currentTitleRomaji: String?
    @Published private(set) var preferredTranslationId: Int?
    /// Explicit manual quality choice for this title/session. Distinct from
    /// `selectedSource?.qualityLabel`, which may be a temporary fallback.
    private(set) var preferredQualityLabel: String?

    /// Called before loading another episode: leaving episode, position and duration for progress sync.
    var onBeforeEpisodeChange: ((_ leavingEpisode: Int, _ position: Double, _ duration: Double) -> Void)?

    /// Called when an episode is considered "watched" (progress >= `watchedThreshold`)
    /// — exactly once per viewing session of that episode. The receiver is
    /// responsible for reporting it to Shikimori (PATCH user_rate.episodes).
    var onEpisodeWatched: ((_ episode: Int) -> Void)?

    /// Watched ratio after which an episode is considered "watched". 0.85 is the
    /// standard (skips ending + credits). Tunable by tests / future UI.
    var watchedThreshold: Double = 0.85

    /// How often the live position is flushed while playing. The engine clock
    /// ticks ~4x per second, so every tick cannot touch UserDefaults; 15s caps
    /// the worst-case loss after a crash / force-quit at one interval.
    /// Tunable by tests.
    var progressSaveInterval: TimeInterval = 15

    /// Injected so tests can advance time without sleeping.
    private let now: () -> Date
    private var lastProgressSaveAt: Date?
    private var lastSavedPosition: Double?

    /// Idempotency — which episodes were already reported during this session.
    /// Reset by `prepare()` (new title / fresh load).
    private var reportedWatchedEpisodes: Set<Int> = []

    /// (Episode, range kind) pairs for which auto-skip already fired in this
    /// session. Prevents the user from being "trapped" if they manually rewind
    /// back into an opening they already skipped past. Cleared on episode /
    /// source switches via `resetAutoSkipFlags()`.
    private var firedAutoSkips: Set<AutoSkipKey> = []
    private struct AutoSkipKey: Hashable {
        let episode: Int
        let kind: PlayerSegmentKind
    }
    /// Cached mirror of `UserDefaults[SettingsKeys.autoSkipChapters]`. Refreshed
    /// only when UserDefaults actually changes — the auto-skip tick runs ~4x
    /// per second and reading the default each time is wasteful even though
    /// the values are in-process cached.
    private var autoSkipEnabled: Bool = UserDefaults.standard.bool(
        forKey: SettingsKeys.autoSkipChapters
    )

    deinit {
        // Cancel the deferred fallback-hint dismissal so a `Task.sleep`
        // outliving the session can't fire after the owner is gone.
        // `[weak self]` already prevents the write, but the slot would still
        // sit in the scheduler for ~3.5s.
        fallbackHintDismissTask?.cancel()
    }

    init(
        sourceRegistry: SourceRegistry = .live,
        progressStore: WatchProgressStore? = nil,
        historyStore: WatchHistoryStore? = nil,
        now: @escaping () -> Date = Date.init
    ) {
        self.sourceRegistry = sourceRegistry
        self.now = now
        self.resumeCoordinator = ResumeCoordinator(
            progressStore: progressStore ?? WatchProgressStore(),
            historyStore: historyStore ?? .shared
        )
        self.prefetchCoordinator = PrefetchCoordinator(
            sourceRegistry: sourceRegistry,
            diagnostics: diagnostics
        )
        engine.$canStartPlayback
            .sink { [weak self] ready in
                guard ready, let self, let option = self.pendingTranslation,
                      self.switchingTranslation == false,
                      self.loadedEpisode == self.currentEpisode,
                      self.selectedSource?.provider == option.provider,
                      self.selectedSource?.studioId == option.studioId else { return }
                self.pendingTranslation = nil
                self.onTranslationChange?(option)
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
        // Refresh the cached toggle only when UserDefaults actually changes.
        // didChangeNotification fires for any key in the suite — that is fine,
        // it still happens orders of magnitude less often than the playback tick.
        NotificationCenter.default
            .publisher(for: UserDefaults.didChangeNotification, object: UserDefaults.standard)
            .sink { [weak self] _ in
                self?.autoSkipEnabled = UserDefaults.standard.bool(
                    forKey: SettingsKeys.autoSkipChapters
                )
            }
            .store(in: &cancellables)
    }
}

// MARK: - Playback control

extension PlaybackSession {
    @discardableResult
    func prepare(
        shikimoriId: Int,
        title: String,
        titleRomaji: String = "",
        episode: Int = 1,
        preferredTranslationId: Int? = nil,
        availableEpisodes: [Int]? = nil,
        translation: TranslationOption? = nil
    ) async -> Bool {
        guard !Task.isCancelled, switchingTranslation == false else { return false }

        resolution?.cancel()
        generation += 1
        let attempt = generation
        isPreparing = true
        lastError = nil
        defer { if attempt == generation { isPreparing = false } }

        let sameTitle = currentShikimoriId == shikimoriId
        var adapter = sameTitle ? pinnedAdapter : nil
        if let translation {
            adapter = sourceRegistry.adapter(for: translation, shikimoriId: shikimoriId, episode: episode, client: videoClient)
            guard adapter != nil else {
                lastError = .noStreamFound
                return false
            }
        }

        if !sameTitle || translation != nil { prefetchCoordinator.resetForNewTitle() }

        NetworkLogStore.shared.logUIEvent(
            "watch_prepare_start shikimori_id=\(shikimoriId) episode=\(episode)"
            + " preferred_translation=\(preferredTranslationId.map(String.init) ?? "nil")"
        )

        let request = SourceResolutionRequest(
            shikimoriId: shikimoriId,
            episode: episode,
            preferredTranslationId: translation?.studioId ?? preferredTranslationId ?? (adapter != nil ? selectedSource?.studioId : nil),
            provider: adapter?.provider
        )
        let task = Task {
            await resolveOrTakePrefetched(request: request, pinned: adapter, episode: episode, title: title)
        }
        resolution = task
        let outcome = await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
        guard attempt == generation else { return false }
        resolution = nil
        guard !Task.isCancelled else { return false }

        let strictId = translation?.studioId ?? (adapter?.provider == .kodik ? request.preferredTranslationId : nil)
        let loaded = outcome.sources.filter { strictId == nil || $0.studioId == strictId }
        guard let first = loaded.first else {
            if selectedSource == nil {
                currentShikimoriId = shikimoriId
                currentEpisode = episode
                currentTitleRomaji = resolvedTitleRomaji(
                    incoming: titleRomaji, sameTitle: sameTitle
                )
                if !sameTitle { preferredQualityLabel = nil }
            }

            lastError = (outcome.firstError as? PlayerError) ?? .noStreamFound
            NetworkLogStore.shared.logUIEvent("watch_prepare_no_sources")
            return false
        }

        // Keep the outgoing episode live until the replacement has resolved.
        if let selectedSource, !sameTitle || selectedSource.episode != episode {
            onBeforeEpisodeChange?(currentEpisode, engine.currentTime, engine.duration)
            saveProgressSnapshot()
        }

        if !sameTitle {
            reportedWatchedEpisodes.removeAll()
            loadedEpisode = nil
            preferredQualityLabel = nil
        }

        prefetchCoordinator.resetTriggerFlag()
        resetAutoSkipFlags()
        resetProgressSaveThrottle()
        let nextTitleRomaji = resolvedTitleRomaji(incoming: titleRomaji, sameTitle: sameTitle)
        currentShikimoriId = shikimoriId
        currentEpisode = episode
        currentTitleRomaji = nextTitleRomaji
        self.pinnedAdapter = adapter
        if translation != nil || !sameTitle || selectedSource?.episode != episode {
            pendingTranslation = translation
        }
        self.preferredTranslationId = first.provider == .anime365 ? nil : request.preferredTranslationId
        if let availableEpisodes {
            self.availableEpisodes = availableEpisodes
        }

        availableSources = loaded
        NetworkLogStore.shared.logUIEvent(
            "watch_prepare_sources_ready count=\(loaded.count) qualities=[\(loaded.map(\.qualityLabel).joined(separator: ","))]"
        )

        let previous = sameTitle ? selectedSource?.qualityLabel : nil
        let matching = StreamSelector.match(in: loaded, qualityHints: [preferredQualityLabel, previous])
        applySource(matching ?? first)
        if loadedEpisode != episode {
            resumeCoordinator.recordStarted(
                shikimoriId: shikimoriId,
                episode: episode,
                title: title,
                titleRomaji: nextTitleRomaji
            )
        }

        return true
    }

    func select(source: MediaSource, autoLoadPlayerItem: Bool = false) {
        preferredQualityLabel = source.qualityLabel
        applySource(source)
        if autoLoadPlayerItem { loadSelectedSource(autoPlay: false) }
    }

    private func applySource(_ source: MediaSource) {
        // A new source may carry different opening/ending ranges (different
        // studio, different quality). Drop the per-episode auto-skip flags so
        // the new ranges get a fresh chance to fire.
        if selectedSource?.streamURL != source.streamURL {
            resetAutoSkipFlags()
        }
        selectedSource = source
        diagnostics.log("selected \(source.provider.rawValue) \(source.qualityLabel)")
    }

    func loadSelectedSource(autoPlay: Bool) {
        guard let source = selectedSource else { return }
        if source.provider == .anime365, loadedEpisode == source.episode, engine.lastLoadError != nil {
            retryCurrentSource()
            return
        }

        load(source, autoPlay: autoPlay)
    }

    private func load(_ source: MediaSource, autoPlay: Bool) {
        loadRetryCount = 0
        lastError = nil
        let position = loadedEpisode == source.episode ? engine.currentTime : 0
        loadedEpisode = source.episode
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
            lastError = .streamBuildFailed(message)
            showHint("Видео недоступно. Для повторной загрузки выберите качество.")
            return
        }

        if loadRetryCount < maxLoadRetries, let current = selectedSource {
            loadRetryCount += 1
            diagnostics.log("retry \(loadRetryCount)/\(maxLoadRetries) for \(current.provider.rawValue) \(current.qualityLabel)")
            // Index into the backoff table by attempt number, clamped to the
            // last entry — keeps the retry behaviour predictable even if
            // `maxLoadRetries` grows.
            let backoffIdx = min(loadRetryCount - 1, Self.loadRetryBackoffNanos.count - 1)
            let delay = Self.loadRetryBackoffNanos[backoffIdx]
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
            loadRetryCount = 0
            engine.load(url: fallback.streamURL, autoPlay: true)
            return
        }
        lastError = .streamBuildFailed(message)
    }

    /// Immediate flush of the live position. Called when the player window
    /// closes; regular playback is covered by `persistProgressIfDue`.
    func saveProgressSnapshot() {
        guard engine.currentTime != lastSavedPosition else { return }
        persistProgress(position: engine.currentTime, duration: engine.duration)
    }

    func closePlayback() {
        resolution?.cancel()
        resolution = nil
        generation += 1
        switchingTranslation = false
        isPreparing = false
        prefetchCoordinator.resetForNewTitle()
        saveProgressSnapshot()
        engine.stopAndUnload()
        loadedEpisode = nil
        pinnedAdapter = nil
        pendingTranslation = nil
        currentTitleRomaji = nil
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
        if let lastSavedPosition, abs(position - lastSavedPosition) < 0.5 { return }
        let timestamp = now()
        if let lastProgressSaveAt, timestamp.timeIntervalSince(lastProgressSaveAt) < progressSaveInterval { return }
        lastProgressSaveAt = timestamp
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
        lastSavedPosition = position
        // Past the threshold `markCompleted` drops the resume point on purpose.
        // Writing the position again on the next tick would resurrect it and
        // make reopening the episode jump straight to the credits.
        if !reportedWatchedEpisodes.contains(currentEpisode) {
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

    private func resetProgressSaveThrottle() {
        lastProgressSaveAt = nil
        lastSavedPosition = nil
    }

    /// If `position / duration >= watchedThreshold` — calls `onEpisodeWatched(episode)` exactly once.
    /// Invoked from every progress flush (periodic tick and player close) and
    /// when switching between episodes (from `selectEpisodeAndLoad`).
    func reportWatchedIfSufficient(episode: Int, position: Double, duration: Double) {
        guard duration > 0, position > 0, episode >= 1 else { return }
        let ratio = position / duration
        guard ratio >= watchedThreshold else { return }
        guard !reportedWatchedEpisodes.contains(episode) else { return }
        reportedWatchedEpisodes.insert(episode)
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

    var currentOpeningRangeSeconds: ClosedRange<Double>? {
        selectedSource?.openingRangeSeconds
    }

    var currentEndingRangeSeconds: ClosedRange<Double>? {
        selectedSource?.endingRangeSeconds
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

    func updateAvailableEpisodes(_ episodes: [Int]) {
        guard !episodes.isEmpty else { return }

        availableEpisodes = episodes.contains(currentEpisode) ? episodes : (episodes + [currentEpisode]).sorted()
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

    private func resolvedTitleRomaji(incoming: String, sameTitle: Bool) -> String? {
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

// MARK: - Source resolution

extension PlaybackSession {
    fileprivate struct ResolutionOutcome {
        let sources: [MediaSource]
        let firstError: Error?
    }

    fileprivate func resolveOrTakePrefetched(
        request: SourceResolutionRequest,
        pinned: SourceAdapter?,
        episode: Int,
        title: String
    ) async -> ResolutionOutcome {
        // Pre-resolve hit: the episode is already in the prefetch cache —
        // skip network calls. The title is overwritten with the current
        // `title` (the prefetched MediaSource may have been built with an
        // empty title).
        if let prefetched = prefetchCoordinator.take(for: request), !prefetched.sources.isEmpty {
            let sources = prefetched.sources.map { source in
                MediaSource(
                    provider: source.provider,
                    streamURL: source.streamURL,
                    qualityLabel: source.qualityLabel,
                    studioLabel: source.studioLabel,
                    studioId: source.studioId,
                    openingRangeSeconds: source.openingRangeSeconds,
                    endingRangeSeconds: source.endingRangeSeconds,
                    episode: source.episode,
                    title: title,
                    anime365Subtitle: source.anime365Subtitle
                )
            }
            NetworkLogStore.shared.logUIEvent(
                "watch_prepare_prefetch_hit episode=\(episode) sources=\(sources.count)"
            )
            return ResolutionOutcome(sources: sources, firstError: nil)
        }
        return await resolveAcrossProviders(request: request, pinned: pinned, episode: episode, title: title)
    }

    private func resolveAcrossProviders(
        request: SourceResolutionRequest,
        pinned: SourceAdapter?,
        episode: Int,
        title: String
    ) async -> ResolutionOutcome {
        let chain = pinned.map { [$0] } ?? sourceRegistry.availableProviders
            .filter { $0 != .anime365 }.compactMap { sourceRegistry.adapters[$0] }
        guard let primary = chain.first else {
            return ResolutionOutcome(sources: [], firstError: PlayerError.noStreamFound)
        }
        let fallbacks = Array(chain.dropFirst())
        do {
            let outcome = try await sourceRegistry.resolveWithFallback(
                request: request,
                primary: primary,
                fallbacks: fallbacks
            )
            let mapped = outcome.result.streams.map {
                MediaSource(stream: $0, provider: outcome.usedAdapter.provider, episode: episode, title: title)
            }
            // Surface the "playing via backup" hint only when something
            // actually fell back. The empty array is the common path today
            // (Kodik-only deployment) and produces no UI noise.
            if !outcome.fallbacksTried.isEmpty {
                let provider = outcome.usedAdapter.provider
                showHint("Воспроизведение через резервный источник: \(provider.rawValue.capitalized)")
                NetworkLogStore.shared.logUIEvent("fallback_hint_shown provider=\(provider.rawValue)")
            }
            return ResolutionOutcome(sources: mapped, firstError: nil)
        } catch {
            diagnostics.log("source chain failed: \(error.localizedDescription)")
            return ResolutionOutcome(sources: [], firstError: error)
        }
    }

    /// Sets the user-facing fallback hint and schedules its dismissal.
    /// Always called from a non-render code path (await flow inside
    /// `prepare`) — never from a SwiftUI body / computed property
    /// (feedback_no_side_effects_in_body).
    private func showHint(_ message: String) {
        fallbackHintDismissTask?.cancel()
        fallbackHint = message
        // Task inherits the enclosing @MainActor isolation — no extra hop
        // required. Cancellation flag is checked after sleep to avoid
        // clobbering a fresh hint with a stale dismissal.
        fallbackHintDismissTask = Task { @MainActor [weak self, fallbackHintAutoDismissSeconds] in
            try? await Task.sleep(nanoseconds: fallbackHintAutoDismissSeconds)
            if Task.isCancelled { return }
            self?.fallbackHint = nil
        }
    }
}

// MARK: - Studio switching

extension PlaybackSession {
    func switchTranslation(_ option: TranslationOption) async throws {
        guard let id = currentShikimoriId, let current = selectedSource, !isPreparing,
              let adapter = sourceRegistry.adapter(for: option, shikimoriId: id, episode: currentEpisode, client: videoClient) else {
            throw PlayerError.noStreamFound
        }
        guard current.provider != option.provider || current.studioId != option.studioId else { return }

        generation += 1
        let attempt = generation
        isPreparing = true
        switchingTranslation = true
        defer {
            if attempt == generation {
                isPreparing = false
                switchingTranslation = false
            }
        }

        let request = SourceResolutionRequest(
            shikimoriId: id, episode: currentEpisode, preferredTranslationId: option.studioId, provider: option.provider
        )
        let outcome = await resolveAcrossProviders(request: request, pinned: adapter, episode: currentEpisode, title: current.title)
        guard generation == attempt, selectedSource == current, !Task.isCancelled else { throw CancellationError() }
        guard let target = StreamSelector.pickSource(
            in: outcome.sources, forStudioId: option.studioId, provider: option.provider,
            qualityHint: current.qualityLabel, preferredQuality: preferredQualityLabel
        ) else { throw outcome.firstError ?? PlayerError.noStreamFound }

        saveProgressSnapshot()
        try await engine.switchStream(to: target.streamURL)
        guard generation == attempt else { throw CancellationError() }

        prefetchCoordinator.resetForNewTitle()
        pinnedAdapter = adapter
        preferredTranslationId = option.provider == .kodik ? option.studioId : nil
        availableSources = outcome.sources.filter { $0.studioId == option.studioId && $0.provider == option.provider }
        pendingTranslation = engine.canStartPlayback ? nil : option
        loadRetryCount = 0
        lastError = nil
        applySource(target)
        if pendingTranslation == nil { onTranslationChange?(option) }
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
            position: now,
            duration: engine.duration,
            availableEpisodes: availableEpisodes,
            title: selectedSource?.title ?? "",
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
            title: selectedSource?.title ?? "",
            preferredTranslationId: preferredTranslationId,
            provider: pinnedAdapter?.provider
        )
    }
}

// MARK: - Auto skip (opening / ending)

extension PlaybackSession {
    /// Reset the per-episode auto-skip "already fired" flags. Called whenever
    /// the episode or selected source changes so a re-entry into a range can
    /// trigger again on the new context.
    func resetAutoSkipFlags() {
        firedAutoSkips.removeAll()
    }

    /// Periodic-tick handler that fires from the same `engine.$currentTime`
    /// publisher used by prefetch. When the user has enabled the toggle in
    /// Settings, jumps to the end of the active opening / ending range exactly
    /// once per episode per kind. Manual rewinds back into an already-skipped
    /// range will NOT re-fire (see `firedAutoSkips`).
    @discardableResult
    func maybeAutoSkipSection(now: Double) -> Bool {
        guard autoSkipEnabled, !isPreparing else { return false }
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
           shouldAutoSkip(range: opening, current: now, kind: .opening, episode: episode) {
            performAutoSkip(toUpperBoundOf: opening, from: now, kind: .opening, episode: episode)
            return true
        }
        if let ending = currentEndingRangeSeconds,
           shouldAutoSkip(range: ending, current: now, kind: .ending, episode: episode) {
            performAutoSkip(toUpperBoundOf: ending, from: now, kind: .ending, episode: episode)
            return true
        }
        return false
    }

    private func shouldAutoSkip(
        range: ClosedRange<Double>,
        current: Double,
        kind: PlayerSegmentKind,
        episode: Int
    ) -> Bool {
        let key = AutoSkipKey(episode: episode, kind: kind)
        if firedAutoSkips.contains(key) { return false }
        // Tolerance window: AVPlayer seek lands a few frames short of the
        // requested target. Without the 0.5s buffer, the tick right after the
        // seek would re-enter the range and the guard above would catch it on
        // the second tick — but skipping that wasted iteration keeps the log
        // clean and avoids flicker.
        guard current >= range.lowerBound, current <= max(range.upperBound - 0.5, range.lowerBound) else {
            return false
        }
        return true
    }

    private func performAutoSkip(
        toUpperBoundOf range: ClosedRange<Double>,
        from position: Double,
        kind: PlayerSegmentKind,
        episode: Int
    ) {
        let target = min(range.upperBound, max(engine.duration - 1, 0))
        firedAutoSkips.insert(AutoSkipKey(episode: episode, kind: kind))
        engine.seek(seconds: target)
        NetworkLogStore.shared.logUIEvent(
            "watch_auto_skip kind=\(kind.rawValue) episode=\(episode)"
            + " from=\(Int(position)) to=\(Int(target))"
        )
    }
}

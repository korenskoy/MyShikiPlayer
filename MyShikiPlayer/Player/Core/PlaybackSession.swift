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

    let sourceRegistry: SourceRegistry
    private(set) var pinnedAdapter: SourceAdapter?
    private var pendingTranslation: TranslationOption?
    var onTranslationChange: ((TranslationOption) -> Void)?
    var onEpisodeFailure: ((Int, PlayerError) -> Void)?
    let resumeCoordinator: ResumeCoordinator
    let prefetchCoordinator: PrefetchCoordinator
    private var cancellables: Set<AnyCancellable> = []
    private var loadRetryCount = 0
    private(set) var generation = 0
    private(set) var loadedEpisode: Int?
    /// How long the fallback banner stays visible before fading out.
    /// 3.5s matches the UI rule of brief, calm hints (feedback_ui_stability).
    private let fallbackHintAutoDismissSeconds: UInt64 = 3_500_000_000
    private var fallbackHintDismissTask: Task<Void, Never>?
    @Published private(set) var currentShikimoriId: Int?
    @Published private(set) var currentEpisode: Int = 1
    private(set) var currentTitleRomaji: String?
    @Published private(set) var preferredTranslationId: Int?
    /// Explicit manual quality choice for this title/session. Distinct from
    /// `selectedSource?.qualityLabel`, which may be a temporary fallback.
    private(set) var preferredQualityLabel: String?

    /// Called before loading another episode: leaving episode, position and duration for progress sync.
    var onBeforeEpisodeChange: ((_ leavingEpisode: Int, _ position: Double, _ duration: Double) -> Void)?

    var onEpisodeWatched: ((Int) -> Void)?
    var watchedThreshold: Double = 0.85
    var progressSaveInterval: TimeInterval = 15

    /// Injected so tests can advance time without sleeping.
    let now: () -> Date
    let autoSkip = PlaybackAutoSkip()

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
        cancellables = observeEngine()
    }

    func confirmTranslation() {
        guard let option = pendingTranslation, !switchingTranslation,
              loadedEpisode == currentEpisode, selectedSource?.provider == option.provider,
              selectedSource?.studioId == option.studioId else { return }

        pendingTranslation = nil
        onTranslationChange?(option)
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
        let outcome = await resolveSources(request: request, pinned: adapter, title: title)
        guard attempt == generation else { return false }
        resolution = nil
        guard !Task.isCancelled else { return false }

        let strictId = translation?.studioId ?? (adapter?.provider == .kodik ? request.preferredTranslationId : nil)
        let loaded = outcome.sources.filter { strictId == nil || $0.studioId == strictId }
        if install(loaded, request: request, adapter: adapter, translation: translation, titleRomaji: titleRomaji) {
            if let availableEpisodes { self.availableEpisodes = availableEpisodes }
            return true
        }

        if selectedSource == nil {
            currentShikimoriId = shikimoriId
            currentEpisode = episode
            currentTitleRomaji = resolvedTitleRomaji(incoming: titleRomaji, sameTitle: sameTitle)
            if !sameTitle { preferredQualityLabel = nil }
        }

        lastError = (outcome.firstError as? PlayerError) ?? .noStreamFound
        NetworkLogStore.shared.logUIEvent("watch_prepare_no_sources")
        return false
    }

    private func resolveSources(
        request: SourceResolutionRequest, pinned: SourceAdapter?, title: String
    ) async -> ResolutionOutcome {
        let task = Task { await resolveOrTakePrefetched(request: request, pinned: pinned, title: title) }
        resolution = task
        return await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
    }

    private func install(
        _ sources: [MediaSource], request: SourceResolutionRequest,
        adapter: SourceAdapter?, translation: TranslationOption?, titleRomaji: String
    ) -> Bool {
        guard let first = sources.first else { return false }

        let shikimoriId = request.shikimoriId
        let episode = request.episode
        let sameTitle = currentShikimoriId == shikimoriId
        // Keep the outgoing episode live until the replacement has resolved.
        if let selectedSource, !sameTitle || selectedSource.episode != episode {
            onBeforeEpisodeChange?(currentEpisode, engine.currentTime, engine.duration)
            saveProgressSnapshot()
        }

        if !sameTitle {
            resumeCoordinator.resetWatchedEpisodes()
            loadedEpisode = nil
            preferredQualityLabel = nil
        }

        prefetchCoordinator.resetTriggerFlag()
        autoSkip.reset()
        resumeCoordinator.resetProgressSaveThrottle()
        let nextTitleRomaji = resolvedTitleRomaji(incoming: titleRomaji, sameTitle: sameTitle)
        currentShikimoriId = shikimoriId
        currentEpisode = episode
        currentTitleRomaji = nextTitleRomaji
        self.pinnedAdapter = adapter
        if translation != nil || !sameTitle || selectedSource?.episode != episode {
            pendingTranslation = translation
        }
        self.preferredTranslationId = first.provider == .anime365 ? nil : request.preferredTranslationId

        availableSources = sources
        NetworkLogStore.shared.logUIEvent(
            "watch_prepare_sources_ready count=\(sources.count) qualities=[\(sources.map(\.qualityLabel).joined(separator: ","))]"
        )

        let previous = sameTitle ? selectedSource?.qualityLabel : nil
        let matching = StreamSelector.match(in: sources, qualityHints: [preferredQualityLabel, previous])
        applySource(matching ?? first)
        if loadedEpisode != episode {
            resumeCoordinator.recordStarted(
                shikimoriId: shikimoriId,
                episode: episode,
                title: first.title,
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

    func applySource(_ source: MediaSource) {
        // A new source may carry different opening/ending ranges (different
        // studio, different quality). Drop the per-episode auto-skip flags so
        // the new ranges get a fresh chance to fire.
        if selectedSource?.streamURL != source.streamURL {
            autoSkip.reset()
        }
        loadRetryCount = 0
        selectedSource = source
        diagnostics.log("selected \(source.provider.rawValue) \(source.qualityLabel)")
    }

    func beginLoading(_ source: MediaSource) -> Double {
        loadRetryCount = 0
        lastError = nil
        let position = loadedEpisode == source.episode ? engine.currentTime : 0
        loadedEpisode = source.episode
        return position
    }

    func nextRetry(limit: Int) -> Int? {
        guard loadRetryCount < limit else { return nil }

        loadRetryCount += 1
        return loadRetryCount
    }

    func reportStreamFailure(_ message: String) {
        lastError = .streamBuildFailed(message)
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

    func updateAvailableEpisodes(_ episodes: [Int]) {
        guard !episodes.isEmpty else { return }

        availableEpisodes = episodes.contains(currentEpisode) ? episodes : (episodes + [currentEpisode]).sorted()
    }

    func showHint(_ message: String) {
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
        let outcome = await resolveAcrossProviders(request: request, pinned: adapter, title: current.title)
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
        lastError = nil
        applySource(target)
        if pendingTranslation == nil { onTranslationChange?(option) }
    }
}

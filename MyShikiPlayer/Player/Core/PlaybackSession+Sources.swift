import Foundation

extension PlaybackSession {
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

    struct ResolutionOutcome {
        let sources: [MediaSource]
        let firstError: Error?
    }

    func resolveOrTakePrefetched(
        request: SourceResolutionRequest,
        pinned: SourceAdapter?,
        title: String
    ) async -> ResolutionOutcome {
        if let streams = prefetchCoordinator.take(for: request) {
            let sources = streams.map {
                MediaSource(stream: $0, provider: .kodik, episode: request.episode, title: title)
            }
            NetworkLogStore.shared.logUIEvent(
                "watch_prepare_prefetch_hit episode=\(request.episode) sources=\(sources.count)"
            )
            return ResolutionOutcome(sources: sources, firstError: nil)
        }
        return await resolveAcrossProviders(request: request, pinned: pinned, title: title)
    }

    func resolveAcrossProviders(
        request: SourceResolutionRequest,
        pinned: SourceAdapter?,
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
                MediaSource(stream: $0, provider: outcome.usedAdapter.provider, episode: request.episode, title: title)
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
}

//
//  StreamSelector.swift
//  MyShikiPlayer
//
//  Pure helpers for picking a `MediaSource` out of a resolved set:
//  matching a studio and provider with a quality hint. No I/O — easy to unit-test in isolation.
//
//  Extracted from PlaybackSession.swift in Phase 4 to keep that facade thin.
//

import Foundation

enum StreamSelector {
    /// Pick the MediaSource matching `studioId`. When `qualityHint` is provided
    /// and a stream of the same quality exists for the target studio, use it —
    /// flipping between dubs at 720p must not silently downgrade to 360p.
    static func pickSource(
        in sources: [PlaybackSession.MediaSource],
        forStudioId studioId: Int,
        provider: SourceProvider,
        qualityHint: String?
    ) -> PlaybackSession.MediaSource? {
        let candidates = sources.filter { $0.provider == provider && $0.studioId == studioId }
        if let qualityHint,
           let exact = candidates.first(where: { $0.qualityLabel == qualityHint }) {
            return exact
        }
        return candidates.first
    }
}

extension PlaybackSession.MediaSource {
    init(stream: SourceStream, provider: SourceProvider, episode: Int, title: String) {
        self.init(
            provider: provider,
            streamURL: stream.url,
            qualityLabel: stream.qualityLabel,
            studioLabel: stream.studioLabel,
            studioId: stream.studioId,
            openingRangeSeconds: stream.openingRangeSeconds,
            endingRangeSeconds: stream.endingRangeSeconds,
            episode: episode,
            title: title,
            anime365Subtitle: stream.anime365Subtitle
        )
    }
}

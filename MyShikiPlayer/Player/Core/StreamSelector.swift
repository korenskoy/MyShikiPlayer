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
    static func pickSource(
        in sources: [PlaybackSession.MediaSource],
        forStudioId studioId: Int,
        provider: SourceProvider,
        qualityHint: String?,
        preferredQuality: String? = nil
    ) -> PlaybackSession.MediaSource? {
        let candidates = sources.filter { $0.provider == provider && $0.studioId == studioId }
        return match(in: candidates, qualityHints: [preferredQuality, qualityHint]) ?? candidates.first
    }

    static func match(
        in sources: [PlaybackSession.MediaSource],
        qualityHints: [String?]
    ) -> PlaybackSession.MediaSource? {
        for case let quality? in qualityHints {
            if let exact = sources.first(where: { $0.qualityLabel == quality }) { return exact }
        }
        return nil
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

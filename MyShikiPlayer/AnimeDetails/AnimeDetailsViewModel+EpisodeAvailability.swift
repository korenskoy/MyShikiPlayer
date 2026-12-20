import Foundation

extension AnimeDetailsViewModel {
    var airedEpisodeCount: Int? {
        guard let detail, !isAnons else { return nil }
        let status = detail.status?.lowercased()
        if detail.ongoing == true || status == "ongoing" {
            return detail.episodesAired
        }
        if status == "released" {
            return detail.episodeCountForPickerFallback
        }
        return detail.episodesAired
    }

    var nextEpisodeRelease: EpisodeRelease? {
        guard let detail, !isAnons else { return nil }
        let status = detail.status?.lowercased()
        guard detail.ongoing == true || status == "ongoing" else { return nil }
        guard let date = [detail.nextEpisodeAt, stats?.nextEpisodeAt].compactMap({ $0 }).first(where: { $0 > Date() }),
              let aired = detail.episodesAired, (0..<10_000).contains(aired) else { return nil }

        let next = aired + 1
        if let total = detail.episodes, total > 0, next > total { return nil }
        return EpisodeRelease(episode: next, date: date)
    }

    var gridEpisodeCount: Int {
        episodeGridAvailability.displayedEpisodeCount(episodeCount)
    }

    var episodeGridAvailability: EpisodeGridAvailability {
        EpisodeGridAvailability(
            airedEpisodeCount: airedEpisodeCount,
            nextRelease: nextEpisodeRelease,
            failedEpisodes: translations.failed,
            kodikFailed: translations.kodikFailed
        )
    }
}

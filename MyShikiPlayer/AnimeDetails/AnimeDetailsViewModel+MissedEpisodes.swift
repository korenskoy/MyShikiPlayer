import Foundation

extension AnimeDetailsViewModel {
    var missedEpisodesStore: LocalMissedEpisodesStore {
        LocalMissedEpisodesStore(defaults: settingsDefaults)
    }

    var missedEpisodesEnabled: Bool {
        LocalMissedEpisodesStore.isEnabled(in: settingsDefaults)
    }
}

extension AnimeDetailsViewModel {
    func missedEpisodesSettingChanged() {
        refreshLocalMissedEpisodes()
        translations.updateAvailability(for: catalogEpisode ?? 1)
        clearAutoWatchFailureIfStateChanged()
    }

    func refreshLocalMissedEpisodes() {
        guard missedEpisodesEnabled, let userId = currentUserId else {
            updateLocalMissedEpisodes([])
            return
        }
        updateLocalMissedEpisodes(missedEpisodesStore.episodes(userId: userId, animeId: shikimoriId)
            .filter { $0 > userEpisodesWatched })
    }

    func storeLocalMissedEpisodes(_ episodes: Set<Int>, userId: Int) {
        let normalized = Set(episodes.filter { $0 > 0 })
        missedEpisodesStore.save(normalized, userId: userId, animeId: shikimoriId)
        guard userId == currentUserId else { return }
        updateLocalMissedEpisodes(missedEpisodesEnabled ? normalized : [])
    }

    private func clearLocalMissedEpisodes(userId: Int, invalidatesRate: Bool = false) {
        missedEpisodesStore.clear(userId: userId, animeId: shikimoriId)
        guard userId == currentUserId else { return }
        updateLocalMissedEpisodes([], invalidatesRate: invalidatesRate)
    }

    func reconcileLocalMissedEpisodesAfterMutation(
        result: UserRateMutationResult?,
        previousRateId: Int?,
        previousProgress: Int,
        monotonicProgress: Bool
    ) {
        guard let userId = currentUserId else {
            updateLocalMissedEpisodes([])
            return
        }
        guard let result else {
            clearLocalMissedEpisodes(userId: userId)
            return
        }
        let rateChanged = previousRateId != nil && previousRateId != result.rateId
        let reset = result.episodesWatched == 0
            || (!monotonicProgress && result.episodesWatched < previousProgress)
            || rateChanged
        if reset {
            clearLocalMissedEpisodes(userId: userId)
            return
        }
        let pending = missedEpisodesStore.episodes(userId: userId, animeId: shikimoriId)
            .filter { $0 > userEpisodesWatched }
        storeLocalMissedEpisodes(pending, userId: userId)
    }

    func reconcileLocalMissedEpisodesAfterSnapshot(rate: UserRateREST?, previousRateId: Int?) {
        guard let userId = currentUserId else {
            updateLocalMissedEpisodes([])
            return
        }
        if let rate {
            if previousRateId != nil, previousRateId != rate.id {
                clearLocalMissedEpisodes(userId: userId, invalidatesRate: true)
                return
            }
            let pending = missedEpisodesStore.episodes(userId: userId, animeId: shikimoriId)
                .filter { $0 > userEpisodesWatched }
            storeLocalMissedEpisodes(pending, userId: userId)
        } else if previousRateId != nil {
            clearLocalMissedEpisodes(userId: userId, invalidatesRate: true)
        } else {
            refreshLocalMissedEpisodes()
        }
    }
}

#if DEBUG
extension AnimeDetailsViewModel {
    func seedLocalMissedEpisodesForUITest(_ episodes: Set<Int>) {
        updateLocalMissedEpisodes(episodes)
    }
}
#endif

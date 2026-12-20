import Foundation

extension AnimeDetailsViewModel {
    @discardableResult
    func retryAutoWatchFailure(activeUserId: () -> Int?) async -> Bool {
        guard !isUpdatingList, let failure = autoWatchStatus.failure else { return false }
        guard autoWatchFailureIsCurrent(failure, activeUserId: activeUserId()) else {
            autoWatchStatus.clear()
            return false
        }

        autoWatchStatus.clear()
        return await markEpisodeWatched(failure.episode, activeUserId: activeUserId)
    }

    func autoWatchFailureIsCurrent(
        _ failure: AutoWatchSyncFailure,
        activeUserId: Int?
    ) -> Bool {
        guard activeUserId == currentUserId, failure.userId == currentUserId,
              failure.animeId == shikimoriId,
              failure.rateId == userRateId,
              failure.previousEpisodesWatched == userEpisodesWatched,
              failure.episode > userEpisodesWatched else { return false }
        if failure.includesLocalMissedEpisodes,
           !LocalMissedEpisodesStore.isEnabled(in: settingsDefaults) { return false }
        let mode = AutoWatchSyncMode.load(from: settingsDefaults)
        return mode.allowsAutoMark(hasExistingRate: userRateId != nil)
    }

    func clearStaleAutoWatchFailure(activeUserId: Int?) {
        guard let failure = autoWatchStatus.failure else { return }
        if !autoWatchFailureIsCurrent(failure, activeUserId: activeUserId) {
            autoWatchStatus.clear()
        }
    }

    func clearAutoWatchFailureIfStateChanged() {
        guard let failure = autoWatchStatus.failure else { return }
        if failure.rateId != userRateId
            || failure.previousEpisodesWatched != userEpisodesWatched {
            autoWatchStatus.clear()
        }
    }
}

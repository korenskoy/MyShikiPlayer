import Foundation
import Combine

extension AnimeDetailsViewModel {
    func setStatus(_ status: String?) async {
        guard !isUpdatingList else { return }

        await withListUpdate {
            await applyUserRateMutation(status: status, score: userScore)
        }
    }

    func setScore(_ score: Int?) async {
        guard !isUpdatingList else { return }

        await withListUpdate {
            await applyUserRateMutation(status: userStatus ?? "planned", score: score)
        }
    }

    private func applyUserRateMutation(status: String?, score: Int?) async {
        guard let userId = currentUserId else { return }
        do {
            if let rateId = userRateId {
                // Convention: status == nil from setStatus(nil) means "remove
                // from list". A bare PATCH with status absent would preserve
                // the existing status server-side, so we DELETE explicitly.
                if status == nil {
                    try await mutations.deleteUserRate(
                        configuration: configuration,
                        animeId: shikimoriId,
                        userId: userId,
                        rateId: rateId
                    )
                    apply(mutationResult: nil)
                    return
                }
                let result = try await mutations.updateUserRate(
                    configuration: configuration,
                    animeId: shikimoriId,
                    userId: userId,
                    rateId: rateId,
                    changes: UserRatePatch(status: status, score: score)
                )
                apply(mutationResult: result)
            } else {
                guard let status else { return }
                let result = try await mutations.createUserRate(
                    configuration: configuration,
                    animeId: shikimoriId,
                    userId: userId,
                    entry: NewUserRate(status: status, score: score)
                )
                apply(mutationResult: result)
            }
        } catch {
            NetworkLogStore.shared.logAppError("details_user_rate_mutation_failed \(error.localizedDescription)")
        }
    }

    func makeRateEditor() -> UserRateEditorViewModel? {
        guard let currentUserId, let userRateId, !isUpdatingList else { return nil }

        return UserRateEditorViewModel(
            configuration: configuration,
            userId: currentUserId, animeId: shikimoriId, rateId: userRateId,
            title: title,
            episodeLimit: isAnons ? 0 : detail?.episodeCountForPickerFallback,
            mutations: mutations
        )
    }
}

extension AnimeDetailsViewModel {
    func markEpisodesWatched(upTo episode: Int, from previous: Int, expectedUserId: Int?) async {
        guard expectedUserId == currentUserId, previous == userEpisodesWatched, canMarkWatched(upTo: episode) else { return }

        let outcome: EpisodeSaveOutcome
        if missedEpisodesEnabled, let userId = currentUserId {
            let pending = missedEpisodesStore.episodes(userId: userId, animeId: shikimoriId)
            let plan = LocalMissedEpisodesPolicy.manualPlan(
                upTo: episode, serverProgress: userEpisodesWatched, pending: pending
            )
            outcome = await persistWatchedEpisode(plan.target)
        } else {
            outcome = await persistWatchedEpisode(episode)
        }
        episodeMarkFailed = outcome == .failed
    }

    /// A manual edit can finish while the player waits. Check the current account
    /// and settings again before sending a second write.
    @discardableResult
    func markEpisodeWatched(_ episode: Int, activeUserId: () -> Int?) async -> Bool {
        let currentActiveUser = activeUserId()
        guard let userId = currentUserId, currentActiveUser == userId,
              episode > userEpisodesWatched else {
            clearStaleAutoWatchFailure(activeUserId: currentActiveUser)
            return false
        }
        guard AutoWatchSyncMode.load(from: settingsDefaults) != .manual else {
            autoWatchStatus.clear()
            return false
        }
        guard await waitForListUpdate(before: episode) else {
            clearStaleAutoWatchFailure(activeUserId: activeUserId())
            return false
        }

        let mode = AutoWatchSyncMode.load(from: settingsDefaults)
        guard !Task.isCancelled, activeUserId() == userId,
              mode != .manual,
              mode.allowsAutoMark(hasExistingRate: userRateId != nil) else {
            if !Task.isCancelled { clearStaleAutoWatchFailure(activeUserId: activeUserId()) }
            return false
        }

        let usesLocalMissedEpisodes = missedEpisodesEnabled
        let failure = AutoWatchSyncFailure(
            userId: userId, animeId: shikimoriId, rateId: userRateId,
            episode: episode, previousEpisodesWatched: userEpisodesWatched,
            includesLocalMissedEpisodes: usesLocalMissedEpisodes
        )
        let outcome: EpisodeSaveOutcome
        if usesLocalMissedEpisodes {
            outcome = await persistAutomaticEpisodeWithLocalMissed(
                episode, userId: userId, activeUserId: activeUserId
            )
        } else {
            outcome = await persistWatchedEpisode(episode, isCurrentUser: { activeUserId() == userId })
        }
        switch outcome {
        case .saved:
            clearStaleAutoWatchFailure(activeUserId: activeUserId())
            return true
        case .skipped:
            return false
        case .failed:
            guard !Task.isCancelled, autoWatchFailureIsCurrent(failure, activeUserId: activeUserId()) else { return false }

            autoWatchStatus.report(failure)
            return false
        }
    }

    private func waitForListUpdate(before episode: Int) async -> Bool {
        let rateIdBeforeEdit = userRateId
        while isUpdatingList {
            guard await $isUpdatingList.values.first(where: { !$0 }) != nil,
                  rateIdBeforeEdit == nil || rateIdBeforeEdit == userRateId,
                  episode > userEpisodesWatched else { return false }
        }

        return true
    }

    private enum EpisodeSaveOutcome {
        case saved
        case skipped
        case failed
    }

    private func persistAutomaticEpisodeWithLocalMissed(
        _ episode: Int,
        userId: Int,
        activeUserId: () -> Int?
    ) async -> EpisodeSaveOutcome {
        guard !isUpdatingList else { return .skipped }
        let progress = userEpisodesWatched
        let pending = missedEpisodesStore.episodes(userId: userId, animeId: shikimoriId)
        let plan = LocalMissedEpisodesPolicy.automaticPlan(
            episode: episode, serverProgress: progress, pending: pending
        )
        guard let target = plan.serverTarget else {
            guard !pending.contains(episode) else { return .skipped }
            guard activeUserId() == userId else { return .skipped }
            storeLocalMissedEpisodes(plan.remaining, userId: userId)
            NetworkLogStore.shared.logUIEvent(
                "details_episode_saved_locally shikimori_id=\(shikimoriId) episode=\(episode)"
            )
            return .saved
        }
        return await persistWatchedEpisode(target, isCurrentUser: { activeUserId() == userId })
    }

    private func persistWatchedEpisode(
        _ episode: Int,
        isCurrentUser: () -> Bool = { true }
    ) async -> EpisodeSaveOutcome {
        guard let userId = currentUserId, !isUpdatingList,
              episode > userEpisodesWatched else { return .skipped }
        guard isCurrentUser() else { return .skipped }

        return await withListUpdate {
            await saveEpisode(episode, userId: userId, isCurrentUser: isCurrentUser)
        }
    }

    private func saveEpisode(_ episode: Int, userId: Int, isCurrentUser: () -> Bool) async -> EpisodeSaveOutcome {
        let generation = rateStateGeneration
        let totalEpisodes = detail?.episodes ?? 0
        let reachesFinal = totalEpisodes > 0 && episode == totalEpisodes
        // Auto-flip to `completed` when the watched episode reaches the
        // title's last; otherwise keep the existing status by passing nil
        // (PATCH preserves missing fields server-side).
        let updateStatus: String? = reachesFinal && userStatus != "completed" ? "completed" : nil
        do {
            let result = try await sendEpisode(episode, userId: userId, status: updateStatus)
            guard generation == rateStateGeneration,
                  currentUserId == userId,
                  isCurrentUser() else {
                return .skipped
            }
            let synced = UserRateMutationResult(
                rateId: result.rateId,
                status: result.status,
                score: result.score,
                episodesWatched: max(result.episodesWatched, episode),
                rewatches: result.rewatches,
                text: result.text
            )
            apply(mutationResult: synced, monotonicProgress: true)
            NetworkLogStore.shared.logUIEvent(
                "details_episode_synced shikimori_id=\(shikimoriId) episodes=\(episode) " +
                "auto_completed=\(reachesFinal && updateStatus == "completed")"
            )
            return .saved
        } catch {
            guard generation == rateStateGeneration else { return .skipped }
            NetworkLogStore.shared.logAppError(
                "details_episode_sync_failed id=\(shikimoriId) ep=\(episode) err=\(error.localizedDescription)"
            )
            return .failed
        }
    }

    private func sendEpisode(_ episode: Int, userId: Int, status: String?) async throws -> UserRateMutationResult {
        if let rateId = userRateId {
            return try await mutations.updateUserRate(
                configuration: configuration, animeId: shikimoriId, userId: userId,
                rateId: rateId, changes: UserRatePatch(status: status, episodesWatched: episode)
            )
        }

        return try await mutations.createUserRate(
            configuration: configuration, animeId: shikimoriId, userId: userId,
            entry: NewUserRate(status: status ?? "watching", episodesWatched: episode)
        )
    }
}

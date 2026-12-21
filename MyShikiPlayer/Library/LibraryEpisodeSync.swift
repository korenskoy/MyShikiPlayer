import Foundation

struct LibraryEpisodeSyncKey: Hashable {
    let userId: Int
    let animeId: Int
    let rateId: Int
}

struct LibraryEpisodeSyncEntry {
    let id = UUID()
    var baseItem: AnimeListViewModel.Item
    var desiredEpisodes: Int
    var desiredStatus: String?
    let configuration: ShikimoriConfiguration
}

final class LibraryEpisodeSyncCoordinator {
    var delayNanoseconds: UInt64 = 350_000_000
    var entries: [LibraryEpisodeSyncKey: LibraryEpisodeSyncEntry] = [:]
    var order: [LibraryEpisodeSyncKey] = []
    var debounceTask: Task<Void, Never>?
    var drainTask: Task<Void, Never>?
    var drainToken = UUID()
    var activeKey: LibraryEpisodeSyncKey?
    var activeSentEpisodes: Int?

    func reset() {
        debounceTask?.cancel()
        debounceTask = nil
        drainTask?.cancel()
        drainTask = nil
        drainToken = UUID()
        activeKey = nil
        activeSentEpisodes = nil
        entries.removeAll()
        order.removeAll()
    }

    @discardableResult
    func remove(_ key: LibraryEpisodeSyncKey) -> LibraryEpisodeSyncEntry? {
        guard let entry = entries.removeValue(forKey: key) else { return nil }

        order.removeAll { $0 == key }
        if order.isEmpty {
            debounceTask?.cancel()
            debounceTask = nil
        }

        return entry
    }
}

extension AnimeListViewModel {
    func incrementEpisode(for item: Item, configuration: ShikimoriConfiguration, userId: Int) async {
        guard let index = episodeSyncIndex(for: item, userId: userId) else { return }
        let current = allItems[index]
        guard let target = current.nextWatchedEpisode else { return }
        queueEpisodeChange(
            current: current, index: index, target: target,
            configuration: configuration, userId: userId
        )
    }

    func setEpisodesWatched(for item: Item, episodes: Int, configuration: ShikimoriConfiguration, userId: Int) async {
        guard let index = episodeSyncIndex(for: item, userId: userId) else { return }
        let current = allItems[index]
        let target = max(0, episodes)
        guard target != current.episodesWatched, target <= (current.episodeLimit ?? Int.max) else { return }
        queueEpisodeChange(
            current: current, index: index, target: target,
            configuration: configuration, userId: userId
        )
    }

    private func episodeSyncIndex(for item: Item, userId: Int) -> Int? {
        guard activeUserId == userId, isCurrentAccount(userId), canQueueEpisode else { return nil }
        return allItems.firstIndex { $0.id == item.id && $0.shikimoriId == item.shikimoriId }
    }

    func scheduleEpisodeSync() {
        guard episodeSync.drainTask == nil, !episodeSync.order.isEmpty else { return }

        episodeSync.debounceTask?.cancel()
        let delay = episodeSync.delayNanoseconds
        episodeSync.debounceTask = Task { [self] in
            if delay > 0 { try? await Task.sleep(nanoseconds: delay) }
            guard !Task.isCancelled else { return }
            episodeSync.debounceTask = nil
            _ = startEpisodeDrainTask()
        }
    }

    private func startEpisodeDrainTask() -> Task<Void, Never>? {
        if let task = episodeSync.drainTask { return task }
        guard !episodeSync.order.isEmpty else { return nil }
        let token = UUID()
        episodeSync.drainToken = token
        let task = Task { [self] in
            await drainPendingEpisodeSyncs()
            guard episodeSync.drainToken == token else { return }
            episodeSync.drainTask = nil
            if !episodeSync.order.isEmpty && activeUserId != nil {
                scheduleEpisodeSync()
            }
        }
        episodeSync.drainTask = task
        return task
    }

    func flushPendingEpisodeChanges() {
        guard activeUserId != nil else { return }
        episodeSync.debounceTask?.cancel()
        episodeSync.debounceTask = nil
        _ = startEpisodeDrainTask()
    }

    func flushPendingEpisodeChangesAndWait() async {
        flushPendingEpisodeChanges()
        await episodeSync.drainTask?.value
    }

    private func drainPendingEpisodeSyncs() async {
        while !Task.isCancelled {
            while let first = episodeSync.order.first, episodeSync.entries[first] == nil {
                episodeSync.order.removeFirst()
            }
            guard let key = episodeSync.order.first, let entry = episodeSync.entries[key] else { return }
            guard isCurrentAccount(key.userId) else {
                switchAccount(to: nil)
                return
            }

            await sendEpisodeSync(key: key, entry: entry)
        }
    }
}

//
//  LocalMissedEpisodesStore.swift
//  MyShikiPlayer
//
//  Persistent local store and pure planning for episodes watched past a gap.
//

import Foundation

enum LocalMissedEpisodesPolicy {
    struct AutomaticPlan: Equatable, Sendable {
        let serverTarget: Int?
        let remaining: Set<Int>
    }

    static func automaticPlan(
        episode: Int,
        serverProgress: Int,
        pending: Set<Int>
    ) -> AutomaticPlan {
        let progress = max(0, serverProgress)
        let validPending = pending.filter { $0 > progress && $0 > 0 }
        guard episode > progress else {
            return AutomaticPlan(serverTarget: nil, remaining: validPending)
        }
        var watched = Set(validPending)
        watched.insert(episode)
        var target = progress
        while target < Int.max, watched.contains(target + 1) {
            target += 1
            watched.remove(target)
        }
        return AutomaticPlan(
            serverTarget: target > progress ? target : nil,
            remaining: watched
        )
    }

    static func manualPlan(
        upTo episode: Int,
        serverProgress: Int,
        pending: Set<Int>
    ) -> (target: Int, remaining: Set<Int>) {
        let progress = max(0, serverProgress)
        var remaining = pending.filter { $0 > progress && $0 > 0 }
        var target = max(progress, episode)
        while target < Int.max, remaining.contains(target + 1) {
            target += 1
            remaining.remove(target)
        }
        remaining = remaining.filter { $0 > target }
        return (target, remaining)
    }
}

final class LocalMissedEpisodesStore {
    private static let keyPrefix = "localMissedEpisodes."
    private let defaults: UserDefaults

    init(defaults: UserDefaults) {
        self.defaults = defaults
    }

    static func isEnabled(in defaults: UserDefaults) -> Bool {
        defaults.bool(forKey: SettingsKeys.autoWatchMissedEpisodes)
    }

    func episodes(userId: Int, animeId: Int) -> Set<Int> {
        guard userId > 0, animeId > 0,
              let data = defaults.data(forKey: key(userId: userId, animeId: animeId)),
              let values = try? JSONDecoder().decode([Int].self, from: data) else {
            return []
        }
        return Set(values.filter { $0 > 0 })
    }

    func save(_ episodes: Set<Int>, userId: Int, animeId: Int) {
        guard userId > 0, animeId > 0 else { return }
        let key = key(userId: userId, animeId: animeId)
        let normalized = episodes.filter { $0 > 0 }.sorted()
        if normalized.isEmpty {
            defaults.removeObject(forKey: key)
            return
        }
        guard let data = try? JSONEncoder().encode(normalized) else { return }
        defaults.set(data, forKey: key)
    }

    func clear(userId: Int, animeId: Int) {
        guard userId > 0, animeId > 0 else { return }
        defaults.removeObject(forKey: key(userId: userId, animeId: animeId))
    }

    private func key(userId: Int, animeId: Int) -> String {
        "\(Self.keyPrefix)\(userId).\(animeId)"
    }
}

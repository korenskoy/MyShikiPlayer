//
//  WatchHistoryStore.swift
//  MyShikiPlayer
//
//  Append-only watch event journal. Unlike WatchProgressStore
//  (one record per title with the latest position — for resume), this is
//  a CHRONOLOGICAL log: started / progress / completed.
//
//  Persistence — JSON at ~/Library/Caches/MyShikiPlayer/<filename>, rotated
//  on overflow (oldest events evicted). This is user data, not cache: every
//  mutation is written through immediately and it deliberately does not go
//  through `DiskBackup`'s coalesced writes.
//

import Foundation
import Combine

@MainActor
final class WatchHistoryStore: ObservableObject {
    static let shared = WatchHistoryStore()

    enum Action: String, Codable, Sendable {
        /// Stream found, player started loading — logged once
        /// per prepare() of a specific episode.
        case started
        /// Periodic position snapshot (throttled — no more often than `progressThrottle`).
        case progress
        /// Episode finished (>= watchedThreshold). Once per session.
        case completed
    }

    struct Event: Codable, Sendable, Identifiable, Equatable {
        let id: UUID
        let shikimoriId: Int
        let episode: Int
        let title: String
        let action: Action
        let position: Double
        let duration: Double
        let occurredAt: Date
        /// Romanized title kept beside the Russian/fallback `title`.
        /// Optional for decoding journals written before this field.
        var titleRomaji: String? = nil
    }

    @Published private(set) var events: [Event] = []

    private let maxEvents = 500
    private let progressThrottle: TimeInterval = 30
    private let filename: String

    /// Latest `progress` timestamp per (shikimoriId, episode) — used for throttling.
    private var lastProgressAt: [String: Date] = [:]

    /// `filename` is injectable so a test can spin up a throwaway journal
    /// instead of writing into the one the app shows in History.
    /// Production code keeps using `shared`.
    init(filename: String = "watch-history.json") {
        self.filename = filename
        restore()
    }

    // MARK: - Recording

    func record(
        _ action: Action,
        shikimoriId: Int,
        episode: Int,
        title: String,
        titleRomaji: String? = nil,
        playback: (position: Double, duration: Double)
    ) {
        let now = Date()
        if action == .progress {
            let key = "\(shikimoriId)/\(episode)"
            if let last = lastProgressAt[key], now.timeIntervalSince(last) < progressThrottle { return }
            lastProgressAt[key] = now
        }

        let event = Event(
            id: UUID(),
            shikimoriId: shikimoriId,
            episode: episode,
            title: title,
            action: action,
            position: playback.position,
            duration: playback.duration,
            occurredAt: now,
            titleRomaji: titleRomaji
        )
        if events.count < maxEvents {
            events.append(event)
        } else {
            var recent = Array(events.suffix(maxEvents - 1))
            recent.append(event)
            events = recent
        }

        persist()
    }

    func remove(eventIds: Set<UUID>) {
        guard !eventIds.isEmpty else { return }

        let remaining = events.filter { !eventIds.contains($0.id) }
        guard remaining.count != events.count else { return }

        events = remaining
        persist()
    }

    func clearAll() {
        events.removeAll()
        lastProgressAt.removeAll()
        persist()
    }

    // MARK: - Persistence (JSON in caches)

    private func fileURL() -> URL? {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
        guard let base else { return nil }
        let dir = base.appendingPathComponent("MyShikiPlayer", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent(filename)
    }

    private func persist() {
        guard let url = fileURL() else { return }
        do {
            let data = try JSONEncoder().encode(events)
            try data.write(to: url, options: [.atomic])
        } catch {
            NetworkLogStore.shared.logAppError(
                "watch_history_persist_failed err=\(error.localizedDescription)"
            )
        }
    }

    private func restore() {
        guard let url = fileURL(),
              let data = try? Data(contentsOf: url) else { return }
        do {
            let decoded = try JSONDecoder().decode([Event].self, from: data)
            events = decoded
            NetworkLogStore.shared.logUIEvent(
                "watch_history_restored count=\(decoded.count)"
            )
        } catch {
            NetworkLogStore.shared.logAppError(
                "watch_history_restore_failed err=\(error.localizedDescription)"
            )
        }
    }
}

extension WatchHistoryStore.Event: BilingualTitleModel {
    var titleRussian: String? { title }
}

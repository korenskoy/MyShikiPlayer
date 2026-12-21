import Foundation

struct LibraryListCache {
    struct Snapshot: Codable {
        let savedAt: Date
        let items: [AnimeListViewModel.Item]
    }

    private static let prefix = "animeList.cache."
    private static let ttl: TimeInterval = 15 * 60
    let defaults: UserDefaults

    private func key(userId: Int) -> String {
        // Keep the v5 suffix so existing full-library caches survive the upgrade.
        Self.prefix + "v5.u=\(userId)|k=all|r=all|s=|q="
    }

    func load(userId: Int) -> Snapshot? {
        let key = key(userId: userId)
        guard let data = defaults.data(forKey: key) else { return nil }
        guard let snapshot = try? JSONDecoder().decode(Snapshot.self, from: data),
              Date().timeIntervalSince(snapshot.savedAt) <= Self.ttl else {
            defaults.removeObject(forKey: key)
            return nil
        }

        return snapshot
    }

    func save(_ items: [AnimeListViewModel.Item], savedAt: Date, userId: Int) {
        let snapshot = Snapshot(savedAt: savedAt, items: items)
        guard let data = try? JSONEncoder().encode(snapshot) else { return }

        defaults.set(data, forKey: key(userId: userId))
    }

    func invalidate(userId: Int) {
        defaults.removeObject(forKey: key(userId: userId))
    }

    func purgeAllVersions() {
        for key in defaults.dictionaryRepresentation().keys where key.hasPrefix(Self.prefix) {
            defaults.removeObject(forKey: key)
        }
    }
}

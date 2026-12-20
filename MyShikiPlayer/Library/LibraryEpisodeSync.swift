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
}

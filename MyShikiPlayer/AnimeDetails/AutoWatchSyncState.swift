import Combine
import Foundation

struct AutoWatchSyncFailure: Equatable, Sendable {
    let userId: Int
    let animeId: Int
    let rateId: Int?
    let episode: Int
    let previousEpisodesWatched: Int

    var message: String {
        "Не удалось отметить серию \(episode) в Shikimori. Прогресс сохранён на Mac."
    }
}

@MainActor
final class AutoWatchSyncStatus: ObservableObject {
    @Published private(set) var failure: AutoWatchSyncFailure?

    func report(_ failure: AutoWatchSyncFailure) {
        self.failure = failure
    }

    func clear() {
        failure = nil
    }
}

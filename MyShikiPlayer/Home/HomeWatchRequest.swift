import Foundation

/// One-shot command from Home's "Смотреть" action into the opened details card.
/// The card consumes it after its snapshot loads, so refreshes and history
/// navigation cannot start playback again.
struct HomeWatchRequest: Identifiable, Equatable, Sendable {
    let id: UUID
    let shikimoriId: Int
    let userId: Int?

    init(id: UUID = UUID(), shikimoriId: Int, userId: Int?) {
        self.id = id
        self.shikimoriId = shikimoriId
        self.userId = userId
    }
}

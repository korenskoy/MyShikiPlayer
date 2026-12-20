import Foundation

/// A partial edit tied to the row that supplied the context menu.
struct LibraryRateChange {
    typealias Save = @MainActor (Self, ShikimoriConfiguration, Int) async throws -> UserRateMutationResult

    let item: AnimeListViewModel.Item
    var episodesWatched: Int?
    var status: String?
    var score: Int?

    func isCurrent(_ current: AnimeListViewModel.Item) -> Bool {
        guard current.id == item.id, current.shikimoriId == item.shikimoriId,
              current.episodesWatched == item.episodesWatched, current.status == item.status,
              current.score == item.score else { return false }

        if let episodesWatched, let limit = current.episodeLimit { return episodesWatched <= limit }
        return true
    }

    @MainActor
    func save(
        using service: UserRateMutating,
        configuration: ShikimoriConfiguration,
        userId: Int
    ) async throws -> UserRateMutationResult {
        try await service.updateUserRate(
            configuration: configuration,
            animeId: item.shikimoriId,
            userId: userId,
            rateId: item.id,
            status: status,
            score: score,
            episodesWatched: episodesWatched
        )
    }
}

#if DEBUG
import Foundation

/// Local UI test for Library card mutations: no signed-in account and no
/// network. Launch with `-library-ui-test`; add `-library-mutation-fail-once`
/// to check the error banner and retry.
enum LibraryFixture {
    static let enabled = ProcessInfo.processInfo.arguments.contains("-library-ui-test")

    static let userId = 42

    @MainActor
    static func makeModel() -> AnimeListViewModel {
        var failNext = ProcessInfo.processInfo.arguments.contains("-library-mutation-fail-once")

        return AnimeListViewModel(
            saveRate: { change, _, _ in
                if failNext {
                    failNext = false
                    throw URLError(.notConnectedToInternet)
                }

                return UserRateMutationResult(
                    rateId: change.item.id,
                    status: change.status ?? change.item.status,
                    score: change.score ?? change.item.score,
                    episodesWatched: change.episodesWatched ?? change.item.episodesWatched
                )
            },
            items: [item],
            userId: userId,
            defaults: UserDefaults(suiteName: "LibraryFixture." + UUID().uuidString)!
        )
    }

    private static let item = AnimeListViewModel.Item(
        id: 1,
        shikimoriId: 100,
        title: "Тестовый сериал",
        kind: "TV",
        year: "2026",
        status: "watching",
        score: 7,
        episodesWatched: 1,
        posterURL: nil,
        updatedAt: Date(),
        animeStatus: "released",
        animeSeason: "2026",
        animeScore: 8.5,
        animeEpisodes: 3,
        animeEpisodesAired: 3
    )
}
#endif

#if DEBUG
import Foundation
import SwiftUI

/// Local UI test for Library card mutations: no signed-in account and no
/// network. Launch with `-library-ui-test`; add `-library-mutation-fail-once`
/// to check the error banner and retry.
enum LibraryFixture {
    static let enabled = ProcessInfo.processInfo.arguments.contains("-library-ui-test")
    static let userId = 42

    @MainActor
    static func makeFilter() -> AnimeFilterViewModel {
        let filter = AnimeFilterViewModel(scope: "library-ui-test")
        filter.reset()
        return filter
    }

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
            items: items,
            userId: userId,
            defaults: UserDefaults(suiteName: "LibraryFixture." + UUID().uuidString)!
        )
    }

    private static let items = [
        AnimeListViewModel.Item(
            id: 1,
            shikimoriId: 100,
            title: "Тестовый сериал",
            kind: "TV",
            year: "2026",
            status: "watching",
            score: 7,
            episodesWatched: 1,
            posterURL: nil,
            updatedAt: Date(timeIntervalSince1970: 3000),
            animeStatus: "released",
            animeSeason: "2026",
            animeScore: 8.5,
            animeEpisodes: 3,
            animeEpisodesAired: 3
        ),
        AnimeListViewModel.Item(
            id: 2,
            shikimoriId: 101,
            title: "Десять серий",
            kind: "TV",
            year: "2026",
            status: "planned",
            score: 0,
            episodesWatched: 0,
            posterURL: nil,
            updatedAt: Date(timeIntervalSince1970: 2000),
            animeStatus: "released",
            animeSeason: "2026",
            animeScore: 7.0,
            animeEpisodes: 10,
            animeEpisodesAired: 0
        ),
        AnimeListViewModel.Item(
            id: 3,
            shikimoriId: 102,
            title: "Онгоинг",
            kind: "TV",
            year: "2026",
            status: "watching",
            score: 9,
            episodesWatched: 4,
            posterURL: nil,
            updatedAt: Date(timeIntervalSince1970: 1000),
            animeStatus: "ongoing",
            animeSeason: "2026",
            animeScore: 8.0,
            animeEpisodes: 12,
            animeEpisodesAired: 5
        )
    ]
}

struct LibraryFixtureHost: View {
    let auth: ShikimoriAuthController
    @State private var openedId: Int?

    var body: some View {
        LibraryView(auth: auth) { openedId = $0 }
            .overlay(alignment: .bottomLeading) {
                if let openedId {
                    Text("ID \(openedId)")
                        .accessibilityIdentifier("library.fixtureOpenedId.\(openedId)")
                }
            }
    }
}
#endif

#if DEBUG
import SwiftUI

/// Local Home UI smoke: no signed-in account and no network. Launch with
/// `-home-ui-test -shikicinema-ui-test` to disable real playback fixtures.
enum HomeFixture {
    static let enabled = ProcessInfo.processInfo.arguments.contains("-home-ui-test")
    static let userId = 42
    static let continueAnimeId = 100
    static let heroAnimeId = 200

    static let snapshot: HomeSectionsRepo.Snapshot = {
        let hero = AnimeListItem(
            id: heroAnimeId,
            name: "Hero Offline",
            russian: "Онгоинг с главной",
            image: nil,
            url: nil,
            kind: "tv",
            score: "8.5",
            status: "ongoing",
            episodes: 12,
            episodesAired: 4,
            airedOn: "2026-01-01",
            releasedOn: nil
        )
        let continued = AnimeListItem(
            id: continueAnimeId,
            name: "Continue Offline",
            russian: "Тестовый сериал",
            image: nil,
            url: nil,
            kind: "tv",
            score: "7.5",
            status: "released",
            episodes: 3,
            episodesAired: 3,
            airedOn: "2026-01-01",
            releasedOn: "2026-03-01"
        )
        let continueItem = HomeContinueItem(
            id: continueAnimeId,
            anime: continued,
            episodesWatched: 1,
            episodesAired: 3,
            totalEpisodes: 3,
            note: "сегодня"
        )
        return HomeSectionsRepo.Snapshot(
            featuredHero: hero,
            trending: [hero],
            newEpisodes: [],
            recommendations: [],
            continueWatching: [continueItem]
        )
    }()

    @MainActor
    static let detailsRepository = HomeFixtureDetailsRepository()
}

@MainActor
final class HomeFixtureRepository: HomeRepository {
    func cachedSnapshot(userId: Int?, allowStale: Bool) -> HomeSectionsRepo.Snapshot? {
        HomeFixture.snapshot
    }

    func snapshot(
        configuration: ShikimoriConfiguration,
        userId: Int?,
        forceRefresh: Bool
    ) async throws -> HomeSectionsRepo.Snapshot {
        HomeFixture.snapshot
    }
}

@MainActor
final class HomeFixtureDetailsRepository: AnimeDetailsRepository {
    func cachedSnapshot(id: Int, allowStale: Bool) -> AnimeDetailRepo.Snapshot? { nil }

    func snapshot(
        id: Int,
        configuration: ShikimoriConfiguration,
        kodikClient: KodikClient,
        forceRefresh: Bool
    ) async throws -> AnimeDetailRepo.Snapshot {
        let json = """
        {"id":\(id),"name":"Offline","russian":"Тестовый сериал","status":"released","episodes":3,"episodesAired":3,
        "userRate":{"id":1,"score":7,"status":"watching","episodes":1,"rewatches":0}}
        """
        let detail = try JSONDecoder().decode(AnimeDetail.self, from: Data(json.utf8))
        let catalog = [
            KodikCatalogEntry(
                translation: KodikTranslation(id: 7, title: "Студия", kind: .voice),
                episodes: [1: "one", 3: "three"],
                fallbackLink: nil
            )
        ]
        return AnimeDetailRepo.Snapshot(
            detail: detail, stats: nil, kodikCatalog: catalog, screenshots: [], videos: [],
            related: [], franchiseItems: []
        )
    }

    func reloadKodikCatalog(id: Int, kodikClient: KodikClient) async -> KodikCatalogResult {
        KodikCatalogResult(entries: [], failed: false)
    }
}

struct HomeFixtureHost: View {
    let auth: ShikimoriAuthController
    @State private var openedId: Int?
    @State private var watchRequest: HomeWatchRequest?
    @State private var consumedCount = 0

    var body: some View {
        ZStack {
            HomeView(
                auth: auth,
                onOpenDetails: { openDetails($0) },
                onWatch: { openWatch($0) },
                onOpenSchedule: {}
            )
            if let id = openedId {
                AnimeDetailsView(
                    auth: auth,
                    configuration: .testing(),
                    shikimoriId: id,
                    repository: HomeFixture.detailsRepository,
                    onClose: { closeDetails() },
                    onOpenAnime: { _ in },
                    currentUserId: HomeFixture.userId,
                    watchRequest: watchRequest,
                    onWatchRequestConsumed: {
                        consumedCount += 1
                        watchRequest = nil
                    }
                )
                .id(id)
            }
        }
        .overlay(alignment: .topLeading) {
            if openedId != nil {
                Button("Закрыть карточку") { closeDetails() }
                    .accessibilityIdentifier("home.fixture.closeDetails")
                    .padding(8)
            }
        }
        .overlay(alignment: .topTrailing) {
            Text("\(consumedCount)")
                .font(.dsMono(10))
                .padding(4)
                .background(Color.black.opacity(0.6))
                .foregroundStyle(.white)
                .accessibilityIdentifier("home.fixture.autoWatchConsumed")
        }
    }

    private func openDetails(_ id: Int) {
        watchRequest = nil
        openedId = id
    }

    private func openWatch(_ id: Int) {
        watchRequest = HomeWatchRequest(shikimoriId: id, userId: HomeFixture.userId)
        openedId = id
    }

    private func closeDetails() {
        watchRequest = nil
        openedId = nil
    }
}
#endif

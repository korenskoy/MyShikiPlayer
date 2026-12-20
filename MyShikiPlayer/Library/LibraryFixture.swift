#if DEBUG
import Foundation
import SwiftUI

/// Local UI test for Library card mutations: no signed-in account and no
/// network. Launch with `-library-ui-test`; add `-library-mutation-fail-once`
/// to check the error banner and retry.
enum LibraryFixture {
    static let titleLanguageEnabled = ProcessInfo.processInfo.arguments.contains("-title-language-ui-test")
    static let enabled = ProcessInfo.processInfo.arguments.contains("-library-ui-test") || titleLanguageEnabled
    static let detailsEnabled = ProcessInfo.processInfo.arguments.contains("-library-details-rate-ui-test")
    static let profileNavigationEnabled = ProcessInfo.processInfo.arguments.contains("-library-profile-navigation-ui-test")
    static let filteredEnabled = ProcessInfo.processInfo.arguments.contains("-library-filtered-ui-test")
    static let userId = 42

    static let statusBuckets: [UserStatBucket] = [
        UserStatBucket(id: 1, groupedId: "watching", name: "watching", size: 2, value: nil, type: nil),
        UserStatBucket(id: 2, groupedId: "planned", name: "planned", size: 1, value: nil, type: nil),
    ]

    @MainActor
    static func makeFilter() -> AnimeFilterViewModel {
        let filter = AnimeFilterViewModel(scope: "library-ui-test")
        filter.reset()
        if filteredEnabled {
            filter.selectedStatuses = [.released]
        }
        return filter
    }

    @MainActor
    static let rateService = LibraryFixtureRateService()

    @MainActor
    static func makeModel() -> AnimeListViewModel {
        AnimeListViewModel(
            saveRate: { change, configuration, userId in
                try await change.save(using: rateService, configuration: configuration, userId: userId)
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
            animeEpisodesAired: 3,
            titleRomaji: titleLanguageEnabled ? "Beta Test" : nil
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
            animeEpisodesAired: 0,
            titleRomaji: titleLanguageEnabled ? "Zeta Ten" : nil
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
            animeEpisodesAired: 5,
            titleRomaji: titleLanguageEnabled ? "Alpha Ongoing" : nil
        )
    ]
}

@MainActor
final class LibraryFixtureRateService: UserRateMutating {
    private struct Rate {
        let animeId: Int
        let userId: Int
        var status: String
        var score: Int
        var episodes: Int
        var rewatches: Int
        var note: String
    }

    private var rates: [Int: Rate] = [
        1: Rate(
            animeId: 100, userId: 42, status: "watching", score: 7,
            episodes: 1, rewatches: 2, note: "Старая заметка"
        ),
        2: Rate(
            animeId: 101, userId: 42, status: "planned", score: 0,
            episodes: 0, rewatches: 0, note: ""
        ),
        3: Rate(
            animeId: 102, userId: 42, status: "watching", score: 9,
            episodes: 4, rewatches: 1, note: "Онгоинг"
        )
    ]
    private var failNext = ProcessInfo.processInfo.arguments.contains("-library-mutation-fail-once")

    func updateUserRate(
        configuration: ShikimoriConfiguration,
        animeId: Int,
        userId: Int,
        rateId: Int,
        changes: UserRatePatch
    ) async throws -> UserRateMutationResult {
        if failNext {
            failNext = false
            throw URLError(.notConnectedToInternet)
        }
        guard var rate = rates[rateId], rate.animeId == animeId, rate.userId == userId else {
            throw URLError(.badServerResponse)
        }
        if let status = changes.status { rate.status = status }
        if let score = changes.score { rate.score = score }
        if let episodes = changes.episodesWatched { rate.episodes = episodes }
        if let rewatches = changes.rewatches { rate.rewatches = rewatches }
        if let text = changes.text { rate.note = text }
        rates[rateId] = rate
        return UserRateMutationResult(
            rateId: rateId,
            status: rate.status,
            score: rate.score,
            episodesWatched: rate.episodes,
            rewatches: rate.rewatches,
            text: rate.note
        )
    }

    func fetchUserRate(configuration: ShikimoriConfiguration, rateId: Int) async throws -> UserRateV2 {
        guard let rate = rates[rateId] else { throw URLError(.badServerResponse) }
        return UserRateV2(
            id: rateId,
            userId: rate.userId,
            targetId: rate.animeId,
            targetType: "Anime",
            score: rate.score,
            status: rate.status,
            rewatches: rate.rewatches,
            episodes: rate.episodes,
            volumes: 0,
            chapters: 0,
            text: rate.note,
            textHtml: rate.note,
            createdAt: Date(timeIntervalSince1970: 0),
            updatedAt: Date(timeIntervalSince1970: 0)
        )
    }

    func createUserRate(
        configuration: ShikimoriConfiguration,
        animeId: Int,
        userId: Int,
        status: String,
        score: Int?,
        episodesWatched: Int?
    ) async throws -> UserRateMutationResult {
        if failNext {
            failNext = false
            throw URLError(.notConnectedToInternet)
        }
        let rateId = (rates.keys.max() ?? 0) + 1
        let episodes = episodesWatched ?? 0
        let value = score ?? 0
        rates[rateId] = Rate(
            animeId: animeId, userId: userId, status: status, score: value,
            episodes: episodes, rewatches: 0, note: ""
        )
        return UserRateMutationResult(
            rateId: rateId, status: status, score: value,
            episodesWatched: episodes, rewatches: 0, text: ""
        )
    }

    func setAnimeStatus(
        configuration: ShikimoriConfiguration,
        userId: Int,
        animeId: Int,
        status: String,
        isCurrentUser: () -> Bool
    ) async throws -> UserRateMutationResult {
        guard isCurrentUser() else { throw CancellationError() }
        guard userId > 0, animeId > 0 else { throw URLError(.badServerResponse) }
        let result: UserRateMutationResult
        if let rateId = rates.first(where: {
            $0.value.animeId == animeId && $0.value.userId == userId
        })?.key {
            result = try await updateUserRate(
                configuration: configuration,
                animeId: animeId,
                userId: userId,
                rateId: rateId,
                changes: UserRatePatch(status: status)
            )
        } else {
            result = try await createUserRate(
                configuration: configuration,
                animeId: animeId,
                userId: userId,
                status: status,
                score: nil,
                episodesWatched: nil
            )
        }
        CacheEvents.postUserRateChanged(
            animeId: animeId, userId: userId, payload: result.cachePayload()
        )
        return result
    }

    func deleteUserRate(
        configuration: ShikimoriConfiguration,
        animeId: Int,
        userId: Int,
        rateId: Int
    ) async throws {
        rates.removeValue(forKey: rateId)
    }

    func toggleFavorite(
        configuration: ShikimoriConfiguration,
        animeId: Int,
        userId: Int,
        currentlyFavorite: Bool
    ) async throws -> Bool {
        !currentlyFavorite
    }
}

struct LibraryProfileFixtureHost: View {
    let auth: ShikimoriAuthController
    @StateObject private var history: NavigationHistoryStore
    @State private var requestedTab: AnimeListViewModel.StatusTab?

    init(auth: ShikimoriAuthController) {
        self.auth = auth
        let defaults = UserDefaults(suiteName: "LibraryProfileFixture.\(UUID().uuidString)")!
        _history = StateObject(wrappedValue: NavigationHistoryStore(defaults: defaults))
    }

    var body: some View {
        VStack(spacing: 0) {
            if history.currentEntry == .branch(.myLists) {
                HStack {
                    Button("Назад к профилю") {
                        _ = history.goBack()
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("libraryProfile.back")
                    Spacer()
                }
                .padding(.horizontal, 28)
                .padding(.top, 12)
                LibraryView(
                    auth: auth,
                    requestedTab: requestedTab,
                    onRequestedTabConsumed: { requestedTab = nil },
                    onOpenDetails: { _ in }
                )
            } else {
                VStack(alignment: .leading, spacing: 24) {
                    ProfileStatusBar(buckets: LibraryFixture.statusBuckets) { status in
                        requestedTab = status
                        history.push(.branch(.myLists))
                    }
                    Button("Мои списки") {
                        history.push(.branch(.myLists))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("libraryProfile.openLibrary")
                    Spacer()
                }
                .padding(40)
            }
        }
        .onAppear {
            if history.currentEntry == nil {
                history.push(.branch(.profile))
            }
        }
    }
}

struct LibraryFixtureHost: View {
    let auth: ShikimoriAuthController
    let showsTitleLanguagePicker: Bool
    @State private var openedId: Int?

    init(auth: ShikimoriAuthController, showsTitleLanguagePicker: Bool = false) {
        self.auth = auth
        self.showsTitleLanguagePicker = showsTitleLanguagePicker
    }

    var body: some View {
        if showsTitleLanguagePicker {
            VStack(spacing: 0) {
                HStack(alignment: .top) {
                    TitleLanguagePicker()
                        .frame(maxWidth: 420, alignment: .leading)
                    Spacer()
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 12)
                Divider()
                library
            }
        } else {
            library
        }
    }

    private var library: some View {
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

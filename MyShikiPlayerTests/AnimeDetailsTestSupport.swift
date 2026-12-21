import XCTest
@testable import MyShikiPlayer

extension AnimeDetailsViewModelTests {
    // MARK: - Helpers

    func makeViewModel(
        repository: AnimeDetailsRepository,
        shikimoriId: Int = 1,
        currentUserId: Int? = nil,
        mutations: UserRateMutating? = nil,
        settingsDefaults: UserDefaults? = nil
    ) -> AnimeDetailsViewModel {
        // Default param expressions are evaluated in nonisolated context, so
        // a @MainActor `NoopUserRateMutating()` can't be the literal default —
        // resolve here where we have main-actor isolation.
        let resolvedDefaults = settingsDefaults
            ?? UserDefaults(suiteName: "AnimeDetailsViewModelTests.\(UUID().uuidString)")!
        return AnimeDetailsViewModel(
            shikimoriId: shikimoriId,
            configuration: .testing(),
            currentUserId: currentUserId,
            session: PlaybackSession(),
            kodikClient: KodikClient(),
            repository: repository,
            mutations: mutations ?? NoopUserRateMutating(),
            settingsDefaults: resolvedDefaults
        )
    }

    func loaded(
        detail: AnimeDetail,
        catalog: [KodikCatalogEntry] = [],
        related: [AnimeListItem] = []
    ) async -> AnimeDetailsViewModel {
        let repo = StubAnimeDetailsRepository()
        repo.snapshotResult = .success(
            makeSnapshot(detail: detail, catalog: catalog, related: related)
        )
        let viewModel = makeViewModel(repository: repo, shikimoriId: detail.id)
        await viewModel.load()
        return viewModel
    }

    func makeSnapshot(
        detail: AnimeDetail,
        catalog: [KodikCatalogEntry] = [],
        related: [AnimeListItem] = []
    ) -> AnimeDetailRepo.Snapshot {
        AnimeDetailRepo.Snapshot(
            detail: detail,
            stats: nil,
            kodikCatalog: catalog,
            screenshots: [],
            videos: detail.videos ?? [],
            related: related,
            franchiseItems: []
        )
    }

    func makeCatalogEntry(translationId: Int, episodes: [Int]) -> KodikCatalogEntry {
        let map = Dictionary(uniqueKeysWithValues: episodes.map { ($0, "https://kodik/\($0)") })
        return KodikCatalogEntry(
            translation: KodikTranslation(id: translationId, title: "Studio \(translationId)", kind: .voice),
            episodes: map,
            fallbackLink: nil
        )
    }

    func makeListItem(id: Int, name: String) -> AnimeListItem {
        AnimeListItem(
            id: id,
            name: name,
            russian: nil,
            image: nil,
            url: nil,
            kind: "tv",
            score: nil,
            status: "released",
            episodes: 12,
            episodesAired: 12,
            airedOn: nil,
            releasedOn: nil
        )
    }

    func makeDetail(
        id: Int = 1,
        name: String = "Anime",
        russian: String? = "Аниме",
        status: String? = "released",
        anons: Bool? = nil,
        ongoing: Bool? = nil,
        episodes: Int? = 12,
        episodesAired: Int? = 12,
        image: AnimeImageURLs? = nil,
        videos: [AnimeVideoREST]? = nil,
        favoured: Bool? = nil,
        userRate: UserRateREST? = nil
    ) -> AnimeDetail {
        AnimeDetail(
            id: id,
            name: name,
            russian: russian,
            image: image,
            url: nil,
            kind: "tv",
            score: "7.5",
            status: status,
            episodes: episodes,
            episodesAired: episodesAired,
            airedOn: nil,
            releasedOn: nil,
            rating: nil,
            english: nil,
            japanese: nil,
            synonyms: nil,
            licenseNameRu: nil,
            duration: 24,
            description: nil,
            descriptionHtml: nil,
            descriptionSource: nil,
            franchise: nil,
            favoured: favoured,
            anons: anons,
            ongoing: ongoing,
            threadId: nil,
            topicId: nil,
            myanimelistId: nil,
            updatedAt: nil,
            nextEpisodeAt: nil,
            fansubbers: nil,
            fandubbers: nil,
            licensors: nil,
            genres: nil,
            studios: nil,
            videos: videos,
            screenshots: nil,
            userRate: userRate
        )
    }
}

// MARK: - Test doubles

actor DetailsTitleSourceMock: SourceAdapter {
    nonisolated let provider: SourceProvider = .kodik

    func resolve(request: SourceResolutionRequest) async throws -> SourceResolutionResult {
        SourceResolutionResult(streams: [
            SourceStream(
                qualityLabel: "720p",
                studioLabel: "Studio",
                studioId: request.preferredTranslationId ?? 7,
                url: URL(fileURLWithPath: "/sample/\(request.episode)"),
                openingRangeSeconds: nil,
                endingRangeSeconds: nil
            ),
        ])
    }
}

@MainActor
final class StubAnimeDetailsRepository: AnimeDetailsRepository {
    var cached: AnimeDetailRepo.Snapshot?
    var snapshotResult: Result<AnimeDetailRepo.Snapshot, Error> = .failure(DetailsStubError.notSet)
    var reloadKodikResult = KodikCatalogResult(entries: [], failed: true)
    private(set) var snapshotCallCount = 0
    private(set) var reloadKodikCallCount = 0

    func cachedSnapshot(id: Int, allowStale: Bool) -> AnimeDetailRepo.Snapshot? {
        cached
    }

    func snapshot(
        id: Int,
        configuration: ShikimoriConfiguration,
        kodikClient: KodikClient,
        forceRefresh: Bool
    ) async throws -> AnimeDetailRepo.Snapshot {
        snapshotCallCount += 1
        return try snapshotResult.get()
    }

    func reloadKodikCatalog(id: Int, kodikClient: KodikClient) async -> KodikCatalogResult {
        reloadKodikCallCount += 1
        return reloadKodikResult
    }
}

enum DetailsStubError: Error {
    case unreachable
    case notSet
}

/// Default mutation stub used by VM tests that don't exercise mutation paths.
/// Each method traps if invoked — tests that need mutation behaviour should
/// provide their own conforming double.
@MainActor
private final class NoopUserRateMutating: UserRateMutating {
    func updateUserRate(
        configuration: ShikimoriConfiguration,
        animeId: Int,
        userId: Int,
        rateId: Int,
        changes: UserRatePatch
    ) async throws -> UserRateMutationResult {
        XCTFail("Unexpected updateUserRate call in non-mutation test")
        throw DetailsStubError.unreachable
    }

    func fetchUserRate(
        configuration: ShikimoriConfiguration,
        rateId: Int
    ) async throws -> UserRateV2 {
        XCTFail("Unexpected fetchUserRate call in non-mutation test")
        throw DetailsStubError.unreachable
    }

    func createUserRate(
        configuration: ShikimoriConfiguration,
        animeId: Int,
        userId: Int,
        entry: NewUserRate
    ) async throws -> UserRateMutationResult {
        XCTFail("Unexpected createUserRate call in non-mutation test")
        throw DetailsStubError.unreachable
    }

    func deleteUserRate(
        configuration: ShikimoriConfiguration,
        animeId: Int,
        userId: Int,
        rateId: Int
    ) async throws {
        XCTFail("Unexpected deleteUserRate call in non-mutation test")
        throw DetailsStubError.unreachable
    }

    func toggleFavorite(
        configuration: ShikimoriConfiguration,
        animeId: Int,
        userId: Int,
        currentlyFavorite: Bool
    ) async throws -> Bool {
        XCTFail("Unexpected toggleFavorite call in non-mutation test")
        throw DetailsStubError.unreachable
    }
}

/// Records calls and returns canned `UserRateMutationResult`s — used by
/// tests that need to drive a user_rate mutation without going to the network.
@MainActor
final class StubUserRateMutating: UserRateMutating {
    var nextUpdateResult: UserRateMutationResult?
    var nextCreateResult: UserRateMutationResult?
    var onUpdate: ((UserRatePatch) async throws -> UserRateMutationResult)?
    private(set) var updateCallCount = 0
    private(set) var createCallCount = 0
    private(set) var updatedStatus: String?
    private(set) var updatedEpisodesWatched: Int?
    private(set) var updatedChanges: UserRatePatch?
    private(set) var createdStatus: String?
    private(set) var createdEpisodesWatched: Int?

    func updateUserRate(
        configuration: ShikimoriConfiguration,
        animeId: Int,
        userId: Int,
        rateId: Int,
        changes: UserRatePatch
    ) async throws -> UserRateMutationResult {
        updateCallCount += 1
        if let onUpdate { return try await onUpdate(changes) }
        guard let result = nextUpdateResult else {
            XCTFail("updateUserRate called without nextUpdateResult set")
            throw DetailsStubError.notSet
        }
        updatedStatus = changes.status
        updatedEpisodesWatched = changes.episodesWatched
        updatedChanges = changes
        return result
    }

    func fetchUserRate(
        configuration: ShikimoriConfiguration,
        rateId: Int
    ) async throws -> UserRateV2 {
        XCTFail("Unexpected fetchUserRate call in stub")
        throw DetailsStubError.unreachable
    }

    func createUserRate(
        configuration: ShikimoriConfiguration,
        animeId: Int,
        userId: Int,
        entry: NewUserRate
    ) async throws -> UserRateMutationResult {
        createCallCount += 1
        createdStatus = entry.status
        createdEpisodesWatched = entry.episodesWatched
        guard let result = nextCreateResult else {
            XCTFail("createUserRate called without nextCreateResult set")
            throw DetailsStubError.notSet
        }
        return result
    }

    func deleteUserRate(
        configuration: ShikimoriConfiguration,
        animeId: Int,
        userId: Int,
        rateId: Int
    ) async throws {
        // no-op — tests that need to assert delete behaviour can subclass.
    }

    func toggleFavorite(
        configuration: ShikimoriConfiguration,
        animeId: Int,
        userId: Int,
        currentlyFavorite: Bool
    ) async throws -> Bool {
        XCTFail("Unexpected toggleFavorite call in stub")
        throw DetailsStubError.unreachable
    }
}

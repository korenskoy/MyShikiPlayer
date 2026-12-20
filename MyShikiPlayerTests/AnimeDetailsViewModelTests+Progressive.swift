import XCTest
@testable import MyShikiPlayer

extension AnimeDetailsViewModelTests {
    func testLoadShowsDetailAndWatchBeforeSecondaryCompletes() async {
        let detail = makeDetail(id: 42, name: "Primary", russian: "Основное", episodes: 12, episodesAired: 12)
        let catalog = [
            makeCatalogEntry(translationId: 7, episodes: [1, 2, 3]),
            makeCatalogEntry(translationId: 9, episodes: [1, 2, 3]),
        ]
        let primary = makeSnapshot(detail: detail, catalog: catalog)
        let staleFullDetail = makeDetail(
            id: 42, name: "Primary", russian: "Основное", episodes: 12, episodesAired: 12,
            userRate: UserRateREST(id: 1, score: 5, status: "watching", episodes: 0, rewatches: 0)
        )
        let full = makeSnapshot(
            detail: staleFullDetail,
            catalog: catalog,
            related: [makeListItem(id: 100, name: "Related")]
        )
        let repo = ProgressiveDetailsRepository(responses: [
            .init(primary: primary, full: full, deferFull: true)
        ])
        let viewModel = makeViewModel(repository: repo, shikimoriId: 42)
        let load = Task { await viewModel.load() }
        await repo.waitForCallCount(1)

        XCTAssertEqual(viewModel.detail?.id, 42)
        XCTAssertEqual(viewModel.title, "Основное")
        XCTAssertEqual(viewModel.state, .content)
        XCTAssertTrue(viewModel.primaryResolved)
        XCTAssertTrue(viewModel.canWatch)
        let initialTranslationId = viewModel.selectedTranslationId
        XCTAssertNotNil(initialTranslationId)
        let chosenTranslationId = initialTranslationId == 7 ? 9 : 7
        XCTAssertTrue(viewModel.related.isEmpty)
        XCTAssertEqual(repo.callCount, 1)

        viewModel.apply(mutationResult: UserRateMutationResult(
            rateId: 1, status: "completed", score: 9, episodesWatched: 2
        ))
        viewModel.translations.choose(TranslationOption(
            provider: .kodik, studioId: chosenTranslationId, author: "Studio \(chosenTranslationId)",
            language: "ru", kind: "озвучка"
        ))
        repo.releaseFull(callIndex: 0)
        await load.value

        XCTAssertEqual(viewModel.related.map(\.id), [100])
        XCTAssertEqual(viewModel.userStatus, "completed")
        XCTAssertEqual(viewModel.userScore, 9)
        XCTAssertEqual(viewModel.userEpisodesWatched, 2)
        XCTAssertEqual(viewModel.selectedTranslationId, chosenTranslationId)
    }

    func testSupersededLoadDoesNotOverwriteNewerContent() async {
        let catalog = [makeCatalogEntry(translationId: 7, episodes: [1])]
        let oldDetail = makeDetail(id: 42, name: "Old", russian: "Старое")
        let newDetail = makeDetail(id: 42, name: "New", russian: "Новое")
        let oldPrimary = makeSnapshot(detail: oldDetail, catalog: catalog)
        let oldFull = makeSnapshot(
            detail: oldDetail, catalog: catalog,
            related: [makeListItem(id: 100, name: "Old related")]
        )
        let newPrimary = makeSnapshot(detail: newDetail, catalog: catalog)
        let newFull = makeSnapshot(
            detail: newDetail, catalog: catalog,
            related: [makeListItem(id: 200, name: "New related")]
        )
        let repo = ProgressiveDetailsRepository(responses: [
            .init(primary: oldPrimary, full: oldFull, deferPrimary: true),
            .init(primary: newPrimary, full: newFull),
        ])
        let viewModel = makeViewModel(repository: repo, shikimoriId: 42)

        let oldLoad = Task { await viewModel.load() }
        await repo.waitForCallCount(1)
        await viewModel.load()
        XCTAssertEqual(viewModel.title, "Новое")
        XCTAssertEqual(viewModel.related.map(\.id), [200])

        repo.releasePrimary(callIndex: 0)
        await oldLoad.value

        XCTAssertEqual(viewModel.title, "Новое")
        XCTAssertEqual(viewModel.related.map(\.id), [200])
        guard case .content = viewModel.state else {
            return XCTFail("Expected newer content to stay, got \(viewModel.state)")
        }
    }

    func testCanceledLoadDoesNotOverwriteNewerContent() async {
        let catalog = [makeCatalogEntry(translationId: 7, episodes: [1])]
        let oldDetail = makeDetail(id: 42, name: "Old", russian: "Старое")
        let newDetail = makeDetail(id: 42, name: "New", russian: "Новое")
        let oldPrimary = makeSnapshot(detail: oldDetail, catalog: catalog)
        let oldFull = makeSnapshot(
            detail: oldDetail, catalog: catalog,
            related: [makeListItem(id: 100, name: "Old related")]
        )
        let newPrimary = makeSnapshot(detail: newDetail, catalog: catalog)
        let newFull = makeSnapshot(
            detail: newDetail, catalog: catalog,
            related: [makeListItem(id: 200, name: "New related")]
        )
        let repo = ProgressiveDetailsRepository(responses: [
            .init(primary: oldPrimary, full: oldFull, deferPrimary: true),
            .init(primary: newPrimary, full: newFull),
        ])
        let viewModel = makeViewModel(repository: repo, shikimoriId: 42)

        let oldLoad = Task { await viewModel.load() }
        await repo.waitForCallCount(1)
        oldLoad.cancel()
        XCTAssertFalse(viewModel.primaryResolved)
        await viewModel.load()
        repo.releasePrimary(callIndex: 0)
        await oldLoad.value

        XCTAssertEqual(viewModel.title, "Новое")
        XCTAssertEqual(viewModel.related.map(\.id), [200])
        guard case .content = viewModel.state else {
            return XCTFail("Expected newer content to stay, got \(viewModel.state)")
        }
    }
}

@MainActor
private final class ProgressiveDetailsRepository: AnimeDetailsRepository {
    struct Response {
        let primary: AnimeDetailRepo.Snapshot
        let full: AnimeDetailRepo.Snapshot
        var deferPrimary = false
        var deferFull = false
    }

    private let responses: [Response]
    private(set) var callCount = 0
    private var callWaiters: [CheckedContinuation<Void, Never>] = []
    private var primaryGates: [Int: CheckedContinuation<Void, Never>] = [:]
    private var fullGates: [Int: CheckedContinuation<Void, Never>] = [:]

    init(responses: [Response]) {
        self.responses = responses
    }

    func cachedSnapshot(id: Int, allowStale: Bool) -> AnimeDetailRepo.Snapshot? { nil }

    func snapshot(
        id: Int,
        configuration: ShikimoriConfiguration,
        kodikClient: KodikClient,
        forceRefresh: Bool
    ) async throws -> AnimeDetailRepo.Snapshot {
        try await loadSnapshot(
            id: id, configuration: configuration, kodikClient: kodikClient,
            forceRefresh: forceRefresh, onPrimary: { _ in }
        )
    }

    func loadSnapshot(
        id: Int,
        configuration: ShikimoriConfiguration,
        kodikClient: KodikClient,
        forceRefresh: Bool,
        onPrimary: @escaping (AnimeDetailRepo.Snapshot) -> Void
    ) async throws -> AnimeDetailRepo.Snapshot {
        let index = callCount
        callCount += 1
        callWaiters.forEach { $0.resume() }
        callWaiters.removeAll()
        let response = responses[index]
        if response.deferPrimary {
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                primaryGates[index] = continuation
            }
        }
        onPrimary(response.primary)
        if response.deferFull {
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                fullGates[index] = continuation
            }
        }
        return response.full
    }

    func waitForCallCount(_ expected: Int) async {
        while callCount < expected {
            await withCheckedContinuation { callWaiters.append($0) }
        }
    }

    func releasePrimary(callIndex: Int) {
        primaryGates.removeValue(forKey: callIndex)?.resume(returning: ())
    }

    func releaseFull(callIndex: Int) {
        fullGates.removeValue(forKey: callIndex)?.resume(returning: ())
    }

    func reloadKodikCatalog(id: Int, kodikClient: KodikClient) async -> KodikCatalogResult {
        KodikCatalogResult(entries: [], failed: false)
    }
}

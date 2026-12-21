import XCTest
@testable import MyShikiPlayer

@MainActor
final class GuestCatalogModelTests: XCTestCase {
    func testEntryStateKeepsGuestOnCancelAndClearsOnSignOut() {
        var state = GuestEntryState()
        state.enterGuestCatalog()
        XCTAssertTrue(state.isBrowsingCatalog)
        XCTAssertNil(state.pendingDetailId)

        state.requestSignIn(returnToDetailId: 101)
        state.signInEnded(success: false)
        XCTAssertTrue(state.isBrowsingCatalog)
        XCTAssertNil(state.pendingDetailId)

        state.requestSignIn(returnToDetailId: 101)
        state.signInEnded(success: true)
        XCTAssertFalse(state.isBrowsingCatalog)
        XCTAssertEqual(state.pendingDetailId, 101)
        XCTAssertEqual(state.consumePendingDetailId(), 101)
        XCTAssertNil(state.pendingDetailId)

        state.enterGuestCatalog()
        state.requestSignIn(returnToDetailId: 202)
        state.signInEnded(success: true)
        XCTAssertEqual(state.pendingDetailId, 202)
        state.signedOut()
        XCTAssertFalse(state.isBrowsingCatalog)
        XCTAssertNil(state.pendingDetailId)
    }

    func testCancelledBrowserTimeoutCannotEndTheNextSignIn() async throws {
        let auth = ShikimoriAuthController()
        let first = Task { try await auth.waitForOAuthCallbackCode(timeoutSeconds: 0.2) }
        await waitFor { auth.isWaitingForBrowser }
        auth.cancelPendingSignIn()

        do {
            _ = try await first.value
            XCTFail("Cancelled sign-in must not return a code")
        } catch ShikimoriOAuthBrowserLoginError.userCancelled {
            XCTAssertFalse(auth.isWaitingForBrowser)
        }

        let second = Task { try await auth.waitForOAuthCallbackCode(timeoutSeconds: 3) }
        await waitFor { auth.isWaitingForBrowser }
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertTrue(auth.isWaitingForBrowser)
        auth.cancelPendingSignIn()

        do {
            _ = try await second.value
            XCTFail("Cancelled sign-in must not return a code")
        } catch ShikimoriOAuthBrowserLoginError.userCancelled {
            XCTAssertFalse(auth.isWaitingForBrowser)
        }
    }

    func testModelLoadsPagesSearchesAndRetriesWithoutAutoDetails() async {
        let service = GuestCatalogFakeService()
        service.pages = [
            1: (1...20).map { makeItem(id: $0) },
            2: [makeItem(id: 20), makeItem(id: 21), makeItem(id: 21)],
        ]
        let model = GuestCatalogModel(service: service)
        XCTAssertTrue(model.items.isEmpty)
        XCTAssertEqual(service.detailRequestCount, 0)

        model.loadInitialIfNeeded()
        model.loadInitialIfNeeded()
        await waitFor { !model.isLoading }
        XCTAssertEqual(model.items.map(\.id), Array(1...20))
        XCTAssertFalse(model.reachedEnd)
        XCTAssertEqual(service.detailRequestCount, 0)
        let firstQuery = service.queries.first
        XCTAssertEqual(firstQuery?.rating, GuestCatalogPolicy.ratingParameter)
        XCTAssertEqual(firstQuery?.censored, true)
        XCTAssertNil(firstQuery?.mylist)

        service.failCatalog = true
        model.loadNextPage()
        await waitFor { !model.isLoadingMore }
        XCTAssertNotNil(model.loadMoreErrorMessage)
        XCTAssertEqual(model.items.count, 20)

        service.failCatalog = false
        model.loadNextPage()
        await waitFor { !model.isLoadingMore }
        XCTAssertNil(model.loadMoreErrorMessage)
        XCTAssertEqual(model.items.map(\.id), Array(1...21))
        XCTAssertTrue(model.reachedEnd)
        XCTAssertEqual(service.queries.last?.page, 2)

        service.pages = [1: [makeItem(id: 99)]]
        model.search("  naruto  ")
        await waitFor { !model.isLoading && model.items.map(\.id) == [99] }
        XCTAssertEqual(model.submittedSearch, "naruto")
        XCTAssertEqual(service.queries.last?.search, "naruto")
        XCTAssertEqual(service.queries.last?.page, 1)

        service.failCatalog = true
        model.retry()
        await waitFor { !model.isLoading }
        XCTAssertNotNil(model.errorMessage)
        XCTAssertTrue(model.items.isEmpty)

        service.failCatalog = false
        service.pages = [1: [makeItem(id: 7)]]
        model.retry()
        await waitFor { !model.isLoading && model.items.map(\.id) == [7] }
        XCTAssertNil(model.errorMessage)
        XCTAssertTrue(model.reachedEnd)
    }

    func testModelRejectsWrongIdAndDisallowedDetailAndDoesNotRequestOnCardSelectionAlone() async throws {
        let service = GuestCatalogFakeService()
        let model = GuestCatalogModel(service: service)
        let item = makeItem(id: 42)

        service.details[42] = try makeDetail(id: 99, rating: "pg_13")
        model.select(item)
        await waitFor { !model.isDetailLoading }
        XCTAssertNil(model.detail)
        XCTAssertNil(model.confirmedDetailId)
        XCTAssertNotNil(model.detailErrorMessage)
        XCTAssertEqual(model.selectedItem?.id, 42)

        for rating in ["r", "r_plus", "rx", "none", "unknown"] {
            service.details[42] = try makeDetail(id: 42, rating: rating)
            model.select(item)
            await waitFor { !model.isDetailLoading }
            XCTAssertNil(model.detail, rating)
            XCTAssertNil(model.confirmedDetailId, rating)
            XCTAssertNotNil(model.detailErrorMessage, rating)
        }

        service.details[42] = try makeDetail(id: 42, rating: "pg_13")
        model.select(item)
        await waitFor { !model.isDetailLoading }
        XCTAssertEqual(model.detail?.id, 42)
        XCTAssertEqual(model.confirmedDetailId, 42)
        XCTAssertNil(model.detailErrorMessage)

        model.closeDetail()
        XCTAssertNil(model.selectedItem)
        XCTAssertNil(model.detail)
        XCTAssertNil(model.confirmedDetailId)
        let before = service.detailRequestCount
        model.select(makeItem(id: 0))
        XCTAssertEqual(service.detailRequestCount, before)
    }

    private func waitFor(
        timeout: TimeInterval = 2,
        _ condition: @escaping () -> Bool
    ) async {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() { return }
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTFail("Timed out waiting for condition")
    }
}

@MainActor
private final class GuestCatalogFakeService: GuestCatalogServing {
    var pages: [Int: [AnimeListItem]] = [:]
    var details: [Int: AnimeDetail] = [:]
    var queries: [AnimeListQuery] = []
    var failCatalog = false
    var detailRequestCount = 0

    @MainActor func fetchCatalog(query: AnimeListQuery) async throws -> [AnimeListItem] {
        queries.append(query)
        if failCatalog { throw GuestCatalogError.httpStatus(500) }
        return pages[query.page ?? 1] ?? []
    }

    @MainActor func fetchDetail(id: Int) async throws -> AnimeDetail {
        detailRequestCount += 1
        guard let detail = details[id] else { throw GuestCatalogError.invalidID }
        return detail
    }
}

private func makeItem(id: Int) -> AnimeListItem {
    AnimeListItem(
        id: id,
        name: "Guest \(id)",
        russian: "Гость \(id)",
        image: nil,
        url: nil,
        kind: "tv",
        score: "8.0",
        status: "released",
        episodes: 12,
        episodesAired: 12,
        airedOn: "2024-01-01",
        releasedOn: "2024-01-01"
    )
}

private func makeDetail(id: Int, rating: String) throws -> AnimeDetail {
    let json = #"{"id":\#(id),"name":"Guest","rating":"\#(rating)"}"#
    return try JSONDecoder().decode(AnimeDetail.self, from: Data(json.utf8))
}

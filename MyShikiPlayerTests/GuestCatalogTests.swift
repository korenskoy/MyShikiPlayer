//
//  GuestCatalogTests.swift
//  MyShikiPlayerTests
//

import Foundation
import XCTest
@testable import MyShikiPlayer

@MainActor
final class GuestCatalogClientTests: XCTestCase {
    func testCatalogSanitizesQueryAndSendsNoOwnerCredentials() async throws {
        let captured = GuestLockedBox<URLRequest?>(nil)
        let session = MockURLSession.make { request in
            captured.set(request)
            return (guestResponse(request), Data("[]".utf8))
        }
        let owner = ShikimoriConfiguration.testing(
            apiBaseURL: URL(string: "https://api.test")!,
            oauthBaseURL: URL(string: "https://shikimori.one")!
        ).withAccessToken("owner-token")
        let client = GuestCatalogClient(configuration: owner, session: session)
        var query = AnimeListQuery()
        query.page = 2
        query.limit = 20
        query.rating = "rx"
        query.censored = false
        query.mylist = "watching"
        query.search = "naruto"

        _ = try await client.fetchCatalog(query: query)

        let request = try XCTUnwrap(captured.get())
        let url = try XCTUnwrap(request.url)
        let components = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false))
        let items = Dictionary(
            uniqueKeysWithValues: (components.queryItems ?? []).map { ($0.name, $0.value ?? "") }
        )
        XCTAssertEqual(url.path, "/api/animes")
        XCTAssertEqual(items["rating"], GuestCatalogPolicy.ratingParameter)
        XCTAssertEqual(items["censored"], "true")
        XCTAssertNil(items["mylist"])
        XCTAssertEqual(items["search"], "naruto")
        XCTAssertEqual(items["page"], "2")
        XCTAssertEqual(request.httpMethod, "GET")
        XCTAssertNil(request.value(forHTTPHeaderField: "Authorization"))
        XCTAssertNil(request.value(forHTTPHeaderField: "Cookie"))
        XCTAssertEqual(request.value(forHTTPHeaderField: "User-Agent"), "MyShikiPlayerTests")
        XCTAssertEqual(GuestCatalogPolicy.allowedRatings, ["g", "pg", "pg_13"])
        for rating in ["r", "r_plus", "rx", "none", "unknown"] {
            XCTAssertFalse(GuestCatalogPolicy.allowedRatings.contains(rating))
        }
    }

    func testPosterURLAllowsOnlyOwnSystemAnimeOnStandardMirror() throws {
        let base = URL(string: "https://shikimori.one")!
        let relative = AnimeImageURLs(
            original: nil,
            preview: "/system/animes/preview/31964.jpg?1711944324",
            x96: nil,
            x48: nil
        )
        XCTAssertEqual(
            GuestCatalogPolicy.posterURL(for: relative, itemId: 31964, baseURL: base)?.absoluteString,
            "https://shikimori.one/system/animes/preview/31964.jpg?1711944324"
        )
        let absolute = AnimeImageURLs(
            original: "https://shikimori.me/system/animes/original/31964.jpg",
            preview: nil,
            x96: nil,
            x48: nil
        )
        XCTAssertEqual(
            GuestCatalogPolicy.posterURL(for: absolute, itemId: 31964, baseURL: base)?.absoluteString,
            "https://shikimori.me/system/animes/original/31964.jpg"
        )
        XCTAssertNil(GuestCatalogPolicy.posterURL(for: relative, itemId: 31965, baseURL: base))
        for raw in [
            "https://evil.example/system/animes/preview/31964.jpg",
            "http://shikimori.one/system/animes/preview/31964.jpg",
            "/system/user_images/31964.jpg",
            "/assets/globals/missing_preview.jpg",
            "//shikimori.one/system/animes/preview/31964.jpg",
            "/system/animes/preview/../31964.jpg",
            "/system/animes/preview/31964.jpg#fragment",
            "/system/animes/preview/31964.jpg?data=invalid",
            "/system/animes/%2F/31964.jpg",
        ] {
            let image = AnimeImageURLs(original: raw, preview: nil, x96: nil, x48: nil)
            XCTAssertNil(GuestCatalogPolicy.posterURL(for: image, itemId: 31964, baseURL: base), raw)
        }
        XCTAssertNil(GuestCatalogPolicy.posterURL(for: relative, itemId: 31964, baseURL: URL(string: "https://evil.example")!))
        XCTAssertNil(GuestCatalogPolicy.posterURL(for: nil, itemId: 31964, baseURL: base))
    }

    func testPosterLoaderCachesInMemoryAndDoesNotRepeatRequests() async throws {
        let pngBase64 = "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII="
        let pngData = try XCTUnwrap(Data(base64Encoded: pngBase64))
        let hits = GuestLockedBox<Int>(0)
        let captured = GuestLockedBox<URLRequest?>(nil)
        let session = MockURLSession.make { request in
            hits.set(hits.get() + 1)
            captured.set(request)
            return (guestResponse(request), pngData)
        }
        let owner = ShikimoriConfiguration.testing(
            apiBaseURL: URL(string: "https://api.test")!,
            oauthBaseURL: URL(string: "https://shikimori.one")!
        ).withAccessToken("owner-token")
        let loader = GuestPosterLoader(configuration: owner, session: session)
        let image = AnimeImageURLs(
            original: nil,
            preview: "/system/animes/preview/64.jpg?1711944324",
            x96: nil,
            x48: nil
        )
        let url = try XCTUnwrap(loader.posterURL(for: image, itemId: 64))
        await loader.load(url)
        await loader.load(url)
        await loader.load(url)
        XCTAssertEqual(hits.get(), 1)
        XCTAssertNotNil(loader.image(for: url))
        let request = try XCTUnwrap(captured.get())
        XCTAssertEqual(request.url, url)
        XCTAssertNil(request.value(forHTTPHeaderField: "Authorization"))
        XCTAssertNil(request.value(forHTTPHeaderField: "Cookie"))
        XCTAssertEqual(request.value(forHTTPHeaderField: "User-Agent"), "MyShikiPlayerTests")
    }

    func testPosterLoaderFailureUsesPlaceholderWithoutRetry() async throws {
        let hits = GuestLockedBox<Int>(0)
        let session = MockURLSession.make { request in
            hits.set(hits.get() + 1)
            return (guestResponse(request, status: 404), Data())
        }
        let loader = GuestPosterLoader(
            configuration: .testing(
                apiBaseURL: URL(string: "https://api.test")!,
                oauthBaseURL: URL(string: "https://shikimori.one")!
            ),
            session: session
        )
        let image = AnimeImageURLs(
            original: nil,
            preview: "/system/animes/preview/64.jpg",
            x96: nil,
            x48: nil
        )
        let url = try XCTUnwrap(loader.posterURL(for: image, itemId: 64))
        await loader.load(url)
        await loader.load(url)
        XCTAssertNil(loader.image(for: url))
        XCTAssertTrue(loader.failedURLs.contains(url))
        XCTAssertEqual(hits.get(), 1)
    }

    func testGuestConfigurationAndSessionDropOwnerStorage() {
        let owner = ShikimoriConfiguration.testing(
            apiBaseURL: URL(string: "https://api.test")!,
            oauthBaseURL: URL(string: "https://shikimori.one")!
        ).withAccessToken("owner-token")
        let clean = owner.sanitizedForGuest()
        XCTAssertNil(clean.accessToken)
        XCTAssertEqual(clean.clientId, "")
        XCTAssertEqual(clean.clientSecret, "")
        XCTAssertEqual(clean.redirectURI, "")
        XCTAssertEqual(clean.apiBaseURL, owner.apiBaseURL)
        let session = GuestCatalogClient.makeEphemeralSession()
        XCTAssertNil(session.configuration.urlCache)
        XCTAssertNil(session.configuration.httpCookieStorage)
        XCTAssertFalse(session.configuration.httpShouldSetCookies)
    }

    func testDetailRejectsWrongIdAndDisallowedRatings() async throws {
        let wrongID = Data(#"{"id":999,"name":"Wrong","rating":"pg_13"}"#.utf8)
        let wrongClient = GuestCatalogClient(
            configuration: .testing(apiBaseURL: URL(string: "https://api.test")!),
            session: MockURLSession.make { request in
                (guestResponse(request), wrongID)
            }
        )
        do {
            _ = try await wrongClient.fetchDetail(id: 42)
            XCTFail("Expected invalidID")
        } catch {
            XCTAssertEqual(error as? GuestCatalogError, .invalidID)
        }

        for rating in ["r", "r_plus", "rx", "none", "unknown"] {
            let restricted = Data(#"{"id":42,"name":"Restricted","rating":"\#(rating)"}"#.utf8)
            let client = GuestCatalogClient(
                configuration: .testing(apiBaseURL: URL(string: "https://api.test")!),
                session: MockURLSession.make { request in
                    (guestResponse(request), restricted)
                }
            )
            do {
                _ = try await client.fetchDetail(id: 42)
                XCTFail("Expected restrictedRating for \(rating)")
            } catch {
                XCTAssertEqual(error as? GuestCatalogError, .restrictedRating, rating)
            }
        }

        let missingRating = Data(#"{"id":42,"name":"Missing"}"#.utf8)
        let missingClient = GuestCatalogClient(
            configuration: .testing(apiBaseURL: URL(string: "https://api.test")!),
            session: MockURLSession.make { request in
                (guestResponse(request), missingRating)
            }
        )
        do {
            _ = try await missingClient.fetchDetail(id: 42)
            XCTFail("Expected restrictedRating for missing rating")
        } catch {
            XCTAssertEqual(error as? GuestCatalogError, .restrictedRating)
        }

        let valid = Data(#"{"id":42,"name":"Valid","rating":"pg_13"}"#.utf8)
        let validClient = GuestCatalogClient(
            configuration: .testing(apiBaseURL: URL(string: "https://api.test")!),
            session: MockURLSession.make { request in
                (guestResponse(request), valid)
            }
        )
        let detail = try await validClient.fetchDetail(id: 42)
        XCTAssertEqual(detail.id, 42)
        XCTAssertEqual(detail.rating, "pg_13")

        let hits = GuestLockedBox<Int>(0)
        let zeroClient = GuestCatalogClient(
            configuration: .testing(apiBaseURL: URL(string: "https://api.test")!),
            session: MockURLSession.make { request in
                hits.set(hits.get() + 1)
                return (guestResponse(request), Data("[]".utf8))
            }
        )
        do {
            _ = try await zeroClient.fetchDetail(id: 0)
            XCTFail("Expected invalidID")
        } catch {
            XCTAssertEqual(error as? GuestCatalogError, .invalidID)
        }
        XCTAssertEqual(hits.get(), 0)
    }

    func testUnauthorizedResponseDoesNotTouchOwnerLogsOrNotifications() async {
        let notifications = GuestLockedBox<Int>(0)
        let observer = NotificationCenter.default.addObserver(
            forName: .shikimoriUnauthorized, object: nil, queue: nil
        ) { _ in
            notifications.set(notifications.get() + 1)
        }
        defer { NotificationCenter.default.removeObserver(observer) }
        let logCount = NetworkLogStore.shared.entries.count
        let client = GuestCatalogClient(
            configuration: .testing(apiBaseURL: URL(string: "https://api.test")!),
            session: MockURLSession.make { request in
                (guestResponse(request, status: 401), Data())
            }
        )

        do {
            _ = try await client.fetchCatalog(query: GuestCatalogPolicy.makeQuery(search: "", page: 1))
            XCTFail("Expected httpStatus")
        } catch {
            XCTAssertEqual(error as? GuestCatalogError, .httpStatus(401))
        }
        XCTAssertEqual(notifications.get(), 0)
        XCTAssertEqual(NetworkLogStore.shared.entries.count, logCount)
    }
}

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

private func guestResponse(_ request: URLRequest, status: Int = 200) -> HTTPURLResponse {
    HTTPURLResponse(
        url: request.url!,
        statusCode: status,
        httpVersion: nil,
        headerFields: ["Content-Type": "application/json"]
    )!
}

private final class GuestLockedBox<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var value: Value

    init(_ value: Value) {
        self.value = value
    }

    func get() -> Value {
        lock.lock()
        defer { lock.unlock() }
        return value
    }

    func set(_ newValue: Value) {
        lock.lock()
        defer { lock.unlock() }
        value = newValue
    }
}

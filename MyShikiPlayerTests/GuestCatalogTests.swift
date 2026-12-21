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

    private func detailClient(_ data: Data) -> GuestCatalogClient {
        GuestCatalogClient(
            configuration: .testing(apiBaseURL: URL(string: "https://api.test")!),
            session: MockURLSession.make { request in
                (guestResponse(request), data)
            }
        )
    }

    private func assertDetailRejected(_ data: Data, error expected: GuestCatalogError) async {
        do {
            _ = try await detailClient(data).fetchDetail(id: 42)
            XCTFail("Expected \(expected)")
        } catch {
            XCTAssertEqual(error as? GuestCatalogError, expected)
        }
    }

    func testDetailRejectsWrongIdAndDisallowedRatings() async throws {
        let wrongID = Data(#"{"id":999,"name":"Wrong","rating":"pg_13"}"#.utf8)
        await assertDetailRejected(wrongID, error: .invalidID)

        for rating in ["r", "r_plus", "rx", "none", "unknown"] {
            let restricted = Data(#"{"id":42,"name":"Restricted","rating":"\#(rating)"}"#.utf8)
            await assertDetailRejected(restricted, error: .restrictedRating)
        }

        let missingRating = Data(#"{"id":42,"name":"Missing"}"#.utf8)
        await assertDetailRejected(missingRating, error: .restrictedRating)

        let valid = Data(#"{"id":42,"name":"Valid","rating":"pg_13"}"#.utf8)
        let detail = try await detailClient(valid).fetchDetail(id: 42)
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

//
//  PlayerShareContentTests.swift
//  MyShikiPlayerTests
//

import XCTest
@testable import MyShikiPlayer

final class PlayerShareContentTests: XCTestCase {
    private let configuration = ShikimoriConfiguration.testing(
        oauthBaseURL: URL(string: "https://shikimori.one")!
    )

    func testMessageUsesEpisodeAndOnlySharesTimeOnRequest() throws {
        let content = try XCTUnwrap(PlayerShareContent(shikimoriId: 123, episode: 3, configuration: configuration))
        XCTAssertEqual(content.message(), "Серия 3\nhttps://shikimori.one/animes/123")
        XCTAssertEqual(content.message(at: 125.9), "Серия 3 — 02:05\nhttps://shikimori.one/animes/123")
        XCTAssertEqual(content.message(at: 3_723), "Серия 3 — 1:02:03\nhttps://shikimori.one/animes/123")
        XCTAssertEqual(content.message(at: 0), "Серия 3 — 00:00\nhttps://shikimori.one/animes/123")
    }

    func testInvalidPositionDoesNotInventATime() throws {
        let content = try XCTUnwrap(PlayerShareContent(shikimoriId: 123, episode: 3, configuration: configuration))
        for value in [-5.0, .nan, .infinity, .greatestFiniteMagnitude] {
            XCTAssertEqual(content.message(at: value), content.message())
        }
    }

    func testPublicURLRequiresPositiveIDAndKnownHTTPSHost() {
        for host in ShikimoriHostsStore.knownMirrors {
            let mirror = ShikimoriConfiguration.testing(
                oauthBaseURL: URL(string: "https://\(host)")!
            )
            XCTAssertEqual(
                PlayerShareContent.publicURL(shikimoriId: 777, configuration: mirror),
                URL(string: "https://\(host)/animes/777")
            )
        }
        XCTAssertNil(PlayerShareContent.publicURL(shikimoriId: 0, configuration: configuration))
        XCTAssertNil(PlayerShareContent.publicURL(shikimoriId: -10, configuration: configuration))
        XCTAssertNil(PlayerShareContent.publicURL(shikimoriId: 777, configuration: nil))

        let rejectedURLs = [
            "https://evil.example",
            "http://shikimori.one",
            "https://shikimori.one?token=secret",
            "https://shikimori.one#fragment",
            "https://user:pass@shikimori.one",
            "https://shikimori.one/prefix",
        ]
        for raw in rejectedURLs {
            let config = ShikimoriConfiguration.testing(
                oauthBaseURL: URL(string: raw)!
            )
            XCTAssertNil(
                PlayerShareContent.publicURL(shikimoriId: 777, configuration: config),
                "Expected rejection for \(raw)"
            )
        }
        XCTAssertEqual(
            PlayerShareContent.publicURL(shikimoriId: 777, configuration: configuration),
            configuration.webURLForAnime(shikimoriId: 777)
        )
    }

    func testMessageContainsNoStreamAuthOrServiceData() {
        let config = ShikimoriConfiguration.testing(
            apiBaseURL: URL(string: "https://api.secret.example")!,
            oauthBaseURL: URL(string: "https://shikimori.me")!,
            userAgentAppName: "secret-app",
            clientId: "secret-client-id",
            clientSecret: "secret-client-secret",
            redirectURI: "myshikiplayer://secret-callback",
            accessToken: "secret-access-token"
        )
        let text = PlayerShareContent(shikimoriId: 123, episode: 4, configuration: config)?.message(at: 61)
        XCTAssertEqual(text, "Серия 4 — 01:01\nhttps://shikimori.me/animes/123")
        for privateValue in [
            "secret", "token", "api.secret", "stream", "client", "callback",
            "oauth", "https://shikimori.me/animes/123?",
        ] {
            XCTAssertFalse(text?.contains(privateValue) ?? true)
        }
    }

    func testShareIsUnavailableWithoutValidTitleOrEpisode() {
        XCTAssertNil(PlayerShareContent(shikimoriId: nil, episode: 1, configuration: configuration))
        XCTAssertNil(PlayerShareContent(shikimoriId: 0, episode: 1, configuration: configuration))
        XCTAssertNil(PlayerShareContent(shikimoriId: 10, episode: nil, configuration: configuration))
        XCTAssertNil(PlayerShareContent(shikimoriId: 10, episode: 0, configuration: configuration))
        XCTAssertNil(PlayerShareContent(shikimoriId: 10, episode: 1, configuration: nil))
    }
}

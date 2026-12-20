//
//  PublicProfileSiteLinkTests.swift
//  MyShikiPlayerTests
//

import XCTest
@testable import MyShikiPlayer

final class PublicProfileSiteLinkTests: XCTestCase {
    private func makeProfile(
        id: Int = 42,
        nickname: String = "Test",
        url: String?
    ) -> UserProfile {
        UserProfile(
            id: id, nickname: nickname, avatar: nil, image: nil, lastOnlineAt: nil,
            url: url, name: nickname, sex: nil, website: nil, birthOn: nil, fullYears: nil,
            locale: nil, commonInfo: nil, stats: nil
        )
    }

    private func makeConfiguration(_ raw: String) -> ShikimoriConfiguration {
        ShikimoriConfiguration.testing(
            apiBaseURL: URL(string: "https://api.test")!,
            oauthBaseURL: URL(string: raw)!
        )
    }

    func testRelativeProfileURLUsesSelectedMirrorAndEncodesNickname() {
        let profile = makeProfile(nickname: "Тест Имя", url: "/Тест Имя")
        XCTAssertEqual(
            PublicProfileSiteLink.manageURL(
                profile: profile, userId: 42, currentUserId: 7,
                configuration: makeConfiguration("https://shikimori.one")
            )?.absoluteString,
            "https://shikimori.one/%D0%A2%D0%B5%D1%81%D1%82+%D0%98%D0%BC%D1%8F"
        )
        XCTAssertEqual(
            PublicProfileSiteLink.manageURL(
                profile: makeProfile(nickname: "Test Name", url: "/Test%20Name"), userId: 42, currentUserId: 7,
                configuration: makeConfiguration("https://shikimori.me")
            )?.absoluteString,
            "https://shikimori.me/Test+Name"
        )
        XCTAssertEqual(
            PublicProfileSiteLink.manageURL(
                profile: makeProfile(nickname: "Nick +", url: "/Nick+%2B"), userId: 42, currentUserId: 7,
                configuration: makeConfiguration("https://shikimori.io")
            )?.absoluteString,
            "https://shikimori.io/Nick+%2B"
        )
    }

    func testAbsoluteKnownMirrorURLsUseSelectedMirror() {
        let profile = makeProfile(url: "https://shikimori.me/Test")
        XCTAssertEqual(
            PublicProfileSiteLink.manageURL(
                profile: profile, userId: 42, currentUserId: 7,
                configuration: makeConfiguration("https://shikimori.one")
            )?.absoluteString,
            "https://shikimori.one/Test"
        )
        XCTAssertEqual(
            PublicProfileSiteLink.manageURL(
                profile: makeProfile(url: "https://shikimori.one/Test"),
                userId: 42, currentUserId: 7,
                configuration: makeConfiguration("https://shikimori.one")
            )?.absoluteString,
            "https://shikimori.one/Test"
        )
    }

    func testRejectsUntrustedMirrorsServicePathsAndInjection() {
        let config = makeConfiguration("https://shikimori.one")
        let rejectedURLs = [
            "https://evil.example/Test",
            "/AnotherNickname",
            "http://shikimori.one/Test",
            "//shikimori.one/Test",
            "javascript:alert(1)",
            "https://user:pass@shikimori.one/Test",
            "https://shikimori.one:8443/Test",
            "https://shikimori.one/Test?x=1",
            "https://shikimori.one/Test#frag",
            "https://shikimori.one//Test",
            "https://shikimori.one/Test/",
            "/users/1",
            "/users",
            "/login",
            "/Test?x=1",
            "/Test#frag",
            "/Test%2Fother",
            "/Test%5Cother",
            "/Test%3Fx=1",
            "/Test%23frag",
            "/..",
            "/%2e%2e",
            "/a/../b",
            "/",
            "",
            "Test",
            "/ Test",
        ]
        for raw in rejectedURLs {
            let url = PublicProfileSiteLink.manageURL(
                profile: makeProfile(url: raw), userId: 42, currentUserId: 7,
                configuration: config
            )
            XCTAssertNil(url, raw)
        }
    }

    func testRejectsInvalidConfiguration() {
        for raw in [
            "http://shikimori.one",
            "https://custom.mirror",
            "https://shikimori.one/prefix",
            "https://user:pass@shikimori.one",
            "https://shikimori.one?x=1",
            "https://shikimori.one#frag",
            "https://shikimori.one:8443",
        ] {
            let url = PublicProfileSiteLink.manageURL(
                profile: makeProfile(url: "/Test"), userId: 42, currentUserId: 7,
                configuration: makeConfiguration(raw)
            )
            XCTAssertNil(url, raw)
        }
    }

    func testRejectsMissingProfileMismatchAndOwnProfile() {
        let config = makeConfiguration("https://shikimori.one")
        XCTAssertNil(PublicProfileSiteLink.manageURL(
            profile: nil, userId: 42, currentUserId: 7, configuration: config
        ))
        XCTAssertNil(PublicProfileSiteLink.manageURL(
            profile: makeProfile(id: 42, url: nil), userId: 42, currentUserId: 7,
            configuration: config
        ))
        XCTAssertNil(PublicProfileSiteLink.manageURL(
            profile: makeProfile(id: 42, url: "   "), userId: 42, currentUserId: 7,
            configuration: config
        ))
        XCTAssertNil(PublicProfileSiteLink.manageURL(
            profile: makeProfile(id: 99, url: "/Test"), userId: 42, currentUserId: 7,
            configuration: config
        ))
        XCTAssertNil(PublicProfileSiteLink.manageURL(
            profile: makeProfile(url: "/Test"), userId: 42, currentUserId: 42,
            configuration: config
        ))
        XCTAssertEqual(
            PublicProfileSiteLink.manageURL(
                profile: makeProfile(url: "/Test"), userId: 42, currentUserId: 7,
                configuration: config
            )?.absoluteString,
            "https://shikimori.one/Test"
        )
        XCTAssertEqual(
            PublicProfileSiteLink.manageURL(
                profile: makeProfile(url: "/Test"), userId: 42, currentUserId: nil,
                configuration: config
            )?.absoluteString,
            "https://shikimori.one/Test"
        )
    }
}

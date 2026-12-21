//
//  ProfileFavouritesTests.swift
//  MyShikiPlayerTests
//

import XCTest
@testable import MyShikiPlayer

@MainActor
final class ProfileFavouritesTests: XCTestCase {
    private let configuration = ShikimoriConfiguration.testing(
        apiBaseURL: URL(string: "https://api.test")!,
        oauthBaseURL: URL(string: "https://shikimori.me")!
    )

    private func makeProfile(id: Int = 42, nickname: String = "User") -> UserProfile {
        UserProfile(
            id: id, nickname: nickname, avatar: nil, image: nil, lastOnlineAt: nil,
            url: nil, name: nil, sex: nil, website: nil, birthOn: nil, fullYears: nil,
            locale: nil, commonInfo: nil, stats: nil
        )
    }

    private func makeAnime(id: Int, name: String) -> AnimeListItem {
        let image = "https://img.test/\(id).jpg"
        return AnimeListItem(
            id: id, name: name, russian: nil,
            image: AnimeImageURLs(original: image, preview: image, x96: image, x48: image),
            url: nil, kind: "tv", score: nil, status: nil, episodes: nil,
            episodesAired: nil, airedOn: nil, releasedOn: nil
        )
    }

    func testEpisodeTotalRejectsInvalidCountsAndOverflow() {
        XCTAssertEqual(UserRateV2.episodeTotal([]), 0)
        XCTAssertEqual(UserRateV2.episodeTotal([1, 0, 3]), 4)
        XCTAssertNil(UserRateV2.episodeTotal([-1]))
        XCTAssertNil(UserRateV2.episodeTotal([Int.max, 1]))
    }

    func testFavouritesDecodeSeparatesTypesAndDeduplicatesPeopleWithoutFailingOnOneField() throws {
        let data = Data("""
        {"animes":[{"id":1,"name":"Anime"}],
         "mangakas":"broken",
         "characters":[{"id":10,"name":"Char","russian":"Персонаж"},{"id":10,"name":"Dup"}],
         "people":[{"id":20,"name":"P1"},{"id":21,"name":"P2"}],
         "seyu":[{"id":21,"name":"P2 seiyu"},{"id":23,"name":"Seiyu"}],
         "producers":[{"id":24,"name":"Producer"},{"id":22,"name":"Mangaka producer"}]}
        """.utf8)
        let favourites = try JSONDecoder().decode(UserFavourites.self, from: data)
        XCTAssertEqual(favourites.animes.map(\.id), [1])
        XCTAssertEqual(favourites.favouriteCharacters.map(\.id), [10])
        XCTAssertEqual(favourites.favouriteCharacters.first?.displayTitle, "Персонаж")
        XCTAssertEqual(favourites.favouritePeople.map(\.id), [20, 21, 23, 24, 22])

        let empty = try JSONDecoder().decode(UserFavourites.self, from: Data("{}".utf8))
        XCTAssertTrue(empty.favouriteCharacters.isEmpty)
        XCTAssertTrue(empty.favouritePeople.isEmpty)

        let sameId = try JSONDecoder().decode(UserFavourites.self, from: Data("""
        {"characters":[{"id":501,"name":"Character"}],
         "people":[{"id":501,"name":"Person"}],
         "mangakas":[{"id":501,"name":"Person duplicate"}]}
        """.utf8))
        XCTAssertEqual(sameId.favouriteCharacters.map(\.id), [501])
        XCTAssertEqual(sameId.favouritePeople.map(\.id), [501])
        XCTAssertEqual(sameId.favouritePeople.first?.name, "Person")
    }

    func testLegacyProfileSnapshotDecodesWithEmptyCharactersAndPeople() throws {
        let snapshot = ProfileRepo.Snapshot(
            profile: makeProfile(),
            favourites: [makeAnime(id: 700, name: "Favourite")],
            favouriteCharacters: [UserFavouriteEntity(
                id: 10, name: "Char", russian: nil, image: nil, url: nil
            )],
            favouritePeople: [UserFavouriteEntity(
                id: 20, name: "Person", russian: nil, image: nil, url: nil
            )]
        )
        let encoded = try JSONEncoder().encode(snapshot)
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        object.removeValue(forKey: "favouriteCharacters")
        object.removeValue(forKey: "favouritePeople")
        let legacy = try JSONSerialization.data(withJSONObject: object)

        let decoded = try JSONDecoder().decode(ProfileRepo.Snapshot.self, from: legacy)
        XCTAssertEqual(decoded.profile.id, 42)
        XCTAssertEqual(decoded.favourites.map(\.id), [700])
        XCTAssertTrue(decoded.favouriteCharacters.isEmpty)
        XCTAssertTrue(decoded.favouritePeople.isEmpty)
    }

    private func favouritesSession() -> URLSession {
        MockURLSession.make { request in
            switch request.url?.path {
            case "/api/v2/user_rates":
                guard request.value(forHTTPHeaderField: "Authorization") == nil,
                      request.url?.query?.contains("user_id=42") == true else {
                    return (HTTPURLResponse(url: request.url!, statusCode: 403, httpVersion: nil, headerFields: nil)!, Data())
                }
                let row = """
                {"id":1,"user_id":42,"target_id":50,"target_type":"Anime","status":"watching","score":0,
                 "episodes":7,"volumes":0,"chapters":0,"rewatches":0,
                 "created_at":"2026-01-01T00:00:00Z","updated_at":"2026-01-02T00:00:00Z"}
                """
                return profileResponse(request, body: "[\(row),\(row)]")
            case "/api/users/42":
                return profileResponse(request, body: #"{"id":42,"nickname":"A"}"#)
            case "/api/users/42/favourites":
                return profileResponse(request, body: """
                {"animes":[{"id":700,"name":"Anime 700"}],
                 "characters":[{"id":501,"name":"Character 42"}],
                 "people":[{"id":601,"name":"Person 42"}],
                 "mangakas":[{"id":601,"name":"Person 42 duplicate"}],
                 "seyu":[{"id":602,"name":"Person 602"}]}
                """)
            case "/api/users/43":
                return profileResponse(request, body: #"{"id":43,"nickname":"B"}"#)
            case "/api/users/43/favourites":
                return profileResponse(request, body: """
                {"animes":[{"id":701,"name":"Anime 701"}],
                 "characters":[{"id":501,"name":"Character 43"}],
                 "seyu":[{"id":701,"name":"Person 43"}]}
                """)
            case "/api/animes":
                return profileResponse(request, body: """
                [{"id":700,"name":"Anime 700","image":{
                    "original":"https://img.test/700.jpg","preview":"https://img.test/700.jpg",
                    "x96":"https://img.test/700.jpg","x48":"https://img.test/700.jpg"}},
                 {"id":701,"name":"Anime 701","image":{
                    "original":"https://img.test/701.jpg","preview":"https://img.test/701.jpg",
                    "x96":"https://img.test/701.jpg","x48":"https://img.test/701.jpg"}}]
                """)
            default:
                return (HTTPURLResponse(
                    url: request.url!, statusCode: 404, httpVersion: nil, headerFields: nil
                )!, Data())
            }
        }
    }

    func testProfileRepoKeepsFavouriteDataPerUserAndType() async throws {
        let session = favouritesSession()
        let repo = ProfileRepo(session: session, publicOnly: true)

        let owner = configuration.withAccessToken("test-owner")
        let first = try await repo.snapshot(configuration: owner, userId: 42)
        let second = try await repo.snapshot(configuration: configuration, userId: 43)

        XCTAssertEqual(first.profile.id, 42)
        XCTAssertEqual(first.watchedEpisodes, 7)
        XCTAssertNil(second.watchedEpisodes)
        XCTAssertEqual(first.favourites.map(\.id), [700])
        XCTAssertEqual(first.favouriteCharacters.map(\.id), [501])
        XCTAssertEqual(first.favouriteCharacters.first?.name, "Character 42")
        XCTAssertEqual(first.favouritePeople.map(\.id), [601, 602])
        XCTAssertEqual(second.profile.id, 43)
        XCTAssertEqual(second.favourites.map(\.id), [701])
        XCTAssertEqual(second.favouriteCharacters.first?.name, "Character 43")
        XCTAssertEqual(second.favouritePeople.map(\.id), [701])
        XCTAssertEqual(repo.cachedSnapshot(userId: 42)?.favouritePeople.map(\.id), [601, 602])
        XCTAssertEqual(repo.cachedSnapshot(userId: 43)?.favouriteCharacters.first?.name, "Character 43")
    }

    func testProfileViewModelReplacesFavouriteEntitiesWhenUserChanges() async {
        let session = MockURLSession.make { request in
            switch request.url?.path {
            case "/api/v2/user_rates":
                guard request.value(forHTTPHeaderField: "Authorization") == nil,
                      request.url?.query?.contains("user_id=42") == true else {
                    return (HTTPURLResponse(url: request.url!, statusCode: 403, httpVersion: nil, headerFields: nil)!, Data())
                }
                let row = """
                {"id":1,"user_id":42,"target_id":50,"target_type":"Anime","status":"watching","score":0,
                 "episodes":7,"volumes":0,"chapters":0,"rewatches":0,
                 "created_at":"2026-01-01T00:00:00Z","updated_at":"2026-01-02T00:00:00Z"}
                """
                return profileResponse(request, body: "[\(row),\(row)]")
            case "/api/users/42":
                return profileResponse(request, body: #"{"id":42,"nickname":"A"}"#)
            case "/api/users/42/favourites":
                return profileResponse(request, body: """
                {"characters":[{"id":10,"name":"Char 42"}],"people":[{"id":20,"name":"Person 42"}]}
                """)
            case "/api/users/43":
                return profileResponse(request, body: #"{"id":43,"nickname":"B"}"#)
            case "/api/users/43/favourites":
                return profileResponse(request, body: "{}")
            default:
                return (HTTPURLResponse(
                    url: request.url!, statusCode: 404, httpVersion: nil, headerFields: nil
                )!, Data())
            }
        }
        let repo = ProfileRepo(session: session, publicOnly: true)
        let viewModel = ProfileViewModel(repository: repo)

        await viewModel.loadPublicProfile(configuration: configuration, userId: 42)
        XCTAssertEqual(viewModel.snapshot?.favouriteCount, 2)
        XCTAssertEqual(viewModel.snapshot?.favouriteCharacters.map(\.id), [10])
        XCTAssertEqual(viewModel.snapshot?.favouritePeople.map(\.id), [20])

        await viewModel.loadPublicProfile(configuration: configuration, userId: 43)
        XCTAssertEqual(viewModel.profile?.id, 43)
        XCTAssertEqual(viewModel.snapshot?.favouriteCount, 0)
        XCTAssertEqual(viewModel.snapshot?.favouriteCharacters.isEmpty, true)
        XCTAssertEqual(viewModel.snapshot?.favouritePeople.isEmpty, true)
    }

    func testProfileStatisticsIgnoreUnratedTitlesAndKeepStatusTotals() throws {
        let data = Data("""
        {"statuses":{"anime":[{"name":"completed","size":2},{"name":"watching","size":1}]},
         "scores":{"anime":[{"name":"8","value":2},{"name":"5","size":1},{"name":"0","size":50}]}}
        """.utf8)
        let stats = ProfileStatistics(stats: try JSONDecoder().decode(UserStats.self, from: data))
        XCTAssertEqual(stats.totalTitles, 3)
        XCTAssertEqual(stats.ratingHistogram[7], 2)
        XCTAssertEqual(stats.averageScore, 7)
        XCTAssertNil(ProfileStatistics(stats: nil).averageScore)
    }

    func testClubsLinkUsesTrustedSelectedMirrorOnly() {
        XCTAssertEqual(
            ShikimoriURL.publicWeb(path: "/clubs", configuration: configuration)?.absoluteString,
            "https://shikimori.me/clubs"
        )
        let untrusted = ShikimoriConfiguration.testing(
            apiBaseURL: URL(string: "https://api.test")!,
            oauthBaseURL: URL(string: "https://evil.example")!
        )
        XCTAssertNil(ShikimoriURL.publicWeb(path: "/clubs", configuration: untrusted))
        let insecure = ShikimoriConfiguration.testing(
            apiBaseURL: URL(string: "https://api.test")!,
            oauthBaseURL: URL(string: "http://shikimori.me")!
        )
        XCTAssertNil(ShikimoriURL.publicWeb(path: "/clubs", configuration: insecure))
    }
}

private func profileResponse(_ request: URLRequest, body: String) -> (HTTPURLResponse, Data) {
    let http = HTTPURLResponse(
        url: request.url!, statusCode: 200, httpVersion: nil,
        headerFields: ["Content-Type": "application/json"]
    )!
    return (http, Data(body.utf8))
}

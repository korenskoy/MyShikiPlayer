//
//  ShikimoriRESTClient.swift
//  MyShikiPlayer
//

import Foundation

final class ShikimoriRESTClient: Sendable {
    private let http: ShikimoriHTTPClient
    private let apiBase: URL

    init(
        configuration: ShikimoriConfiguration,
        session: URLSession = .shared,
        throttler: RequestThrottler = .shared
    ) {
        self.http = ShikimoriHTTPClient(configuration: configuration, session: session, throttler: throttler)
        self.apiBase = configuration.apiBaseURL
    }

    private static let restDecoder: JSONDecoder = {
        let d = ShikimoriJSON.decoder()
        d.keyDecodingStrategy = .convertFromSnakeCase
        return d
    }()

    private static let referenceDecoder: JSONDecoder = ShikimoriJSON.decoder()

    private static let userRateEncoder: JSONEncoder = {
        let e = JSONEncoder()
        e.keyEncodingStrategy = .convertToSnakeCase
        return e
    }()

    // MARK: - v1

    func animes(query: AnimeListQuery = AnimeListQuery()) async throws -> [AnimeListItem] {
        try await get("api/animes", queryItems: query.queryItems())
    }

    /// Adds an anime to favourites. Shikimori responds with `{"success":true}`; we only care about 2xx.
    func addFavorite(animeId: Int) async throws {
        let url = apiBase.appendingPathComponent("api/favorites/Anime/\(animeId)")
        let (data, httpResp) = try await http.jsonRequest(url: url, method: "POST")
        try ShikimoriHTTPClient.throwIfNotOK(response: httpResp, body: data, acceptable: [200, 201])
    }

    /// Removes an anime from favourites.
    func removeFavorite(animeId: Int) async throws {
        let url = apiBase.appendingPathComponent("api/favorites/Anime/\(animeId)")
        let (data, httpResp) = try await http.jsonRequest(url: url, method: "DELETE")
        try ShikimoriHTTPClient.throwIfNotOK(response: httpResp, body: data, acceptable: [200, 204])
    }

    /// Full list of screenshots. REST `/api/animes/{id}` returns only 2,
    /// while this endpoint returns all of them.
    func animeScreenshots(id: Int) async throws -> [AnimeScreenshotREST] {
        try await get("api/animes/\(id)/screenshots")
    }

    /// Schedule of ongoings with `next_episode_at`. Shikimori returns a single
    /// global list with no parameters — filtering/grouping by day is done on the client.
    func calendar() async throws -> [CalendarEntry] {
        try await get("api/calendar")
    }

    /// Full list of videos/trailers (similarly — a separate endpoint).
    func animeVideos(id: Int) async throws -> [AnimeVideoREST] {
        try await get("api/animes/\(id)/videos")
    }

    func anime(id: Int) async throws -> AnimeDetail {
        try await get("api/animes/\(id)")
    }

    /// Recommendations from the title card's "similar" endpoint.
    func animeSimilar(id: Int) async throws -> [AnimeListItem] {
        try await get("api/animes/\(id)/similar")
    }

    /// Direct franchise links from the title card's "related" endpoint.
    func animeRelated(id: Int) async throws -> [AnimeRelatedREST] {
        try await get("api/animes/\(id)/related")
    }

    /// External sites linked to a title (official site, Wikipedia, databases, social).
    func animeExternalLinks(id: Int) async throws -> [AnimeExternalLinkREST] {
        try await get("api/animes/\(id)/external_links")
    }

    /// Full user profile (stats, common_info, etc.).
    func userProfile(id: Int) async throws -> UserProfile {
        try await get("api/users/\(id)")
    }

    /// User history: views, status changes, scores.
    /// `targetType` = "Anime" (or "Manga") filters to only anime events.
    func userHistory(
        id: Int,
        targetType: String? = "Anime",
        limit: Int = 20,
        page: Int = 1
    ) async throws -> [UserHistoryEntry] {
        var items: [URLQueryItem] = [
            URLQueryItem(name: "limit", value: String(limit)),
            URLQueryItem(name: "page", value: String(page)),
        ]
        if let targetType, !targetType.isEmpty {
            items.append(URLQueryItem(name: "target_type", value: targetType))
        }

        return try await get("api/users/\(id)/history", queryItems: items)
    }

    /// User's friends.
    /// Without an explicit `limit`, Shikimori returns only one record, so we
    /// always pass it. 100 is the API's per-page maximum.
    func userFriends(id: Int, limit: Int = 100) async throws -> [UserFriend] {
        try await get("api/users/\(id)/friends", queryItems: [URLQueryItem(name: "limit", value: String(limit))])
    }

    /// User's favourites split into animes, characters, people and other collections.
    func userFavourites(id: Int) async throws -> UserFavourites {
        try await get("api/users/\(id)/favourites")
    }

    // MARK: - Social (topics + comments)

    /// Topic feed. `forum` defaults to `animanga` — the category closest to us
    /// (anime + manga). Empty parameters are dropped, since Shikimori sometimes
    /// fails on empty values.
    func topics(forum: String? = "animanga", limit: Int = 30, page: Int = 1) async throws -> [Topic] {
        var items: [URLQueryItem] = [
            URLQueryItem(name: "limit", value: String(limit)),
            URLQueryItem(name: "page", value: String(page)),
        ]
        if let forum, !forum.isEmpty {
            items.append(URLQueryItem(name: "forum", value: forum))
        }

        return try await get("api/topics", queryItems: items)
    }

    /// Discussion identifiers only. The topic body loads after navigation.
    func animeTopics(id: Int, episode: Int) async throws -> [EpisodeTopic] {
        try await get("api/animes/\(id)/topics", queryItems: [URLQueryItem(name: "episode", value: String(episode))])
    }

    /// Full topic (includes html_body, forum, linked).
    func topic(id: Int) async throws -> Topic {
        try await get("api/topics/\(id)")
    }

    /// Comments for an object. `type` is usually `"Topic"`, but may also be
    /// `"Review"`, `"User"`, or `"Anime"`. Shikimori returns `desc=true` by default.
    func comments(
        commentableType: String,
        commentableId: Int,
        limit: Int = 30,
        page: Int = 1
    ) async throws -> [TopicComment] {
        try await get("api/comments", queryItems: [
            URLQueryItem(name: "commentable_type", value: commentableType),
            URLQueryItem(name: "commentable_id", value: String(commentableId)),
            URLQueryItem(name: "limit", value: String(limit)),
            URLQueryItem(name: "page", value: String(page)),
        ])
    }

    func whoami() async throws -> CurrentUser {
        try await get("api/users/whoami")
    }

    // MARK: - Reference catalogs

    func genres() async throws -> [Genre] {
        try await get("api/genres", decoder: Self.referenceDecoder)
    }

    func studios() async throws -> [Studio] {
        try await get("api/studios", decoder: Self.referenceDecoder)
    }

    // MARK: - v2 user_rates

    func userRates(query: UserRatesListQuery = UserRatesListQuery()) async throws -> [UserRateV2] {
        try await get("api/v2/user_rates", queryItems: query.queryItems())
    }

    /// The unpaginated endpoint returns the entire anime list.
    func animeRates(userId: Int) async throws -> [Int: UserRateV2] {
        var query = UserRatesListQuery()
        query.userId = userId
        query.targetType = "Anime"
        let rates = try await userRates(query: query)
        guard rates.allSatisfy({ $0.userId == userId && $0.targetType == "Anime" && $0.episodes >= 0 }) else {
            throw URLError(.badServerResponse)
        }

        return Dictionary(rates.map { ($0.targetId, $0) }, uniquingKeysWith: { first, second in
            first.updatedAt > second.updatedAt ? first : second
        })
    }

    func userRate(id: Int) async throws -> UserRateV2 {
        try await get("api/v2/user_rates/\(id)")
    }

    func createUserRate(_ body: UserRateV2CreateBody) async throws -> UserRateV2 {
        let url = apiBase.appendingPathComponent("api/v2/user_rates")
        let payload = try Self.userRateEncoder.encode(body)
        let (data, httpResp) = try await http.jsonRequest(url: url, method: "POST", jsonBody: payload)
        try ShikimoriHTTPClient.throwIfNotOK(response: httpResp, body: data, acceptable: [200, 201])
        return try Self.decode(data, using: Self.restDecoder)
    }

    func updateUserRate(id: Int, body: UserRateV2UpdateBody) async throws -> UserRateV2 {
        let url = apiBase.appendingPathComponent("api/v2/user_rates/\(id)")
        let payload = try Self.userRateEncoder.encode(body)
        let (data, httpResp) = try await http.jsonRequest(url: url, method: "PATCH", jsonBody: payload)
        try ShikimoriHTTPClient.throwIfNotOK(response: httpResp, body: data)
        return try Self.decode(data, using: Self.restDecoder)
    }

    func incrementUserRate(id: Int) async throws -> UserRateV2 {
        let url = apiBase.appendingPathComponent("api/v2/user_rates/\(id)/increment")
        let (data, httpResp) = try await http.jsonRequest(url: url, method: "POST")
        try ShikimoriHTTPClient.throwIfNotOK(response: httpResp, body: data)
        return try Self.decode(data, using: Self.restDecoder)
    }

    func deleteUserRate(id: Int) async throws {
        let url = apiBase.appendingPathComponent("api/v2/user_rates/\(id)")
        let (data, httpResp) = try await http.jsonRequest(url: url, method: "DELETE")
        try ShikimoriHTTPClient.throwIfNotOK(response: httpResp, body: data, acceptable: [200, 204])
    }
}

extension ShikimoriRESTClient {
    func animeRoles(id: Int) async throws -> [AnimeRoleREST] {
        try await get("api/animes/\(id)/roles")
    }

    func character(id: Int) async throws -> AnimeCharacterREST {
        try await get("api/characters/\(id)")
    }

    func animeFranchise(id: Int) async throws -> AnimeFranchiseREST {
        try await get("api/animes/\(id)/franchise")
    }

    func person(id: Int) async throws -> AnimePersonREST {
        try await get("api/people/\(id)")
    }

    func searchCharacters(query: String) async throws -> [AnimeRolePersonREST] {
        try await get(
            "api/characters/search",
            queryItems: [URLQueryItem(name: "search", value: query)]
        )
    }

    func searchPeople(query: String) async throws -> [AnimeRolePersonREST] {
        try await get(
            "api/people/search",
            queryItems: [URLQueryItem(name: "search", value: query)]
        )
    }

    func searchManga(query: String) async throws -> [MangaREST] {
        try await searchWorks(path: "api/mangas", query: query)
    }

    func searchRanobe(query: String) async throws -> [MangaREST] {
        try await searchWorks(path: "api/ranobe", query: query)
    }

    private func searchWorks(path: String, query: String) async throws -> [MangaREST] {
        try await get(
            path,
            queryItems: [
                URLQueryItem(name: "search", value: query),
                URLQueryItem(name: "limit", value: "50"),
                URLQueryItem(name: "censored", value: "true"),
            ]
        )
    }

    private func get<Value: Decodable>(
        _ path: String,
        queryItems: [URLQueryItem] = [],
        decoder: JSONDecoder = ShikimoriRESTClient.restDecoder
    ) async throws -> Value {
        let base = apiBase.appendingPathComponent(path)
        let url = queryItems.isEmpty ? base : base.appending(queryItems: queryItems)
        let (data, response) = try await http.jsonRequest(url: url, method: "GET")
        try ShikimoriHTTPClient.throwIfNotOK(response: response, body: data)

        return try Self.decode(data, using: decoder)
    }

    private static func decode<Value: Decodable>(_ data: Data, using decoder: JSONDecoder) throws -> Value {
        do {
            return try decoder.decode(Value.self, from: data)
        } catch {
            throw ShikimoriAPIError.decoding(underlying: error, body: data)
        }
    }
}

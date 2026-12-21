//
//  GuestCatalogClient.swift
//  MyShikiPlayer
//
//  Read-only public catalog client for the signed-out guest branch. Uses a
//  sanitized configuration and an ephemeral session with no cookies/cache.
//

import Foundation

enum GuestCatalogPolicy {
    /// Guests use the same explicit rating list for search and details.
    static let allowedRatings: [String] = ["g", "pg", "pg_13"]
    static let ratingParameter = allowedRatings.joined(separator: ",")
    static let pageSize = 20

    static func isAllowedRating(_ rating: String?) -> Bool {
        guard let rating else { return false }
        return allowedRatings.contains(rating)
    }

    static func makeQuery(
        search: String,
        page: Int,
        limit: Int = pageSize
    ) -> AnimeListQuery {
        var query = AnimeListQuery()
        query.page = max(1, page)
        query.limit = max(1, limit)
        query.rating = ratingParameter
        query.censored = true
        query.mylist = nil
        let trimmed = search.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { query.search = trimmed }
        return query
    }

    static func sanitizedQuery(_ query: AnimeListQuery) -> AnimeListQuery {
        makeQuery(search: query.search ?? "", page: query.page ?? 1, limit: query.limit ?? pageSize)
    }
}

enum GuestCatalogError: LocalizedError, Equatable {
    case invalidURL
    case invalidID
    case restrictedRating
    case invalidResponse
    case httpStatus(Int)

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "Неверный адрес каталога."
        case .invalidID:
            return "Карточка тайтла недоступна."
        case .restrictedRating:
            return "Тайтл недоступен для гостевого просмотра."
        case .invalidResponse:
            return "Не удалось загрузить данные каталога."
        case .httpStatus(let code):
            return "Сервис Shikimori вернул ошибку \(code)."
        }
    }
}

protocol GuestCatalogServing: Sendable {
    func fetchCatalog(query: AnimeListQuery) async throws -> [AnimeListItem]
    func fetchDetail(id: Int) async throws -> AnimeDetail
}

final class GuestCatalogClient: GuestCatalogServing, Sendable {
    private let configuration: ShikimoriConfiguration
    private let session: URLSession

    private static let decoder: JSONDecoder = {
        let decoder = ShikimoriJSON.decoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return decoder
    }()

    init(configuration: ShikimoriConfiguration, session: URLSession? = nil) {
        self.configuration = configuration.sanitizedForGuest()
        self.session = session ?? Self.makeEphemeralSession()
    }

    static func makeEphemeralSession() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.urlCredentialStorage = nil
        return URLSession(configuration: config, delegate: RejectRedirectDelegate(), delegateQueue: nil)
    }

    func fetchCatalog(query: AnimeListQuery) async throws -> [AnimeListItem] {
        let safeQuery = GuestCatalogPolicy.sanitizedQuery(query)
        let url = try makeURL(path: "api/animes", queryItems: safeQuery.queryItems())
        let items: [AnimeListItem] = try await get(url)
        return items
    }

    func fetchDetail(id: Int) async throws -> AnimeDetail {
        guard id > 0 else { throw GuestCatalogError.invalidID }
        let url = try makeURL(path: "api/animes/\(id)", queryItems: [URLQueryItem(name: "censored", value: "true")])
        let detail: AnimeDetail = try await get(url)
        guard detail.id == id else { throw GuestCatalogError.invalidID }
        guard GuestCatalogPolicy.isAllowedRating(detail.rating) else {
            throw GuestCatalogError.restrictedRating
        }
        return detail
    }

    private func makeURL(path: String, queryItems: [URLQueryItem]) throws -> URL {
        guard var components = URLComponents(
            url: configuration.apiBaseURL.appendingPathComponent(path),
            resolvingAgainstBaseURL: false
        ) else {
            throw GuestCatalogError.invalidURL
        }
        if !queryItems.isEmpty { components.queryItems = queryItems }
        guard let url = components.url else { throw GuestCatalogError.invalidURL }
        return url
    }

    private func get<T: Decodable>(_ url: URL) async throws -> T {
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.httpShouldHandleCookies = false
        request.timeoutInterval = 20
        request.setValue(configuration.userAgentHeaderValue, forHTTPHeaderField: "User-Agent")
        let (data, response) = try await session.boundedData(for: request, limit: ResponseSizeLimit.catalogJSON)
        guard let http = response as? HTTPURLResponse else {
            throw GuestCatalogError.invalidResponse
        }
        guard (200..<300).contains(http.statusCode) else {
            throw GuestCatalogError.httpStatus(http.statusCode)
        }
        do {
            return try Self.decoder.decode(T.self, from: data)
        } catch {
            throw GuestCatalogError.invalidResponse
        }
    }
}

extension GuestCatalogPolicy {
    static func posterURL(
        for image: AnimeImageURLs?,
        itemId: Int,
        baseURL: URL
    ) -> URL? {
        guard itemId > 0 else { return nil }
        let candidates = [
            image?.preview,
            image?.original,
            image?.x96,
            image?.x48,
        ]
        for raw in candidates {
            guard let raw, !raw.isEmpty, !raw.contains("missing_") else { continue }
            if let url = sanitizedPosterURL(raw, itemId: itemId, baseURL: baseURL) {
                return url
            }
        }
        return nil
    }

    static func sanitizedPosterURL(
        _ raw: String,
        itemId: Int,
        baseURL: URL
    ) -> URL? {
        guard itemId > 0 else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              !trimmed.contains("missing_"),
              !trimmed.contains("\\"),
              !trimmed.contains(".."),
              !trimmed.unicodeScalars.contains(where: {
                  CharacterSet.controlCharacters.contains($0)
              }) else { return nil }

        let candidate: URL?
        if trimmed.hasPrefix("/") {
            guard trimmed.hasPrefix("/system/animes/"), !trimmed.hasPrefix("//") else {
                return nil
            }
            guard let base = URLComponents(url: baseURL, resolvingAgainstBaseURL: false),
                  base.scheme?.lowercased() == "https",
                  let host = base.host?.lowercased(),
                  ShikimoriHostsStore.knownMirrors.contains(host),
                  base.user == nil,
                  base.password == nil,
                  base.port == nil || base.port == 443,
                  base.path.isEmpty || base.path == "/",
                  base.query == nil,
                  base.fragment == nil else { return nil }
            candidate = URL(string: "https://\(host)\(trimmed)")
        } else {
            candidate = URL(string: trimmed)
        }

        guard let url = candidate,
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              components.scheme?.lowercased() == "https",
              let host = components.host?.lowercased(),
              ShikimoriHostsStore.knownMirrors.contains(host),
              components.user == nil,
              components.password == nil,
              components.port == nil || components.port == 443,
              components.fragment == nil,
              components.path.hasPrefix("/system/animes/"),
              components.path == components.percentEncodedPath,
              components.query?.allSatisfy({ $0.isASCII && $0.isNumber }) ?? true,
              !components.path.contains(".."),
              !components.percentEncodedPath.contains(".."),
              let last = components.path.split(separator: "/").last else { return nil }
        let filename = String(last) as NSString
        let fileExtension = filename.pathExtension.lowercased()
        guard filename.deletingPathExtension == String(itemId),
              ["jpg", "jpeg", "png", "webp"].contains(fileExtension) else { return nil }
        return url
    }
}

extension ShikimoriConfiguration {
    nonisolated static func publicGuest() -> ShikimoriConfiguration? {
        fromMainBundle(respectsHostOverrides: false)?.sanitizedForGuest()
    }

    nonisolated func sanitizedForGuest() -> ShikimoriConfiguration {
        ShikimoriConfiguration(
            apiBaseURL: apiBaseURL,
            oauthBaseURL: oauthBaseURL,
            userAgentAppName: userAgentAppName,
            clientId: "",
            clientSecret: "",
            redirectURI: "",
            accessToken: nil
        )
    }
}

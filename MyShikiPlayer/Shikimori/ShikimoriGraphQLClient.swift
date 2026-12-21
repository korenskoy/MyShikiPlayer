//
//  ShikimoriGraphQLClient.swift
//  MyShikiPlayer
//

import Foundation

/// Shared shape of every GraphQL response we decode. `perform` inspects
/// `errors` before handing the envelope back, so all call sites fail alike.
protocol GraphQLEnvelope: Decodable {
    var errors: [GraphQLErrorMessage]? { get }
}

extension GraphQLAnimesEnvelope: GraphQLEnvelope {}
extension GraphQLAnimeStatsEnvelope: GraphQLEnvelope {}
extension GraphQLGenresEnvelope: GraphQLEnvelope {}

private struct GraphQLRequestBody<Variables: Encodable>: Encodable {
    let query: String
    let variables: Variables
}

private struct GraphQLRequestBodyNoVariables: Encodable {
    let query: String
}

final class ShikimoriGraphQLClient: Sendable {
    private let http: ShikimoriHTTPClient
    private let graphqlURL: URL

    init(
        configuration: ShikimoriConfiguration,
        session: URLSession = .shared,
        throttler: RequestThrottler = .shared
    ) {
        self.http = ShikimoriHTTPClient(configuration: configuration, session: session, throttler: throttler)
        self.graphqlURL = configuration.apiBaseURL.appendingPathComponent("api/graphql")
    }

    private static let gqlDecoder: JSONDecoder = {
        let d = ShikimoriJSON.decoder()
        d.keyDecodingStrategy = .useDefaultKeys
        return d
    }()

    private static let gqlEncoder: JSONEncoder = {
        let e = JSONEncoder()
        e.keyEncodingStrategy = .useDefaultKeys
        return e
    }()

    // MARK: - Transport

    /// POSTs a ready payload and returns the raw body. Non-2xx surfaces as
    /// `.httpStatus`; the body is kept so the alert can quote the server.
    private func postGraphQL(payload: Data) async throws -> Data {
        let (data, httpResp) = try await http.jsonRequest(url: graphqlURL, method: "POST", jsonBody: payload)
        try ShikimoriHTTPClient.throwIfNotOK(response: httpResp, body: data)
        return data
    }

    /// Sends a pre-encoded payload and decodes the envelope. Malformed JSON
    /// becomes `.decoding`, a non-empty `errors` array becomes `.graphqlErrors`.
    private func perform<Envelope: GraphQLEnvelope>(payload: Data) async throws -> Envelope {
        let data = try await postGraphQL(payload: payload)
        let envelope: Envelope
        do {
            envelope = try Self.gqlDecoder.decode(Envelope.self, from: data)
        } catch {
            throw ShikimoriAPIError.decoding(underlying: error, body: data)
        }
        if let errs = envelope.errors, !errs.isEmpty {
            throw ShikimoriAPIError.graphqlErrors(errs)
        }
        return envelope
    }

    private func perform<Envelope: GraphQLEnvelope, Vars: Encodable>(query: String, variables: Vars) async throws -> Envelope {
        try await perform(payload: Self.gqlEncoder.encode(GraphQLRequestBody(query: query, variables: variables)))
    }

    private func perform<Envelope: GraphQLEnvelope>(query: String) async throws -> Envelope {
        try await perform(payload: Self.gqlEncoder.encode(GraphQLRequestBodyNoVariables(query: query)))
    }

    // MARK: - Animes

    func animes(ids: [Int]) async throws -> [GraphQLAnimeSummary] {
        guard !ids.isEmpty else { return [] }

        let vars = AnimesByIdsVariables(ids: ids.map(String.init).joined(separator: ","), limit: ids.count)
        let envelope: GraphQLAnimesEnvelope = try await perform(query: ShikimoriGraphQLQueries.animesByIds, variables: vars)
        return envelope.data?.animes ?? []
    }

    /// Community statistics for a title: distribution of scores and statuses.
    /// Returns nil if GraphQL returned an empty result — the UI simply hides the block.
    func animeStats(id: Int) async throws -> GraphQLAnimeStatsEntry? {
        let vars = AnimeStatsVariables(id: String(id))
        let envelope: GraphQLAnimeStatsEnvelope = try await perform(query: ShikimoriGraphQLQueries.animeStats, variables: vars)
        return envelope.data?.animes?.first
    }

    /// Current genre/theme/demographic vocabulary (GraphQL V2 ids).
    func genresV2() async throws -> [GraphQLGenre] {
        let envelope: GraphQLGenresEnvelope = try await perform(query: ShikimoriGraphQLQueries.genresV2)
        return envelope.data?.genres ?? []
    }
}

// MARK: - Current user

extension ShikimoriGraphQLClient {
    func currentUser() async throws -> CurrentUser {
        // Try the previously-known-good query shape first to avoid wasting
        // a round-trip per cold start re-discovering it. Shikimori's
        // `User` schema occasionally drops fields (e.g. `avatarUrl`),
        // so we still fall back to the full candidate list on first failure.
        let queries = Self.orderedCandidates(preferred: Self.cachedCurrentUserQuery)
        do {
            let (user, query) = try await firstWorkingCurrentUserQuery(in: queries)
            Self.cacheCurrentUserQuery(query)
            return user
        } catch {
            // None of the candidates worked — clear the memoised pick so we
            // don't keep starting from a dead one next launch.
            Self.cacheCurrentUserQuery(nil)
            throw error
        }
    }

    private func firstWorkingCurrentUserQuery(
        in queries: [String]
    ) async throws -> (CurrentUser, String) {
        var lastError: Error?
        for query in queries {
            do {
                return (try await currentUser(using: query), query)
            } catch let err as ShikimoriAPIError {
                lastError = err
                if case .graphqlErrors(let gqlErrors) = err, Self.isUnknownFieldError(gqlErrors) {
                    continue
                }
                throw err
            } catch {
                throw error
            }
        }
        throw lastError ?? ShikimoriAPIError.invalidResponse
    }

    static let currentUserQueryDefaultsKey = "shikimori.gql.currentUserQuery"

    private static var cachedCurrentUserQuery: String? {
        UserDefaults.standard.string(forKey: currentUserQueryDefaultsKey)
    }

    private static func cacheCurrentUserQuery(_ query: String?) {
        if let query, ShikimoriGraphQLQueries.currentUserCandidates.contains(query) {
            UserDefaults.standard.set(query, forKey: currentUserQueryDefaultsKey)
        } else {
            UserDefaults.standard.removeObject(forKey: currentUserQueryDefaultsKey)
        }
    }

    private static func orderedCandidates(preferred: String?) -> [String] {
        let candidates = ShikimoriGraphQLQueries.currentUserCandidates
        guard let preferred, candidates.contains(preferred) else { return candidates }
        var ordered: [String] = [preferred]
        ordered.append(contentsOf: candidates.filter { $0 != preferred })
        return ordered
    }

    /// Parsed by hand instead of through `perform`: the candidates ask for
    /// different field sets, and a missing or blank user has to surface as
    /// `.invalidResponse` rather than as a decoding failure — the caller uses
    /// that distinction to decide whether to try the next candidate.
    private func currentUser(using query: String) async throws -> CurrentUser {
        let payload = try Self.gqlEncoder.encode(GraphQLRequestBodyNoVariables(query: query))
        let data = try await postGraphQL(payload: payload)
        let jsonObject: Any
        do {
            jsonObject = try JSONSerialization.jsonObject(with: data)
        } catch {
            throw ShikimoriAPIError.decoding(underlying: error, body: data)
        }
        guard let json = jsonObject as? [String: Any] else { throw ShikimoriAPIError.invalidResponse }
        if let errorsRaw = json["errors"] as? [[String: Any]], !errorsRaw.isEmpty {
            let errors = errorsRaw.compactMap { dict -> GraphQLErrorMessage? in
                guard let message = dict["message"] as? String else { return nil }
                return GraphQLErrorMessage(message: message)
            }
            throw ShikimoriAPIError.graphqlErrors(errors)
        }
        guard
            let dataField = json["data"] as? [String: Any],
            let user = dataField["currentUser"] as? [String: Any]
        else {
            throw ShikimoriAPIError.invalidResponse
        }
        return try Self.currentUser(fromUserObject: user)
    }

    private static func currentUser(fromUserObject user: [String: Any]) throws -> CurrentUser {
        let idValue = user["id"]
        let userId: Int
        if let idString = idValue as? String, let parsed = Int(idString) {
            userId = parsed
        } else if let idInt = idValue as? Int {
            userId = idInt
        } else {
            throw ShikimoriAPIError.invalidResponse
        }
        let nickname = user["nickname"] as? String ?? ""
        if nickname.isEmpty {
            throw ShikimoriAPIError.invalidResponse
        }

        // `image` / `avatar` are not on the current `User` type, so no live
        // candidate asks for them — read them anyway, that way restoring a
        // richer candidate is a one-line change in the query list.
        let imageObject = user["image"] as? [String: Any]
        let imageSet = UserImageSet(
            x160: imageObject?["x160"] as? String,
            x148: imageObject?["x148"] as? String,
            x80: imageObject?["x80"] as? String,
            x64: imageObject?["x64"] as? String,
            x48: imageObject?["x48"] as? String,
            x32: imageObject?["x32"] as? String,
            x16: imageObject?["x16"] as? String
        )
        let avatar = (user["avatarUrl"] as? String) ?? (user["avatar"] as? String)

        return CurrentUser(
            id: userId,
            nickname: nickname,
            avatar: avatar,
            image: imageObject == nil ? nil : imageSet,
            lastOnlineAt: nil,
            url: nil,
            name: nil,
            sex: nil,
            website: nil,
            birthOn: nil,
            fullYears: nil,
            locale: nil
        )
    }

    private static func isUnknownFieldError(_ errors: [GraphQLErrorMessage]) -> Bool {
        errors.contains { error in
            let message = error.message.lowercased()
            return message.contains("field") && (message.contains("doesn't exist") || message.contains("unknown"))
        }
    }
}

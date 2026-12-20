//
//  UserRateMutationService.swift
//  MyShikiPlayer
//
//  Owner of every Shikimori user_rate / favorite mutation. Centralises the
//  three branches (create / update / delete) plus favorite toggle so VMs
//  hold no `ShikimoriRESTClient` of their own and only see typed results.
//
//  Cache invalidation events (`CacheEvents.*`) are posted from inside this
//  service — repos that subscribe to them (`AnimeDetailRepo`,
//  `HomeSectionsRepo`, `ProfileRepo`, `HistoryRepo`) drop affected entries
//  uniformly, no matter which screen issued the change.
//

import Foundation

/// Public-facing outcome of a successful user_rate mutation. Mirrors the
/// fields VMs need to reflect on screen — it's intentionally narrower than
/// `UserRateV2` so consumers don't depend on REST-decoder details.
struct UserRateMutationResult: Equatable, Sendable {
    let rateId: Int
    let status: String
    let score: Int?
    let episodesWatched: Int
    var rewatches: Int?
    var text: String?

    func cachePayload(fallbackScore: Int = 0) -> CacheEvents.UserRatePayload {
        CacheEvents.UserRatePayload(
            rateId: rateId, status: status, score: score ?? fallbackScore,
            episodes: episodesWatched, updatedAt: nil
        )
    }
}

enum UserRateStatusMutationError: LocalizedError, Equatable {
    case invalidResponse

    var errorDescription: String? {
        "Не удалось подтвердить изменение записи. Обновите список."
    }
}

/// Typed partial edit for an existing `user_rate`. `nil` means the field was
/// not edited and is omitted from the PATCH body; `0` and `""` are real
/// values (clear score/rewatches or note).
struct UserRatePatch: Equatable, Sendable {
    var status: String?
    var score: Int?
    var episodesWatched: Int?
    var rewatches: Int?
    var text: String?

    var isEmpty: Bool {
        status == nil && score == nil && episodesWatched == nil && rewatches == nil && text == nil
    }
}

/// Existing list entries support loading and partial updates.
@MainActor
protocol UserRateEditing: AnyObject {
    /// PATCHes an existing `user_rate` with only the edited fields. To remove
    /// a rate entirely, call `deleteUserRate(...)` instead.
    func updateUserRate(
        configuration: ShikimoriConfiguration,
        animeId: Int,
        userId: Int,
        rateId: Int,
        changes: UserRatePatch
    ) async throws -> UserRateMutationResult

    /// Loads the latest server copy of an existing `user_rate` before editing.
    func fetchUserRate(
        configuration: ShikimoriConfiguration,
        rateId: Int
    ) async throws -> UserRateV2
}

@MainActor
protocol UserRateMutating: UserRateEditing {
    /// Creates a fresh `user_rate`. `status` is required by the API.
    func createUserRate(
        configuration: ShikimoriConfiguration,
        animeId: Int,
        userId: Int,
        status: String,
        score: Int?,
        episodesWatched: Int?
    ) async throws -> UserRateMutationResult

    /// Removes an existing `user_rate` and notifies subscribed caches.
    func deleteUserRate(
        configuration: ShikimoriConfiguration,
        animeId: Int,
        userId: Int,
        rateId: Int
    ) async throws

    /// Toggles favorite state. Returns the new state — VMs reflect it
    /// without needing a separate fetch.
    func toggleFavorite(
        configuration: ShikimoriConfiguration,
        animeId: Int,
        userId: Int,
        currentlyFavorite: Bool
    ) async throws -> Bool

    /// Looks up the current user's rate for one anime, then patches its real
    /// id or creates a new entry when the lookup succeeded with no record.
    func setAnimeStatus(
        configuration: ShikimoriConfiguration,
        userId: Int,
        animeId: Int,
        status: String,
        isCurrentUser: () -> Bool
    ) async throws -> UserRateMutationResult
}

@MainActor
final class UserRateMutationService: UserRateMutating {
    static let shared = UserRateMutationService()

    private let session: URLSession

    init(session: URLSession = .shared) {
        self.session = session
    }

    // MARK: - User rate

    func updateUserRate(
        configuration: ShikimoriConfiguration,
        animeId: Int,
        userId: Int,
        rateId: Int,
        changes: UserRatePatch
    ) async throws -> UserRateMutationResult {
        let rest = ShikimoriRESTClient(configuration: configuration, session: session)
        let body = UserRateV2UpdateBody(userRate: .init(
            chapters: nil,
            episodes: changes.episodesWatched.map(String.init),
            volumes: nil,
            rewatches: changes.rewatches.map(String.init),
            score: changes.score.map(String.init),
            status: changes.status,
            text: changes.text
        ))
        let updated = try await rest.updateUserRate(id: rateId, body: body)
        guard updated.id == rateId,
              updated.userId == userId,
              updated.targetId == animeId,
              updated.targetType == "Anime",
              changes.status == nil || updated.status == changes.status else {
            throw UserRateStatusMutationError.invalidResponse
        }
        let result = UserRateMutationResult(
            rateId: updated.id,
            status: updated.status,
            score: updated.score,
            episodesWatched: updated.episodes,
            rewatches: updated.rewatches,
            text: updated.text
        )
        postChanged(animeId: animeId, userId: userId, result: result)
        return result
    }

    func fetchUserRate(configuration: ShikimoriConfiguration, rateId: Int) async throws -> UserRateV2 {
        let rest = ShikimoriRESTClient(configuration: configuration, session: session)
        return try await rest.userRate(id: rateId)
    }

    func deleteUserRate(
        configuration: ShikimoriConfiguration,
        animeId: Int,
        userId: Int,
        rateId: Int
    ) async throws {
        let rest = ShikimoriRESTClient(configuration: configuration, session: session)
        try await rest.deleteUserRate(id: rateId)
        CacheEvents.postUserRateRemoved(animeId: animeId, userId: userId)
    }

    func createUserRate(
        configuration: ShikimoriConfiguration,
        animeId: Int,
        userId: Int,
        status: String,
        score: Int?,
        episodesWatched: Int?
    ) async throws -> UserRateMutationResult {
        let rest = ShikimoriRESTClient(configuration: configuration, session: session)
        let body = UserRateV2CreateBody(userRate: .init(
            userId: String(userId),
            targetId: String(animeId),
            targetType: "Anime",
            status: status,
            score: score.map(String.init),
            chapters: nil,
            episodes: episodesWatched.map(String.init),
            volumes: nil,
            rewatches: nil,
            text: nil
        ))
        let created = try await rest.createUserRate(body)
        guard created.id > 0,
              created.userId == userId,
              created.targetId == animeId,
              created.targetType == "Anime",
              created.status == status else {
            throw UserRateStatusMutationError.invalidResponse
        }
        let result = UserRateMutationResult(
            rateId: created.id,
            status: created.status,
            score: created.score,
            episodesWatched: created.episodes
        )
        postChanged(animeId: animeId, userId: userId, result: result)
        return result
    }

    func setAnimeStatus(
        configuration: ShikimoriConfiguration,
        userId: Int,
        animeId: Int,
        status: String,
        isCurrentUser: () -> Bool
    ) async throws -> UserRateMutationResult {
        let rest = ShikimoriRESTClient(configuration: configuration, session: session)
        var query = UserRatesListQuery()
        query.userId = userId
        query.targetId = animeId
        query.targetType = "Anime"
        let rates = try await rest.userRates(query: query)
        try Task.checkCancellation()
        guard isCurrentUser() else { throw CancellationError() }

        guard rates.count <= 1,
              rates.allSatisfy({
                  $0.id > 0 && $0.userId == userId && $0.targetId == animeId && $0.targetType == "Anime"
              }) else {
            throw UserRateStatusMutationError.invalidResponse
        }

        if let existing = rates.first {
            return try await updateUserRate(
                configuration: configuration,
                animeId: animeId,
                userId: userId,
                rateId: existing.id,
                changes: UserRatePatch(status: status)
            )
        }

        return try await createUserRate(
            configuration: configuration,
            animeId: animeId,
            userId: userId,
            status: status,
            score: nil,
            episodesWatched: nil
        )
    }

    // MARK: - Favorites

    func toggleFavorite(
        configuration: ShikimoriConfiguration,
        animeId: Int,
        userId: Int,
        currentlyFavorite: Bool
    ) async throws -> Bool {
        let rest = ShikimoriRESTClient(configuration: configuration, session: session)
        let desired = !currentlyFavorite
        if desired {
            try await rest.addFavorite(animeId: animeId)
        } else {
            try await rest.removeFavorite(animeId: animeId)
        }
        CacheEvents.postFavoriteToggled(animeId: animeId, userId: userId)
        return desired
    }

    // MARK: - Helpers

    private func postChanged(animeId: Int, userId: Int, result: UserRateMutationResult) {
        CacheEvents.postUserRateChanged(animeId: animeId, userId: userId, payload: result.cachePayload())
    }
}

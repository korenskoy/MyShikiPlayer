//
//  ProfileViewModel.swift
//  MyShikiPlayer
//
//  Thin layer over ProfileRepo. Works with userId taken from auth.
//

import Foundation
import Combine

@MainActor
final class ProfileViewModel: ObservableObject {
    @Published private(set) var profile: UserProfile?
    @Published private(set) var favourites: [AnimeListItem] = []
    @Published private(set) var favouriteCharacters: [UserFavouriteEntity] = []
    @Published private(set) var favouritePeople: [UserFavouriteEntity] = []
    @Published private(set) var isLoading: Bool = false
    @Published private(set) var errorMessage: String?

    private let repository: ProfileRepository
    private var loadGeneration = 0

    init(repository: ProfileRepository? = nil) {
        self.repository = repository ?? ProfileRepo.shared
    }

    func reload(configuration: ShikimoriConfiguration, userId: Int, forceRefresh: Bool = false) async {
        await load(
            configuration: configuration,
            userId: userId,
            forceRefresh: forceRefresh,
            isPublic: false
        )
    }

    /// Read-only profile for another user. Never forwards the owner's token;
    /// access restrictions are reported as an unavailable profile.
    func loadPublicProfile(
        configuration: ShikimoriConfiguration,
        userId: Int,
        forceRefresh: Bool = false
    ) async {
        await load(
            configuration: configuration.withAccessToken(nil),
            userId: userId,
            forceRefresh: forceRefresh,
            isPublic: true
        )
    }

    private func load(
        configuration: ShikimoriConfiguration,
        userId: Int,
        forceRefresh: Bool,
        isPublic: Bool
    ) async {
        loadGeneration += 1
        let generation = loadGeneration
        defer {
            if generation == loadGeneration { isLoading = false }
        }
        if profile?.id != userId {
            profile = nil
            favourites = []
            favouriteCharacters = []
            favouritePeople = []
        }
        if !forceRefresh, let cached = repository.cachedSnapshot(userId: userId, allowStale: true),
           cached.profile.id == userId {
            apply(cached)
        } else {
            isLoading = true
        }
        errorMessage = nil
        do {
            let snap = try await repository.snapshot(
                configuration: configuration,
                userId: userId,
                forceRefresh: forceRefresh
            )
            guard !Task.isCancelled, generation == loadGeneration else { return }
            guard snap.profile.id == userId else { throw ProfileIdentityMismatch() }
            apply(snap)
        } catch {
            guard !Task.isCancelled, generation == loadGeneration else { return }
            if isPublic {
                profile = nil
                favourites = []
                favouriteCharacters = []
                favouritePeople = []
                errorMessage = Self.publicErrorMessage(for: error)
            } else if profile == nil {
                errorMessage = error.localizedDescription
            }
        }
    }

    private static func publicErrorMessage(for error: Error) -> String {
        if error is ProfileIdentityMismatch { return "Профиль недоступен." }
        if let apiError = error as? ShikimoriAPIError,
           case let .httpStatus(code, _) = apiError,
           code == 401 || code == 403 || code == 404 {
            return "Профиль закрыт или недоступен."
        }
        return "Не удалось загрузить профиль."
    }

    private func apply(_ snap: ProfileRepo.Snapshot) {
        profile = snap.profile
        favourites = snap.favourites
        favouriteCharacters = snap.favouriteCharacters
        favouritePeople = snap.favouritePeople
    }

    // MARK: - Derived data

    var favouriteCount: Int {
        favourites.count + favouriteCharacters.count + favouritePeople.count
    }

    /// Anime status distribution: non-empty buckets only.
    var statusBuckets: [UserStatBucket] {
        (profile?.stats?.statuses?.anime ?? []).filter { $0.count >= 1 }
    }

    /// Distribution of scores 1-10. Returns a 10-element array indexed by score:
    /// `result[0]` = count of "1", `result[9]` = count of "10". Empty buckets are 0.
    var ratingHistogram: [Int] {
        var bins = Array(repeating: 0, count: 10)
        for bucket in profile?.stats?.scores?.anime ?? [] {
            guard let name = bucket.name, let score = Int(name), (1...10).contains(score) else { continue }
            bins[score - 1] = bucket.count
        }
        return bins
    }

    /// Total number of scores used for averaging.
    var averageScore: Double? {
        let bins = ratingHistogram
        let total = bins.reduce(0, +)
        guard total > 0 else { return nil }
        var weighted = 0
        for (idx, count) in bins.enumerated() {
            weighted += (idx + 1) * count
        }
        return Double(weighted) / Double(total)
    }

    /// Total number of titles across all anime statuses.
    var totalTitles: Int {
        statusBuckets.reduce(0) { $0 + $1.count }
    }

    /// Approximate number of watched episodes. Shikimori's stats has no
    /// ready-made counter — use completed * 12 as a rough estimate.
    var totalWatchedEpisodes: Int {
        let completed = statusBuckets.first { bucket in
            let key = bucket.groupedId?.split(separator: ",").first.map(String.init) ?? bucket.name?.lowercased()
            return key == "completed"
        }?.count ?? 0
        return completed * 12
    }
}

private struct ProfileIdentityMismatch: Error {}

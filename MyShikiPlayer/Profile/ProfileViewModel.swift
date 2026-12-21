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
    @Published private(set) var snapshot: ProfileRepo.Snapshot?
    var profile: UserProfile? { snapshot?.profile }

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
            snapshot = nil
        }
        if !forceRefresh, let cached = repository.cachedSnapshot(userId: userId, allowStale: true),
           cached.profile.id == userId {
            snapshot = cached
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
            snapshot = snap
        } catch {
            guard !Task.isCancelled, generation == loadGeneration else { return }
            if isPublic {
                snapshot = nil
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
}

private struct ProfileIdentityMismatch: Error {}

extension ProfileRepo.Snapshot {
    var favouriteCount: Int {
        favourites.count + favouriteCharacters.count + favouritePeople.count
    }
}

struct ProfileStatistics {
    let statusBuckets: [UserStatBucket]
    let ratingHistogram: [Int]
    let averageScore: Double?

    init(stats: UserStats?) {
        statusBuckets = (stats?.statuses?.anime ?? []).filter { $0.count >= 1 }
        var bins = Array(repeating: 0, count: 10)
        for bucket in stats?.scores?.anime ?? [] {
            guard let name = bucket.name, let score = Int(name), (1...10).contains(score) else { continue }
            bins[score - 1] = bucket.count
        }
        ratingHistogram = bins

        let total = bins.reduce(0, +)
        let weighted = bins.enumerated().reduce(0) { $0 + ($1.offset + 1) * $1.element }
        averageScore = total > 0 ? Double(weighted) / Double(total) : nil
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

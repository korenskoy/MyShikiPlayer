//
//  PublicProfileTests.swift
//  MyShikiPlayerTests
//

import Foundation
import XCTest
@testable import MyShikiPlayer

@MainActor
final class PublicProfileTests: XCTestCase {
    func testPublicProfileUsesCachedSnapshotAndStripsOwnerToken() async {
        let repo = FakeProfileRepository()
        repo.cachedSnapshots[42] = makeSnapshot(profileId: 42, nickname: "Cached", favouriteIds: [501])
        repo.snapshots[42] = makeSnapshot(profileId: 42, nickname: "Fresh", favouriteIds: [502])
        repo.suspendedUserIds = [42]
        let viewModel = ProfileViewModel(repository: repo)

        let task = Task {
            await viewModel.loadPublicProfile(
                configuration: .testing(accessToken: "owner-token"), userId: 42
            )
        }
        await repo.waitUntilSnapshotStarted(userId: 42)

        XCTAssertEqual(viewModel.profile?.nickname, "Cached")
        XCTAssertEqual(viewModel.snapshot?.favourites.map(\.id), [501])
        XCTAssertEqual(repo.cachedCalls.first?.userId, 42)
        XCTAssertTrue(repo.cachedCalls.first?.allowStale ?? false)
        XCTAssertEqual(repo.snapshotCalls.first?.userId, 42)
        XCTAssertNil(repo.snapshotCalls.first?.accessToken)

        repo.resume(userId: 42)
        await task.value

        XCTAssertEqual(viewModel.profile?.nickname, "Fresh")
        XCTAssertEqual(viewModel.snapshot?.favourites.map(\.id), [502])
        XCTAssertNil(repo.snapshotCalls.first?.accessToken)
    }

    func testPublicProfileIgnoresCachedAndReturnedSnapshotForAnotherUserId() async {
        let repo = FakeProfileRepository()
        repo.cachedSnapshots[42] = makeSnapshot(profileId: 99, nickname: "Other")
        repo.snapshots[42] = makeSnapshot(profileId: 42, nickname: "Right")
        repo.suspendedUserIds = [42]
        let viewModel = ProfileViewModel(repository: repo)

        let task = Task {
            await viewModel.loadPublicProfile(configuration: .testing(), userId: 42)
        }
        await repo.waitUntilSnapshotStarted(userId: 42)
        XCTAssertNil(viewModel.profile)
        repo.resume(userId: 42)
        await task.value
        XCTAssertEqual(viewModel.profile?.id, 42)

        let mismatchRepo = FakeProfileRepository()
        mismatchRepo.snapshots[42] = makeSnapshot(profileId: 99, nickname: "Other")
        let mismatchViewModel = ProfileViewModel(repository: mismatchRepo)
        await mismatchViewModel.loadPublicProfile(configuration: .testing(), userId: 42)
        XCTAssertNil(mismatchViewModel.profile)
        XCTAssertEqual(mismatchViewModel.errorMessage, "Профиль недоступен.")
    }

    func testPublicProfileAccessErrorsMapToUnavailableProfile() async {
        for code in [401, 403, 404] {
            let repo = FakeProfileRepository()
            repo.cachedSnapshots[42] = makeSnapshot(profileId: 42, nickname: "Cached", favouriteIds: [501])
            repo.errors[42] = ShikimoriAPIError.httpStatus(code: code, body: nil)
            let viewModel = ProfileViewModel(repository: repo)

            await viewModel.loadPublicProfile(
                configuration: .testing(accessToken: "owner-token"), userId: 42
            )

            XCTAssertNil(viewModel.profile)
            XCTAssertNil(viewModel.snapshot)
            XCTAssertEqual(viewModel.errorMessage, "Профиль закрыт или недоступен.")
            XCTAssertFalse(viewModel.isLoading)
            XCTAssertNil(repo.snapshotCalls.first?.accessToken)
        }
    }

    func testCanceledAndSupersededPublicProfileLoadsDoNotOverwriteNewerProfile() async {
        let repo = FakeProfileRepository()
        repo.snapshots[41] = makeSnapshot(profileId: 41, nickname: "Old")
        repo.snapshots[42] = makeSnapshot(profileId: 42, nickname: "New")
        repo.suspendedUserIds = [41]
        let viewModel = ProfileViewModel(repository: repo)

        let canceled = Task {
            await viewModel.loadPublicProfile(configuration: .testing(), userId: 41)
        }
        await repo.waitUntilSnapshotStarted(userId: 41)
        canceled.cancel()
        repo.resume(userId: 41)
        await canceled.value
        XCTAssertNil(viewModel.profile)
        XCTAssertFalse(viewModel.isLoading)

        let stale = Task {
            await viewModel.loadPublicProfile(configuration: .testing(), userId: 41)
        }
        await repo.waitUntilSnapshotStarted(userId: 41, count: 2)
        await viewModel.loadPublicProfile(configuration: .testing(), userId: 42)
        XCTAssertEqual(viewModel.profile?.id, 42)
        repo.resume(userId: 41)
        await stale.value
        XCTAssertEqual(viewModel.profile?.id, 42)
        XCTAssertEqual(viewModel.profile?.nickname, "New")
    }

    func testPublicProfileRequestDoesNotSendOwnerTokenOrNotifyAuthOwner() async throws {
        let center = NotificationCenter()
        let notifications = LockedValue<Int>(0)
        let observer = center.addObserver(
            forName: .shikimoriUnauthorized, object: nil, queue: nil
        ) { _ in
            notifications.set(notifications.get() + 1)
        }
        defer { center.removeObserver(observer) }
        let throttler = RequestThrottler(minInterval: 0, windowDuration: 1, maxRequestsInWindow: 100)
        let authorization = LockedValue<String?>(nil)

        let publicSession = MockURLSession.make { request in
            authorization.set(request.value(forHTTPHeaderField: "Authorization"))
            return (testHTTPResponse(request, status: 401), Data())
        }
        let publicClient = ShikimoriHTTPClient(
            configuration: .testing().withAccessToken(nil),
            session: publicSession,
            throttler: throttler,
            notificationCenter: center
        )
        _ = try await publicClient.jsonRequest(url: URL(string: "https://api.test/api/users/501")!)
        XCTAssertNil(authorization.get())
        XCTAssertEqual(notifications.get(), 0)

        let authenticatedSession = MockURLSession.make { request in
            authorization.set(request.value(forHTTPHeaderField: "Authorization"))
            return (testHTTPResponse(request, status: 401), Data())
        }
        let authenticatedClient = ShikimoriHTTPClient(
            configuration: .testing().withAccessToken("owner-token"),
            session: authenticatedSession,
            throttler: throttler,
            notificationCenter: center
        )
        _ = try await authenticatedClient.jsonRequest(url: URL(string: "https://api.test/api/users/501")!)
        XCTAssertEqual(authorization.get(), "Bearer owner-token")
        XCTAssertEqual(notifications.get(), 1)
    }

    private func makeSnapshot(
        profileId: Int,
        nickname: String,
        favouriteIds: [Int] = [700]
    ) -> ProfileRepo.Snapshot {
        let profile = UserProfile(
            id: profileId, nickname: nickname, avatar: nil, image: nil, lastOnlineAt: nil,
            url: nil, name: nil, sex: nil, website: nil, birthOn: nil, fullYears: nil,
            locale: nil, commonInfo: nil, stats: nil
        )
        let favourites = favouriteIds.map { id in
            AnimeListItem(
                id: id, name: "Anime \(id)", russian: nil, image: nil, url: nil,
                kind: "tv", score: nil, status: nil, episodes: nil, episodesAired: nil,
                airedOn: nil, releasedOn: nil
            )
        }
        return ProfileRepo.Snapshot(profile: profile, favourites: favourites)
    }
}

private func testHTTPResponse(_ request: URLRequest, status: Int) -> HTTPURLResponse {
    HTTPURLResponse(
        url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil
    )!
}

private final class LockedValue<Value>: @unchecked Sendable {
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
        value = newValue
        lock.unlock()
    }
}

@MainActor
private final class FakeProfileRepository: ProfileRepository {
    var cachedSnapshots: [Int: ProfileRepo.Snapshot] = [:]
    var snapshots: [Int: ProfileRepo.Snapshot] = [:]
    var errors: [Int: Error] = [:]
    var suspendedUserIds: Set<Int> = []
    private(set) var cachedCalls: [(userId: Int, allowStale: Bool)] = []
    private(set) var snapshotCalls: [(userId: Int, forceRefresh: Bool, accessToken: String?)] = []
    private var startedUserIds: [Int] = []
    private var waiters: [(userId: Int, continuation: CheckedContinuation<Void, Never>)] = []
    private var suspensions: [Int: [CheckedContinuation<Void, Never>]] = [:]

    func cachedSnapshot(userId: Int, allowStale: Bool) -> ProfileRepo.Snapshot? {
        cachedCalls.append((userId, allowStale))
        return cachedSnapshots[userId]
    }

    func snapshot(
        configuration: ShikimoriConfiguration,
        userId: Int,
        forceRefresh: Bool
    ) async throws -> ProfileRepo.Snapshot {
        snapshotCalls.append((userId, forceRefresh, configuration.accessToken))
        startedUserIds.append(userId)
        resumeWaiters(for: userId)
        if suspendedUserIds.contains(userId) {
            await withCheckedContinuation { continuation in
                suspensions[userId, default: []].append(continuation)
            }
        }
        if let error = errors[userId] { throw error }
        guard let snapshot = snapshots[userId] else { throw URLError(.resourceUnavailable) }
        return snapshot
    }

    func waitUntilSnapshotStarted(userId: Int, count: Int = 1) async {
        while startedUserIds.filter({ $0 == userId }).count < count {
            await withCheckedContinuation { continuation in
                waiters.append((userId, continuation))
            }
        }
    }

    func resume(userId: Int) {
        guard var queue = suspensions[userId], !queue.isEmpty else { return }
        let continuation = queue.removeFirst()
        suspensions[userId] = queue
        continuation.resume(returning: ())
    }

    private func resumeWaiters(for userId: Int) {
        let ready = waiters.filter { $0.userId == userId }
        waiters.removeAll { $0.userId == userId }
        ready.forEach { $0.continuation.resume() }
    }
}

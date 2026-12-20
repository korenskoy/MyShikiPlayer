//
//  AnimeDetailsAutoWatchErrorTests.swift
//  MyShikiPlayerTests
//

import XCTest
@testable import MyShikiPlayer

@MainActor
extension AnimeDetailsViewModelTests {
    private func makeErrorSettings(
        _ mode: AutoWatchSyncMode = .addWhileWatching
    ) -> (defaults: UserDefaults, suiteName: String) {
        let suiteName = "auto-watch-error-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        defaults.set(mode.rawValue, forKey: SettingsKeys.autoWatchSyncMode)
        return (defaults, suiteName)
    }

    private func makeFailedMark(
        settings: UserDefaults,
        mutations: StubUserRateMutating
    ) async -> AnimeDetailsViewModel {
        mutations.onUpdate = { _ in throw URLError(.notConnectedToInternet) }
        let viewModel = await loadedForMarking(mutations, settingsDefaults: settings)
        let saved = await viewModel.markEpisodeWatched(2) { 42 }
        XCTAssertFalse(saved)
        return viewModel
    }

    private func makeDetailWithoutRate() throws -> AnimeDetail {
        let json = #"{"id":100,"name":"Offline","status":"released","episodes":3,"episodesAired":3}"#
        return try JSONDecoder().decode(AnimeDetail.self, from: Data(json.utf8))
    }

    func testAutoWatchFailureRecordsErrorAndRetrySucceeds() async throws {
        let settings = makeErrorSettings()
        defer { settings.defaults.removePersistentDomain(forName: settings.suiteName) }
        let mutations = StubUserRateMutating()
        let viewModel = await makeFailedMark(settings: settings.defaults, mutations: mutations)

        let failure = try XCTUnwrap(viewModel.autoWatchFailure)
        XCTAssertEqual(failure.userId, 42)
        XCTAssertEqual(failure.animeId, viewModel.shikimoriId)
        XCTAssertEqual(failure.rateId, 1)
        XCTAssertEqual(failure.episode, 2)
        XCTAssertEqual(failure.previousEpisodesWatched, 1)
        XCTAssertTrue(failure.message.contains("серию 2"))
        XCTAssertFalse(viewModel.episodeMarkFailed)
        XCTAssertEqual(viewModel.userEpisodesWatched, 1)
        XCTAssertEqual(mutations.updateCallCount, 1)

        mutations.onUpdate = nil
        mutations.nextUpdateResult = UserRateMutationResult(
            rateId: 1, status: "watching", score: 7, episodesWatched: 2
        )
        let retried = await viewModel.retryAutoWatchFailure { 42 }
        XCTAssertTrue(retried)
        XCTAssertNil(viewModel.autoWatchFailure)
        XCTAssertEqual(mutations.updateCallCount, 2)
        XCTAssertEqual(viewModel.userEpisodesWatched, 2)
    }

    func testManualModeSkipDoesNotRecordError() async {
        let settings = makeErrorSettings(.manual)
        defer { settings.defaults.removePersistentDomain(forName: settings.suiteName) }
        let mutations = StubUserRateMutating()
        let viewModel = await loadedForMarking(mutations, settingsDefaults: settings.defaults)

        let saved = await viewModel.markEpisodeWatched(2) { 42 }
        XCTAssertFalse(saved)
        XCTAssertNil(viewModel.autoWatchFailure)
        XCTAssertEqual(mutations.updateCallCount, 0)
    }

    func testListedOnlyWithoutRateDoesNotRecordError() async throws {
        let settings = makeErrorSettings(.listedOnly)
        defer { settings.defaults.removePersistentDomain(forName: settings.suiteName) }
        let mutations = StubUserRateMutating()
        let detail = try makeDetailWithoutRate()
        let viewModel = await loadedForMarking(
            mutations, detail: detail, settingsDefaults: settings.defaults
        )

        let saved = await viewModel.markEpisodeWatched(2) { 42 }
        XCTAssertFalse(saved)
        XCTAssertNil(viewModel.autoWatchFailure)
        XCTAssertEqual(mutations.updateCallCount, 0)
        XCTAssertEqual(mutations.createCallCount, 0)
    }

    func testAlreadyWatchedSkipDoesNotRecordError() async {
        let settings = makeErrorSettings()
        defer { settings.defaults.removePersistentDomain(forName: settings.suiteName) }
        let mutations = StubUserRateMutating()
        let viewModel = await loadedForMarking(mutations, settingsDefaults: settings.defaults)

        let saved = await viewModel.markEpisodeWatched(1) { 42 }
        XCTAssertFalse(saved)
        XCTAssertNil(viewModel.autoWatchFailure)
        XCTAssertEqual(mutations.updateCallCount, 0)
    }

    func testRetryCannotRunTwiceAndOffersRetryAgainOnAnotherFailure() async {
        let settings = makeErrorSettings()
        defer { settings.defaults.removePersistentDomain(forName: settings.suiteName) }
        let mutations = StubUserRateMutating()
        let model = await makeFailedMark(settings: settings.defaults, mutations: mutations)
        let started = expectation(description: "Retry started")
        var pending: CheckedContinuation<UserRateMutationResult, Error>?
        mutations.onUpdate = { _ in
            try await withCheckedThrowingContinuation { continuation in
                pending = continuation
                started.fulfill()
            }
        }

        let retry = Task { await model.retryAutoWatchFailure { 42 } }
        await fulfillment(of: [started], timeout: 2)
        XCTAssertNil(model.autoWatchFailure)
        let duplicate = await model.retryAutoWatchFailure { 42 }
        XCTAssertFalse(duplicate)
        XCTAssertEqual(mutations.updateCallCount, 2)

        pending?.resume(throwing: URLError(.notConnectedToInternet))
        let saved = await retry.value
        XCTAssertFalse(saved)
        XCTAssertEqual(model.autoWatchFailure?.episode, 2)
    }

    func testRetryRejectsForeignAccountAndClearsFailure() async {
        let settings = makeErrorSettings()
        defer { settings.defaults.removePersistentDomain(forName: settings.suiteName) }
        let mutations = StubUserRateMutating()
        let viewModel = await makeFailedMark(settings: settings.defaults, mutations: mutations)

        let retried = await viewModel.retryAutoWatchFailure { 99 }
        XCTAssertFalse(retried)
        XCTAssertNil(viewModel.autoWatchFailure)
        XCTAssertEqual(mutations.updateCallCount, 1)
    }

    func testRetryRejectsModeChangeAndClearsFailure() async {
        let settings = makeErrorSettings()
        defer { settings.defaults.removePersistentDomain(forName: settings.suiteName) }
        let mutations = StubUserRateMutating()
        let viewModel = await makeFailedMark(settings: settings.defaults, mutations: mutations)
        settings.defaults.set(AutoWatchSyncMode.manual.rawValue, forKey: SettingsKeys.autoWatchSyncMode)

        let retried = await viewModel.retryAutoWatchFailure { 42 }
        XCTAssertFalse(retried)
        XCTAssertNil(viewModel.autoWatchFailure)
        XCTAssertEqual(mutations.updateCallCount, 1)
    }

    func testRetryRejectsProgressChangeAndClearsFailure() async {
        let settings = makeErrorSettings()
        defer { settings.defaults.removePersistentDomain(forName: settings.suiteName) }
        let mutations = StubUserRateMutating()
        let viewModel = await makeFailedMark(settings: settings.defaults, mutations: mutations)

        viewModel.apply(mutationResult: UserRateMutationResult(
            rateId: 1, status: "watching", score: 7, episodesWatched: 2
        ))
        XCTAssertNil(viewModel.autoWatchFailure)

        let retried = await viewModel.retryAutoWatchFailure { 42 }
        XCTAssertFalse(retried)
        XCTAssertEqual(mutations.updateCallCount, 1)
    }

    func testRetryRejectsRateChangeAndClearsFailure() async {
        let settings = makeErrorSettings()
        defer { settings.defaults.removePersistentDomain(forName: settings.suiteName) }
        let mutations = StubUserRateMutating()
        let viewModel = await makeFailedMark(settings: settings.defaults, mutations: mutations)

        viewModel.apply(mutationResult: UserRateMutationResult(
            rateId: 2, status: "watching", score: 7, episodesWatched: 1
        ))
        XCTAssertNil(viewModel.autoWatchFailure)

        let retried = await viewModel.retryAutoWatchFailure { 42 }
        XCTAssertFalse(retried)
        XCTAssertEqual(mutations.updateCallCount, 1)
    }
}

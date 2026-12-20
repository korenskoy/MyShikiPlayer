//
//  AutoWatchSyncModeTests.swift
//  MyShikiPlayerTests
//

import XCTest
@testable import MyShikiPlayer

final class AutoWatchSyncModeTests: XCTestCase {
    private func makeDefaults() -> (defaults: UserDefaults, suiteName: String) {
        let suiteName = "auto-watch-mode-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        return (defaults, suiteName)
    }

    func testMissingOrInvalidSettingDefaultsToAddWhileWatching() {
        let settings = makeDefaults()
        defer { settings.defaults.removePersistentDomain(forName: settings.suiteName) }

        XCTAssertEqual(AutoWatchSyncMode.load(from: settings.defaults), .addWhileWatching)
        settings.defaults.set("unknown", forKey: SettingsKeys.autoWatchSyncMode)
        XCTAssertEqual(AutoWatchSyncMode.load(from: settings.defaults), .addWhileWatching)
    }

    func testAllModesRoundTripThroughSettingsKeyAndHaveTitles() {
        let settings = makeDefaults()
        defer { settings.defaults.removePersistentDomain(forName: settings.suiteName) }

        let titles: [(AutoWatchSyncMode, String)] = [
            (.manual, "Вручную"),
            (.listedOnly, "Только для моих списков"),
            (.addWhileWatching, "Добавлять при просмотре"),
        ]
        for (mode, title) in titles {
            settings.defaults.set(mode.rawValue, forKey: SettingsKeys.autoWatchSyncMode)
            XCTAssertEqual(AutoWatchSyncMode.load(from: settings.defaults), mode)
            XCTAssertEqual(mode.title, title)
            XCTAssertFalse(mode.explanation.isEmpty)
        }
    }

    func testModePolicyMatrix() {
        XCTAssertFalse(AutoWatchSyncMode.manual.allowsAutoMark(hasExistingRate: false))
        XCTAssertFalse(AutoWatchSyncMode.manual.allowsAutoMark(hasExistingRate: true))
        XCTAssertFalse(AutoWatchSyncMode.listedOnly.allowsAutoMark(hasExistingRate: false))
        XCTAssertTrue(AutoWatchSyncMode.listedOnly.allowsAutoMark(hasExistingRate: true))
        XCTAssertTrue(AutoWatchSyncMode.addWhileWatching.allowsAutoMark(hasExistingRate: false))
        XCTAssertTrue(AutoWatchSyncMode.addWhileWatching.allowsAutoMark(hasExistingRate: true))
    }
}

// MARK: - Automatic Shikimori sync modes

extension AnimeDetailsViewModelTests {
    private func makeModeSettings(_ mode: AutoWatchSyncMode? = nil) -> (defaults: UserDefaults, suiteName: String) {
        let suiteName = "auto-watch-sync-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        if let mode {
            defaults.set(mode.rawValue, forKey: SettingsKeys.autoWatchSyncMode)
        }
        return (defaults, suiteName)
    }

    func testManualModeSkipsPlaybackMarkButAllowsManualMark() async {
        let settings = makeModeSettings(.manual)
        defer { settings.defaults.removePersistentDomain(forName: settings.suiteName) }
        let mutations = StubUserRateMutating()
        mutations.nextUpdateResult = UserRateMutationResult(
            rateId: 1, status: "watching", score: 7, episodesWatched: 2
        )
        let viewModel = await loadedForMarking(mutations, settingsDefaults: settings.defaults)

        let saved = await viewModel.markEpisodeWatched(2) { 42 }
        XCTAssertFalse(saved)
        XCTAssertEqual(mutations.updateCallCount, 0)
        XCTAssertEqual(viewModel.userEpisodesWatched, 1)

        await viewModel.markEpisodesWatched(upTo: 2, from: 1, expectedUserId: 42)
        XCTAssertEqual(mutations.updateCallCount, 1)
        XCTAssertEqual(mutations.updatedEpisodesWatched, 2)
        XCTAssertEqual(viewModel.userEpisodesWatched, 2)
        XCTAssertFalse(viewModel.episodeMarkFailed)
    }

    func testListedOnlyModeSkipsMissingRateAndManualCanCreateIt() async {
        let settings = makeModeSettings(.listedOnly)
        defer { settings.defaults.removePersistentDomain(forName: settings.suiteName) }
        let mutations = StubUserRateMutating()
        mutations.nextCreateResult = UserRateMutationResult(
            rateId: 9, status: "watching", score: 0, episodesWatched: 2
        )
        let detail = makeDetail(episodes: 3, episodesAired: 3)
        let viewModel = await loadedForMarking(
            mutations, detail: detail, settingsDefaults: settings.defaults
        )

        let saved = await viewModel.markEpisodeWatched(2) { 42 }
        XCTAssertFalse(saved)
        XCTAssertEqual(mutations.createCallCount, 0)
        XCTAssertNil(viewModel.userRateId)

        await viewModel.markEpisodesWatched(upTo: 2, from: 0, expectedUserId: 42)
        XCTAssertEqual(mutations.createCallCount, 1)
        XCTAssertEqual(mutations.createdEpisodesWatched, 2)
        XCTAssertEqual(viewModel.userRateId, 9)
        XCTAssertEqual(viewModel.userEpisodesWatched, 2)
    }

    func testListedOnlyModeUpdatesExistingRate() async {
        let settings = makeModeSettings(.listedOnly)
        defer { settings.defaults.removePersistentDomain(forName: settings.suiteName) }
        let mutations = StubUserRateMutating()
        mutations.nextUpdateResult = UserRateMutationResult(
            rateId: 1, status: "watching", score: 7, episodesWatched: 2
        )
        let viewModel = await loadedForMarking(mutations, settingsDefaults: settings.defaults)

        let saved = await viewModel.markEpisodeWatched(2) { 42 }
        XCTAssertTrue(saved)
        XCTAssertEqual(mutations.updateCallCount, 1)
        XCTAssertEqual(viewModel.userEpisodesWatched, 2)
    }

    func testDefaultModeAddsMissingRateWhileWatching() async {
        let settings = makeModeSettings()
        defer { settings.defaults.removePersistentDomain(forName: settings.suiteName) }
        let mutations = StubUserRateMutating()
        mutations.nextCreateResult = UserRateMutationResult(
            rateId: 9, status: "watching", score: 0, episodesWatched: 2
        )
        let detail = makeDetail(episodes: 3, episodesAired: 3)
        let viewModel = await loadedForMarking(
            mutations, detail: detail, settingsDefaults: settings.defaults
        )

        let saved = await viewModel.markEpisodeWatched(2) { 42 }
        XCTAssertTrue(saved)
        XCTAssertEqual(mutations.createCallCount, 1)
        XCTAssertEqual(mutations.createdEpisodesWatched, 2)
        XCTAssertEqual(viewModel.userRateId, 9)
        XCTAssertEqual(viewModel.userEpisodesWatched, 2)
    }

    func testChangingModeDuringPlaybackAffectsNextPlaybackMark() async {
        let settings = makeModeSettings(.manual)
        defer { settings.defaults.removePersistentDomain(forName: settings.suiteName) }
        let mutations = StubUserRateMutating()
        mutations.nextUpdateResult = UserRateMutationResult(
            rateId: 1, status: "watching", score: 7, episodesWatched: 2
        )
        let viewModel = await loadedForMarking(mutations, settingsDefaults: settings.defaults)

        let skipped = await viewModel.markEpisodeWatched(2) { 42 }
        XCTAssertFalse(skipped)
        XCTAssertEqual(mutations.updateCallCount, 0)

        settings.defaults.set(
            AutoWatchSyncMode.addWhileWatching.rawValue,
            forKey: SettingsKeys.autoWatchSyncMode
        )
        let saved = await viewModel.markEpisodeWatched(2) { 42 }
        XCTAssertTrue(saved)
        XCTAssertEqual(mutations.updateCallCount, 1)
        XCTAssertEqual(viewModel.userEpisodesWatched, 2)
    }

    func testPlaybackMarkRejectsForeignAccountButManualUsesExpectedAccount() async {
        let settings = makeModeSettings(.addWhileWatching)
        defer { settings.defaults.removePersistentDomain(forName: settings.suiteName) }
        let mutations = StubUserRateMutating()
        mutations.nextUpdateResult = UserRateMutationResult(
            rateId: 1, status: "watching", score: 7, episodesWatched: 2
        )
        let viewModel = await loadedForMarking(mutations, settingsDefaults: settings.defaults)

        let foreign = await viewModel.markEpisodeWatched(2) { 99 }
        let anonymous = await viewModel.markEpisodeWatched(2) { nil }
        XCTAssertFalse(foreign)
        XCTAssertFalse(anonymous)
        XCTAssertEqual(mutations.updateCallCount, 0)

        let accepted = await viewModel.markEpisodeWatched(2) { 42 }
        XCTAssertTrue(accepted)
        XCTAssertEqual(mutations.updateCallCount, 1)
        XCTAssertEqual(viewModel.userEpisodesWatched, 2)

        await viewModel.markEpisodesWatched(upTo: 3, from: 2, expectedUserId: 99)
        XCTAssertEqual(mutations.updateCallCount, 1)
    }

    func testPlaybackMarkRechecksAccountAfterWaitingForManualEdit() async {
        let mutations = StubUserRateMutating()
        let viewModel = await loadedForMarking(mutations)
        let started = expectation(description: "Manual edit started")
        var pending: CheckedContinuation<UserRateMutationResult, Error>?
        mutations.onUpdate = { _ in
            try await withCheckedThrowingContinuation { continuation in
                pending = continuation
                started.fulfill()
            }
        }

        let manual = Task { await viewModel.markEpisodesWatched(upTo: 2, from: 1, expectedUserId: 42) }
        await fulfillment(of: [started], timeout: 2)

        var account: Int? = 42
        let waiting = expectation(description: "Playback mark waiting")
        let playback = Task {
            await viewModel.markEpisodeWatched(3) {
                if account == 42 { waiting.fulfill() }
                return account
            }
        }
        await fulfillment(of: [waiting], timeout: 2)

        account = nil
        mutations.onUpdate = nil
        pending?.resume(returning: UserRateMutationResult(rateId: 1, status: "watching", score: 7, episodesWatched: 2))
        await manual.value
        let saved = await playback.value

        XCTAssertFalse(saved)
        XCTAssertEqual(mutations.updateCallCount, 1)
        XCTAssertEqual(viewModel.userEpisodesWatched, 2)
    }

    func testPlaybackMarkPreservesDuplicateAndBackwardProgressGuards() async {
        let settings = makeModeSettings(.addWhileWatching)
        defer { settings.defaults.removePersistentDomain(forName: settings.suiteName) }
        let mutations = StubUserRateMutating()
        mutations.nextUpdateResult = UserRateMutationResult(
            rateId: 1, status: "completed", score: 7, episodesWatched: 3
        )
        let rate = UserRateREST(id: 1, score: 7, status: "watching", episodes: 2, rewatches: 0)
        let detail = makeDetail(episodes: 3, episodesAired: 3, userRate: rate)
        let viewModel = await loadedForMarking(
            mutations, detail: detail, settingsDefaults: settings.defaults
        )

        let duplicate = await viewModel.markEpisodeWatched(2) { 42 }
        let backward = await viewModel.markEpisodeWatched(1) { 42 }
        XCTAssertFalse(duplicate)
        XCTAssertFalse(backward)
        XCTAssertEqual(mutations.updateCallCount, 0)

        let next = await viewModel.markEpisodeWatched(3) { 42 }
        XCTAssertTrue(next)
        XCTAssertEqual(mutations.updateCallCount, 1)
        XCTAssertEqual(viewModel.userEpisodesWatched, 3)
    }
}

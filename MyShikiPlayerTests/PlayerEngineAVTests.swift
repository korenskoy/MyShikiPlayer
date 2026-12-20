//
//  PlayerEngineAVTests.swift
//  MyShikiPlayerTests
//

import AVFoundation
import XCTest
@testable import MyShikiPlayer

@MainActor
final class PlayerEngineAVTests: XCTestCase {
    private func fixtureURL() -> URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures/episode-av.mp4")
    }

    private func waitUntil(
        timeout: Duration,
        _ condition: () -> Bool
    ) async -> Bool {
        let deadline = ContinuousClock.now + timeout
        while !condition(), ContinuousClock.now < deadline {
            if Task.isCancelled { return false }
            try? await Task.sleep(for: .milliseconds(50))
        }
        return condition()
    }

    private func assertHasVideoAndAudioTracks(_ item: AVPlayerItem?) async throws {
        let item = try XCTUnwrap(item)
        let asset = item.asset
        let videoTracks = try await asset.loadTracks(withMediaType: .video)
        let audioTracks = try await asset.loadTracks(withMediaType: .audio)
        XCTAssertFalse(videoTracks.isEmpty)
        XCTAssertFalse(audioTracks.isEmpty)
        let itemTypes = Set(item.tracks.compactMap { $0.assetTrack?.mediaType })
        XCTAssertTrue(itemTypes.contains(.video))
        XCTAssertTrue(itemTypes.contains(.audio))
    }

    func testFixturePlaybackKeepsVideoAndAudioTracksAndSeekPosition() async throws {
        let engine = PlayerEngine()
        defer { engine.stopAndUnload() }
        engine.load(url: fixtureURL(), autoPlay: false)
        let ready = await waitUntil(timeout: .seconds(5)) { engine.canStartPlayback }
        XCTAssertTrue(ready)
        guard ready else { return }
        XCTAssertTrue(engine.player.currentItem?.status == .readyToPlay)
        try await assertHasVideoAndAudioTracks(engine.player.currentItem)

        engine.seek(seconds: 0.8)
        let sought = await waitUntil(timeout: .seconds(5)) {
            abs(engine.player.currentTime().seconds - 0.8) < 0.15 && !engine.isBuffering
        }
        XCTAssertTrue(sought)
        guard sought else { return }
        XCTAssertEqual(engine.player.rate, 0)
        XCTAssertFalse(engine.isPlaying)
        XCTAssertFalse(engine.isBuffering)
        try await assertHasVideoAndAudioTracks(engine.player.currentItem)
    }

    func testSwitchStreamToCopiedFixturePreservesTracksPositionAndPausedState() async throws {
        let fixture = fixtureURL()
        let secondURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("episode-av-switch-\(UUID().uuidString).mp4")
        try FileManager.default.copyItem(at: fixture, to: secondURL)
        defer { try? FileManager.default.removeItem(at: secondURL) }

        let engine = PlayerEngine()
        defer { engine.stopAndUnload() }
        engine.load(url: fixture, autoPlay: false)
        let ready = await waitUntil(timeout: .seconds(5)) { engine.canStartPlayback }
        XCTAssertTrue(ready)
        guard ready else { return }

        engine.seek(seconds: 0.8)
        let sought = await waitUntil(timeout: .seconds(5)) {
            abs(engine.player.currentTime().seconds - 0.8) < 0.15
        }
        XCTAssertTrue(sought)
        guard sought else { return }
        let positionBeforeSwitch = engine.player.currentTime().seconds

        try await engine.switchStream(to: secondURL)
        let switched = await waitUntil(timeout: .seconds(5)) {
            engine.canStartPlayback && abs(engine.player.currentTime().seconds - positionBeforeSwitch) < 0.15
        }
        XCTAssertTrue(switched)
        guard switched else { return }
        let currentAsset = try XCTUnwrap(engine.player.currentItem?.asset as? AVURLAsset)
        XCTAssertEqual(currentAsset.url.standardizedFileURL, secondURL.standardizedFileURL)
        XCTAssertTrue(engine.player.currentItem?.status == .readyToPlay)
        XCTAssertEqual(engine.duration, 2, accuracy: 0.25)
        XCTAssertEqual(engine.player.rate, 0)
        XCTAssertFalse(engine.isPlaying)
        XCTAssertNil(engine.lastLoadError)
        try await assertHasVideoAndAudioTracks(engine.player.currentItem)

        engine.seek(seconds: 1.2)
        let soughtAfterSwitch = await waitUntil(timeout: .seconds(5)) {
            abs(engine.player.currentTime().seconds - 1.2) < 0.15
        }
        XCTAssertTrue(soughtAfterSwitch)
        guard soughtAfterSwitch else { return }
        XCTAssertEqual(engine.player.rate, 0)
        XCTAssertFalse(engine.isPlaying)
        try await assertHasVideoAndAudioTracks(engine.player.currentItem)
    }
}

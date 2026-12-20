//
//  EpisodeExternalPlayerTests.swift
//  MyShikiPlayerTests
//

import XCTest
import AVFoundation
@testable import MyShikiPlayer

private final class ExternalTestBox<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var value: Value

    init(_ value: Value) {
        self.value = value
    }

    func with<R>(_ body: (inout Value) -> R) -> R {
        lock.lock()
        defer { lock.unlock() }
        return body(&value)
    }

    func get() -> Value {
        with { $0 }
    }
}

final class EpisodeExternalPlayerTests: XCTestCase {
    private func makeDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("episode-external-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    func testSavedEpisodeFilePolicyRejectsMissingDirectoriesSymlinksAndWrongFiles() throws {
        let root = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: root) }

        let real = root.appendingPathComponent("episode.mp4")
        try Data("video".utf8).write(to: real)
        XCTAssertTrue(SavedEpisodeFilePolicy.isValid(real))

        let upper = root.appendingPathComponent("EPISODE.MP4")
        try Data("video".utf8).write(to: upper)
        XCTAssertTrue(SavedEpisodeFilePolicy.isValid(upper))

        XCTAssertFalse(SavedEpisodeFilePolicy.isValid(URL(string: "file://elsewhere/episode.mp4")!))

        let directory = root.appendingPathComponent("folder.mp4")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        XCTAssertFalse(SavedEpisodeFilePolicy.isValid(directory))

        let symlink = root.appendingPathComponent("link.mp4")
        try FileManager.default.createSymbolicLink(at: symlink, withDestinationURL: real)
        XCTAssertFalse(SavedEpisodeFilePolicy.isValid(symlink))

        let missing = root.appendingPathComponent("missing.mp4")
        XCTAssertFalse(SavedEpisodeFilePolicy.isValid(missing))

        let wrongExtension = root.appendingPathComponent("episode.txt")
        try Data("video".utf8).write(to: wrongExtension)
        XCTAssertFalse(SavedEpisodeFilePolicy.isValid(wrongExtension))

        let empty = root.appendingPathComponent("empty.mp4")
        try Data().write(to: empty)
        XCTAssertFalse(SavedEpisodeFilePolicy.isValid(empty))

        XCTAssertFalse(SavedEpisodeFilePolicy.isValid(URL(string: "https://cdn.example/video.mp4")!))
    }

    @MainActor
    func testFinishedSaveListsPlayersAndOpeningPausesWithoutMarkingWatched() async throws {
        let root = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let destination = root.appendingPathComponent("episode.mp4")
        let fixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("Fixtures/episode-av.mp4")
        let payload = try Data(contentsOf: fixture)
        let sessionURL = URL(string: "https://cdn.example/episode.mp4")!
        let source = PlaybackSession.MediaSource(
            provider: .anime365, streamURL: sessionURL, qualityLabel: "720p",
            studioLabel: "Студия", studioId: 7, openingRangeSeconds: nil,
            endingRangeSeconds: nil, episode: 1, title: "Тестовый сериал"
        )
        let playback = PlaybackSession(sourceRegistry: SourceRegistry(adapters: [:]))
        playback.select(source: source)
        let watchedCount = ExternalTestBox<Int>(0)
        playback.onEpisodeWatched = { _ in watchedCount.with { $0 += 1 } }

        let openResult = ExternalTestBox<Bool>(true)
        let opened = ExternalTestBox<[(URL, ExternalVideoPlayer)]>([])
        let providerCalls = ExternalTestBox<[URL]>([])
        let player = ExternalVideoPlayer(
            name: "Тестовый плеер",
            applicationURL: URL(fileURLWithPath: "/Applications/TestPlayer.app")
        )
        let urlSession = MockURLSession.make { request in
            (
                HTTPURLResponse(
                    url: request.url!, statusCode: 200, httpVersion: nil,
                    headerFields: ["Content-Type": "video/mp4", "Content-Length": "\(payload.count)"]
                )!,
                payload
            )
        }
        let service = EpisodeDownloadService(
            session: urlSession, capacity: { _ in Int64(payload.count) + 1 }
        )
        let model = PlayerEpisodeDownloadModel(
            service: service,
            chooseDestination: { _ in destination },
            revealInFinder: { _ in },
            playersProvider: { url in
                providerCalls.with { $0.append(url) }
                return [player]
            },
            openInPlayer: { fileURL, selected in
                opened.with { $0.append((fileURL, selected)) }
                return openResult.get()
            }
        )

        model.save(from: playback)
        let result = await waitForFinished(model)
        let savedURL = try XCTUnwrap(result, "Unexpected save state \(model.phase)")
        XCTAssertEqual(savedURL.standardizedFileURL, destination.standardizedFileURL)
        XCTAssertEqual(
            providerCalls.get().map(\.standardizedFileURL),
            [destination.standardizedFileURL]
        )
        XCTAssertEqual(model.externalPlayers, [player])
        XCTAssertNil(model.openError)

        playback.engine.load(url: destination, autoPlay: false)
        defer { playback.engine.stopAndUnload() }
        for _ in 0..<200 where !playback.engine.canStartPlayback {
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertTrue(playback.engine.canStartPlayback)
        playback.engine.play()
        XCTAssertTrue(playback.engine.isPlaying)

        await model.openSavedFile(with: player)
        XCTAssertEqual(opened.get().count, 1)
        XCTAssertEqual(opened.get().first?.0.standardizedFileURL, destination.standardizedFileURL)
        XCTAssertEqual(opened.get().first?.1, player)
        XCTAssertEqual(playback.engine.player.rate, 0)
        XCTAssertEqual(watchedCount.get(), 0)
        XCTAssertNil(model.openError)

        openResult.with { $0 = false }
        playback.engine.play()
        await model.openSavedFile(with: player)
        XCTAssertGreaterThan(playback.engine.player.rate, 0)
        XCTAssertEqual(opened.get().count, 2)
        XCTAssertEqual(model.openError, "Не удалось открыть файл во внешнем плеере.")

        let otherSource = PlaybackSession.MediaSource(
            provider: .anime365,
            streamURL: URL(string: "https://cdn.example/episode2.mp4")!,
            qualityLabel: "720p", studioLabel: "Студия", studioId: 7,
            openingRangeSeconds: nil, endingRangeSeconds: nil,
            episode: 1, title: "Тестовый сериал"
        )
        playback.select(source: otherSource)
        let countBefore = opened.get().count
        await model.openSavedFile(with: player)
        XCTAssertEqual(opened.get().count, countBefore)
        XCTAssertEqual(model.openError, "Сохранённый файл недоступен.")

        playback.select(source: source)
        try FileManager.default.removeItem(at: destination)
        await model.openSavedFile(with: player)
        XCTAssertEqual(opened.get().count, countBefore)
        XCTAssertEqual(model.openError, "Сохранённый файл недоступен.")
    }
}

@MainActor
private func waitForFinished(_ model: PlayerEpisodeDownloadModel) async -> URL? {
    for _ in 0..<200 {
        if case .finished(let url) = model.phase { return url }
        if !model.isActive { return nil }
        try? await Task.sleep(nanoseconds: 10_000_000)
    }
    return nil
}

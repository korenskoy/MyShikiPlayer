import XCTest
@testable import MyShikiPlayer

extension EpisodeDownloadTests {
    func testServiceCancellationDuringValidationKeepsOldFileAndCleansUp() async throws {
        let root = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let destination = root.appendingPathComponent("episode.mp4")
        let old = Data("old".utf8)
        try old.write(to: destination)
        let body = Data("video".utf8)

        let session = MockURLSession.make { request in
            (
                self.httpResponse(
                    request, headers: ["Content-Type": "video/mp4", "Content-Length": "\(body.count)"]
                ),
                body
            )
        }
        let started = expectation(description: "Validation started")
        let gate = ValidationGate()
        let service = EpisodeDownloadService(
            session: session,
            validator: { _ in
                started.fulfill()
                await gate.wait()
            },
            capacity: { _ in 100 }
        )
        let task = Task {
            try await service.download(
                makeSource(), to: destination, progress: { _ in }, isStillCurrent: { true }
            )
        }
        await fulfillment(of: [started], timeout: 2)
        task.cancel()
        gate.open()
        do {
            _ = try await task.value
            XCTFail("Expected cancellation")
        } catch is CancellationError {
            // Expected.
        } catch {
            XCTFail("Unexpected cancellation error: \(error)")
        }
        XCTAssertEqual(try Data(contentsOf: destination), old)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: root.path), ["episode.mp4"])
    }

    @MainActor
    func testCurrentSourceRequiresAnime365SelectedEpisodeAndSupportedURL() throws {
        let session = PlaybackSession(sourceRegistry: SourceRegistry(adapters: [:]))
        XCTAssertNil(EpisodeDownloadSource.current(in: session))

        func mediaSource(
            provider: SourceProvider = .anime365,
            url: String = "https://cdn.example/video.mp4",
            quality: String = "720p",
            episode: Int = 1
        ) -> PlaybackSession.MediaSource {
            PlaybackSession.MediaSource(
                provider: provider, streamURL: URL(string: url)!, qualityLabel: quality,
                studioLabel: "Студия", studioId: 7, openingRangeSeconds: nil,
                endingRangeSeconds: nil, episode: episode, title: "Тестовый сериал"
            )
        }

        session.select(source: mediaSource(provider: .kodik))
        XCTAssertNil(EpisodeDownloadSource.current(in: session))

        let current = mediaSource()
        session.select(source: current)
        XCTAssertEqual(EpisodeDownloadSource.current(in: session)?.episode, 1)
        XCTAssertEqual(EpisodeDownloadSource.current(in: session)?.streamURL, current.streamURL)
        XCTAssertEqual(EpisodeDownloadSource.current(in: session)?.qualityLabel, "720p")

        session.select(source: mediaSource(url: "https://cdn.example/video.m3u8"))
        XCTAssertNil(EpisodeDownloadSource.current(in: session))
    }
}

private final class ValidationGate: @unchecked Sendable {
    private let lock = NSLock()
    private var waiters: [CheckedContinuation<Void, Never>] = []
    private var isOpen = false

    func wait() async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            lock.lock()
            if isOpen {
                lock.unlock()
                continuation.resume()
            } else {
                waiters.append(continuation)
                lock.unlock()
            }
        }
    }

    func open() {
        lock.lock()
        isOpen = true
        let pending = waiters
        waiters.removeAll()
        lock.unlock()
        pending.forEach { $0.resume() }
    }
}

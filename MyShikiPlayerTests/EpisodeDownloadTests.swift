//
//  EpisodeDownloadTests.swift
//  MyShikiPlayerTests
//

import XCTest
@testable import MyShikiPlayer

private final class DownloadBox<Value>: @unchecked Sendable {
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

private final class ValidationProbe: @unchecked Sendable {
    private struct Snapshot {
        let url: URL?
        let data: Data?
    }

    private let lock = NSLock()
    private var snapshot = Snapshot(url: nil, data: nil)

    func record(url: URL, data: Data) {
        lock.lock()
        snapshot = Snapshot(url: url, data: data)
        lock.unlock()
    }

    func read() -> (url: URL?, data: Data?) {
        lock.lock()
        defer { lock.unlock() }
        return (snapshot.url, snapshot.data)
    }
}

final class EpisodeDownloadTests: XCTestCase {
    private let sourceURL = URL(string: "https://cdn.example/video")!

    private func makeSource(_ url: URL? = nil) -> EpisodeDownloadSource {
        EpisodeDownloadSource(
            shikimoriId: 1, episode: 3, streamURL: url ?? sourceURL, qualityLabel: "720p",
            title: "Тестовый сериал", studioId: 7, generation: 4
        )
    }

    private func makeDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("episode-download-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func httpResponse(
        _ request: URLRequest,
        status: Int = 200,
        headers: [String: String] = ["Content-Type": "video/mp4"],
        url: URL? = nil
    ) -> HTTPURLResponse {
        HTTPURLResponse(
            url: url ?? request.url!, statusCode: status, httpVersion: nil, headerFields: headers
        )!
    }

    func testPolicyRequiresHTTPSDirectMP4AndConfirmsExtensionlessFormat() throws {
        let valid = [
            "https://cdn.example/video.mp4?signature=abc",
            "https://cdn.example/video",
        ]
        for raw in valid {
            XCTAssertTrue(EpisodeDownloadPolicy.isCandidateURL(URL(string: raw)!), raw)
        }
        let rejected = [
            "http://cdn.example/video.mp4",
            "https://user:pass@cdn.example/video.mp4",
            "https://cdn.example:8443/video.mp4",
            "https://localhost/video.mp4",
            "https://server.local/video.mp4",
            "https://127.0.0.1/video.mp4",
            "https://cdn.example/video.m3u8",
            "https://cdn.example/video.html",
            "https://cdn.example/video.mp4?access_token=test",
            "https://cdn.example/video.ts",
            "https://cdn.example/video.mpd",
            "https://cdn.example/video.mov",
            "https://cdn.example/video.webm",
        ]
        for raw in rejected {
            XCTAssertFalse(EpisodeDownloadPolicy.isCandidateURL(URL(string: raw)!), raw)
        }

        let request = URLRequest(url: sourceURL)
        let confirmed = httpResponse(
            request, headers: ["Content-Type": "video/mp4; charset=binary", "Content-Length": "10"]
        )
        XCTAssertEqual(try EpisodeDownloadPolicy.validateResponse(confirmed), 10)
        let extensionlessHTML = httpResponse(request, headers: ["Content-Type": "text/html"])
        XCTAssertThrowsError(try EpisodeDownloadPolicy.validateResponse(extensionlessHTML)) {
            XCTAssertEqual($0 as? EpisodeDownloadError, .unsupportedFormat)
        }
        let missingType = httpResponse(request, headers: [:])
        XCTAssertThrowsError(try EpisodeDownloadPolicy.validateResponse(missingType)) {
            XCTAssertEqual($0 as? EpisodeDownloadError, .unsupportedFormat)
        }
        let mp4URL = URL(string: "https://cdn.example/video.mp4")!
        let mp4Request = URLRequest(url: mp4URL)
        let genericMP4 = httpResponse(
            mp4Request, headers: ["Content-Type": "application/octet-stream", "Content-Length": "4"]
        )
        XCTAssertEqual(try EpisodeDownloadPolicy.validateResponse(genericMP4), 4)
        let htmlMP4 = httpResponse(mp4Request, headers: ["Content-Type": "text/html"])
        XCTAssertThrowsError(try EpisodeDownloadPolicy.validateResponse(htmlMP4)) {
            XCTAssertEqual($0 as? EpisodeDownloadError, .unsupportedFormat)
        }
        let hlsType = httpResponse(request, headers: ["Content-Type": "application/vnd.apple.mpegurl"])
        XCTAssertThrowsError(try EpisodeDownloadPolicy.validateResponse(hlsType)) {
            XCTAssertEqual($0 as? EpisodeDownloadError, .unsupportedFormat)
        }
        let partial = httpResponse(request, status: 206, headers: ["Content-Type": "video/mp4"])
        XCTAssertThrowsError(try EpisodeDownloadPolicy.validateResponse(partial)) {
            XCTAssertEqual($0 as? EpisodeDownloadError, .httpFailure)
        }
        let badFinalURL = httpResponse(request, url: URL(string: "http://cdn.example/video.mp4"))
        XCTAssertThrowsError(try EpisodeDownloadPolicy.validateResponse(badFinalURL)) {
            XCTAssertEqual($0 as? EpisodeDownloadError, .invalidURL)
        }
        let badFinalPlaylist = httpResponse(request, url: URL(string: "https://cdn.example/video.m3u8"))
        XCTAssertThrowsError(try EpisodeDownloadPolicy.validateResponse(badFinalPlaylist)) {
            XCTAssertEqual($0 as? EpisodeDownloadError, .invalidURL)
        }
    }

    func testSafeFilenameAndDestinationAreSanitized() {
        let name = EpisodeDownloadPolicy.safeFilename(
            title: "../../My: Show?\u{0000}", episode: 3, qualityLabel: "720p"
        )
        XCTAssertTrue(name.hasSuffix(".mp4"))
        XCTAssertFalse(name.contains("/"))
        XCTAssertFalse(name.contains(":"))
        XCTAssertFalse(name.contains("\u{0000}"))
        XCTAssertTrue(name.contains("серия 3"))
        XCTAssertTrue(name.contains("720p"))
        XCTAssertEqual(
            EpisodeDownloadPolicy.safeFilename(title: "   ", episode: 0, qualityLabel: " "),
            "Серия — серия 1.mp4"
        )
        let base = URL(fileURLWithPath: "/tmp/episode")
        XCTAssertEqual(EpisodeDownloadPolicy.preparedDestination(base).lastPathComponent, "episode.mp4")
        XCTAssertEqual(
            EpisodeDownloadPolicy.preparedDestination(base.appendingPathExtension("mp4")).lastPathComponent,
            "episode.mp4"
        )
    }

    func testValidatesRealMP4AndRejectsTruncationEvenWithMatchingHTTPSize() async throws {
        let fixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("Fixtures/episode-av.mp4")
        let data = try Data(contentsOf: fixture)
        let root = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let destination = root.appendingPathComponent("episode.mp4")

        for payload in [data, Data(data.dropLast(50))] {
            let session = MockURLSession.make { request in
                let headers = ["Content-Type": "video/mp4", "Content-Length": String(payload.count)]
                return (self.httpResponse(request, headers: headers), payload)
            }

            do {
                _ = try await EpisodeDownloadService(session: session).download(
                    makeSource(), to: destination, progress: { _ in }, isStillCurrent: { true }
                )
                XCTAssertEqual(payload, data)
            } catch {
                XCTAssertNotEqual(payload, data)
                XCTAssertEqual(error as? EpisodeDownloadError, .incomplete)
            }

            XCTAssertEqual(try Data(contentsOf: destination), data)
        }
    }

    func testServiceDownloadsValidatesAndAtomicallyReplacesOldFile() async throws {
        let root = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = root.appendingPathComponent("folder", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let destination = folder.appendingPathComponent("episode.mp4")
        try Data("old".utf8).write(to: destination)

        let payload = Data((0..<2048).map { UInt8($0 % 251) })
        let session = MockURLSession.make { request in
            XCTAssertEqual(request.url, self.sourceURL)
            XCTAssertEqual(request.httpMethod, "GET")
            XCTAssertNil(request.value(forHTTPHeaderField: "Authorization"))
            XCTAssertNil(request.value(forHTTPHeaderField: "Cookie"))
            return (
                self.httpResponse(
                    request,
                    headers: ["Content-Type": "video/mp4", "Content-Length": "\(payload.count)"]
                ),
                payload
            )
        }
        let probe = ValidationProbe()
        let progress = DownloadBox<[Double?]>([])
        let service = EpisodeDownloadService(
            session: session,
            validator: { url in
                let data = try Data(contentsOf: url)
                probe.record(url: url, data: data)
            },
            capacity: { _ in Int64(payload.count) + 1 }
        )

        let saved = try await service.download(
            makeSource(),
            to: destination,
            progress: { value in progress.with { $0.append(value) } },
            isStillCurrent: { true }
        )

        XCTAssertEqual(saved.standardizedFileURL, destination.standardizedFileURL)
        XCTAssertEqual(try Data(contentsOf: destination), payload)
        let validated = probe.read()
        XCTAssertEqual(validated.data, payload)
        XCTAssertEqual(validated.url?.pathExtension, "mp4")
        XCTAssertEqual(progress.get().compactMap { $0 }.last, 1)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path), ["episode.mp4"])
    }

    func testServiceRejectsInvalidResponsesAndPreservesDestination() async throws {
        let root = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let destination = root.appendingPathComponent("episode.mp4")
        let old = Data("old".utf8)
        try old.write(to: destination)

        struct Case {
            let name: String
            let url: URL
            let status: Int
            let headers: [String: String]
            let body: Data
            let capacity: Int64
            let expected: EpisodeDownloadError
        }
        let cases: [Case] = [
            Case(
                name: "html", url: sourceURL, status: 200, headers: ["Content-Type": "text/html", "Content-Length": "4"],
                body: Data("html".utf8), capacity: 100, expected: .unsupportedFormat
            ),
            Case(
                name: "incomplete", url: sourceURL, status: 200, headers: ["Content-Type": "video/mp4", "Content-Length": "10"],
                body: Data("1234".utf8), capacity: 100, expected: .incomplete
            ),
            Case(
                name: "http", url: sourceURL, status: 503, headers: ["Content-Type": "video/mp4", "Content-Length": "4"],
                body: Data("1234".utf8), capacity: 100, expected: .httpFailure
            ),
            Case(
                name: "space", url: sourceURL, status: 200, headers: ["Content-Type": "video/mp4", "Content-Length": "4"],
                body: Data("1234".utf8), capacity: 3, expected: .notEnoughSpace
            ),
        ]

        for item in cases {
            let session = MockURLSession.make { request in
                (self.httpResponse(request, status: item.status, headers: item.headers), item.body)
            }
            let validatorCalled = DownloadBox<Bool>(false)
            let service = EpisodeDownloadService(
                session: session,
                validator: { _ in validatorCalled.with { $0 = true } },
                capacity: { _ in item.capacity }
            )
            do {
                _ = try await service.download(
                    makeSource(item.url), to: destination,
                    progress: { _ in }, isStillCurrent: { true }
                )
                XCTFail("Expected failure for \(item.name)")
            } catch let error as EpisodeDownloadError {
                XCTAssertEqual(error, item.expected, item.name)
            } catch {
                XCTFail("Unexpected error for \(item.name): \(error)")
            }
            XCTAssertFalse(validatorCalled.get(), item.name)
            XCTAssertEqual(try Data(contentsOf: destination), old, item.name)
            XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: root.path), ["episode.mp4"], item.name)
        }

        let unsupported = URL(string: "https://cdn.example/video.m3u8")!
        let session = MockURLSession.make { _ in
            XCTFail("Unsupported source must not request network")
            throw URLError(.badURL)
        }
        let service = EpisodeDownloadService(session: session, validator: { _ in }, capacity: { _ in 100 })
        do {
            _ = try await service.download(
                makeSource(unsupported), to: destination,
                progress: { _ in }, isStillCurrent: { true }
            )
            XCTFail("Expected unsupported source")
        } catch let error as EpisodeDownloadError {
            XCTAssertEqual(error, .unsupportedSource)
        }
        XCTAssertEqual(try Data(contentsOf: destination), old)
    }

    func testServiceValidationFailureAndStaleResultDoNotReplaceFile() async throws {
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
        let corruptService = EpisodeDownloadService(
            session: session,
            validator: { _ in throw URLError(.cannotOpenFile) },
            capacity: { _ in 100 }
        )
        do {
            _ = try await corruptService.download(
                makeSource(), to: destination, progress: { _ in }, isStillCurrent: { true }
            )
            XCTFail("Expected corrupt media")
        } catch let error as EpisodeDownloadError {
            XCTAssertEqual(error, .corruptMedia)
        }
        XCTAssertEqual(try Data(contentsOf: destination), old)

        let staleService = EpisodeDownloadService(
            session: session, validator: { _ in }, capacity: { _ in 100 }
        )
        do {
            _ = try await staleService.download(
                makeSource(), to: destination, progress: { _ in }, isStillCurrent: { false }
            )
            XCTFail("Expected stale result")
        } catch let error as EpisodeDownloadError {
            XCTAssertEqual(error, .stale)
        }
        XCTAssertEqual(try Data(contentsOf: destination), old)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: root.path), ["episode.mp4"])
    }
}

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

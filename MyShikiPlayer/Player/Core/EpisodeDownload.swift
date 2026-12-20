//
//  EpisodeDownload.swift
//  MyShikiPlayer
//
//  Saves exactly one selected Anime365 episode/quality stream as a direct MP4.
//  No token is requested again and no playlist/page parsing is involved.
//

import AVFoundation
import Foundation

enum EpisodeDownloadError: Error, Equatable, Sendable {
    case unsupportedSource
    case invalidURL
    case httpFailure
    case unsupportedFormat
    case incomplete
    case corruptMedia
    case notEnoughSpace
    case writeFailed
    case stale

    var userMessage: String {
        switch self {
        case .unsupportedSource, .invalidURL:
            return "Этот источник нельзя сохранить."
        case .httpFailure:
            return "Не удалось скачать серию. Проверьте подключение и попробуйте ещё раз."
        case .unsupportedFormat:
            return "Источник не отдаёт поддерживаемый MP4-файл."
        case .incomplete:
            return "Загрузка серии не завершилась полностью."
        case .corruptMedia:
            return "Файл видео повреждён или не содержит видео и аудио."
        case .notEnoughSpace:
            return "Недостаточно места для сохранения серии."
        case .writeFailed:
            return "Не удалось сохранить файл."
        case .stale:
            return "Сохранение устарело."
        }
    }
}

struct EpisodeDownloadSource: Equatable, Sendable {
    let shikimoriId: Int?
    let episode: Int
    let streamURL: URL
    let qualityLabel: String
    let title: String
    let studioId: Int?
    let generation: Int

    @MainActor
    static func current(in session: PlaybackSession) -> EpisodeDownloadSource? {
        guard let source = session.selectedSource,
              source.provider == .anime365,
              source.episode == session.currentEpisode,
              source.episode > 0,
              EpisodeDownloadPolicy.isCandidateURL(source.streamURL) else { return nil }
        return EpisodeDownloadSource(
            shikimoriId: session.currentShikimoriId,
            episode: source.episode,
            streamURL: source.streamURL,
            qualityLabel: source.qualityLabel,
            title: source.title,
            studioId: source.studioId,
            generation: session.generation
        )
    }
}

enum EpisodeDownloadPolicy {
    private static let mp4Types: Set<String> = ["video/mp4", "application/mp4"]

    static func isCandidateURL(_ url: URL) -> Bool {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              !(url.absoluteString.removingPercentEncoding ?? "").lowercased().contains("access_token"),
              components.scheme?.lowercased() == "https",
              components.user == nil, components.password == nil,
              components.port == nil || components.port == 443,
              let host = components.host?.lowercased(),
              isValidHost(host) else { return false }
        let ext = url.pathExtension.lowercased()
        return ext.isEmpty || ext == "mp4"
    }

    static func validateResponse(_ response: HTTPURLResponse) throws -> Int64? {
        guard let finalURL = response.url, isCandidateURL(finalURL) else {
            throw EpisodeDownloadError.invalidURL
        }
        guard response.statusCode == 200 else { throw EpisodeDownloadError.httpFailure }
        guard response.value(forHTTPHeaderField: "Content-Range") == nil else {
            throw EpisodeDownloadError.incomplete
        }
        let rawType = response.value(forHTTPHeaderField: "Content-Type") ?? ""
        let contentType = rawType.split(separator: ";", maxSplits: 1)
            .first?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
        let isMP4 = mp4Types.contains(contentType)
        if !isMP4 {
            let generic = contentType.isEmpty || contentType == "application/octet-stream"
            guard finalURL.pathExtension.lowercased() == "mp4", generic else {
                throw EpisodeDownloadError.unsupportedFormat
            }
        }
        if let raw = response.value(forHTTPHeaderField: "Content-Length") {
            guard let length = Int64(raw.trimmingCharacters(in: .whitespacesAndNewlines)), length > 0 else {
                throw EpisodeDownloadError.incomplete
            }
            return length
        }

        let value = response.expectedContentLength
        return value >= 0 ? value : nil
    }

    static func safeFilename(title: String, episode: Int, qualityLabel: String) -> String {
        func clean(_ raw: String, fallback: String) -> String {
            let invalid = CharacterSet(charactersIn: "/\\:*?\"<>|")
                .union(.controlCharacters).union(.newlines)
            let parts = raw.components(separatedBy: invalid)
                .flatMap { $0.split(whereSeparator: { $0.isWhitespace }).map { String($0) } }
            let joined = parts.joined(separator: " ")
            let trimmed = joined.trimmingCharacters(in: CharacterSet(charactersIn: ". "))
            let limited = String(trimmed.prefix(90)).trimmingCharacters(in: CharacterSet(charactersIn: ". "))
            return limited.isEmpty ? fallback : limited
        }
        let cleanTitle = clean(title, fallback: "Серия")
        let cleanQuality = clean(qualityLabel, fallback: "")
        var name = "\(cleanTitle) — серия \(max(1, episode))"
        if !cleanQuality.isEmpty { name += " (\(cleanQuality))" }
        return "\(name).mp4"
    }

    static func preparedDestination(_ url: URL) -> URL {
        url.pathExtension.lowercased() == "mp4" ? url : url.appendingPathExtension("mp4")
    }

    static func makeEphemeralSession() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.urlCache = nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.waitsForConnectivity = false
        return URLSession(configuration: config)
    }

    static func availableCapacity(at url: URL) -> Int64? {
        let directory = url.deletingLastPathComponent()
        return try? directory.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
            .volumeAvailableCapacityForImportantUsage
    }

    static func mapFileError(_ error: Error) -> EpisodeDownloadError {
        let ns = error as NSError
        if ns.domain == NSCocoaErrorDomain, ns.code == NSFileWriteOutOfSpaceError { return .notEnoughSpace }
        if ns.domain == NSPOSIXErrorDomain, ns.code == Int(POSIXErrorCode.ENOSPC.rawValue) { return .notEnoughSpace }
        return .writeFailed
    }

    private static func isValidHost(_ host: String) -> Bool {
        host.wholeMatch(of: #/(?:[a-z0-9-]+\.)+[a-z]{2,63}/#) != nil
            && !host.hasSuffix(".local")
            && !host.hasSuffix(".localhost")
            && !host.hasSuffix(".internal")
    }
}

struct EpisodeDownloadService {
    typealias Validator = (URL) async throws -> Void
    typealias CapacityProvider = (URL) -> Int64?
    typealias ProgressHandler = (Double?) -> Void
    typealias CurrentCheck = @MainActor () async -> Bool

    let session: URLSession?
    let validator: Validator
    let capacity: CapacityProvider

    init(
        session: URLSession? = nil,
        validator: @escaping Validator = { try await EpisodeMediaValidator.validate(fileURL: $0) },
        capacity: @escaping CapacityProvider = { EpisodeDownloadPolicy.availableCapacity(at: $0) }
    ) {
        self.session = session
        self.validator = validator
        self.capacity = capacity
    }

    func download(
        _ source: EpisodeDownloadSource,
        to destination: URL,
        progress: @escaping ProgressHandler,
        isStillCurrent: @escaping CurrentCheck
    ) async throws -> URL {
        try Task.checkCancellation()
        guard EpisodeDownloadPolicy.isCandidateURL(source.streamURL) else {
            throw EpisodeDownloadError.unsupportedSource
        }

        let destination = EpisodeDownloadPolicy.preparedDestination(destination)
        let fileManager = FileManager.default
        let replacementDirectory: URL
        do {
            replacementDirectory = try fileManager.url(
                for: .itemReplacementDirectory,
                in: .userDomainMask,
                appropriateFor: destination,
                create: true
            )
        } catch {
            throw EpisodeDownloadPolicy.mapFileError(error)
        }
        defer { try? fileManager.removeItem(at: replacementDirectory) }

        let tempFile = replacementDirectory.appendingPathComponent("episode.mp4")
        let session = self.session ?? EpisodeDownloadPolicy.makeEphemeralSession()
        let shouldInvalidate = self.session == nil
        defer { if shouldInvalidate { session.finishTasksAndInvalidate() } }

        do {
            try await transfer(
                session: session,
                sourceURL: source.streamURL,
                destination: destination,
                tempFile: tempFile,
                progress: progress
            )
            try Task.checkCancellation()
            do {
                try await validator(tempFile)
            } catch is CancellationError {
                throw CancellationError()
            } catch let error as EpisodeDownloadError {
                throw error
            } catch {
                throw EpisodeDownloadError.corruptMedia
            }
            try Task.checkCancellation()
            guard await isStillCurrent() else { throw EpisodeDownloadError.stale }
            try Task.checkCancellation()
            try commit(tempFile: tempFile, destination: destination, fileManager: fileManager)
            return destination
        } catch {
            if Task.isCancelled { throw CancellationError() }
            throw EpisodeDownloadPolicy.normalizedError(error)
        }
    }

    private func transfer(
        session: URLSession,
        sourceURL: URL,
        destination: URL,
        tempFile: URL,
        progress: @escaping ProgressHandler
    ) async throws {
        var request = URLRequest(
            url: sourceURL,
            cachePolicy: .reloadIgnoringLocalCacheData,
            timeoutInterval: 60
        )
        request.httpMethod = "GET"
        request.httpShouldHandleCookies = false
        request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        let transfer = EpisodeDownloadTransfer(
            tempFileURL: tempFile,
            destination: destination,
            capacity: capacity,
            progress: progress
        )
        let task = session.dataTask(with: request)
        task.delegate = transfer
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                transfer.attach(continuation)
                task.resume()
            }
        } onCancel: {
            task.cancel()
        }
    }

    private func commit(tempFile: URL, destination: URL, fileManager: FileManager) throws {
        do {
            if fileManager.fileExists(atPath: destination.path) {
                _ = try fileManager.replaceItemAt(destination, withItemAt: tempFile)
            } else {
                try fileManager.moveItem(at: tempFile, to: destination)
            }
        } catch {
            throw EpisodeDownloadPolicy.mapFileError(error)
        }
    }
}

extension EpisodeDownloadPolicy {
    fileprivate static func normalizedError(_ error: Error) -> Error {
        if let error = error as? EpisodeDownloadError { return error }
        if error is CancellationError { return CancellationError() }
        if let urlError = error as? URLError, urlError.code == .cancelled { return CancellationError() }
        return EpisodeDownloadError.httpFailure
    }
}

enum EpisodeMediaValidator {
    @concurrent
    static func validate(fileURL: URL) async throws {
        try Task.checkCancellation()
        try validateContainer(fileURL)
        let asset = AVURLAsset(url: fileURL)
        do {
            let playable = try await asset.load(.isPlayable)
            let protected = try await asset.load(.hasProtectedContent)
            let duration = try await asset.load(.duration)
            guard playable, !protected, duration.seconds.isFinite, duration.seconds > 0 else {
                throw EpisodeDownloadError.corruptMedia
            }
            let videoTracks = try await asset.loadTracks(withMediaType: .video)
            let audioTracks = try await asset.loadTracks(withMediaType: .audio)
            guard !videoTracks.isEmpty, !audioTracks.isEmpty else {
                throw EpisodeDownloadError.corruptMedia
            }
            for track in videoTracks + audioTracks {
                let enabled = try await track.load(.isEnabled)
                let descriptions = try await track.load(.formatDescriptions)
                guard enabled, !descriptions.isEmpty else { throw EpisodeDownloadError.corruptMedia }
                try validateSamples(asset: asset, track: track)
            }
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as EpisodeDownloadError {
            throw error
        } catch {
            throw EpisodeDownloadError.corruptMedia
        }
    }

    // AVAssetReader can finish successfully on a truncated fast-start file.
    // Check the declared bounds of every top-level MP4 box before reading samples.
    private static func validateContainer(_ url: URL) throws {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        let length = try handle.seekToEnd()
        var offset: UInt64 = 0
        var sawMovie = false
        var sawMedia = false

        while offset < length {
            try Task.checkCancellation()
            try handle.seek(toOffset: offset)
            guard let header = try handle.read(upToCount: 16), header.count >= 8 else {
                throw EpisodeDownloadError.incomplete
            }

            let type = String(decoding: header[4..<8], as: UTF8.self)
            if offset == 0 {
                guard type == "ftyp", header.count == 16,
                      !header[8..<12].elementsEqual("qt  ".utf8) else { throw EpisodeDownloadError.unsupportedFormat }
            }

            var size = header.prefix(4).reduce(UInt64.zero) { ($0 << 8) | UInt64($1) }
            if size == 1 {
                guard header.count == 16 else { throw EpisodeDownloadError.incomplete }
                size = header.suffix(8).reduce(UInt64.zero) { ($0 << 8) | UInt64($1) }
                guard size >= 16 else { throw EpisodeDownloadError.corruptMedia }
            }
            guard size >= 8, size <= length - offset else { throw EpisodeDownloadError.incomplete }

            if type == "moov" { sawMovie = true }
            if type == "mdat" { sawMedia = true }
            offset += size
        }

        guard sawMovie, sawMedia else { throw EpisodeDownloadError.corruptMedia }
    }

    private static func validateSamples(asset: AVAsset, track: AVAssetTrack) throws {
        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: nil)
        guard reader.canAdd(output) else { throw EpisodeDownloadError.corruptMedia }
        reader.add(output)
        guard reader.startReading() else { throw EpisodeDownloadError.corruptMedia }
        var sampleCount = 0
        while output.copyNextSampleBuffer() != nil {
            sampleCount += 1
            if sampleCount % 128 == 0 { try Task.checkCancellation() }
        }
        try Task.checkCancellation()
        guard reader.status == .completed, sampleCount > 0 else {
            throw EpisodeDownloadError.corruptMedia
        }
    }
}

private final class EpisodeDownloadTransfer: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private let tempFileURL: URL
    private let destination: URL
    private let capacity: EpisodeDownloadService.CapacityProvider
    private let progress: EpisodeDownloadService.ProgressHandler
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Void, Error>?
    private var fileHandle: FileHandle?
    private var expectedLength: Int64?
    private var received: Int64 = 0
    private var failure: Error?
    private var finished = false
    private var completion: Result<Void, Error>?
    private var lastPercent = -1

    init(
        tempFileURL: URL,
        destination: URL,
        capacity: @escaping EpisodeDownloadService.CapacityProvider,
        progress: @escaping EpisodeDownloadService.ProgressHandler
    ) {
        self.tempFileURL = tempFileURL
        self.destination = destination
        self.capacity = capacity
        self.progress = progress
    }

    func attach(_ continuation: CheckedContinuation<Void, Error>) {
        lock.lock()
        if finished, let completion {
            lock.unlock()
            continuation.resume(with: completion)
            return
        }
        self.continuation = continuation
        lock.unlock()
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        guard let url = request.url, EpisodeDownloadPolicy.isCandidateURL(url) else {
            completionHandler(nil)
            return
        }
        var clean = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 60)
        clean.httpMethod = "GET"
        clean.httpShouldHandleCookies = false
        clean.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        completionHandler(clean)
    }

    func urlSession(
        _ session: URLSession,
        dataTask: URLSessionDataTask,
        didReceive response: URLResponse,
        completionHandler: @escaping (URLSession.ResponseDisposition) -> Void
    ) {
        guard let http = response as? HTTPURLResponse else {
            setFailure(EpisodeDownloadError.invalidURL)
            completionHandler(.cancel)
            return
        }
        do {
            let expected = try EpisodeDownloadPolicy.validateResponse(http)
            if let expected, let available = capacity(destination), available < expected {
                throw EpisodeDownloadError.notEnoughSpace
            }
            guard FileManager.default.createFile(atPath: tempFileURL.path, contents: nil) else {
                throw EpisodeDownloadError.writeFailed
            }
            let handle = try FileHandle(forWritingTo: tempFileURL)
            lock.lock()
            expectedLength = expected
            fileHandle = handle
            lock.unlock()
            progress(0)
            completionHandler(.allow)
        } catch {
            setFailure(error is EpisodeDownloadError ? error : EpisodeDownloadPolicy.mapFileError(error))
            completionHandler(.cancel)
        }
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        lock.lock()
        guard !finished, failure == nil, let handle = fileHandle else {
            lock.unlock()
            return
        }
        lock.unlock()
        do {
            try handle.write(contentsOf: data)
        } catch {
            setFailure(EpisodeDownloadPolicy.mapFileError(error))
            dataTask.cancel()
            return
        }
        let update: (Double?, Bool)
        lock.lock()
        received += Int64(data.count)
        let value: Double?
        if let total = expectedLength, total > 0 { value = min(1, Double(received) / Double(total)) } else { value = nil }
        let percent = Int((value ?? 0) * 100)
        let shouldReport = percent != lastPercent
        if shouldReport { lastPercent = percent }
        update = (value, shouldReport)
        lock.unlock()
        if update.1 { progress(update.0) }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        lock.lock()
        let savedFailure = failure
        let count = received
        let expected = expectedLength
        lock.unlock()
        if let savedFailure {
            finish(.failure(savedFailure))
        } else if let error {
            finish(.failure(error))
        } else if count <= 0 || (expected != nil && count != expected) {
            finish(.failure(EpisodeDownloadError.incomplete))
        } else {
            finish(.success(()))
        }
    }

    private func setFailure(_ error: Error) {
        lock.lock()
        if failure == nil { failure = error }
        lock.unlock()
    }

    private func finish(_ result: Result<Void, Error>) {
        let pending: CheckedContinuation<Void, Error>?
        let handle: FileHandle?
        lock.lock()
        guard !finished else {
            lock.unlock()
            return
        }
        finished = true
        completion = result
        pending = continuation
        continuation = nil
        handle = fileHandle
        fileHandle = nil
        lock.unlock()
        do {
            try handle?.close()
            pending?.resume(with: result)
        } catch {
            pending?.resume(throwing: EpisodeDownloadPolicy.mapFileError(error))
        }
    }
}

import Foundation

final class EpisodeDownloadTransfer: NSObject, URLSessionDataDelegate, @unchecked Sendable {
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

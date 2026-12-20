#if DEBUG
import AppKit
import Combine
import SwiftUI

/// Local UI-test host for the compact player window: no account, media or network.
enum PlayerCompactFixture {
    static let enabled = ProcessInfo.processInfo.arguments.contains("-player-compact-ui-test")
}

@MainActor
final class PlayerCompactFixtureModel: ObservableObject {
    let session: PlaybackSession
    let catalog: TranslationCatalog
    let coordinator = PlayerWindowCoordinator()
    let autoWatchStatus = AutoWatchSyncStatus()
    private let episodeDownloadModel: PlayerEpisodeDownloadModel?
    private var didOpen = false

    init() {
        if EpisodeSaveFixture.enabled {
            session = PlaybackSession(sourceRegistry: SourceRegistry(adapters: [.anime365: EpisodeSaveSourceAdapter()]))
            episodeDownloadModel = EpisodeSaveFixture.makeDownloadModel()
        } else {
            session = PlaybackSession(sourceRegistry: SourceRegistry(adapters: [:]))
            episodeDownloadModel = nil
        }
        catalog = TranslationCatalog(
            animeId: 1,
            userId: nil,
            client: ShikicinemaFixture(),
            subscription: Anime365Subscription(access: .init(load: { nil }))
        )
    }

    func open(auth: ShikimoriAuthController) async {
        guard !didOpen else { return }
        didOpen = true
        if EpisodeSaveFixture.enabled {
            let option = TranslationOption(
                provider: .anime365, studioId: 7, author: "Студия", language: "ru", kind: "озвучка"
            )
            _ = await session.prepare(
                shikimoriId: 1, title: "Тестовый сериал", episode: 1, translation: option
            )
        }
        coordinator.open(
            session: session,
            catalog: catalog,
            auth: auth,
            autoWatchStatus: autoWatchStatus,
            onRetryAutoWatch: {},
            downloadModel: episodeDownloadModel,
            onClose: {}
        )
    }
}

@MainActor
struct PlayerCompactFixtureHost: View {
    let auth: ShikimoriAuthController
    @StateObject private var fixture: PlayerCompactFixtureModel

    init(auth: ShikimoriAuthController) {
        self.auth = auth
        _fixture = StateObject(wrappedValue: PlayerCompactFixtureModel())
    }

    var body: some View {
        VStack(spacing: 8) {
            Text("Player compact fixture")
                .accessibilityIdentifier("player.fixture.root")
        }
        .frame(minWidth: 360, minHeight: 220)
        .task { await fixture.open(auth: auth) }
    }
}

private enum EpisodeSaveFixture {
    static let enabled = ProcessInfo.processInfo.arguments.contains("-episode-save-ui-test")
    static let errorMode = ProcessInfo.processInfo.arguments.contains("-episode-save-error-ui-test")
    static let cancelMode = ProcessInfo.processInfo.arguments.contains("-episode-save-cancel-ui-test")
    static let streamURL = URL(string: "https://cdn.example/episode.mp4")!
    private static let destination = FileManager.default.temporaryDirectory
        .appendingPathComponent("mshp-episode-save-ui-\(UUID().uuidString).mp4")

    @MainActor static func makeDownloadModel() -> PlayerEpisodeDownloadModel {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [EpisodeSaveFixtureURLProtocol.self]
        let service = EpisodeDownloadService(
            session: URLSession(configuration: config),
            validator: { _ in },
            capacity: { _ in 1_000_000 }
        )
        let player = ExternalVideoPlayer(
            name: "Тестовый плеер", applicationURL: URL(fileURLWithPath: "/Applications/TestPlayer.app")
        )
        return PlayerEpisodeDownloadModel(
            service: service,
            chooseDestination: { _ in destination },
            revealInFinder: { _ in },
            playersProvider: { _ in [player] },
            openInPlayer: { _, _ in true }
        )
    }
}

private struct EpisodeSaveSourceAdapter: SourceAdapter {
    let provider: SourceProvider = .anime365

    func resolve(request: SourceResolutionRequest) async throws -> SourceResolutionResult {
        SourceResolutionResult(streams: [
            SourceStream(
                qualityLabel: "720p",
                studioLabel: "Студия",
                studioId: 7,
                url: EpisodeSaveFixture.streamURL,
                openingRangeSeconds: nil,
                endingRangeSeconds: nil,
                anime365Subtitle: nil
            ),
        ])
    }
}

private final class EpisodeSaveFixtureURLProtocol: URLProtocol, @unchecked Sendable {
    private let lock = NSLock()
    private var pendingWork: DispatchWorkItem?
    private var stopped = false

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }
        if EpisodeSaveFixture.cancelMode {
            let work = DispatchWorkItem { [weak self] in
                self?.deliverSuccess(url: url)
            }
            lock.lock()
            pendingWork = work
            lock.unlock()
            DispatchQueue.global().asyncAfter(deadline: .now() + 5, execute: work)
            return
        }
        if EpisodeSaveFixture.errorMode {
            let response = HTTPURLResponse(url: url, statusCode: 503, httpVersion: nil, headerFields: nil)!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocolDidFinishLoading(self)
            return
        }
        deliverSuccess(url: url)
    }

    override func stopLoading() {
        lock.lock()
        stopped = true
        pendingWork?.cancel()
        pendingWork = nil
        lock.unlock()
    }

    private func deliverSuccess(url: URL) {
        lock.lock()
        let shouldStop = stopped
        lock.unlock()
        guard !shouldStop else { return }
        let data = Data(repeating: 0x41, count: 4096)
        let response = HTTPURLResponse(
            url: url, statusCode: 200, httpVersion: nil,
            headerFields: ["Content-Type": "video/mp4", "Content-Length": "4096"]
        )!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }
}
#endif

import XCTest
@testable import MyShikiPlayer

private actor ManualSourceMock: SourceAdapter {
  nonisolated let provider: SourceProvider
  private(set) var requests: [Int] = []
  private var pending: CheckedContinuation<Void, Never>?

  init(provider: SourceProvider = .anime365) {
    self.provider = provider
  }

  func resolve(request: SourceResolutionRequest) async throws -> SourceResolutionResult {
    let episode = request.episode
    requests.append(episode)
    if episode == 2 {
      await withCheckedContinuation { pending = $0 }
    }

    guard episode != 4 else { throw PlayerError.noStreamFound }

    let link = URL(fileURLWithPath: "/sample/\(episode)")
    let subtitle = SubtitleTrack(
      id: episode, language: .ru, studioName: "Sample", fullTitle: nil, vttURL: link, assURL: nil
    )
    let streams = ["720p", "360p"].map { quality in
      SourceStream(
        qualityLabel: quality, studioLabel: "Sample", studioId: episode, url: link.appendingPathComponent(quality),
        openingRangeSeconds: nil, endingRangeSeconds: nil, anime365Subtitle: subtitle
      )
    }
    return SourceResolutionResult(streams: streams)
  }

  func waitForSecondEpisode() async {
    let deadline = ContinuousClock.now + .seconds(3)
    while pending == nil, ContinuousClock.now < deadline { await Task.yield() }
    XCTAssertNotNil(pending)
  }

  func release() {
    pending?.resume()
    pending = nil
  }
}

@MainActor
final class ManualPlaybackTests: XCTestCase {
  private func selection(_ id: Int) -> TranslationOption {
    TranslationOption(provider: .anime365, studioId: id, author: "Sample", language: "ru", kind: "озвучка")
  }

  private func makeSession(_ source: ManualSourceMock) -> (PlaybackSession, WatchHistoryStore) {
    let filename = "manual-playback-\(UUID().uuidString).json"
    let history = WatchHistoryStore(filename: filename)
    let session = PlaybackSession(
      sourceRegistry: SourceRegistry(adapters: [.anime365: source]),
      historyStore: history
    )

    addTeardownBlock {
      let file = URL.cachesDirectory.appending(path: "MyShikiPlayer").appending(path: filename)
      try? FileManager.default.removeItem(at: file)
    }
    return (session, history)
  }

  func testPaidProviderNeedsExplicitSelectionEvenIfItIsTheOnlyAdapter() async {
    let source = ManualSourceMock()
    let (session, _) = makeSession(source)
    let result = await session.prepare(shikimoriId: 31, title: "Test")
    let requests = await source.requests
    XCTAssertFalse(result)
    XCTAssertTrue(requests.isEmpty)
  }

  func testFailedSwitchKeepsSourceAndDoesNotPrefetchOrRecordStart() async {
    let source = ManualSourceMock()
    let (session, history) = makeSession(source)
    await session.prepare(shikimoriId: 31, title: "Test", translation: selection(1))
    let original = session.selectedSource
    var leaving: [Int] = []
    session.onBeforeEpisodeChange = { episode, _, _ in leaving.append(episode) }

    await session.prefetchEpisode(3)
    await session.selectEpisodeAndLoad(4)

    let requests = await source.requests
    XCTAssertEqual(requests, [1, 4])
    XCTAssertEqual(session.currentEpisode, 1)
    XCTAssertEqual(session.selectedSource, original)
    XCTAssertNotNil(session.lastError)
    XCTAssertTrue(leaving.isEmpty)
    XCTAssertEqual(history.events.map(\.episode), [1])
  }

  func testOnlyNewestRequestChangesEpisodeAndRetainsQuality() async throws {
    let source = ManualSourceMock()
    let (session, history) = makeSession(source)
    await session.prepare(shikimoriId: 31, title: "Test", translation: selection(1))
    session.select(source: try XCTUnwrap(session.availableSources.last))

    let delayed = Task { await session.prepare(shikimoriId: 31, title: "Test", episode: 2) }
    await source.waitForSecondEpisode()
    XCTAssertEqual(session.currentEpisode, 1)
    await session.prepare(shikimoriId: 31, title: "Test", episode: 3)
    await source.release()
    let accepted = await delayed.value

    XCTAssertFalse(accepted)
    XCTAssertEqual(session.currentEpisode, 3)
    XCTAssertEqual(session.selectedSource?.qualityLabel, "360p")
    XCTAssertEqual(session.selectedSource?.anime365Subtitle?.id, 3)
    XCTAssertEqual(history.events.map(\.episode), [1, 3])
  }

  func testCanceledNewTitleDoesNotLeakRomajiIntoHistory() async {
    let source = ManualSourceMock()
    let (session, history) = makeSession(source)
    await session.prepare(
      shikimoriId: 31, title: "Первый", titleRomaji: "First", translation: selection(1)
    )
    let delayed = Task {
      await session.prepare(
        shikimoriId: 32, title: "Второй", titleRomaji: "Second", episode: 2, translation: selection(2)
      )
    }
    await source.waitForSecondEpisode()
    session.closePlayback()
    await source.release()
    let accepted = await delayed.value

    XCTAssertFalse(accepted)
    XCTAssertEqual(history.events.count, 1)
    XCTAssertEqual(history.events.first?.titleRomaji, "First")
    XCTAssertEqual(session.currentShikimoriId, 31)
  }

  func testCloseInvalidatesPendingRequest() async {
    let source = ManualSourceMock()
    let (session, history) = makeSession(source)
    let delayed = Task { await session.prepare(shikimoriId: 31, title: "Test", episode: 2, translation: selection(2)) }
    await source.waitForSecondEpisode()
    session.closePlayback()
    await source.release()
    let accepted = await delayed.value

    XCTAssertFalse(accepted)
    XCTAssertNil(session.selectedSource)
    XCTAssertTrue(history.events.isEmpty)
    XCTAssertFalse(session.isPreparing)
  }

  func testStudioIDsAreScopedToProvider() {
    let sources = [SourceProvider.kodik, .anime365].map { provider in
      PlaybackSession.MediaSource(
        provider: provider, streamURL: URL(fileURLWithPath: "/sample"), qualityLabel: "720p",
        studioLabel: "Sample", studioId: 7, openingRangeSeconds: nil, endingRangeSeconds: nil,
        episode: 1, title: "Test"
      )
    }
    let selected = StreamSelector.pickSource(in: sources, forStudioId: 7, provider: .anime365, qualityHint: "720p")
    XCTAssertEqual(selected?.provider, .anime365)
  }

  func testChangingStudioDiscardsOldPrefetch() async {
    let source = ManualSourceMock(provider: .kodik)
    let coordinator = PrefetchCoordinator(
      sourceRegistry: SourceRegistry(adapters: [.kodik: source]), diagnostics: PlayerDiagnostics()
    )
    let request = SourceResolutionRequest(shikimoriId: 31, episode: 3, preferredTranslationId: 8)

    await coordinator.prefetchEpisode(3, shikimoriId: 31, title: "Test", preferredTranslationId: 7)
    XCTAssertNil(coordinator.take(for: request))

    await coordinator.prefetchEpisode(3, shikimoriId: 31, title: "Test", preferredTranslationId: 8)
    XCTAssertEqual(coordinator.take(for: request)?.sources.first?.provider, .kodik)
  }
}

import AVFoundation
import XCTest
@testable import MyShikiPlayer

private actor TranslationSourceMock: SourceAdapter {
  nonisolated let provider: SourceProvider
  private let media: URL
  private(set) var requests: [Int] = []

  init(_ provider: SourceProvider, media: URL) {
    self.provider = provider
    self.media = media
  }

  func resolve(request: SourceResolutionRequest) async throws -> SourceResolutionResult {
    requests.append(request.episode)
    if request.episode == 4 { throw PlayerError.noStreamFound }
    if request.preferredTranslationId == 98 { throw PlayerError.providerAuthFailed("Anime365") }

    let target = request.preferredTranslationId ?? 7
    let studio = provider == .anime365 && request.episode == 2 ? 8 : target
    let url = target == 99 ? media.appendingPathExtension("missing") : media
    let streams = ["720p", "360p"].map { quality in
      SourceStream(
        qualityLabel: quality, studioLabel: "Studio", studioId: studio, url: url,
        openingRangeSeconds: nil, endingRangeSeconds: nil
      )
    }

    return SourceResolutionResult(streams: streams)
  }
}

@MainActor
final class UnifiedPlaybackTests: XCTestCase {
  private let animeId = Int.random(in: 1_000_000_000...2_000_000_000)

  private func option(_ provider: SourceProvider, id: Int = 7) -> TranslationOption {
    TranslationOption(provider: provider, studioId: id, author: "Studio", language: "ru", kind: "озвучка")
  }

  private func makeSession(
    _ kodik: TranslationSourceMock, _ anime365: TranslationSourceMock
  ) -> (PlaybackSession, WatchHistoryStore) {
    let filename = "unified-playback-\(UUID().uuidString).json"
    let history = WatchHistoryStore(filename: filename)
    let session = PlaybackSession(
      sourceRegistry: SourceRegistry(adapters: [.kodik: kodik, .anime365: anime365]),
      historyStore: history
    )

    addTeardownBlock {
      let file = URL.cachesDirectory.appending(path: "MyShikiPlayer").appending(path: filename)
      try? FileManager.default.removeItem(at: file)
    }

    return (session, history)
  }

  private func silentAudio() throws -> URL {
    let url = URL.temporaryDirectory.appending(path: "\(UUID().uuidString).wav")
    addTeardownBlock { try? FileManager.default.removeItem(at: url) }
    let file = try AVAudioFile(forWriting: url, settings: [
      AVFormatIDKey: kAudioFormatLinearPCM,
      AVSampleRateKey: 16_000,
      AVNumberOfChannelsKey: 1,
      AVLinearPCMBitDepthKey: 16,
      AVLinearPCMIsFloatKey: false,
      AVLinearPCMIsBigEndianKey: false
    ])
    let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 160_000))
    buffer.frameLength = buffer.frameCapacity
    let samples = try XCTUnwrap(buffer.floatChannelData)
    samples[0].update(repeating: 0, count: Int(buffer.frameLength))
    try file.write(from: buffer)

    return url
  }

  private func waitUntil(_ condition: () -> Bool) async throws {
    let deadline = ContinuousClock.now + .seconds(5)
    while !condition(), ContinuousClock.now < deadline {
      try await Task.sleep(for: .milliseconds(50))
    }

    XCTAssertTrue(condition())
  }

  func testPinnedProviderOwnsNextEpisodeAndPrefetch() async throws {
    let url = try silentAudio()
    let kodik = TranslationSourceMock(.kodik, media: url)
    let anime365 = TranslationSourceMock(.anime365, media: url)
    let (session, history) = makeSession(kodik, anime365)
    defer {
      session.closePlayback()
      session.progressStore.clearIfMatches(shikimoriId: animeId, episode: session.currentEpisode)
    }
    var changed: [TranslationOption] = []
    var failed: [Int] = []
    session.onTranslationChange = { changed.append($0) }
    session.onEpisodeFailure = { episode, _ in failed.append(episode) }

    await session.prepare(shikimoriId: animeId, title: "Test", translation: option(.kodik))
    session.select(source: try XCTUnwrap(session.availableSources.last))
    session.loadSelectedSource(autoPlay: false)
    try await waitUntil { session.engine.canStartPlayback }
    await session.prefetchEpisode(2)
    try await session.switchTranslation(option(.anime365))
    await session.prefetchEpisode(3)
    await session.selectEpisodeAndLoad(2)
    await session.reloadCurrentTranslation()
    XCTAssertEqual(session.selectedSource?.provider, .anime365)
    XCTAssertEqual(session.selectedSource?.studioId, 8)
    XCTAssertEqual(session.selectedSource?.qualityLabel, "360p")
    XCTAssertEqual(changed, [option(.kodik), option(.anime365)])

    await session.selectEpisodeAndLoad(4)
    XCTAssertEqual(failed, [4])
    XCTAssertEqual(session.currentEpisode, 2)
    XCTAssertEqual(history.events.filter { $0.action == .started }.map(\.episode), [1, 2])
    let freeRequests = await kodik.requests
    let paidRequests = await anime365.requests
    XCTAssertEqual(freeRequests, [1, 2])
    XCTAssertEqual(paidRequests, [1, 2, 2, 4])
  }

  func testFailedKodikDoesNotStartAnime365() async {
    let url = URL(fileURLWithPath: "/sample")
    let kodik = TranslationSourceMock(.kodik, media: url)
    let anime365 = TranslationSourceMock(.anime365, media: url)
    let (session, history) = makeSession(kodik, anime365)

    for translation in [nil, option(.kodik)] {
      let ready = await session.prepare(shikimoriId: animeId, title: "Test", episode: 4, translation: translation)
      XCTAssertFalse(ready)
    }

    let requests = await anime365.requests
    XCTAssertTrue(requests.isEmpty)
    XCTAssertTrue(history.events.isEmpty)
  }

  func testSwitchPreservesPauseAndRollsBackOnFailure() async throws {
    let url = try silentAudio()
    let (session, history) = makeSession(
      TranslationSourceMock(.kodik, media: url), TranslationSourceMock(.anime365, media: url)
    )
    defer {
      session.closePlayback()
      session.progressStore.clearIfMatches(shikimoriId: animeId, episode: session.currentEpisode)
    }
    let engine = session.engine
    let rate = engine.playbackRate
    var changed: [TranslationOption] = []
    session.onTranslationChange = { changed.append($0) }
    await session.prepare(shikimoriId: animeId, title: "Test", translation: option(.kodik))
    session.select(source: try XCTUnwrap(session.availableSources.last))
    session.loadSelectedSource(autoPlay: false)
    try await waitUntil { engine.canStartPlayback }
    engine.seek(seconds: 4)
    try await waitUntil { abs(engine.currentTime - 4) < 1 }

    for provider in [SourceProvider.anime365, .kodik] {
      try await session.switchTranslation(option(provider))
      try await waitUntil { abs(engine.currentTime - 4) < 1 }
      XCTAssertEqual(session.selectedSource?.provider, provider)
      XCTAssertEqual(session.selectedSource?.qualityLabel, "360p")
      XCTAssertEqual(engine.player.rate, 0)
      XCTAssertEqual(engine.playbackRate, rate)
    }

    let original = try XCTUnwrap(engine.player.currentItem)
    for id in [98, 99] {
      do {
        try await session.switchTranslation(option(.anime365, id: id))
        XCTFail("Expected failure for translation \(id)")
      } catch is PlayerError {
        XCTAssertTrue(engine.player.currentItem === original)
        try await waitUntil { engine.canStartPlayback && abs(engine.currentTime - 4) < 1 }
        XCTAssertEqual(engine.player.rate, 0)
        XCTAssertEqual(session.selectedSource?.provider, .kodik)
      }
    }

    XCTAssertEqual(changed, [option(.kodik), option(.anime365), option(.kodik)])
    XCTAssertEqual(history.events.filter { $0.action == .started }.map(\.episode), [1])
    XCTAssertLessThanOrEqual(history.events.filter { $0.action == .progress }.count, 1)
  }
}

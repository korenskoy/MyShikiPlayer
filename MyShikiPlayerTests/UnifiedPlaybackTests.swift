import AVFoundation
import XCTest
@testable import MyShikiPlayer

private actor TranslationSourceMock: SourceAdapter {
  nonisolated let provider: SourceProvider
  private let media: URL
  private let qualitiesByEpisode: [Int: [String]]
  private(set) var requests: [Int] = []

  init(_ provider: SourceProvider, media: URL, qualitiesByEpisode: [Int: [String]] = [:]) {
    self.qualitiesByEpisode = qualitiesByEpisode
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
    let streams = (qualitiesByEpisode[request.episode] ?? ["720p", "360p"]).map { quality in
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
      progressStore: WatchProgressStore(defaults: nil),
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

  func testPrefetchUsesCurrentTitleWithoutResolvingTwice() async throws {
    let url = try silentAudio()
    let kodik = TranslationSourceMock(.kodik, media: url)
    let (session, _) = makeSession(kodik, TranslationSourceMock(.anime365, media: url))
    defer { session.closePlayback() }

    await session.prepare(shikimoriId: animeId, title: "First", translation: option(.kodik))
    await session.prefetchEpisode(2)
    await session.prepare(shikimoriId: animeId, title: "Updated", episode: 2, preferredTranslationId: 7)

    let requests = await kodik.requests
    XCTAssertEqual(requests, [1, 2])
    XCTAssertEqual(session.selectedSource?.title, "Updated")
    XCTAssertEqual(session.selectedSource?.episode, 2)
    XCTAssertEqual(session.selectedSource?.provider, .kodik)
    XCTAssertEqual(session.selectedSource?.studioId, 7)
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

  func testTitleRomajiFollowsEpisodeTranslationAndTitleChanges() async throws {
    let url = try silentAudio()
    let (session, history) = makeSession(
      TranslationSourceMock(.kodik, media: url), TranslationSourceMock(.anime365, media: url)
    )
    defer { session.closePlayback() }

    await session.prepare(
      shikimoriId: animeId, title: "Атака", titleRomaji: "Shingeki", translation: option(.kodik)
    )
    XCTAssertEqual(history.events.last { $0.action == .started }?.titleRomaji, "Shingeki")
    session.loadSelectedSource(autoPlay: false)
    try await waitUntil { session.engine.canStartPlayback }

    await session.selectEpisodeAndLoad(2)
    try await waitUntil {
      session.selectedSource?.episode == 2 && session.engine.canStartPlayback
    }
    XCTAssertEqual(
      history.events.last { $0.action == .started && $0.episode == 2 }?.titleRomaji,
      "Shingeki"
    )

    try await session.switchTranslation(option(.anime365, id: 8))
    session.persistProgressIfDue(position: 100, duration: 1_000)
    XCTAssertEqual(history.events.last { $0.action == .progress }?.titleRomaji, "Shingeki")
    session.reportWatchedIfSufficient(episode: 2, position: 900, duration: 1_000)
    XCTAssertEqual(
      history.events.last { $0.action == .completed && $0.episode == 2 }?.titleRomaji,
      "Shingeki"
    )

    await session.prepare(
      shikimoriId: animeId + 1, title: "Другое", titleRomaji: "Second", translation: option(.kodik)
    )
    XCTAssertEqual(history.events.last { $0.action == .started }?.titleRomaji, "Second")
    session.persistProgressIfDue(position: 100, duration: 1_000)
    XCTAssertEqual(history.events.last { $0.action == .progress }?.titleRomaji, "Second")

    await session.prepare(
      shikimoriId: animeId + 2, title: "Без ромадзи", translation: option(.kodik)
    )
    XCTAssertNil(history.events.last { $0.action == .started }?.titleRomaji)
    session.reportWatchedIfSufficient(episode: 1, position: 900, duration: 1_000)
    XCTAssertNil(history.events.last { $0.action == .completed }?.titleRomaji)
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

extension UnifiedPlaybackTests {
  func testPreferredQualityRestoredAcrossThreeEpisodes() async throws {
    let media = try silentAudio()
    let kodik = TranslationSourceMock(.kodik, media: media, qualitiesByEpisode: [
      1: ["720p", "1080p"],
      2: ["720p", "480p"],
      3: ["720p", "1080p"],
    ])
    let anime365 = TranslationSourceMock(.anime365, media: media)
    let (session, _) = makeSession(kodik, anime365)
    defer { session.closePlayback() }

    await session.prepare(shikimoriId: animeId, title: "Test", translation: option(.kodik))
    XCTAssertEqual(session.selectedSource?.qualityLabel, "720p")
    XCTAssertNil(session.preferredQualityLabel)
    let manual1080 = try XCTUnwrap(session.availableSources.first { $0.qualityLabel == "1080p" })
    session.select(source: manual1080)
    XCTAssertEqual(session.selectedSource?.qualityLabel, "1080p")
    XCTAssertEqual(session.preferredQualityLabel, "1080p")

    await session.selectEpisodeAndLoad(2)
    XCTAssertEqual(session.currentEpisode, 2)
    XCTAssertEqual(session.selectedSource?.qualityLabel, "720p")
    XCTAssertEqual(session.preferredQualityLabel, "1080p")

    await session.selectEpisodeAndLoad(3)
    XCTAssertEqual(session.currentEpisode, 3)
    XCTAssertEqual(session.selectedSource?.qualityLabel, "1080p")
    XCTAssertEqual(session.preferredQualityLabel, "1080p")

    await session.selectEpisodeAndLoad(4)
    XCTAssertEqual(session.currentEpisode, 3)
    XCTAssertEqual(session.preferredQualityLabel, "1080p")
  }

  func testTranslationSwitchPrefersManualQualityAndTemporaryFallbackDoesNotReplaceIt() async throws {
    let media = try silentAudio()
    let kodik = TranslationSourceMock(.kodik, media: media, qualitiesByEpisode: [
      1: ["720p", "1080p"],
    ])
    let anime365 = TranslationSourceMock(.anime365, media: media, qualitiesByEpisode: [
      1: ["480p", "720p"],
    ])
    let (session, _) = makeSession(kodik, anime365)
    defer { session.closePlayback() }

    await session.prepare(shikimoriId: animeId, title: "Test", translation: option(.kodik))
    let manual1080 = try XCTUnwrap(session.availableSources.first { $0.qualityLabel == "1080p" })
    session.select(source: manual1080)
    session.loadSelectedSource(autoPlay: false)
    try await waitUntil { session.engine.canStartPlayback }

    try await session.switchTranslation(option(.anime365))
    XCTAssertEqual(session.selectedSource?.provider, .anime365)
    XCTAssertEqual(session.selectedSource?.qualityLabel, "480p")
    XCTAssertEqual(session.preferredQualityLabel, "1080p")

    try await session.switchTranslation(option(.kodik))
    XCTAssertEqual(session.selectedSource?.provider, .kodik)
    XCTAssertEqual(session.selectedSource?.qualityLabel, "1080p")
    XCTAssertEqual(session.preferredQualityLabel, "1080p")
  }

  func testManualChoiceMatchingTemporaryQualityBecomesPreference() async throws {
    let media = try silentAudio()
    let kodik = TranslationSourceMock(.kodik, media: media, qualitiesByEpisode: [
      1: ["1080p", "720p", "480p"],
    ])
    let anime365 = TranslationSourceMock(.anime365, media: media, qualitiesByEpisode: [
      1: ["720p", "480p"],
    ])
    let (session, _) = makeSession(kodik, anime365)
    defer { session.closePlayback() }

    await session.prepare(shikimoriId: animeId, title: "Test", translation: option(.kodik))
    let manual1080 = try XCTUnwrap(session.availableSources.first { $0.qualityLabel == "1080p" })
    session.select(source: manual1080)
    session.loadSelectedSource(autoPlay: false)
    try await waitUntil { session.engine.canStartPlayback }
    try await session.switchTranslation(option(.anime365))
    XCTAssertEqual(session.selectedSource?.qualityLabel, "720p")
    XCTAssertEqual(session.preferredQualityLabel, "1080p")

    let temporary720 = try XCTUnwrap(session.selectedSource)
    session.select(source: temporary720)
    XCTAssertEqual(session.preferredQualityLabel, "720p")

    try await session.switchTranslation(option(.kodik))
    XCTAssertEqual(session.selectedSource?.qualityLabel, "720p")
    XCTAssertEqual(session.preferredQualityLabel, "720p")
  }

  func testPreferredQualityDoesNotLeakToAnotherTitle() async throws {
    let media = try silentAudio()
    let kodik = TranslationSourceMock(.kodik, media: media, qualitiesByEpisode: [
      1: ["720p", "1080p"],
    ])
    let anime365 = TranslationSourceMock(.anime365, media: media)
    let (session, _) = makeSession(kodik, anime365)
    defer { session.closePlayback() }

    await session.prepare(shikimoriId: animeId, title: "First", translation: option(.kodik))
    let manual1080 = try XCTUnwrap(session.availableSources.first { $0.qualityLabel == "1080p" })
    session.select(source: manual1080)
    XCTAssertEqual(session.preferredQualityLabel, "1080p")

    await session.prepare(shikimoriId: animeId + 1, title: "Second", translation: option(.kodik))
    XCTAssertNil(session.preferredQualityLabel)
    XCTAssertEqual(session.selectedSource?.qualityLabel, "720p")
  }

  func testStreamSelectorTriesQualityHintsInOrder() {
    let sources = ["480p", "720p", "1080p"].map { quality in
      PlaybackSession.MediaSource(
        provider: .kodik, streamURL: URL(fileURLWithPath: "/sample/\(quality)"),
        qualityLabel: quality, studioLabel: "Studio", studioId: 7,
        openingRangeSeconds: nil, endingRangeSeconds: nil, episode: 1, title: "Test"
      )
    }
    let selected = StreamSelector.pickSource(
      in: sources, forStudioId: 7, provider: .kodik, qualityHint: "720p", preferredQuality: "1080p"
    )
    XCTAssertEqual(selected?.qualityLabel, "1080p")
    let unavailableFirst = StreamSelector.pickSource(
      in: sources, forStudioId: 7, provider: .kodik, qualityHint: "720p", preferredQuality: "2160p"
    )
    XCTAssertEqual(unavailableFirst?.qualityLabel, "720p")
    let fallback = StreamSelector.pickSource(
      in: sources, forStudioId: 7, provider: .kodik, qualityHint: "2160p"
    )
    XCTAssertEqual(fallback?.qualityLabel, "480p")
  }
}

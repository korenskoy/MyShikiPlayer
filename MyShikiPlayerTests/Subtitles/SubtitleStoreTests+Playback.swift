import Combine
import XCTest
@testable import MyShikiPlayer

extension SubtitleStoreTests {
  func testNativeTrackLoadsOnceAndKeepsManualChoiceAcrossQualityChanges() async throws {
    let session = PlaybackSession(sourceRegistry: SourceRegistry(adapters: [:]))
    _ = await session.prepare(shikimoriId: 1, title: "Test")
    let track = makeTrack(id: 1, withAss: true)
    offsetStorage.setOffset(2, forShikimoriId: 1, translationId: track.id)
    session.select(source: source(.anime365, track: track))
    let attachment = store.attach(to: session)
    defer { attachment.cancel() }

    for _ in 0..<200 where store.loadedCues.isEmpty {
      try await Task.sleep(for: .milliseconds(5))
    }

    XCTAssertFalse(store.loadedCues.isEmpty)
    XCTAssertNotNil(store.loadedAssBytes)
    XCTAssertEqual(store.selectedTrack, track)
    XCTAssertEqual(store.availableTracks, [track])
    XCTAssertEqual(service.callCount, 0)
    XCTAssertEqual(store.timeOffset, 0)
    store.setOffset(4)
    XCTAssertEqual(offsetStorage.offset(forShikimoriId: 1, translationId: track.id), 2)

    service.result = .success(makeSearchResult(count: 2))
    await store.requestTracks()
    XCTAssertEqual(store.availableTracks.map(\.id), [1, 2])
    let other = try XCTUnwrap(store.availableTracks.last)
    await store.selectTrack(other)
    session.select(source: source(.anime365, track: track, quality: "360p"))
    XCTAssertEqual(store.selectedTrack, other)
    XCTAssertEqual(store.timeOffset, 4)
  }

  func testKodikDoesNotStartTrackRequestsOrRetainNativeTrack() async {
    let session = PlaybackSession(sourceRegistry: SourceRegistry(adapters: [:]))
    let attachment = store.attach(to: session)
    defer { attachment.cancel() }

    let track = makeTrack(id: 1, withAss: false)
    session.select(source: source(.anime365, track: track))
    XCTAssertEqual(store.availableTracks, [track])
    session.select(source: source(.kodik, track: nil))
    await Task.yield()

    XCTAssertEqual(service.callCount, 0)
    XCTAssertNil(store.selectedTrack)
    XCTAssertTrue(store.availableTracks.isEmpty)
    XCTAssertTrue(store.loadedCues.isEmpty)
  }

  func testTrackSearchCannotRestoreResultsAfterEpisodeChange() async {
    store.reset(shikimoriId: 1, episode: 1, translationId: nil)
    service.result = .success(makeSearchResult(count: 2))
    service.beforeReply = { [weak self] in
      self?.store.reset(shikimoriId: 1, episode: 2, translationId: nil)
    }
    await store.requestTracks()

    XCTAssertEqual(store.episode, 2)
    XCTAssertTrue(store.availableTracks.isEmpty)
    XCTAssertFalse(store.didRequestTracks)
    XCTAssertFalse(store.isLoadingTracks)
  }

  func testRetryAdditionalSearchKeepsNativeTrackAndOffset() async throws {
    let session = PlaybackSession(sourceRegistry: SourceRegistry(adapters: [:]))
    _ = await session.prepare(shikimoriId: 1, title: "Test")
    let track = makeTrack(id: 1, withAss: true)
    session.select(source: source(.anime365, track: track))
    let attachment = store.attach(to: session)
    defer { attachment.cancel() }

    for _ in 0..<200 where store.loadedCues.isEmpty {
      try await Task.sleep(for: .milliseconds(5))
    }

    store.setOffset(2)
    service.result = .failure(URLError(.timedOut))
    await store.requestTracks()
    XCTAssertNotNil(store.errorMessage)
    XCTAssertFalse(store.trackLoadFailed)
    XCTAssertEqual(store.availableTracks, [track])
    XCTAssertEqual(store.selectedTrack, track)

    service.result = .success(makeSearchResult(count: 2))
    await store.requestTracks()
    XCTAssertNil(store.errorMessage)
    XCTAssertEqual(store.availableTracks.map(\.id), [1, 2])
    XCTAssertEqual(store.selectedTrack, track)
    XCTAssertEqual(store.timeOffset, 2)
    XCTAssertFalse(store.loadedCues.isEmpty)
  }

  func testRetryAfterBothFormatsFailedLoadsTheSameTrackWithoutAnotherSearch() async throws {
    let transport = MockURLSession.make { _ in throw URLError(.timedOut) }
    store = SubtitleStore(service: service, offsetStorage: offsetStorage, session: transport)
    store.reset(shikimoriId: 1, episode: 1, translationId: nil)
    service.result = .success(makeSearchResult(count: 2))
    await store.requestTracks()
    let track = try XCTUnwrap(store.availableTracks.first)
    await store.selectTrack(track)

    XCTAssertTrue(store.trackLoadFailed)
    XCTAssertEqual(store.availableTracks.count, 2)
    XCTAssertFalse(store.isLoadingTrackContent)

    transport.mshpMockHandler = { request in
      let url = try XCTUnwrap(request.url)
      guard url.pathExtension == "vtt" else { throw URLError(.timedOut) }
      let response = try XCTUnwrap(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil))
      return (response, Data(vttFixture.utf8))
    }
    await store.selectTrack(track)

    XCTAssertEqual(service.callCount, 1)
    XCTAssertEqual(store.loadedCues.first?.text, "Line one.")
    XCTAssertFalse(store.trackLoadFailed)
    XCTAssertNil(store.loadedAssBytes)
  }

  func testValidAssStillWorksWhenVttIsUnavailable() async {
    setupStore(vttBody: "")
    await store.selectTrack(makeTrack(id: 1, withAss: true))

    XCTAssertTrue(store.loadedCues.isEmpty)
    XCTAssertNotNil(store.loadedAssBytes)
    XCTAssertFalse(store.trackLoadFailed)
  }

  func testTrackFailureClearsOnOffAndEpisodeChange() async {
    setupStore(vttBody: "", assBody: "<html>Unavailable</html>")
    let track = makeTrack(id: 1, withAss: true)
    await store.selectTrack(track)
    XCTAssertTrue(store.trackLoadFailed)
    await store.selectTrack(nil)
    XCTAssertFalse(store.trackLoadFailed)

    await store.selectTrack(track)
    XCTAssertTrue(store.trackLoadFailed)
    store.reset(shikimoriId: 1, episode: 2, translationId: nil)
    XCTAssertFalse(store.trackLoadFailed)
  }

  // MARK: - Helpers

  func source(_ provider: SourceProvider, track: SubtitleTrack?, quality: String = "720p") -> PlaybackSession.MediaSource {
    PlaybackSession.MediaSource(
      provider: provider,
      streamURL: URL(string: "https://example.com/\(quality)")!,
      qualityLabel: quality,
      studioLabel: nil,
      studioId: track?.id,
      openingRangeSeconds: nil,
      endingRangeSeconds: nil,
      episode: 1,
      title: "Test",
      anime365Subtitle: track
    )
  }
}

import Foundation
import Testing
@testable import MyShikiPlayer

struct Anime365AdapterTests {
  private func request(_ episode: Int, anime: Int = 42) -> SourceResolutionRequest {
    SourceResolutionRequest(shikimoriId: anime, episode: episode, preferredTranslationId: nil)
  }

  private func selection(mal: Int = 42, episode: Int = 1, id: Int = 7, kind: String = "sub") -> String {
    """
    {"data":{"series":{"id":8,"myAnimeListId":\(mal)},
      "episode":{"id":10,"episodeInt":\(episode),"isActive":1,"episodeType":"tv"},
      "id":\(id),"type":"\(kind)Ru","typeKind":"\(kind)","typeLang":"ru","isActive":1,"authorsSummary":"Studio"}}
    """
  }

  private func sessionForTest(
    selection: String,
    translations: String = "",
    premium: Bool = true,
    playback: String = #"{"data":{"stream":[{"height":720,"urls":["https://cdn.example/video"]}]}}"#,
    record: @escaping (String) -> Void = { _ in }
  ) -> URLSession {
    MockURLSession.make { request in
      let url = try #require(request.url)
      #expect(url.host == "smotret-anime.org")
      #expect(url.scheme == "https")
      #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
      record(url.path)
      let body: String
      switch url.path {
      case "/api/me":
        #expect(url.query == "access_token=fake-token")
        body = #"{"data":{"isLogined":true,"isPremium":\#(premium)}}"#
      case "/api/translations/7": body = selection
      case "/api/series":
        body = """
          {"data":[{"id":8,"myAnimeListId":42,"episodes":[
            {"id":11,"isActive":1,"episodeInt":2,"episodeType":"opening"},
            {"id":12,"isActive":1,"episodeInt":"2","episodeType":"tv"}
          ]}]}
          """
      case "/api/episodes/12": body = #"{"data":{"id":12,"translations":[\#(translations)]}}"#
      case "/api/translations/embed/7", "/api/translations/embed/9":
        #expect(url.query == "access_token=fake-token")
        body = playback
      default:
        Issue.record("Unexpected API method")
        throw URLError(.badURL)
      }

      if !url.path.contains("/embed/"), url.path != "/api/me" {
        #expect(url.query?.contains("access_token") != true)
      }

      let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)
      return (try #require(response), Data(body.utf8))
    }
  }

  private func adapter(_ session: URLSession) -> Anime365Adapter {
    Anime365Adapter(shikimoriId: 42, episode: 1, translationId: 7, session: session, token: { "fake-token" })
  }

  @Test func verifiesOnceAndKeepsTranslationAcrossEpisodes() async throws {
    let rows = """
      {"id":8,"type":"subRu","typeKind":"sub","typeLang":"ru","isActive":1,"authorsSummary":"Other"},
      {"id":9,"type":"subRu","typeKind":"sub","typeLang":"ru","isActive":1,"authorsSummary":"Studio"}
      """
    var paths: [String] = []
    let source = adapter(sessionForTest(selection: selection(), translations: rows) { paths.append($0) })

    for (episode, id) in [(1, 7), (2, 9)] {
      let result = try await source.resolve(request: request(episode))
      #expect(result.streams.count == 1)
      let stream = try #require(result.streams.first)
      #expect(stream.studioId == id)
      #expect(stream.studioLabel == "Studio")
      #expect(stream.qualityLabel == "720p")
      #expect(stream.openingRangeSeconds == nil)
      #expect(stream.endingRangeSeconds == nil)
      #expect(stream.anime365Subtitle?.vttURL.absoluteString == "https://smotret-anime.org/translations/vtt/\(id)")
      #expect(stream.anime365Subtitle?.assURL?.absoluteString == "https://smotret-anime.org/translations/ass/\(id)")
    }

    #expect(paths == [
      "/api/translations/7", "/api/me", "/api/translations/embed/7", "/api/series", "/api/episodes/12", "/api/translations/embed/9"
    ])
  }

  @Test func onlySubtitleTranslationsAttachATrack() async throws {
    let source = adapter(sessionForTest(selection: selection(kind: "voice")))
    let result = try await source.resolve(request: request(1))
    #expect(result.streams.first?.anime365Subtitle == nil)
  }

  @Test func mismatchedArchiveRecordsNeverSendToken() async {
    for record in [selection(mal: 41), selection(episode: 2), selection(id: 99)] {
      var paths: [String] = []
      let source = adapter(sessionForTest(selection: record) { paths.append($0) })
      await #expect(throws: PlayerError.self) { try await source.resolve(request: request(1)) }
      #expect(paths == ["/api/translations/7"])
    }
  }

  @Test func doesNotGuessBetweenMultipleTranslationsOrSwitchLanguages() async {
    let match = #"{"id":9,"type":"subRu","typeKind":"sub","typeLang":"ru","isActive":1,"authorsSummary":"Studio"}"#
    let other = match.replacingOccurrences(of: #""ru""#, with: #""en""#)
    for rows in [other, match + "," + match.replacingOccurrences(of: "9", with: "10")] {
      var paths: [String] = []
      let source = adapter(sessionForTest(selection: selection(), translations: rows) { paths.append($0) })
      await #expect(throws: PlayerError.self) { try await source.resolve(request: request(2)) }
      #expect(paths.last == "/api/episodes/12")
    }
  }

  @Test func keepsEditionWhenMultipleReleasesShareAnAuthor() async throws {
    let first = selection().replacingOccurrences(of: #""id":7"#, with: #""id":7,"qualityType":"bd""#)
    let rows = """
      {"id":8,"type":"subRu","typeKind":"sub","typeLang":"ru","isActive":1,"authorsSummary":"Studio","qualityType":"tv"},
      {"id":9,"type":"subRu","typeKind":"sub","typeLang":"ru","isActive":1,"authorsSummary":"Studio","qualityType":"BD"}
      """
    let source = adapter(sessionForTest(selection: first, translations: rows))

    let result = try await source.resolve(request: request(2))
    #expect(result.streams.first?.studioId == 9)
  }

  @Test func missingAuthorDoesNotMatchAnotherAnonymousTranslation() async {
    let first = selection().replacingOccurrences(of: "Studio", with: "")
    let row = #"{"id":9,"type":"subRu","typeKind":"sub","typeLang":"ru","isActive":1}"#
    var paths: [String] = []
    let source = adapter(sessionForTest(selection: first, translations: row) { paths.append($0) })

    await #expect(throws: PlayerError.self) { try await source.resolve(request: request(2)) }
    #expect(!paths.contains { $0.contains("/embed/") })
  }

  @Test func denialMapsToProviderAuthFailure() async {
    let source = adapter(sessionForTest(selection: selection(), playback: #"{"error":{"code":403,"message":"private"}}"#))
    await #expect {
      try await source.resolve(request: request(1))
    } throws: { error in
      guard case PlayerError.providerAuthFailed("Anime365") = error else { return false }
      return true
    }
  }

  @Test func expiredSubscriptionRequestsSettingsBeforePlayback() async {
    var paths: [String] = []
    let source = adapter(sessionForTest(selection: selection(), premium: false) { paths.append($0) })
    await #expect {
      try await source.resolve(request: request(1))
    } throws: { error in
      guard case PlayerError.providerAuthFailed("Anime365") = error else { return false }
      return true
    }

    #expect(paths == ["/api/translations/7", "/api/me"])
  }
}

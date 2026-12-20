import Foundation
import Testing
@testable import MyShikiPlayer

struct Anime365PlaybackClientTests {
  private typealias Failure = Anime365PlaybackClient.Failure

  @Test @MainActor func connectsFromOfficialResponseOrTokenOnly() {
    #expect(Anime365ConnectionSheet.token(from: " sample-token\n") == "sample-token")
    #expect(Anime365ConnectionSheet.token(from: #"{"data":{"access_token":"sample-token"}}"#) == "sample-token")
    #expect(Anime365ConnectionSheet.token(from: #"{"error":{"code":403}}"#) == nil)
    #expect(Anime365ConnectionSheet.token(from: "app-example") == nil)
    #expect(Anime365ConnectionSheet.token(from: "https://example.test/") == nil)
    #expect(Anime365ConnectionSheet.token(from: " ") == nil)
    #expect(Anime365PlaybackClient.subscriptionURL.absoluteString == "https://smotret-anime.org/support")
    #expect(Anime365PlaybackClient.loginURL.absoluteString == "https://smotret-anime.org/users/login")
  }

  private func response(_ request: URLRequest, _ body: String, status: Int = 200) throws -> (HTTPURLResponse, Data) {
    let url = try #require(request.url)
    let http = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)
    return (try #require(http), Data(body.utf8))
  }

  @Test(arguments: [true, false])
  func returnsSubscriptionFlagForSignedInAccount(premium: Bool) async throws {
    let session = MockURLSession.make { request in
      #expect(request.url?.absoluteString == "https://smotret-anime.org/api/me?access_token=fake%2Btoken")
      #expect(request.httpMethod == "GET")
      #expect(request.value(forHTTPHeaderField: "Cookie") == nil)
      return try response(request, #"{"data":{"isLogined":true,"isPremium":\#(premium),"id":"ignored"}}"#)
    }
    let client = Anime365PlaybackClient(session: session)
    let subscribed = try await client.hasSubscription(token: " fake+token ")
    #expect(subscribed == premium)
  }

  @Test func subscriptionFailureDoesNotImplyInactiveSubscription() async {
    let session = MockURLSession.make { try response($0, #"{"data":{"isLogined":false}}"#) }
    let client = Anime365PlaybackClient(session: session)
    await #expect(throws: Failure.denied) { try await client.hasSubscription(token: "fake") }

    session.mshpMockHandler = { try response($0, #"{"data":{"isLogined":true}}"#) }
    await #expect(throws: Failure.invalidResponse) { try await client.hasSubscription(token: "fake") }

    session.mshpMockHandler = { _ in throw URLError(.timedOut) }
    await #expect(throws: Failure.network) { try await client.hasSubscription(token: "fake") }
  }

  @Test func encodesTokenAndSelectsFirstSafeMirrorPerQuality() async throws {
    let login = Anime365PlaybackClient.authorizationURL
    #expect(login.absoluteString.hasPrefix("https://smotret-anime.org/api/accessToken?app=app-"))

    let session = MockURLSession.make { request in
      #expect(request.url?.absoluteString == "https://smotret-anime.org/api/translations/embed/7?access_token=fake%2B%26%3D%23%25")
      #expect(request.httpMethod == "GET")
      #expect(request.value(forHTTPHeaderField: "Cookie") == nil)
      #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
      return try response(request, """
        {"data":{"stream":[
          {"height":360,"urls":[null,"","https://cdn.example/360","https://cdn.example/backup"]},
          null, {}, {"height":0,"urls":["https://cdn.example/0"]},
          {"height":720,"urls":["http://cdn.example/720","https://cdn.example/720?signature=test"]}
        ],"subtitlesUrl":"/translations/ass/7"}}
        """)
    }

    let client = Anime365PlaybackClient(session: session)
    let playback = try await client.playback(translationId: 7, token: " fake+&=#% ")
    #expect(playback.streams.map(\.height) == [720, 360])
    #expect(playback.streams.map(\.url.absoluteString) == ["https://cdn.example/720?signature=test", "https://cdn.example/360"])
    #expect(playback.subtitlesURL?.absoluteString == "https://smotret-anime.org/translations/ass/7")
  }

  @Test func rejectsUnsafeURLsAndCredentialEchoes() async throws {
    let session = MockURLSession.make { request in
      try response(request, """
        {"data":{"stream":[{"height":720,"urls":[
          "https://user:pw@cdn.example/a","https://cdn.example:8080/a","file:///tmp/a",
          "https://localhost/a","https://server.local/a","https://127.0.0.1/a","https://[::1]/a",
          "https://cdn.example/?access_token=other","https://cdn.example/fake%2Bsecret","https://cdn.example/valid"
        ]}],"subtitlesUrl":"https://cdn.example/?value=fake+secret"}}
        """)
    }
    let result = try await Anime365PlaybackClient(session: session).playback(translationId: 7, token: "fake+secret")
    #expect(result.streams.first?.url.absoluteString == "https://cdn.example/valid")
    #expect(result.subtitlesURL == nil)
  }

  @Test func mapsHTTPAndJSONErrorsWithoutReturningPayloads() async {
    let session = MockURLSession.make()
    let client = Anime365PlaybackClient(session: session)
    func check(_ status: Int, _ body: String, _ expected: Failure) async {
      session.mshpMockHandler = { try response($0, body, status: status) }
      await #expect(throws: expected) { try await client.playback(translationId: 7, token: "fake-secret") }
    }

    await check(403, "", .denied)
    await check(200, #"{"error":{"code":403,"message":"private"}}"#, .denied)
    await check(200, #"{"error":{"code":404}}"#, .unavailable)
    await check(404, "", .unavailable)
    await check(200, #"{"data":{"stream":[]}}"#, .unavailable)
    await check(302, "", .invalidResponse)
    await check(200, "invalid", .invalidResponse)
    await check(503, "", .network)

    session.mshpMockHandler = { request in
      throw URLError(.timedOut, userInfo: [NSURLErrorFailingURLErrorKey: request.url as Any])
    }
    await #expect(throws: Failure.network) { try await client.playback(translationId: 7, token: "fake-secret") }
  }

  @Test func rejectsOversizeBodyAndChangedResponseURL() async {
    let session = MockURLSession.make { try response($0, String(repeating: " ", count: 1024 * 1024 + 1)) }
    let client = Anime365PlaybackClient(session: session)
    await #expect(throws: Failure.invalidResponse) { try await client.playback(translationId: 7, token: "fake-secret") }

    session.mshpMockHandler = { _ in
      let other = try #require(URL(string: "https://other.invalid/"))
      return try response(URLRequest(url: other), "", status: 403)
    }
    await #expect(throws: Failure.invalidResponse) { try await client.playback(translationId: 7, token: "fake-secret") }
  }

  @Test func rejectsInvalidInputAndCancellationBeforeSending() async {
    let session = MockURLSession.make { _ in
      Issue.record("Unexpected transport call")
      throw URLError(.cancelled)
    }
    let client = Anime365PlaybackClient(session: session)
    await #expect(throws: Failure.denied) { try await client.playback(translationId: 7, token: " ") }
    await #expect(throws: Failure.unavailable) { try await client.playback(translationId: -1, token: "fake-secret") }

    let task = Task {
      withUnsafeCurrentTask { $0?.cancel() }
      return try await client.playback(translationId: 7, token: "fake-secret")
    }
    await #expect(throws: CancellationError.self) { try await task.value }
  }
}

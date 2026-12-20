import Foundation

struct Anime365PlaybackClient: Sendable {
  struct Playback: Sendable {
    let streams: [Stream]
    let subtitlesURL: URL?
  }

  struct Stream: Sendable {
    let height: Int
    let url: URL
  }

  enum Failure: Error, Equatable {
    case denied, unavailable, invalidResponse, network
  }

  private struct Response<Payload: Decodable>: Decodable {
    let error: Problem?
    let data: Payload?
  }

  private struct Problem: Decodable {
    let code: Int
  }

  private struct Subscription: Decodable {
    let isLogined: Bool
    let isPremium: Bool?
  }

  private struct Media: Decodable {
    let stream: [Quality?]?
    let subtitlesUrl: String?
  }

  private struct Quality: Decodable {
    let height: Int?
    let urls: [String?]?
  }

  private static let origin = URL(string: "https://smotret-anime.org/")!
  static let loginURL = origin.appending(path: "users/login")
  static let subscriptionURL = origin.appending(path: "support")
  static let authorizationURL = origin.appending(path: "api/accessToken")
    .appending(queryItems: [URLQueryItem(name: "app", value: "app-57bab1aa36c3c55e0315233c")])

  private let session: URLSession?

  init(session: URLSession? = nil) {
    self.session = session
  }

  func hasSubscription(token: String) async throws -> Bool {
    let status: Subscription = try await request("me", token: token.trimmingCharacters(in: .whitespacesAndNewlines))
    guard status.isLogined else { throw Failure.denied }
    guard let premium = status.isPremium else { throw Failure.invalidResponse }

    return premium
  }

  func playback(translationId: Int, token: String) async throws -> Playback {
    guard translationId > 0 else { throw Failure.unavailable }
    let token = token.trimmingCharacters(in: .whitespacesAndNewlines)
    let media: Media = try await request("translations/embed/\(translationId)", token: token)
    let streams = (media.stream ?? []).compactMap { quality -> Stream? in
      guard let height = quality?.height, height > 0,
            let url = quality?.urls?.lazy.compactMap({ Self.mediaURL($0, token: token) }).first else { return nil }
      return Stream(height: height, url: url)
    }
    guard !streams.isEmpty else { throw Failure.unavailable }

    let subtitles = Self.mediaURL(media.subtitlesUrl, relativeTo: Self.origin, token: token)
    return Playback(streams: streams.sorted { $0.height > $1.height }, subtitlesURL: subtitles)
  }

  private func request<Payload: Decodable>(_ path: String, token: String) async throws -> Payload {
    try Task.checkCancellation()
    guard !token.isEmpty else { throw Failure.denied }

    let endpoint = Self.origin.appending(path: "api/\(path)")
    let unreserved = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))
    guard let encoded = token.addingPercentEncoding(withAllowedCharacters: unreserved),
          let url = URL(string: "?access_token=\(encoded)", relativeTo: endpoint)?.absoluteURL else {
      throw Failure.invalidResponse
    }

    let request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
    let transport = session ?? Self.privateSession()
    defer { if session == nil { transport.finishTasksAndInvalidate() } }

    do {
      let (data, response) = try await transport.boundedData(for: request, limit: 1024 * 1024)
      try Task.checkCancellation()
      guard let http = response as? HTTPURLResponse, http.url == url else { throw Failure.invalidResponse }
      guard http.statusCode == 200 else { throw Self.failure(for: http.statusCode) }

      let result = try JSONDecoder().decode(Response<Payload>.self, from: data)
      if let error = result.error { throw Self.failure(for: error.code) }
      guard let payload = result.data else { throw Failure.invalidResponse }

      return payload
    } catch let error as Failure {
      throw error
    } catch is DecodingError, is BoundedResponseError {
      throw Failure.invalidResponse
    } catch {
      // Transport errors can include the full authenticated request URL.
      try Task.checkCancellation()
      throw Failure.network
    }
  }

  static func privateSession() -> URLSession {
    let config = URLSessionConfiguration.ephemeral
    config.httpShouldSetCookies = false
    config.httpCookieStorage = nil
    config.urlCredentialStorage = nil
    config.urlCache = nil
    return URLSession(configuration: config, delegate: RejectRedirectDelegate(), delegateQueue: nil)
  }

  private static func failure(for code: Int) -> Failure {
    switch code {
    case 401, 403: return .denied
    case 404, 410: return .unavailable
    case 429, 500...599: return .network
    default: return .invalidResponse
    }
  }

  private static func mediaURL(_ raw: String?, relativeTo base: URL? = nil, token: String) -> URL? {
    guard let raw, !raw.isEmpty,
          let url = URL(string: raw, relativeTo: base)?.absoluteURL,
          url.scheme == "https", url.user == nil, url.password == nil, url.port == nil || url.port == 443,
          let host = url.host?.lowercased(),
          host.wholeMatch(of: #/(?:[a-z0-9-]+\.)+[a-z]{2,63}/#) != nil,
          !host.hasSuffix(".local"), !host.hasSuffix(".localhost"), !host.hasSuffix(".internal"),
          let decoded = url.absoluteString.removingPercentEncoding,
          !decoded.contains(token), !decoded.lowercased().contains("access_token") else { return nil }

    return url
  }
}

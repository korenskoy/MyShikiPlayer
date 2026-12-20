//
//  SearchEntityTests.swift
//  MyShikiPlayerTests
//

import XCTest
@testable import MyShikiPlayer

@MainActor
final class SearchEntityTests: XCTestCase {
  private let configuration = ShikimoriConfiguration.testing(
    apiBaseURL: URL(string: "https://api.test")!
  )

  func testRESTClientSearchEndpointsUseURLQueryItems() async throws {
    let log = SearchRequestLog()
    let session = MockURLSession.make { request in
      log.record(request)
      let payload = Data("""
      [{"id":501,"name":"Jet Black","russian":"Джет Блэк"}]
      """.utf8)
      return (searchResponse(request), payload)
    }
    let client = ShikimoriRESTClient(configuration: configuration, session: session)

    let characters = try await client.searchCharacters(query: "Jet Black")
    let people = try await client.searchPeople(query: "Ishizuka")

    XCTAssertEqual(characters.map(\.id), [501])
    XCTAssertEqual(characters.first?.russian, "Джет Блэк")
    XCTAssertEqual(people.map(\.id), [501])
    let requests = log.entries()
    XCTAssertEqual(requests.map(\.path), ["/api/characters/search", "/api/people/search"])
    XCTAssertEqual(requests.map(\.search), ["Jet Black", "Ishizuka"])
    XCTAssertTrue(requests.allSatisfy { $0.method == "GET" })
  }

  func testSearchViewModelDoesNotRequestEmptyQueryAndDebounces() async {
    let gate = SearchDebounceGate()
    var calls: [(mode: SearchMode, query: String)] = []
    let person = AnimeRolePersonREST(
      id: 501, name: "Jet Black", russian: "Джет Блэк", image: nil, url: nil
    )
    let model = SearchEntityViewModel(
      debounce: .milliseconds(300),
      sleep: { _ in await gate.wait() },
      fetcher: { mode, query, _ in
        calls.append((mode, query))
        return [person, person]
      }
    )

    await model.search(mode: .characters, query: "   ", configuration: configuration)
    XCTAssertTrue(calls.isEmpty)
    XCTAssertEqual(model.state, .idle)

    await model.search(mode: .anime, query: "Naruto", configuration: configuration)
    XCTAssertTrue(calls.isEmpty)

    let task = Task {
      await model.search(mode: .characters, query: " Jet Black ", configuration: configuration)
    }
    await gate.waitUntilEntered()
    XCTAssertTrue(calls.isEmpty)
    XCTAssertEqual(model.state, .loading)

    gate.open()
    await task.value
    XCTAssertEqual(calls.count, 1)
    XCTAssertEqual(calls.first?.mode, .characters)
    XCTAssertEqual(calls.first?.query, "Jet Black")
    XCTAssertEqual(model.state, .loaded)
    XCTAssertEqual(model.items.map(\.id), [501])
  }

  func testSearchViewModelIgnoresStaleModeAndQueryResponsesAndCancellation() async {
    let firstStarted = expectation(description: "Character search started")
    let secondStarted = expectation(description: "People search started")
    let canceledStarted = expectation(description: "Canceled search started")
    var pending: [String: CheckedContinuation<[AnimeRolePersonREST], Error>] = [:]
    let jet = AnimeRolePersonREST(id: 501, name: "Jet Black", russian: nil, image: nil, url: nil)
    let ishizuka = AnimeRolePersonREST(id: 357, name: "Ishizuka", russian: nil, image: nil, url: nil)
    let model = SearchEntityViewModel(
      debounce: .zero,
      fetcher: { mode, query, _ in
        if mode == .characters, query == "Jet" { firstStarted.fulfill() }
        if mode == .people, query == "Ishizuka" { secondStarted.fulfill() }
        if mode == .characters, query == "Cancel" { canceledStarted.fulfill() }
        return try await withCheckedThrowingContinuation { continuation in
          pending["\(mode.rawValue):\(query)"] = continuation
        }
      }
    )

    let first = Task {
      await model.search(mode: .characters, query: "Jet", configuration: configuration)
    }
    await fulfillment(of: [firstStarted], timeout: 2)
    let second = Task {
      await model.search(mode: .people, query: "Ishizuka", configuration: configuration)
    }
    await fulfillment(of: [secondStarted], timeout: 2)

    pending["people:Ishizuka"]?.resume(returning: [ishizuka])
    await second.value
    XCTAssertEqual(model.state, .loaded)
    XCTAssertEqual(model.items.map(\.id), [357])

    pending["characters:Jet"]?.resume(returning: [jet])
    await first.value
    XCTAssertEqual(model.state, .loaded)
    XCTAssertEqual(model.items.map(\.id), [357])

    let canceled = Task {
      await model.search(mode: .characters, query: "Cancel", configuration: configuration)
    }
    await fulfillment(of: [canceledStarted], timeout: 2)
    canceled.cancel()
    pending["characters:Cancel"]?.resume(returning: [jet])
    await canceled.value
    XCTAssertEqual(model.state, .idle)
    XCTAssertTrue(model.items.isEmpty)
  }

  func testSearchViewModelReportsErrorEmptyAndRetries() async {
    var shouldFail = true
    var callCount = 0
    let person = AnimeRolePersonREST(
      id: 501, name: "Jet Black", russian: "Джет Блэк", image: nil, url: nil
    )
    let model = SearchEntityViewModel(
      debounce: .zero,
      fetcher: { mode, query, _ in
        callCount += 1
        if shouldFail { throw URLError(.notConnectedToInternet) }
        if mode == .people, query == "Nobody" { return [] }
        return [person]
      }
    )

    await model.search(mode: .characters, query: "Jet", configuration: configuration)
    guard case .failed = model.state else {
      return XCTFail("Expected failed search state")
    }
    XCTAssertTrue(model.items.isEmpty)

    shouldFail = false
    await model.search(mode: .characters, query: "Jet", configuration: configuration)
    XCTAssertEqual(model.state, .loaded)
    XCTAssertEqual(model.items.map(\.id), [501])

    await model.search(mode: .people, query: "Nobody", configuration: configuration)
    XCTAssertEqual(model.state, .loaded)
    XCTAssertTrue(model.items.isEmpty)
    XCTAssertEqual(callCount, 3)
  }
}

private func searchResponse(_ request: URLRequest, status: Int = 200) -> HTTPURLResponse {
  HTTPURLResponse(
    url: request.url!, statusCode: status, httpVersion: nil,
    headerFields: ["Content-Type": "application/json"]
  )!
}

private final class SearchRequestLog: @unchecked Sendable {
  private let lock = NSLock()
  private var recorded: [(method: String, path: String, search: String)] = []

  func record(_ request: URLRequest) {
    guard let url = request.url else { return }
    let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
    let search = components?.queryItems?.first { $0.name == "search" }?.value ?? ""
    lock.lock()
    recorded.append((request.httpMethod ?? "", url.path, search))
    lock.unlock()
  }

  func entries() -> [(method: String, path: String, search: String)] {
    lock.lock()
    defer { lock.unlock() }
    return recorded
  }
}

@MainActor
private final class SearchDebounceGate {
  private var waiters: [CheckedContinuation<Void, Never>] = []
  private var observers: [CheckedContinuation<Void, Never>] = []
  private var isOpen = false

  func wait() async {
    if isOpen { return }
    await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
      waiters.append(continuation)
      observers.forEach { $0.resume() }
      observers.removeAll()
    }
  }

  func waitUntilEntered() async {
    if !waiters.isEmpty { return }
    await withCheckedContinuation { observers.append($0) }
  }

  func open() {
    isOpen = true
    waiters.forEach { $0.resume() }
    waiters.removeAll()
  }
}

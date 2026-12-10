//
//  ExploreViewModel.swift
//  MyShikiPlayer
//

import Combine
import Foundation

/// Fetches catalog results and continues each query with its own pagination state.
@MainActor
final class ExploreViewModel: ObservableObject {
  private enum Constants {
    static let pageSize = 50
    static let maxPages = 20
  }

  @Published private(set) var items: [AnimeListItem] = []
  @Published private(set) var isLoading = false
  @Published private(set) var isLoadingMore = false
  @Published private(set) var errorMessage: String?
  @Published private(set) var reachedEnd = false

  private var generation = 0
  private var nextPage = 1
  /// Query snapshot of the active search session. Pagination never re-reads
  /// the filter (or the auth token) that produced it.
  private var session: AnimeListQuery?
  private var reloadTask: Task<Void, Never>?
  private var loadMoreTask: Task<Void, Never>?
  private var posterTask: Task<Void, Never>?
  private let pinQueryFields: (inout AnimeListQuery) -> Void
  private let pageLoader: ((AnimeListQuery, ShikimoriConfiguration) async throws -> [AnimeListItem])?

  /// The default drops `mylist` because the catalog is not a user-list screen.
  init(
    pinQueryFields: @escaping (inout AnimeListQuery) -> Void = { $0.mylist = nil },
    pageLoader: ((AnimeListQuery, ShikimoriConfiguration) async throws -> [AnimeListItem])? = nil
  ) {
    self.pinQueryFields = pinQueryFields
    self.pageLoader = pageLoader
  }

  /// Query of the active session, nil before the first reload and after
  /// `clear()`. Read-only mirror for screens that need to know whether the
  /// filter they show has already been submitted.
  var activeQuery: AnimeListQuery? { session }

  /// Single place that turns a filter into the query this model sends.
  /// Screens must use it instead of calling `buildQuery` themselves, otherwise
  /// their "is the query submitted" check can drift from the real request.
  func makeQuery(from filter: AnimeFilterViewModel) -> AnimeListQuery {
    var query = filter.buildQuery(limit: Constants.pageSize, page: 1)
    pinQueryFields(&query)
    return query
  }

  @discardableResult
  func reload(configuration: ShikimoriConfiguration, filter: AnimeFilterViewModel) -> Task<Void, Never> {
    cancelRequests()
    let query = makeQuery(from: filter)
    session = query
    // Drop the previous query's cards up front: on a failed first page they
    // would otherwise stay on screen with no error and no retry entry point.
    items = []
    isLoading = true
    errorMessage = nil
    reachedEnd = false
    nextPage = 1

    let task = requestPage(query, configuration: configuration)
    reloadTask = task
    return task
  }

  @discardableResult
  func loadMoreIfNeeded(configuration: ShikimoriConfiguration) -> Task<Void, Never>? {
    guard !reachedEnd, !isLoading, !isLoadingMore, nextPage > 1, let session else { return nil }

    isLoadingMore = true
    errorMessage = nil
    var query = session
    query.page = nextPage

    let task = requestPage(query, configuration: configuration)
    loadMoreTask = task
    return task
  }

  func clear() {
    cancelRequests()
    items = []
    errorMessage = nil
    reachedEnd = false
    session = nil
    nextPage = 1
  }

  private func cancelRequests() {
    generation += 1
    reloadTask?.cancel()
    loadMoreTask?.cancel()
    posterTask?.cancel()
    reloadTask = nil
    loadMoreTask = nil
    posterTask = nil
    isLoading = false
    isLoadingMore = false
  }

  private func requestPage(_ query: AnimeListQuery, configuration: ShikimoriConfiguration) -> Task<Void, Never> {
    let requestGeneration = generation
    let page = query.page ?? 1

    return Task { [weak self] in
      guard let self, self.isCurrent(requestGeneration) else { return }
      defer {
        if self.isCurrent(requestGeneration) {
          self.finishPage(page)
        }
      }

      do {
        let chunk = try await self.fetchPage(query, configuration: configuration)
        guard self.isCurrent(requestGeneration) else { return }

        self.applyPage(chunk, page: page, limit: query.limit ?? Constants.pageSize)
        self.enrichPostersIfNeeded(chunk, generation: requestGeneration, configuration: configuration)
      } catch {
        guard self.isCurrent(requestGeneration) else { return }
        self.errorMessage = error.localizedDescription
        NetworkLogStore.shared.logAppError("explore_page_failed page=\(page) \(error.localizedDescription)")
      }
    }
  }

  private func fetchPage(_ query: AnimeListQuery, configuration: ShikimoriConfiguration) async throws -> [AnimeListItem] {
    if let pageLoader { return try await pageLoader(query, configuration) }
    return try await ShikimoriRESTClient(configuration: configuration).animes(query: query)
  }

  private func isCurrent(_ requestGeneration: Int) -> Bool {
    generation == requestGeneration && !Task.isCancelled
  }

  private func finishPage(_ page: Int) {
    if page == 1 {
      isLoading = false
      reloadTask = nil
    } else {
      isLoadingMore = false
      loadMoreTask = nil
    }
  }

  private func applyPage(_ chunk: [AnimeListItem], page: Int, limit: Int) {
    // Shikimori can repeat titles across pages. SwiftUI needs unique IDs.
    var seen = page == 1 ? Set<Int>() : Set(items.map(\.id))
    let fresh = chunk.filter { seen.insert($0.id).inserted }
    if page == 1 {
      items = fresh
    } else {
      items.append(contentsOf: fresh)
    }

    nextPage = page + 1
    reachedEnd = chunk.count < limit || page >= Constants.maxPages
    NetworkLogStore.shared.logUIEvent("explore_page page=\(page) received=\(chunk.count) new=\(fresh.count)")
  }

  /// Posters are cosmetic: the page is already on screen, so the GraphQL
  /// round-trip (and its 429 retries) must not delay it. Only the current
  /// request generation may splice the enriched copies back in.
  private func enrichPostersIfNeeded(
    _ chunk: [AnimeListItem],
    generation: Int,
    configuration: ShikimoriConfiguration
  ) {
    guard pageLoader == nil else { return }

    // A newer page owns the slot; the old task would keep doing GraphQL work
    // that its generation check is going to throw away anyway.
    posterTask?.cancel()
    posterTask = Task { [weak self] in
      guard let self else { return }
      let enriched = await PosterEnricher.shared.enriched(configuration: configuration, items: chunk)
      guard self.isCurrent(generation) else { return }
      self.replacePosters(enriched)
    }
  }

  private func replacePosters(_ enriched: [AnimeListItem]) {
    let byID = Dictionary(enriched.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    var changed = false
    let updated = items.map { item -> AnimeListItem in
      guard let replacement = byID[item.id], replacement != item else { return item }
      changed = true
      return replacement
    }
    // Reassigning an equal array still invalidates the lazy grid.
    guard changed else { return }
    items = updated
  }
}

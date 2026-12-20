//
//  SearchEntityViewModel.swift
//  MyShikiPlayer
//
//  Debounced, cancellable search for characters, people, manga and ranobe.
//  Anime search stays in ExploreViewModel and keeps its filters/history/suggestions.
//

import Combine
import Foundation

enum SearchMode: String, CaseIterable, Identifiable, Sendable {
  case anime
  case characters
  case people
  case manga
  case ranobe

  var id: String { rawValue }

  var title: String {
    switch self {
    case .anime:      return "Аниме"
    case .characters: return "Персонажи"
    case .people:     return "Люди"
    case .manga:      return "Манга"
    case .ranobe:     return "Ранобэ"
    }
  }

  var prompt: String {
    switch self {
    case .anime:      return ""
    case .characters: return "Введите имя персонажа, чтобы найти его."
    case .people:     return "Введите имя человека, чтобы найти его."
    case .manga:      return "Введите название манги, чтобы найти её."
    case .ranobe:     return "Введите название ранобэ, чтобы найти его."
    }
  }

  var emptyResult: String {
    switch self {
    case .anime:      return "Ничего не найдено"
    case .characters: return "Персонажи не найдены"
    case .people:     return "Люди не найдены"
    case .manga:      return "Манга не найдена"
    case .ranobe:     return "Ранобэ не найдено"
    }
  }

  var searchingStatus: String {
    switch self {
    case .anime:      return "Ищем аниме…"
    case .characters: return "Ищем персонажей…"
    case .people:     return "Ищем людей…"
    case .manga:      return "Ищем мангу…"
    case .ranobe:     return "Ищем ранобэ…"
    }
  }

  var workTypeLabel: String {
    self == .ranobe ? "Ранобэ" : "Манга"
  }
}

enum SearchEntityItem: Equatable, Sendable, Identifiable {
  case person(AnimeRolePersonREST)
  case manga(MangaREST)

  var id: Int {
    switch self {
    case .person(let person): return person.id
    case .manga(let manga):   return manga.id
    }
  }
}

@MainActor
final class SearchEntityViewModel: ObservableObject {
  enum State: Equatable {
    case idle
    case loading
    case loaded
    case failed(String)
  }

  typealias Fetcher = @MainActor (
    SearchMode,
    String,
    ShikimoriConfiguration
  ) async throws -> [SearchEntityItem]

  @Published private(set) var state: State = .idle
  @Published private(set) var items: [SearchEntityItem] = []

  private let session: URLSession
  private let debounce: Duration
  private let sleep: @MainActor (Duration) async throws -> Void
  private let fetcher: Fetcher?
  private var generation = 0

  init(
    session: URLSession = .shared,
    debounce: Duration = .milliseconds(300),
    sleep: @escaping @MainActor (Duration) async throws -> Void = { try await Task.sleep(for: $0) },
    fetcher: Fetcher? = nil
  ) {
    self.session = session
    self.debounce = debounce
    self.sleep = sleep
    self.fetcher = fetcher
  }

  func clear() {
    generation += 1
    items = []
    state = .idle
  }

  func search(
    mode: SearchMode,
    query: String,
    configuration: ShikimoriConfiguration?
  ) async {
    generation += 1
    let requestGeneration = generation
    items = []
    let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
    guard mode != .anime, !trimmed.isEmpty, let configuration else {
      state = .idle
      return
    }
    state = .loading
    do {
      if debounce > .zero {
        try await sleep(debounce)
      }
      try Task.checkCancellation()
      guard requestGeneration == generation, !Task.isCancelled else { return }
      let result = try await fetch(mode: mode, query: trimmed, configuration: configuration)
      guard requestGeneration == generation else { return }
      if Task.isCancelled {
        state = .idle
        return
      }
      var ids = Set<Int>()
      items = result.filter { $0.id > 0 && ids.insert($0.id).inserted }
      state = .loaded
    } catch {
      guard requestGeneration == generation else { return }
      if Task.isCancelled || error is CancellationError {
        state = .idle
        return
      }
      items = []
      state = .failed("Не удалось загрузить результаты поиска.")
    }
  }

  private func fetch(
    mode: SearchMode,
    query: String,
    configuration: ShikimoriConfiguration
  ) async throws -> [SearchEntityItem] {
    if let fetcher {
      return try await fetcher(mode, query, configuration)
    }
    #if DEBUG
    if let fixture = try await SearchFixture.search(mode: mode, query: query) {
      return fixture
    }
    #endif
    let client = ShikimoriRESTClient(configuration: configuration, session: session)
    switch mode {
    case .characters:
      return try await client.searchCharacters(query: query).map { .person($0) }
    case .people:
      return try await client.searchPeople(query: query).map { .person($0) }
    case .manga:
      return try await client.searchManga(query: query).map { .manga($0) }
    case .ranobe:
      return try await client.searchRanobe(query: query).map { .manga($0) }
    case .anime:
      return []
    }
  }
}

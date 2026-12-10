import Combine
import Foundation

@MainActor
final class SearchHistoryStore: ObservableObject {
  private enum Constants {
    static let key = "search.recentQueries.v1"
    static let limit = 8
  }

  @Published private(set) var queries: [String]
  private let defaults: UserDefaults

  init(defaults: UserDefaults = .standard) {
    self.defaults = defaults
    let data = defaults.data(forKey: Constants.key)
    let restored = data.flatMap { try? JSONDecoder().decode([String].self, from: $0) } ?? []
    queries = Array(restored.prefix(Constants.limit))
  }

  func record(_ query: String) {
    let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return }

    let older = queries.filter { $0.caseInsensitiveCompare(trimmed) != .orderedSame }
    queries = [trimmed] + older.prefix(Constants.limit - 1)
    persist()
    NetworkLogStore.shared.logUIEvent("search_history_recorded count=\(queries.count)")
  }

  func remove(_ query: String) {
    queries.removeAll { $0.caseInsensitiveCompare(query) == .orderedSame }
    persist()
  }

  func clear() {
    queries = []
    persist()
  }

  private func persist() {
    guard let data = try? JSONEncoder().encode(queries) else { return }
    defaults.set(data, forKey: Constants.key)
  }
}

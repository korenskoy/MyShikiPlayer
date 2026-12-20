import Foundation
import Observation

protocol ShikicinemaServing {
  func anime365(animeId: Int, episode: Int) async throws -> Anime365Catalog.Episode?
  func length(animeId: Int) async throws -> Int
  func page(animeId: Int, episode: Int, offset: Int) async throws -> ShikicinemaPage
}

extension ShikicinemaClient: ShikicinemaServing {}

@MainActor
@Observable
final class ShikicinemaSelection {
  enum Phase {
    case loading, ready, failed
  }

  struct Group: Hashable {
    let kind: String
    let language: String
    let author: String?
    let anonymousId: Int?

    init(_ entry: ShikicinemaEntry) {
      kind = entry.kind
      language = entry.language
      author = entry.author
      anonymousId = entry.author == nil ? entry.id : nil
    }
  }

  private let animeId: Int
  private let client: ShikicinemaServing
  private(set) var episode: Int
  private var archiveCount: Int?
  private var videoCount = 0
  private(set) var video: Anime365Catalog.Episode?
  private(set) var videoPhase: Phase = .loading
  private(set) var videoRequest = 0
  private(set) var request = 0
  private(set) var phase: Phase = .loading
  private(set) var entries: [ShikicinemaEntry] = []
  private(set) var nextOffset: Int?
  private var attemptedLength = false
  private var hasUnsupported = false
  private var preferred: ShikicinemaPreference?
  @ObservationIgnored private let hostDefaults: UserDefaults
  private(set) var hiddenHosts: Set<String>
  var kind = ""

  var episodeCount: Int? {
    guard let archiveCount else { return videoCount > 0 ? videoCount : nil }
    return max(archiveCount, videoCount)
  }

  init(
    animeId: Int,
    initialEpisode: Int,
    episodeCount: Int?,
    client: ShikicinemaServing,
    preferred: ShikicinemaPreference? = nil,
    defaults: UserDefaults = .standard
  ) {
    self.animeId = animeId
    self.client = client
    self.preferred = preferred
    hostDefaults = defaults
    hiddenHosts = ShikicinemaHostFilter.load(from: defaults)
    let knownCount = episodeCount.flatMap { $0 > 0 ? $0 : nil }
    archiveCount = knownCount
    episode = max(1, min(initialEpisode, knownCount ?? Int.max))
  }

  func isHostHidden(_ host: String) -> Bool {
    hiddenHosts.contains(host.lowercased())
  }

  func setHostHidden(_ host: String, _ hidden: Bool) {
    let normalized = host.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    guard !normalized.isEmpty else { return }
    if hidden {
      guard hiddenHosts.insert(normalized).inserted else { return }
    } else {
      guard hiddenHosts.remove(normalized) != nil else { return }
    }
    ShikicinemaHostFilter.save(hiddenHosts, to: hostDefaults)
  }

  func showAllHosts() {
    guard !hiddenHosts.isEmpty else { return }
    hiddenHosts = []
    ShikicinemaHostFilter.save(hiddenHosts, to: hostDefaults)
  }

  var hostOptions: [String] {
    let current = entries
      .filter { $0.anime365TranslationId == nil }
      .map { $0.host.lowercased() }
      .filter { !$0.isEmpty }
    return Set(current).union(hiddenHosts).sorted()
  }

  var hiddenByHostFilter: Bool {
    let matching = entries.filter {
      $0.anime365TranslationId == nil && (kind.isEmpty || $0.kind == kind)
    }
    return !matching.isEmpty && matching.allSatisfy { isHostHidden($0.host) }
  }

  func selectEpisode(_ number: Int) {
    guard number > 0, number <= (episodeCount ?? Int.max), number != episode else { return }

    episode = number
    video = nil
    retryVideo()
    entries = []
    nextOffset = nil
    hasUnsupported = false
    phase = .loading
    request += 1
  }

  func retryVideo() {
    videoPhase = .loading
    videoRequest += 1
  }

  func loadVideo() async {
    let generation = videoRequest
    do {
      let result = try await client.anime365(animeId: animeId, episode: episode)
      guard generation == videoRequest, !Task.isCancelled else { return }

      video = result
      videoCount = result?.count ?? 0
      videoPhase = .ready
    } catch {
      guard generation == videoRequest, !Task.isCancelled else { return }
      videoPhase = .failed
    }
  }

  func loadMoreOrRetry() {
    guard phase == .failed || (phase == .ready && nextOffset != nil) else { return }

    phase = .loading
    request += 1
  }

  func load() async {
    guard phase == .loading, !Task.isCancelled else { return }

    let generation = request
    if archiveCount == nil, !attemptedLength {
      attemptedLength = true
      let count = try? await client.length(animeId: animeId)
      guard generation == request, !Task.isCancelled else { return }
      archiveCount = count
    }

    guard generation == request, !Task.isCancelled else { return }
    guard episode <= (archiveCount ?? Int.max) else {
      phase = .ready
      return
    }

    do {
      let page = try await client.page(animeId: animeId, episode: episode, offset: nextOffset ?? 0)
      guard generation == request, !Task.isCancelled else { return }

      entries += page.entries
      hasUnsupported = hasUnsupported || page.unsupportedCount > 0
      nextOffset = page.nextOffset
      phase = .ready
    } catch {
      guard generation == request, !Task.isCancelled else { return }
      phase = .failed
    }
  }

  var hasAnime365: Bool {
    video != nil || entries.contains { $0.anime365TranslationId != nil }
  }

  var videoEpisodeMissing: Bool {
    video?.entries.isEmpty == true && !entries.contains { $0.anime365TranslationId != nil }
  }

  var emptyMessage: String {
    if episodeCount == 0 { return "В архиве пока нет серий" }
    if let episodeCount, episode > episodeCount { return "Выберите серию от 1 до \(episodeCount)" }
    if hiddenByHostFilter { return "Все подходящие ссылки на хостинги скрыты." }
    if !entries.isEmpty { return "Нет переводов выбранного вида" }
    return hasUnsupported ? "Нет поддерживаемых ссылок" : "Нет переводов этой серии"
  }

  func open(_ entry: ShikicinemaEntry, using action: (ShikicinemaEntry) -> Bool) -> Bool {
    guard entry.anime365TranslationId != nil || !isHostHidden(entry.host),
          action(entry) else { return false }
    preferred = ShikicinemaPreference(entry)
    return true
  }

  var videoOptions: [ShikicinemaEntry] {
    var seen = Set<Int>()
    return ((video?.entries ?? []) + entries).filter { entry in
      guard let id = entry.anime365TranslationId, seen.insert(id).inserted else { return false }
      return kind.isEmpty || entry.kind == kind
    }
  }

  func defaultVideo(in options: [ShikicinemaEntry], locale: Locale) -> ShikicinemaEntry? {
    if let preferred, let match = options.first(where: preferred.matches) { return match }

    return options.first { $0.language == locale.language.languageCode?.identifier } ?? options.first
  }

  typealias VideoGroup = TranslationGroup<ShikicinemaEntry>

  static func videoGroups(_ options: [ShikicinemaEntry], locale: Locale) -> [VideoGroup] {
    VideoGroup.grouped(options, by: \.language, locale: locale) { lhs, rhs in
      if (lhs.author == nil) != (rhs.author == nil) { return lhs.author != nil }

      let order = lhs.videoLabel.compare(rhs.videoLabel, options: [.caseInsensitive, .numeric], locale: locale)
      return order == .orderedSame ? lhs.id < rhs.id : order == .orderedAscending
    }
  }

  var groups: [(key: Group, value: [ShikicinemaEntry])] {
    var visible = entries.filter {
      $0.anime365TranslationId == nil
        && (kind.isEmpty || $0.kind == kind)
        && !isHostHidden($0.host)
    }

    if let preferred {
      visible.sort { preferred.matches($0) && !preferred.matches($1) }
    }

    let groups = Dictionary(grouping: visible, by: Group.init)
    var seen = Set<Group>()
    return visible.map(Group.init).compactMap { key in
      guard seen.insert(key).inserted, let rows = groups[key] else { return nil }
      return (key, rows)
    }
  }
}

extension ShikicinemaEntry {
  var videoLabel: String {
    let name = author ?? "Автор не указан · №\(id)"
    return [name, kind, edition].compactMap { $0 }.joined(separator: " · ")
  }
}

private enum ShikicinemaHostFilter {
  private static let key = "shikicinema.hiddenHosts"

  static func load(from defaults: UserDefaults) -> Set<String> {
    Set((defaults.stringArray(forKey: key) ?? []).map { $0.lowercased() }.filter { !$0.isEmpty })
  }

  static func save(_ hosts: Set<String>, to defaults: UserDefaults) {
    if hosts.isEmpty {
      defaults.removeObject(forKey: key)
    } else {
      defaults.set(hosts.sorted(), forKey: key)
    }
  }
}

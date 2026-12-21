import Combine
import Foundation
import Observation

/// Per-title catalog shared by the details screen, the player and Shikicinema.
@MainActor
@Observable
final class TranslationCatalog {
  let animeId: Int
  let client: ShikicinemaServing
  let subscription: Anime365Subscription
  @ObservationIgnored private var accessChanges: AnyCancellable?
  private(set) var includesAnime365 = false
  private let userId: Int?
  private let defaults: UserDefaults
  private let studioPicker: StudioPickerVM
  private var preference: TranslationPreference?
  private var picked: TranslationOption?
  private var kodikDefault: Int?
  private var videoOptions: [Int: [TranslationOption]] = [:]
  private var videoNumbers = Set<Int>()
  private var kodikNumbers = Set<Int>()
  private var catalogEpisode = 1
  private(set) var nextEpisode = 1
  private(set) var availability = EpisodeAvailability(isKnown: false, episodes: [])
  private var fallbackCount = 1
  private(set) var availableEpisodes: [Int] = []

  private(set) var title = ""
  private(set) var titleRomaji = ""
  private(set) var kodik: [KodikCatalogEntry] = []
  private(set) var kodikFailed = false
  private(set) var kodikLoading = false
  @ObservationIgnored private var kodikReloader: (@MainActor () async -> KodikCatalogResult)?
  @ObservationIgnored private var kodikRequest = 0
  private(set) var loading = Set<Int>()
  private(set) var failed = Set<Int>()

  init(
    animeId: Int, userId: Int?, client: ShikicinemaServing,
    defaults: UserDefaults = .standard, subscription: Anime365Subscription? = nil
  ) {
    self.animeId = animeId
    self.userId = userId
    self.client = client
    self.defaults = defaults
    studioPicker = StudioPickerVM(defaults: defaults)
    self.subscription = subscription ?? .shared
    preference = TranslationPreference.load(userId: userId, animeId: animeId, defaults: defaults)
    accessChanges = self.subscription.$isActive.removeDuplicates().sink { [weak self] active in
      self?.updateAccess(active)
    }
  }

  private func updateAccess(_ active: Bool) {
    guard includesAnime365 != active else { return }

    includesAnime365 = active
    if !active {
      videoOptions.removeAll()
      videoNumbers.removeAll()
      failed.removeAll()
      loading.removeAll()
    }

    if availability.isKnown { updateEpisodes() }
  }

  private var availablePreference: TranslationPreference? {
    if !includesAnime365 && preference?.provider == .anime365 { return nil }
    return preference
  }

  func setKodikReloader(_ loader: @escaping @MainActor () async -> KodikCatalogResult) {
    kodikReloader = loader
  }

  func update(
    title: String, titleRomaji: String = "", kodik: [KodikCatalogEntry], fallbackCount: Int,
    episode: Int = 1, kodikFailed: Bool = false
  ) {
    catalogEpisode = episode
    self.title = title
    self.titleRomaji = titleRomaji
    self.fallbackCount = fallbackCount
    kodikRequest += 1
    kodikLoading = false
    applyKodik(kodik, failed: kodikFailed)
  }

  private func applyKodik(_ entries: [KodikCatalogEntry], failed: Bool) {
    kodikFailed = failed
    if !failed || !entries.isEmpty { kodik = entries }

    kodikDefault = studioPicker.resolvePreferredTranslationId(
      catalogEntries: kodik, currentlySelected: kodikDefault
    )
    kodikNumbers = kodik.reduce(into: Set<Int>()) { numbers, entry in
      numbers.formUnion(Self.numbers(for: entry))
    }
    updateEpisodes()
  }

  func retryKodik() async {
    guard kodikFailed, !kodikLoading, !Task.isCancelled, let loader = kodikReloader else { return }

    kodikLoading = true
    let generation = kodikRequest
    let result = await loader()
    guard kodikRequest == generation else { return }

    kodikLoading = false
    guard !Task.isCancelled else { return }

    // Keep an automatically selected Anime365 translation when Kodik becomes available.
    if picked == nil, !result.entries.isEmpty, let current = selected(for: nextEpisode), current.provider == .anime365 {
      picked = current
    }

    applyKodik(result.entries, failed: result.failed)
  }

  private func updateEpisodes() {
    var numbers = kodikNumbers.union(videoNumbers)
    for (number, rows) in videoOptions where rows.isEmpty && !kodikNumbers.contains(number) {
      numbers.remove(number)
    }

    availableEpisodes = numbers.sorted()
    updateAvailability(for: catalogEpisode)
  }

  private static func numbers(for entry: KodikCatalogEntry) -> Set<Int> {
    if entry.episodes.isEmpty, entry.fallbackLink != nil { return [1] }
    return Set(entry.episodes.keys.filter { (1...10_000).contains($0) })
  }

  var episodeCount: Int {
    availableEpisodes.last ?? min(10_000, max(1, fallbackCount))
  }

  func load(_ episode: Int) async {
    guard includesAnime365, !Task.isCancelled, episode > 0, videoOptions[episode] == nil else { return }

    loading.insert(episode)
    failed.remove(episode)
    defer { loading.remove(episode) }

    do {
      let result = try await client.anime365(animeId: animeId, episode: episode)
      guard includesAnime365, !Task.isCancelled else { return }

      let rows = result?.entries ?? []
      var seen = Set<Int>()
      videoOptions[episode] = rows.compactMap(TranslationOption.init).filter { seen.insert($0.studioId).inserted }

      if let numbers = result?.numbers {
        videoNumbers = numbers.filter { (1...10_000).contains($0) }
      } else if let count = result?.count, (1...10_000).contains(count) {
        videoNumbers = Set(1...count)
      }
      if !rows.isEmpty { videoNumbers.insert(episode) }
      updateEpisodes()
    } catch {
      if includesAnime365 && !Task.isCancelled { failed.insert(episode) }
    }
  }

  func options(for episode: Int) -> [TranslationOption] {
    var seen = Set<Int>()
    let playable = kodik.filter {
      $0.link(for: episode) != nil && (!$0.episodes.isEmpty || episode == 1) && seen.insert($0.translation.id).inserted
    }
    return playable.map(TranslationOption.init) + (videoOptions[episode] ?? [])
  }

  func selected(for episode: Int) -> TranslationOption? {
    let options = options(for: episode)
    if let picked, let exact = options.first(where: { $0.id == picked.id }) { return exact }
    if let availablePreference { return availablePreference.match(in: options) }

    if let studio = options.first(where: { $0.provider == .kodik && $0.studioId == kodikDefault }) { return studio }
    if let first = options.first(where: { $0.provider == .kodik }) { return first }

    let language = Locale.translationMenu.language.languageCode?.identifier
    return options.first { $0.language == language } ?? options.first
  }

  func choose(_ option: TranslationOption) {
    picked = option
    preference = TranslationPreference(option)
    updateAvailability(for: catalogEpisode)
  }

  func remember(_ option: TranslationOption) {
    choose(option)
    preference?.save(userId: userId, animeId: animeId, defaults: defaults)

    if option.provider == .kodik {
      studioPicker.persistStudioName(forTranslationId: option.studioId, in: kodik)
    }
  }

  func updateAvailability(for episode: Int) {
    catalogEpisode = episode
    let next = min(episode, episodeCount)
    nextEpisode = availableEpisodes.first { $0 >= next } ?? availableEpisodes.first ?? next
    let current = selected(for: nextEpisode)
    let target = availablePreference ?? current.map(TranslationPreference.init)
    var confirmed = Set<Int>()
    var unchecked = Set<Int>()
    if target?.provider == .anime365 {
      unchecked = videoNumbers.subtracting(videoOptions.keys)
      for (number, options) in videoOptions {
        if options.contains(where: { $0.id == picked?.id || $0.id == current?.id }) || target?.match(in: options) != nil {
          confirmed.insert(number)
        }
      }
    } else if let id = target?.studioId, let entry = kodik.first(where: { $0.translation.id == id }) {
      confirmed = Self.numbers(for: entry)
    }

    var alternatives = Set(availableEpisodes)
    alternatives.subtract(confirmed)
    alternatives.subtract(unchecked)

    availability = EpisodeAvailability(
      isKnown: true, episodes: confirmed, unchecked: unchecked, alternatives: alternatives, selection: current
    )
  }
}

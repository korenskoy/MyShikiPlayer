import Foundation
import Observation

/// Each window owns its requests and sheets. The catalog and playback session are shared.
@MainActor
@Observable
final class PlaybackTranslations {
  struct Request: Identifiable {
    let id = UUID()
    let episode: Int
    let option: TranslationOption?
    var afterLogin = false
    var matching: TranslationPreference?
    var generation: Int?
  }

  enum Prompt: Identifiable {
    case alternatives(Int)
    case access(Request)

    var id: String {
      switch self {
      case .alternatives(let episode): return "episode-\(episode)"
      case .access(let request): return request.id.uuidString
      }
    }
  }

  let catalog: TranslationCatalog
  let session: PlaybackSession
  let inPlayer: Bool
  private(set) var request: Request?
  var prompt: Prompt?
  var error: String?
  private(set) var retryRequest: Request?

  init(catalog: TranslationCatalog, session: PlaybackSession, inPlayer: Bool) {
    self.catalog = catalog
    self.session = session
    self.inPlayer = inPlayer
  }

  var switching: Bool { request != nil }
  var options: [TranslationOption] { catalog.options(for: session.currentEpisode) }
  var loading: Bool { catalog.loading.contains(session.currentEpisode) }
  var failed: Bool { catalog.failed.contains(session.currentEpisode) }
  var kodikLoading: Bool { catalog.kodikLoading }
  var kodikFailed: Bool { catalog.kodikFailed }

  var selected: TranslationOption? {
    guard let source = session.selectedSource, let id = source.studioId else { return nil }

    return options.first { $0.provider == source.provider && $0.studioId == id }
      ?? TranslationOption(provider: source.provider, studioId: id, author: source.studioLabel, language: "unknown", kind: "перевод")
  }

  func retry() {
    let episode = session.currentEpisode
    Task { await catalog.load(episode) }
  }

  func retryKodik() {
    Task { await catalog.retryKodik() }
  }

  func select(_ option: TranslationOption) {
    guard selected?.id != option.id else { return }

    request = Request(episode: session.currentEpisode, option: option)
  }

  func watch(_ episode: Int, availability: EpisodeAvailability) {
    guard !switching, availability.canPlay(episode) else { return }

    if availability.hasAlternative(episode) {
      prompt = .alternatives(episode)
      return
    }

    if let selection = availability.selection {
      let options = catalog.options(for: episode)
      let exact = options.first { $0.id == selection.id }
      request = Request(episode: episode, option: exact, matching: TranslationPreference(selection))
    } else {
      request = Request(episode: episode, option: catalog.selected(for: episode))
    }
  }

  func choose(_ option: TranslationOption, episode: Int) {
    prompt = nil
    request = Request(episode: episode, option: option)
  }

  func connected(_ pending: Request) {
    guard case .access(let active) = prompt, active.id == pending.id else { return }

    prompt = nil
    guard pending.generation == session.generation else { return }

    var retry = pending
    retry.afterLogin = true
    request = retry
  }

  func retryPlayback() {
    guard let retryRequest, retryRequest.generation == session.generation else { return }

    request = retryRequest
    self.retryRequest = nil
  }

  func handleEpisodeFailure(_ episode: Int, _ failure: PlayerError) {
    let pending = request ?? Request(episode: episode, option: nil)
    handle(failure, for: pending)
  }

  private func handle(_ failure: PlayerError, for pending: Request) {
    var retry = pending
    retry.generation = session.generation
    retryRequest = nil

    switch failure {
    case .providerAuthFailed("Anime365"):
      catalog.subscription.record(false)
      if pending.afterLogin {
        error = failure.localizedDescription
      } else {
        prompt = .access(retry)
      }
    case .noStreamFound:
      prompt = .alternatives(pending.episode)
    case .sourceUnavailable, .providerTransient, .streamBuildFailed:
      retryRequest = retry
      error = failure.localizedDescription
    default:
      error = failure.localizedDescription
    }
  }

  func run(_ pending: Request, onStarted: () -> Void) async {
    guard request?.id == pending.id else { return }
    defer { if request?.id == pending.id { request = nil } }
    if let generation = pending.generation, generation != session.generation { return }

    let episode = pending.episode
    if inPlayer && pending.option == nil {
      if episode == session.currentEpisode {
        await session.reloadCurrentTranslation()
      } else {
        await session.selectEpisodeAndLoad(episode)
      }

      return
    }

    if pending.option == nil {
      await catalog.load(episode)
      guard !Task.isCancelled, request?.id == pending.id else { return }
    }
    let option: TranslationOption?
    if let matching = pending.matching, pending.option == nil {
      option = matching.match(in: catalog.options(for: episode))
    } else {
      option = pending.option ?? catalog.selected(for: episode)
    }
    guard let option else {
      prompt = .alternatives(episode)
      return
    }

    do {
      if inPlayer && episode == session.currentEpisode {
        try await session.switchTranslation(option)
      } else {
        try await start(episode: episode, option: option)
        if !Task.isCancelled { onStarted() }
      }
    } catch let failure as PlayerError {
      guard !Task.isCancelled, request?.id == pending.id else { return }

      var exact = Request(episode: episode, option: option)
      exact.afterLogin = pending.afterLogin
      handle(failure, for: exact)
    } catch {
      if !Task.isCancelled { self.error = "Не удалось открыть перевод. Повторите попытку." }
    }
  }

  func start(episode: Int, option: TranslationOption) async throws {
    guard !session.isPreparing, episode > 0 else { throw PlayerError.noStreamFound }

    #if DEBUG
    if ShikicinemaFixture.enabled {
      try await ShikicinemaFixture.validate(option)
      return
    }
    #endif

    var episodes = catalog.availableEpisodes
    if !episodes.contains(episode) { episodes.append(episode) }
    guard await session.prepare(
      shikimoriId: catalog.animeId, title: catalog.title, titleRomaji: catalog.titleRomaji,
      episode: episode,
      preferredTranslationId: option.provider == .kodik ? option.studioId : nil,
      availableEpisodes: episodes, translation: option
    ) else { throw session.lastError ?? PlayerError.noStreamFound }

    try Task.checkCancellation()
    session.loadSelectedSource(autoPlay: inPlayer)
  }

  func cancel() {
    request = nil
    prompt = nil
    retryRequest = nil
    error = nil
  }
}

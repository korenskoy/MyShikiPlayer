//
//  Anime365Adapter.swift
//  MyShikiPlayer
//

import Foundation

actor Anime365Adapter: SourceAdapter {
  nonisolated let provider: SourceProvider = .anime365

  private let catalog: Anime365Catalog
  private let shikimoriId: Int
  private let episode: Int
  private let translationId: Int
  private let session: URLSession?
  private let token: () -> String?
  private var selection: Selection?
  private let client: ShikicinemaClient

  init(
    shikimoriId: Int,
    episode: Int,
    translationId: Int,
    session: URLSession? = nil,
    client: ShikicinemaClient? = nil,
    token: @escaping () -> String? = { KodikTokenStore.anime365.load() }
  ) {
    self.shikimoriId = shikimoriId
    self.episode = episode
    self.translationId = translationId
    self.session = session
    self.client = client ?? ShikicinemaClient(session: session)
    catalog = Anime365Catalog(session: session)
    self.token = token
  }

  func resolve(request: SourceResolutionRequest) async throws -> SourceResolutionResult {
    try Task.checkCancellation()
    guard shikimoriId > 0, request.shikimoriId == shikimoriId, request.episode > 0,
          episode > 0, translationId > 0 else { throw PlayerError.noStreamFound }
    guard let token = token(), !token.isEmpty else { throw PlayerError.providerAuthFailed("Anime365") }

    do {
      let translation = try await translation(for: request.episode)
      let client = Anime365PlaybackClient(session: session)
      if request.episode == episode {
        guard try await client.hasSubscription(token: token) else { throw PlayerError.providerAuthFailed("Anime365") }
      }

      try Task.checkCancellation()
      let media = try await client.playback(translationId: translation.id, token: token)
      let subtitle = subtitleTrack(for: translation)
      let label = translation.author.isEmpty ? (translation.title ?? "Anime365") : translation.author
      let streams = media.streams.map {
        SourceStream(
          qualityLabel: "\($0.height)p",
          studioLabel: label,
          studioId: translation.id,
          url: $0.url,
          openingRangeSeconds: nil,
          endingRangeSeconds: nil,
          anime365Subtitle: subtitle
        )
      }

      return SourceResolutionResult(streams: streams)
    } catch let error as PlayerError {
      throw error
    } catch Anime365PlaybackClient.Failure.denied {
      throw PlayerError.providerAuthFailed("Anime365")
    } catch Anime365PlaybackClient.Failure.unavailable {
      throw PlayerError.noStreamFound
    } catch {
      try Task.checkCancellation()
      throw PlayerError.sourceUnavailable("Anime365")
    }
  }

  private enum SelectionKey: CodingKey { case series, episode }

  private struct Selection: Decodable {
    let series: Anime365Series
    let episode: Anime365EpisodeSummary
    let translation: Anime365Translation

    init(from decoder: Decoder) throws {
      let fields = try decoder.container(keyedBy: SelectionKey.self)
      series = try fields.decode(Anime365Series.self, forKey: .series)
      episode = try fields.decode(Anime365EpisodeSummary.self, forKey: .episode)
      translation = try Anime365Translation(from: decoder)
    }
  }

  private func verifiedSelection() async throws -> Selection {
    if let selection { return selection }

    let fields = "id,series,episode,type,typeKind,typeLang,isActive,title,authorsSummary,qualityType"
    let selected: Selection = try await catalog.metadata("translations/\(translationId)?fields=\(fields)")
    guard selected.series.myAnimeListId == shikimoriId, selected.series.id > 0,
          selected.episode.isPlayable, selected.episode.episodeInt == Double(episode),
          selected.translation.isActive == 1, selected.translation.id == translationId else {
      throw PlayerError.noStreamFound
    }

    selection = selected
    return selected
  }

  private func translation(for number: Int) async throws -> Anime365Translation {
    let selected = try await verifiedSelection()
    let first = selected.translation
    if number == episode { return first }

    guard let detail = try await client.anime365(animeId: shikimoriId, episode: number),
          detail.seriesId == selected.series.id, detail.episodeType == selected.episode.episodeType,
          let initial = first.videoEntry.flatMap(TranslationOption.init) else {
      throw PlayerError.noStreamFound
    }

    let compatible = detail.translations.filter { $0.type == first.type && $0.typeLang == first.typeLang }
    let options = compatible.compactMap(\.videoEntry).compactMap(TranslationOption.init)
    guard let selected = TranslationPreference(initial).match(in: options),
          let match = compatible.first(where: { $0.id == selected.studioId && $0.isActive == 1 }) else {
      throw PlayerError.noStreamFound
    }

    return match
  }

  private func subtitleTrack(for translation: Anime365Translation) -> SubtitleTrack? {
    guard translation.typeKind == "sub",
          let ass = Anime365Endpoint.assURL(host: Anime365Catalog.host, translationId: translation.id),
          let vtt = Anime365Endpoint.vttURL(host: Anime365Catalog.host, translationId: translation.id) else { return nil }

    return SubtitleTrack.make(from: SubtitleCandidate(
      translationId: translation.id,
      type: translation.type,
      typeKind: translation.typeKind,
      title: translation.title,
      authorsSummary: translation.authorsSummary,
      assURL: ass,
      vttURL: vtt
    ))
  }
}

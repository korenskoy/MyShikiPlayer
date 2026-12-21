#if DEBUG
import AppKit
import Foundation
import SwiftUI

/// Local UI test with no signed-in user, Kodik episodes or external browser.
final class ShikicinemaFixture {
  static let enabled = ProcessInfo.processInfo.arguments.contains("-shikicinema-ui-test")
  static let hostDefaults = UserDefaults(suiteName: "ShikicinemaUITests.\(UUID().uuidString)")!

  static let quickCatalogPageLoader: ((AnimeListQuery, ShikimoriConfiguration) async throws -> [AnimeListItem])? = {
    guard ProcessInfo.processInfo.arguments.contains("-quick-catalog-ui-test") else { return nil }
    return { query, _ in
      let title: String
      let itemId: Int
      if query.genre == "10" {
        title = "Фильтр по жанру"
        itemId = 301
      } else if query.studio == "20" {
        title = "Фильтр по студии"
        itemId = 302
      } else {
        title = "Без фильтра"
        itemId = 303
      }
      return [AnimeListItem(
        id: itemId, name: title, russian: title, image: nil, url: nil, kind: "tv",
        score: "8.0", status: "released", episodes: 12, episodesAired: 12,
        airedOn: nil, releasedOn: nil
      )]
    }
  }()

  @MainActor static let anime365Access: Anime365Subscription.Access = {
    var saved = ProcessInfo.processInfo.arguments.contains("-anime365-saved") ? "fixture" : nil
    return Anime365Subscription.Access(
      load: { saved },
      save: { token in
        saved = token
        return true
      },
      clear: {
        saved = nil
        return true
      },
      hasSubscription: { _ in ProcessInfo.processInfo.arguments.contains("-anime365-active") }
    )
  }()

  @MainActor static func lightboxImage(for url: URL) -> NSImage? {
    guard ProcessInfo.processInfo.arguments.contains("-screenshots-ui-test") else { return nil }
    let color: NSColor = url.absoluteString.contains("shot1") ? .systemBlue : .systemOrange
    let size = NSSize(width: 640, height: 360)
    return NSImage(size: size, flipped: false) { rect in
      color.setFill()
      rect.fill()
      return true
    }
  }

  @MainActor private static var externalLinksAttempted = false

  @MainActor static func loadExternalLinks(animeId: Int) async throws -> [AnimeExternalLinkREST]? {
    let arguments = ProcessInfo.processInfo.arguments
    guard arguments.contains("-external-links-ui-test") else { return nil }
    if arguments.contains("-external-links-empty-ui-test") { return [] }
    if arguments.contains("-external-links-error-ui-test") {
      throw URLError(.notConnectedToInternet)
    }
    if arguments.contains("-external-links-retry-ui-test"), !externalLinksAttempted {
      externalLinksAttempted = true
      throw URLError(.notConnectedToInternet)
    }
    return [
      AnimeExternalLinkREST(
        id: 1, kind: "wikipedia", url: "https://ru.wikipedia.org/wiki/Offline",
        entryId: animeId, entryType: "Anime"
      ),
      AnimeExternalLinkREST(
        id: 2, kind: "wikipedia", url: "https://en.wikipedia.org/wiki/Offline",
        entryId: animeId, entryType: "Anime"
      ),
      AnimeExternalLinkREST(
        id: 3, kind: "official_site", url: "https://www.example.com/offline",
        entryId: animeId, entryType: "Anime"
      ),
      AnimeExternalLinkREST(
        id: 4, kind: "official_site", url: "https://www.example.com/offline/",
        entryId: animeId, entryType: "Anime"
      ),
    ]
  }

  @MainActor static func loadEpisodeTopics(animeId: Int, episode: Int) async throws -> [EpisodeTopic]? {
    let arguments = ProcessInfo.processInfo.arguments
    if arguments.contains("-episode-discussion-error-ui-test") {
      throw URLError(.notConnectedToInternet)
    }
    if arguments.contains("-episode-discussion-missing-ui-test") { return [] }
    guard arguments.contains("-episode-discussion-ui-test") else { return nil }
    return [
      EpisodeTopic(id: 111, linkedId: animeId + 1, linkedType: "Anime", episode: episode, event: "episode"),
      EpisodeTopic(id: 777, linkedId: animeId, linkedType: "Anime", episode: episode, event: "episode"),
    ]
  }

  @MainActor static func loadRoles(animeId: Int) async throws -> [AnimeRoleREST]? {
    let arguments = ProcessInfo.processInfo.arguments
    if arguments.contains("-roles-error-ui-test") {
      throw URLError(.notConnectedToInternet)
    }
    if arguments.contains("-roles-empty-ui-test") { return [] }
    guard arguments.contains("-roles-ui-test") else {
      return (enabled || LibraryFixture.detailsEnabled) ? [] : nil
    }
    return [
      AnimeRoleREST(
        roles: ["Main"], rolesRussian: ["Главный герой"],
        character: AnimeRolePersonREST(
          id: 501, name: "Naruto Uzumaki", russian: "Наруто Узумаки", image: nil, url: nil
        ),
        person: nil
      ),
      AnimeRoleREST(
        roles: ["Main"], rolesRussian: ["Главный герой"],
        character: AnimeRolePersonREST(
          id: 502, name: "Sasuke Uchiha", russian: "Саске Учиха", image: nil, url: nil
        ),
        person: nil
      ),
      AnimeRoleREST(
        roles: ["Director"], rolesRussian: ["Режиссёр"],
        character: nil,
        person: AnimeRolePersonREST(
          id: 503, name: "Hayato Date", russian: "Хаято Датэ", image: nil, url: nil
        )
      ),
      AnimeRoleREST(
        roles: ["Supporting"], rolesRussian: ["Второстепенный"],
        character: AnimeRolePersonREST(
          id: 504, name: "Sakura Haruno", russian: "Сакура Харуно", image: nil, url: nil
        ),
        person: nil
      ),
    ]
  }

  @MainActor static func validate(_ option: TranslationOption) async throws {
    guard option.provider == .anime365 else { return }
    guard let token = anime365Access.load(), try await anime365Access.hasSubscription(token) else {
      throw PlayerError.providerAuthFailed("Anime365")
    }
  }
}

extension ShikicinemaFixture: AnimeDetailsRepository {
  func cachedSnapshot(id: Int, allowStale: Bool) -> AnimeDetailRepo.Snapshot? { nil }

  private static func detail(id: Int, arguments: [String], grouped: Bool) throws -> AnimeDetail {
    let count = arguments.contains("-long-series") ? 120 : (grouped ? 60 : 3)
    let rate = LibraryFixture.detailsEnabled
      ? #", "userRate":{"id":1,"score":7,"status":"watching","episodes":1,"rewatches":2}"#
      : ""
    let tags = arguments.contains("-quick-catalog-ui-test")
      ? #","genres":[{"id":10,"name":"Action","russian":"Экшен"}],"studios":[{"id":20,"name":"Studio MAPPA"}]"#
      : ""
    let upcoming = arguments.contains("-upcoming-episode-ui-test")
    let status = upcoming ? "ongoing" : "released"
    let totalCount = upcoming ? 5 : count
    let airedCount = upcoming ? 2 : count
    let ongoing = upcoming ? #","ongoing":true"# : ""
    let nextEpisode = upcoming ? #","nextEpisodeAt":"2099-12-25T15:00:00Z""# : ""
    let episodeTopicId = arguments.contains("-episode-discussion-missing-ui-test")
      ? #","topicId":555"# : ""
    let json = """
    {"id":\(id),"name":"Offline","russian":"Тестовый сериал","status":"\(status)",
    "episodes":\(totalCount),"episodesAired":\(airedCount)\(ongoing)\(rate)\(tags)\(nextEpisode)\(episodeTopicId)}
    """
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    return try decoder.decode(AnimeDetail.self, from: Data(json.utf8))
  }

  func snapshot(
    id: Int,
    configuration: ShikimoriConfiguration,
    kodikClient: KodikClient,
    forceRefresh: Bool
  ) async throws -> AnimeDetailRepo.Snapshot {
    let arguments = ProcessInfo.processInfo.arguments
    let grouped = arguments.contains("-grouped-episode-previews")
    let detail = try Self.detail(id: id, arguments: arguments, grouped: grouped)

    let failed = arguments.contains("-kodik-failed")
    let catalog = !failed && arguments.contains("-with-kodik") ? [Self.kodik] : []
    let previews = grouped ? [AnimeVideoREST(
      id: 2, url: nil, imageUrl: Bundle.main.url(forResource: "AppIcon", withExtension: "icns")?.absoluteString,
      playerUrl: nil, name: "02", kind: "episode_preview", hosting: nil
    )] : []
    let fallbackRelated = arguments.contains("-similar-fallback-ui-test")
    let related = arguments.contains("-similar-ui-test") || fallbackRelated ? [Self.relatedItem] : []
    let relatedSource: AnimeDetailRepo.RelatedSource = fallbackRelated ? .genre : .similar
    let relatedFixture = arguments.contains("-related-ui-test")
    let franchiseFixture = arguments.contains("-franchise-ui-test")
    let franchiseItems: [AnimeListItem]
    let franchiseRelations: [Int: String]
    if franchiseFixture {
      franchiseItems = [Self.franchisePart2, Self.franchiseSide, Self.franchisePart3]
      franchiseRelations = [201: "Продолжение", 202: "Ответвление", 203: "Продолжение"]
    } else if relatedFixture {
      franchiseItems = [Self.relatedItem]
      franchiseRelations = [201: "Продолжение"]
    } else {
      franchiseItems = []
      franchiseRelations = [:]
    }

    let relatedManga = relatedFixture || franchiseFixture ? [Self.relatedMangaItem] : []
    let screenshots = arguments.contains("-screenshots-ui-test") ? [
      AnimeScreenshotREST(
        original: "https://fixture.test/shot1-original.png",
        preview: "https://fixture.test/shot1-preview.png"
      ),
      AnimeScreenshotREST(original: nil, preview: "https://fixture.test/shot2-preview.png"),
      AnimeScreenshotREST(
        original: "https://fixture.test/shot3-original.png",
        preview: "https://fixture.test/shot3-preview.png"
      ),
    ] : []

    return AnimeDetailRepo.Snapshot(
      detail: detail, stats: nil, kodikCatalog: catalog, screenshots: screenshots, videos: previews,
      related: related,
      franchiseItems: franchiseItems,
      relatedSource: relatedSource,
      kodikFailed: failed,
      franchiseRelations: franchiseRelations,
      relatedManga: relatedManga
    )
  }

  func loadSnapshot(
    id: Int,
    configuration: ShikimoriConfiguration,
    kodikClient: KodikClient,
    forceRefresh: Bool,
    onPrimary: @escaping (AnimeDetailRepo.Snapshot) -> Void
  ) async throws -> AnimeDetailRepo.Snapshot {
    let full = try await snapshot(
      id: id, configuration: configuration, kodikClient: kodikClient, forceRefresh: forceRefresh
    )
    guard !Task.isCancelled else { return full }
    if ProcessInfo.processInfo.arguments.contains("-details-primary-fast-ui-test") {
      onPrimary(AnimeDetailRepo.Snapshot(
        detail: full.detail, stats: nil, kodikCatalog: full.kodikCatalog,
        screenshots: [], videos: [], related: [], franchiseItems: [],
        kodikFailed: full.kodikFailed
      ))
      try? await Task.sleep(nanoseconds: 3_000_000_000)
    } else {
      onPrimary(full)
    }
    return full
  }

  func reloadKodikCatalog(id: Int, kodikClient: KodikClient) async -> KodikCatalogResult {
    let arguments = ProcessInfo.processInfo.arguments
    let entries = arguments.contains("-kodik-failed") || arguments.contains("-with-kodik") ? [Self.kodik] : []
    return KodikCatalogResult(entries: entries, failed: false)
  }

  private static let kodik = KodikCatalogEntry(
    translation: KodikTranslation(id: 7, title: "Студия", kind: .voice),
    episodes: [1: "one", 3: "three"], fallbackLink: nil
  )

  private static let relatedItem = AnimeListItem(
    id: 201, name: "Similar Offline", russian: "Похожий тайтл", image: nil, url: nil,
    kind: "tv", score: "7.9", status: "released", episodes: 12, episodesAired: 12,
    airedOn: nil, releasedOn: nil
  )

  private static let relatedMangaItem = RelatedMangaItem(
    id: 70, displayTitle: "Манга офлайн",
    relationLabel: "Первоисточник"
  )
}

extension ShikicinemaFixture: ShikicinemaServing {
  func length(animeId: Int) async throws -> Int { 3 }

  func page(animeId: Int, episode: Int, offset: Int) async throws -> ShikicinemaPage {
    if ProcessInfo.processInfo.arguments.contains("-hosts-filter-ui-test") {
      let hosts = ["alpha.example", "beta.example"]
      let entries = hosts.enumerated().compactMap { index, host in
        URL(string: "https://\(host)/videoembed/\(episode)").map {
          ShikicinemaEntry(
            id: episode * 100 + index + 1, url: $0, kind: "озвучка", language: "ru", author: "Студия"
          )
        }
      }
      return ShikicinemaPage(entries: entries, nextOffset: nil, unsupportedCount: 0)
    }
    guard let url = URL(string: "https://ok.ru/videoembed/\(episode)") else { throw URLError(.badURL) }
    let entry = ShikicinemaEntry(id: episode, url: url, kind: "озвучка", language: "ru", author: episode == 1 ? nil : "Студия")

    return ShikicinemaPage(entries: [entry], nextOffset: nil, unsupportedCount: 0)
  }

  func anime365(animeId: Int, episode: Int) async throws -> Anime365Catalog.Episode? {
    let rows = [
      (7, "ru", "Студия"), (9, "ja", "Original"), (10, "en", "Studio B"), (11, "unknown", "Other"),
      (8, "ru", "Дубляж"), (12, "en", "Studio A")
    ]
    let entries = rows.map { id, language, author in
      ShikicinemaEntry(
        id: id, url: URL(string: "https://smotret-anime.org/translations/embed/\(id)")!,
        kind: [7: "субтитры", 9: "оригинал"][id] ?? "озвучка", language: language, author: author
      )
    }

    return Anime365Catalog.Episode(count: 3, entries: episode <= 3 ? entries : [])
  }
}

struct ShikicinemaFixtureHost: View {
  let auth: ShikimoriAuthController
  @State private var openedTopicId: Int?
  @State private var openedTopicTitle: String?
  @State private var openedAnimeId: Int?

  var body: some View {
    AnimeDetailsView(
      auth: auth, configuration: .testing(), shikimoriId: 1,
      repository: ShikicinemaFixture(), onClose: {}, onOpenAnime: { openedAnimeId = $0.id },
      onOpenTopic: { id, title in
        openedTopicId = id
        openedTopicTitle = title
      }
    )
    .overlay(alignment: .bottomLeading) {
      if let openedTopicId {
        Text("\(openedTopicId)|\(openedTopicTitle ?? "")")
          .accessibilityIdentifier("episodeDiscussion.fixtureOpenedTopic")
          .accessibilityLabel("\(openedTopicId)|\(openedTopicTitle ?? "")")
      }
    }
    .overlay(alignment: .bottomTrailing) {
      if let openedAnimeId {
        Text("ANIME \(openedAnimeId)")
          .accessibilityIdentifier("details.fixtureOpenedAnime.\(openedAnimeId)")
      }
    }
  }
}
#endif

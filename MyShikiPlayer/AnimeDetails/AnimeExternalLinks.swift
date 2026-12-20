//
//  AnimeExternalLinks.swift
//  MyShikiPlayer
//
//  Lazily loads a title's external links from Shikimori REST, validates and
//  deduplicates them before any URL can reach the browser.
//

import Combine
import Foundation

struct AnimeExternalLink: Hashable, Sendable {
    let siteName: String
    let domain: String
    let url: URL
}

enum AnimeExternalLinksBuilder {
    static func build(from entries: [AnimeExternalLinkREST], animeId: Int) -> [AnimeExternalLink] {
        var seen = Set<String>()
        var result: [AnimeExternalLink] = []

        for entry in entries {
            guard entry.entryId == animeId, entry.entryType == "Anime",
                  let url = validatedURL(from: entry.url),
                  let domain = url.host?.lowercased() else { continue }
            let key = dedupKey(for: url)
            guard seen.insert(key).inserted else { continue }
            result.append(AnimeExternalLink(
                siteName: siteName(for: entry.kind, host: domain),
                domain: domain,
                url: url
            ))
        }

        return result
    }

    private static func validatedURL(from raw: String?) -> URL? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.contains("\\"),
              var components = URLComponents(string: trimmed),
              let scheme = components.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              components.user == nil,
              components.password == nil,
              let rawHost = components.url?.host?.lowercased(),
              !rawHost.isEmpty else { return nil }
        if let port = components.port {
            let standardPort = scheme == "https" ? 443 : 80
            guard port == standardPort else { return nil }
            components.port = nil
        }
        let host = rawHost.hasSuffix(".") ? String(rawHost.dropLast()) : rawHost
        guard isWebsiteDomain(host) else { return nil }
        components.scheme = scheme
        components.host = host
        return components.url
    }

    private static func dedupKey(for url: URL) -> String {
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            return url.absoluteString
        }
        var path = components.percentEncodedPath
        if path.hasSuffix("/") { path.removeLast() }
        components.percentEncodedPath = path
        return components.string ?? url.absoluteString
    }

    private static func siteName(for kind: String?, host: String) -> String {
        switch kind?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "official_site": return "Официальный сайт"
        case "wikipedia": return "Википедия"
        case "anime_news_network": return "Anime News Network"
        case "myanimelist": return "MyAnimeList"
        case "anime_db": return "AniDB"
        case "world_art": return "World-Art"
        case "kinopoisk": return "Кинопоиск"
        case "kage_project": return "Kage Project"
        case "shiki": return "Shikimori"
        case "twitter": return "Twitter"
        default: return host
        }
    }

    private static func isWebsiteDomain(_ host: String) -> Bool {
        let parts = host.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count > 1, host.utf8.count <= 253, let suffix = parts.last,
              suffix.count >= 2, suffix.first?.isLetter == true,
              !["localhost", "local", "internal", "lan", "home", "arpa"].contains(String(suffix)) else { return false }

        return parts.allSatisfy { part in
            (1...63).contains(part.count) && part.first != "-" && part.last != "-" &&
                part.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }
        }
    }
}

@MainActor
final class AnimeExternalLinksLoader: ObservableObject {
    enum State: Equatable {
        case idle
        case loading
        case loaded
        case failed(String)
    }

    @Published private(set) var state: State = .idle
    @Published private(set) var links: [AnimeExternalLink] = []

    private let session: URLSession
    private var loadedId: Int?
    private var requestGeneration = 0

    init(session: URLSession = .shared) {
        self.session = session
    }

    func load(animeId: Int, configuration: ShikimoriConfiguration) async {
        if loadedId == animeId, state == .loaded { return }
        await perform(animeId: animeId, configuration: configuration)
    }

    func retry(animeId: Int, configuration: ShikimoriConfiguration) async {
        await perform(animeId: animeId, configuration: configuration)
    }

    private func perform(animeId: Int, configuration: ShikimoriConfiguration) async {
        if loadedId != animeId { links = [] }
        loadedId = animeId
        requestGeneration += 1
        let generation = requestGeneration
        state = .loading
        do {
            let entries = try await fetchEntries(animeId: animeId, configuration: configuration)
            guard generation == requestGeneration, loadedId == animeId else { return }
            guard !Task.isCancelled else {
                state = .idle
                loadedId = nil
                return
            }
            links = AnimeExternalLinksBuilder.build(from: entries, animeId: animeId)
            state = .loaded
        } catch {
            guard generation == requestGeneration, loadedId == animeId else { return }
            if Task.isCancelled || error is CancellationError {
                state = .idle
                loadedId = nil
                return
            }
            links = []
            state = .failed("Не удалось загрузить ссылки. Проверьте подключение и попробуйте ещё раз.")
        }
    }

    private func fetchEntries(
        animeId: Int,
        configuration: ShikimoriConfiguration
    ) async throws -> [AnimeExternalLinkREST] {
        #if DEBUG
        if let fixture = try await ShikicinemaFixture.loadExternalLinks(animeId: animeId) {
            return fixture
        }
        #endif
        let client = ShikimoriRESTClient(configuration: configuration, session: session)
        return try await client.animeExternalLinks(id: animeId)
    }
}

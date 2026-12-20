//
//  FilterCatalog.swift
//  MyShikiPlayer
//

import Foundation
import Combine

/// Session-wide cache of Shikimori reference catalogs used by the filter UI.
/// Genres and studios persist independently and survive offline launches.
@MainActor
final class FilterCatalog: ObservableObject {
    @Published private(set) var genres: [Genre] = []
    @Published private(set) var genresV2: [GenreV2] = []
    @Published private(set) var studios: [Studio] = []
    var isLoading: Bool {
        genresState == .loading || genresV2State == .loading || studiosState == .loading
    }
    var genresLoadFailed: Bool { genresState == .failed }
    var genresV2LoadFailed: Bool { genresV2State == .failed }
    var studiosLoadFailed: Bool { studiosState == .failed }

    private enum LoadState {
        case idle
        case loading
        case loaded
        case failed
    }

    private let session: URLSession
    private let genresDiskFilename: String
    private let genresV2DiskFilename: String
    private let studiosDiskFilename: String
    private let genresCache = TTLCache<String, [Genre]>(ttl: 24 * 60 * 60, maxEntries: 16)
    private let genresV2Cache = TTLCache<String, [GenreV2]>(ttl: 24 * 60 * 60, maxEntries: 16)
    private let studiosCache = TTLCache<String, [Studio]>(ttl: 24 * 60 * 60, maxEntries: 16)

    @Published private var genresState: LoadState = .idle
    @Published private var genresV2State: LoadState = .idle
    @Published private var studiosState: LoadState = .idle
    private var genresTask: Task<Void, Never>?
    private var genresV2Task: Task<Void, Never>?
    private var studiosTask: Task<Void, Never>?
    private var activeConfiguration: ShikimoriConfiguration?

    init(
        session: URLSession = .shared,
        genresDiskFilename: String = "filter-catalog-genres.json",
        studiosDiskFilename: String = "filter-catalog-studios.json",
        genresV2DiskFilename: String = "filter-catalog-genres-v2.json"
    ) {
        self.session = session
        self.genresDiskFilename = genresDiskFilename
        self.genresV2DiskFilename = genresV2DiskFilename
        self.studiosDiskFilename = studiosDiskFilename
        _ = DiskBackup.load(into: genresCache, filename: genresDiskFilename)
        _ = DiskBackup.load(into: genresV2Cache, filename: genresV2DiskFilename)
        _ = DiskBackup.load(into: studiosCache, filename: studiosDiskFilename)
    }

    func loadIfNeeded(configuration: ShikimoriConfiguration) {
        let domain = configuration.apiBaseURL.absoluteString
        if activeConfiguration?.apiBaseURL != configuration.apiBaseURL {
            genresTask?.cancel()
            genresV2Task?.cancel()
            studiosTask?.cancel()
            genresState = .idle
            genresV2State = .idle
            studiosState = .idle
            genres = genresCache.getStale(domain) ?? []
            genresV2 = genresV2Cache.getStale(domain) ?? []
            studios = studiosCache.getStale(domain) ?? []
        }

        activeConfiguration = configuration
        let rest = ShikimoriRESTClient(configuration: configuration, session: session)
        let graphql = ShikimoriGraphQLClient(configuration: configuration, session: session)

        if genresState == .idle || genresState == .failed {
            genresState = .loading
            genresTask = Task { [weak self] in
                do {
                    let result = try await rest.genres()
                    guard let self, !Task.isCancelled else { return }

                    genres = Self.curatedGenres(result)
                    genresCache.set(genres, for: domain)
                    DiskBackup.save(cache: genresCache, filename: genresDiskFilename)
                    genresState = .loaded
                } catch {
                    guard !Task.isCancelled else { return }
                    self?.genresState = .failed
                }
            }
        }

        if genresV2State == .idle || genresV2State == .failed {
            genresV2State = .loading
            genresV2Task = Task { [weak self] in
                do {
                    let result = try await graphql.genresV2()
                    guard let self, !Task.isCancelled else { return }

                    let curated = Self.curatedGenresV2(result)
                    guard !curated.isEmpty else {
                        genresV2State = .failed
                        return
                    }
                    genresV2 = curated
                    genresV2Cache.set(genresV2, for: domain)
                    DiskBackup.save(cache: genresV2Cache, filename: genresV2DiskFilename)
                    genresV2State = .loaded
                } catch {
                    guard !Task.isCancelled else { return }
                    self?.genresV2State = .failed
                }
            }
        }

        if studiosState == .idle || studiosState == .failed {
            studiosState = .loading
            studiosTask = Task { [weak self] in
                do {
                    let result = try await rest.studios()
                    guard let self, !Task.isCancelled else { return }

                    studios = Self.deduplicated(result)
                    studiosCache.set(studios, for: domain)
                    DiskBackup.save(cache: studiosCache, filename: studiosDiskFilename)
                    studiosState = .loaded
                } catch {
                    guard !Task.isCancelled else { return }
                    self?.studiosState = .failed
                }
            }
        }
    }

    func retryFailed() {
        guard let activeConfiguration else { return }
        loadIfNeeded(configuration: activeConfiguration)
    }

    private static func curatedGenres(_ loaded: [Genre]) -> [Genre] {
        let animeGenres = deduplicated(loaded.filter { genre in
            guard let type = genre.entryType?.lowercased() else { return true }
            return type == "anime"
        })
        return animeGenres.isEmpty ? deduplicated(loaded) : animeGenres
    }

    private static func curatedGenresV2(_ loaded: [GraphQLGenre]) -> [GenreV2] {
        var seen = Set<String>()
        return loaded.compactMap { item in
            let id = item.id?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard let number = Int(id), number > 0, String(number) == id else { return nil }
            let name = item.name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let russian = item.russian?.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty || !(russian ?? "").isEmpty else { return nil }
            guard seen.insert(id).inserted else { return nil }
            return GenreV2(
                id: id,
                name: name.isEmpty ? (russian ?? "") : name,
                russian: russian,
                kind: item.kind
            )
        }
    }

    private static func deduplicated<Item: Identifiable>(_ items: [Item]) -> [Item] where Item.ID == Int {
        var seen = Set<Int>()
        return items.filter { seen.insert($0.id).inserted }
    }

    #if DEBUG
    static func fixture(genresV2: [GenreV2], genres: [Genre] = []) -> FilterCatalog {
        let catalog = FilterCatalog()
        catalog.genres = genres
        catalog.genresV2 = genresV2
        return catalog
    }
    #endif
}

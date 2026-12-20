//
//  AnimeRolesLoader.swift
//  MyShikiPlayer
//
//  Lazy, deduplicated loader for an anime's cast/staff and per-character
//  voice actors. Roles are fetched once per title; voice actors are cached
//  per character and only requested when expanded.
//

import Combine
import Foundation

@MainActor
final class AnimeRolesLoader: ObservableObject {
    enum State: Equatable {
        case idle
        case loading
        case loaded
        case failed(String)
    }

    enum VoiceActorsState: Equatable {
        case loading
        case loaded([AnimeRolePersonREST])
        case failed(String)
    }

    @Published private(set) var state: State = .idle
    @Published private(set) var entries: [AnimeRoleREST] = []
    @Published private(set) var voiceActors: [Int: VoiceActorsState] = [:]

    private let session: URLSession
    private var activeAnimeId: Int?
    private var requestGeneration = 0
    private var voiceGenerations: [Int: Int] = [:]

    init(session: URLSession = .shared) {
        self.session = session
    }

    var mainCharacters: [AnimeRoleREST] {
        entries.filter(\.isMainCharacter)
    }

    var directors: [AnimeRoleREST] {
        entries.filter(\.isDirector)
    }

    func entries(matching query: String) -> [AnimeRoleREST] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return entries }
        let tokens = trimmed.split(whereSeparator: \.isWhitespace).map(String.init)
        return entries.filter { entry in
            let fields = [
                entry.character?.russian,
                entry.character?.name,
                entry.person?.russian,
                entry.person?.name,
            ].compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            return tokens.allSatisfy { token in
                fields.contains { $0.localizedCaseInsensitiveContains(token) }
            }
        }
    }

    func load(animeId: Int, configuration: ShikimoriConfiguration) async {
        if activeAnimeId == animeId, state == .loaded || state == .loading { return }
        await performLoad(animeId: animeId, configuration: configuration)
    }

    func retry(animeId: Int, configuration: ShikimoriConfiguration) async {
        await performLoad(animeId: animeId, configuration: configuration)
    }

    private func performLoad(animeId: Int, configuration: ShikimoriConfiguration) async {
        activeAnimeId = animeId
        requestGeneration += 1
        let generation = requestGeneration
        state = .loading
        entries = []
        voiceActors = [:]
        voiceGenerations = [:]
        do {
            let raw = try await fetchRoles(animeId: animeId, configuration: configuration)
            guard generation == requestGeneration, activeAnimeId == animeId else { return }
            if Task.isCancelled {
                state = .idle
                activeAnimeId = nil
                return
            }
            entries = Self.normalized(raw)
            state = .loaded
        } catch {
            guard generation == requestGeneration, activeAnimeId == animeId else { return }
            if Task.isCancelled || error is CancellationError {
                state = .idle
                activeAnimeId = nil
                return
            }
            entries = []
            state = .failed("Не удалось загрузить героев и команду. Проверьте подключение и попробуйте ещё раз.")
        }
    }

    func loadVoiceActors(characterId: Int, configuration: ShikimoriConfiguration) async {
        guard characterId > 0 else { return }
        if let existing = voiceActors[characterId] {
            if case .loaded = existing { return }
            if case .loading = existing { return }
        }
        let rolesGeneration = requestGeneration
        voiceGenerations[characterId, default: 0] += 1
        let generation = voiceGenerations[characterId] ?? 0
        voiceActors[characterId] = .loading
        do {
            let character = try await fetchCharacter(characterId: characterId, configuration: configuration)
            guard rolesGeneration == requestGeneration,
                  voiceGenerations[characterId] == generation else { return }
            if Task.isCancelled {
                voiceActors[characterId] = nil
                return
            }
            voiceActors[characterId] = .loaded(character.seyu ?? [])
        } catch {
            guard rolesGeneration == requestGeneration,
                  voiceGenerations[characterId] == generation else { return }
            if Task.isCancelled || error is CancellationError {
                voiceActors[characterId] = nil
                return
            }
            voiceActors[characterId] = .failed("Не удалось загрузить актёров озвучки. Попробуйте ещё раз.")
        }
    }

    private func fetchRoles(
        animeId: Int,
        configuration: ShikimoriConfiguration
    ) async throws -> [AnimeRoleREST] {
        #if DEBUG
        if let fixture = try await ShikicinemaFixture.loadRoles(animeId: animeId) {
            return fixture
        }
        #endif
        let client = ShikimoriRESTClient(configuration: configuration, session: session)
        return try await client.animeRoles(id: animeId)
    }

    private func fetchCharacter(
        characterId: Int,
        configuration: ShikimoriConfiguration
    ) async throws -> AnimeCharacterREST {
        #if DEBUG
        if let fixture = try await ShikicinemaFixture.loadCharacter(characterId: characterId) {
            return fixture
        }
        #endif
        let client = ShikimoriRESTClient(configuration: configuration, session: session)
        return try await client.character(id: characterId)
    }

    private static func normalized(_ raw: [AnimeRoleREST]) -> [AnimeRoleREST] {
        var seen = Set<String>()
        var result: [AnimeRoleREST] = []
        for entry in raw {
            guard let key = entry.identityKey, seen.insert(key).inserted else { continue }
            result.append(entry)
        }
        return result
    }
}

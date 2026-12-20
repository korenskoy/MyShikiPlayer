//
//  ShikimoriEntityLoader.swift
//  MyShikiPlayer
//
//  Shared loader for character/person cards. Reused by the roles section,
//  comment entity links and future search.
//

import Combine
import Foundation

@MainActor
final class ShikimoriEntityLoader: ObservableObject {
    enum State: Equatable {
        case idle
        case loading
        case loaded
        case failed(String)
    }

    @Published private(set) var state: State = .idle
    @Published private(set) var character: AnimeCharacterREST?
    @Published private(set) var person: AnimePersonREST?

    private let session: URLSession
    private var activeRoute: ShikimoriEntityRoute?
    private var requestGeneration = 0

    init(session: URLSession = .shared) {
        self.session = session
    }

    func load(route: ShikimoriEntityRoute, configuration: ShikimoriConfiguration) async {
        if activeRoute == route, state == .loaded || state == .loading { return }
        await performLoad(route: route, configuration: configuration)
    }

    func retry(route: ShikimoriEntityRoute, configuration: ShikimoriConfiguration) async {
        await performLoad(route: route, configuration: configuration)
    }

    private func performLoad(route: ShikimoriEntityRoute, configuration: ShikimoriConfiguration) async {
        activeRoute = route
        requestGeneration += 1
        let generation = requestGeneration
        character = nil
        person = nil
        guard route.entityId > 0 else {
            state = .failed("Недоступный идентификатор.")
            return
        }
        state = .loading
        do {
            switch route {
            case .character(let id):
                let value = try await fetchCharacter(characterId: id, configuration: configuration)
                guard generation == requestGeneration, activeRoute == route else { return }
                if Task.isCancelled {
                    state = .idle
                    activeRoute = nil
                    return
                }
                guard value.id == id else { throw URLError(.badServerResponse) }
                character = value
            case .person(let id):
                let value = try await fetchPerson(personId: id, configuration: configuration)
                guard generation == requestGeneration, activeRoute == route else { return }
                if Task.isCancelled {
                    state = .idle
                    activeRoute = nil
                    return
                }
                guard value.id == id else { throw URLError(.badServerResponse) }
                person = value
            }
            state = .loaded
        } catch {
            guard generation == requestGeneration, activeRoute == route else { return }
            if Task.isCancelled || error is CancellationError {
                state = .idle
                activeRoute = nil
                return
            }
            character = nil
            person = nil
            state = .failed("Не удалось загрузить данные.")
        }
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

    private func fetchPerson(
        personId: Int,
        configuration: ShikimoriConfiguration
    ) async throws -> AnimePersonREST {
        #if DEBUG
        if let fixture = try await ShikicinemaFixture.loadPerson(personId: personId) {
            return fixture
        }
        #endif
        let client = ShikimoriRESTClient(configuration: configuration, session: session)
        return try await client.person(id: personId)
    }
}

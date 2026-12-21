//
//  ShikimoriEntitySheet.swift
//  MyShikiPlayer
//
//  Reusable character/person sheet with a native NavigationStack back stack.
//  Opened from anime roles, comment entity links and future search.
//

import SwiftUI

enum ShikimoriEntityRoute: Hashable, Identifiable, Sendable {
    case character(id: Int)
    case person(id: Int)

    var id: String {
        switch self {
        case .character(let id): return "character-\(id)"
        case .person(let id):    return "person-\(id)"
        }
    }

    var entityId: Int {
        switch self {
        case .character(let id), .person(let id): return id
        }
    }

    var webPath: String? {
        guard entityId > 0 else { return nil }
        switch self {
        case .character(let id): return "/characters/\(id)"
        case .person(let id):    return "/people/\(id)"
        }
    }

    func webURL(configuration: ShikimoriConfiguration) -> URL? {
        guard let webPath else { return nil }
        return ShikimoriURL.web(path: webPath, configuration: configuration)
    }
}

struct ShikimoriEntityPresentation: Identifiable {
    let route: ShikimoriEntityRoute
    let seed: AnimeRolePersonREST?
    var id: String { route.id }
}

struct ShikimoriEntitySheet: View {
    @Environment(\.appTheme) private var theme
    let route: ShikimoriEntityRoute
    let initialSeed: AnimeRolePersonREST?
    let configuration: ShikimoriConfiguration
    let onOpenAnime: (AnimeListItem) -> Void
    let onClose: () -> Void

    @State private var path: [ShikimoriEntityRoute] = []
    @State private var seeds: [ShikimoriEntityRoute: AnimeRolePersonREST] = [:]

    var body: some View {
        NavigationStack(path: $path) {
            ShikimoriEntityDetailView(
                route: route,
                seed: initialSeed,
                configuration: configuration,
                onOpenAnime: onOpenAnime,
                onOpenEntity: { next, seed in openEntity(next, seed: seed) }
            )
            .navigationDestination(for: ShikimoriEntityRoute.self) { destination in
                ShikimoriEntityDetailView(
                    route: destination,
                    seed: seeds[destination],
                    configuration: configuration,
                    onOpenAnime: onOpenAnime,
                    onOpenEntity: { next, seed in openEntity(next, seed: seed) }
                )
            }
        }
        .safeAreaInset(edge: .bottom, alignment: .trailing, spacing: 0) {
            DSButton("Закрыть", variant: .secondary, size: .small, action: onClose)
                .keyboardShortcut(.cancelAction)
                .accessibilityIdentifier("entitySheet.close")
                .padding(16)
        }
        .frame(minWidth: 660, minHeight: 540)
        .background(theme.bg)
    }

    private func openEntity(_ next: ShikimoriEntityRoute, seed: AnimeRolePersonREST?) {
        guard next.entityId > 0 else { return }

        if next == route {
            path.removeAll()
            return
        }

        if let index = path.firstIndex(of: next) {
            path.removeSubrange((index + 1)...)
            return
        }

        if let seed { seeds[next] = seed }
        path.append(next)
    }
}

struct ShikimoriEntityDetailView: View {
    @Environment(\.appTheme) private var theme
    @Environment(\.openURL) private var openURL
    @StateObject private var loader = ShikimoriEntityLoader()

    let route: ShikimoriEntityRoute
    let seed: AnimeRolePersonREST?
    let configuration: ShikimoriConfiguration
    let onOpenAnime: (AnimeListItem) -> Void
    let onOpenEntity: (ShikimoriEntityRoute, AnimeRolePersonREST?) -> Void

    var body: some View {
        List {
            headerSection
            stateSection
        }
        .listStyle(.inset)
        .navigationTitle(headerName)
        .task(id: route) {
            await loader.load(route: route, configuration: configuration)
        }
    }

    private var headerPerson: AnimeRolePersonREST? {
        if let character = loader.character {
            return AnimeRolePersonREST(
                id: character.id ?? route.entityId,
                name: character.name ?? seed?.name ?? "",
                russian: character.russian ?? seed?.russian,
                image: character.image ?? seed?.image,
                url: character.url ?? seed?.url
            )
        }
        if let person = loader.person {
            return AnimeRolePersonREST(
                id: person.id,
                name: person.name,
                russian: person.russian,
                image: person.image,
                url: person.url
            )
        }
        return seed
    }

    private var headerName: String {
        if let person = headerPerson, !person.displayName.isEmpty { return person.displayName }
        if case .character = route { return "Персонаж" }
        return "Человек"
    }

    private var headerSection: some View {
        Section {
            HStack(alignment: .center, spacing: 14) {
                if let person = headerPerson {
                    AnimeRoleAvatar(person: person, size: 56)
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(headerName)
                        .font(.dsTitle(20, weight: .bold))
                        .foregroundStyle(theme.fg)
                        .accessibilityIdentifier("entitySheet.title")
                    if let person = headerPerson, person.name != person.displayName, !person.name.isEmpty {
                        Text(person.name)
                            .font(.dsMono(11))
                            .foregroundStyle(theme.fg3)
                    }
                }
                Spacer(minLength: 8)
                if let url = route.webURL(configuration: configuration) {
                    Button {
                        openURL(url)
                    } label: {
                        Label("Shikimori", systemImage: "safari")
                            .font(.dsBody(12, weight: .semibold))
                            .foregroundStyle(theme.accent)
                    }
                    .buttonStyle(.plain)
                    .help("Открыть страницу на Shikimori")
                    .accessibilityIdentifier("entitySheet.web")
                }
            }
            .padding(.vertical, 4)
        }
    }

    @ViewBuilder
    private var stateSection: some View {
        switch loader.state {
        case .idle, .loading:
            Section {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Загружаем данные…")
                        .font(.dsBody(12))
                        .foregroundStyle(theme.fg3)
                }
                .accessibilityIdentifier("entitySheet.loading")
            }
        case .failed(let message):
            Section {
                VStack(alignment: .leading, spacing: 10) {
                    Text(message)
                        .font(.dsBody(12))
                        .foregroundStyle(theme.fg3)
                    Button("Повторить") {
                        Task { await loader.retry(route: route, configuration: configuration) }
                    }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("entitySheet.retry")
                }
                .accessibilityIdentifier("entitySheet.error")
            }
        case .loaded:
            switch route {
            case .character:
                if let character = loader.character {
                    characterSections(character)
                } else {
                    emptySection
                }
            case .person:
                if let person = loader.person {
                    personSections(person)
                } else {
                    emptySection
                }
            }
        }
    }

    private var emptySection: some View {
        Section {
            Text("Нет данных.")
                .font(.dsBody(12))
                .foregroundStyle(theme.fg3)
                .accessibilityIdentifier("entitySheet.empty")
        }
    }

    @ViewBuilder
    private func characterSections(_ character: AnimeCharacterREST) -> some View {
        let works = character.animes ?? []
        Section("Работы") {
            if works.isEmpty {
                Text("Работы не указаны.")
                    .font(.dsBody(12))
                    .foregroundStyle(theme.fg3)
                    .accessibilityIdentifier("entitySheet.works.empty")
            } else {
                ForEach(Array(works.enumerated()), id: \.offset) { _, item in
                    EntityAnimeRow(item: item, role: nil) { onOpenAnime(item) }
                }
            }
        }
        let actors = character.seyu ?? []
        Section("Актёры озвучки") {
            if actors.isEmpty {
                Text("Актёры озвучки не указаны.")
                    .font(.dsBody(12))
                    .foregroundStyle(theme.fg3)
                    .accessibilityIdentifier("entitySheet.actors.empty")
            } else {
                ForEach(actors, id: \.id) { actor in
                    let actorRoute = ShikimoriEntityRoute.person(id: actor.id)
                    EntityPersonRow(
                        seed: actor,
                        title: actor.displayName,
                        subtitle: actor.name != actor.displayName ? actor.name : nil,
                        identifier: "entitySheet.open.person.\(actor.id)"
                    ) {
                        onOpenEntity(actorRoute, actor)
                    }
                    .id(actorRoute)
                }
            }
        }
    }

    @ViewBuilder
    private func personSections(_ person: AnimePersonREST) -> some View {
        let roles = person.roles ?? []
        Section("Роли") {
            if roles.isEmpty {
                Text("Роли не указаны.")
                    .font(.dsBody(12))
                    .foregroundStyle(theme.fg3)
                    .accessibilityIdentifier("entitySheet.roles.empty")
            } else {
                ForEach(Array(roles.enumerated()), id: \.offset) { _, role in
                    VStack(alignment: .leading, spacing: 6) {
                        let characters = role.characters ?? []
                        let animes = role.animes ?? []
                        if characters.isEmpty && animes.isEmpty {
                            Text("—")
                                .font(.dsBody(12))
                                .foregroundStyle(theme.fg3)
                        }
                        ForEach(Array(characters.enumerated()), id: \.offset) { _, character in
                            EntityPersonRow(
                                seed: character,
                                title: character.displayName,
                                subtitle: character.name != character.displayName ? character.name : nil,
                                identifier: "entitySheet.open.character.\(character.id)"
                            ) {
                                onOpenEntity(.character(id: character.id), character)
                            }
                        }
                        ForEach(Array(animes.enumerated()), id: \.offset) { _, anime in
                            EntityAnimeRow(item: anime, role: nil) { onOpenAnime(anime) }
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        }
        worksSection(person)
    }

    @ViewBuilder
    private func worksSection(_ person: AnimePersonREST) -> some View {
        let works = person.works ?? []
        Section("Работы") {
            if works.isEmpty {
                Text("Работы не указаны.")
                    .font(.dsBody(12))
                    .foregroundStyle(theme.fg3)
                    .accessibilityIdentifier("entitySheet.works.empty")
            } else {
                ForEach(Array(works.enumerated()), id: \.offset) { _, work in
                    if let anime = work.anime {
                        EntityAnimeRow(item: anime, role: work.role) { onOpenAnime(anime) }
                    } else if let manga = work.manga, let title = manga.displayTitle {
                        EntityMangaRow(manga: manga, title: title, role: work.role, configuration: configuration)
                    }
                }
            }
        }
    }
}

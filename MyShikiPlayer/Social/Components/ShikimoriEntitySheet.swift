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
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Закрыть") { onClose() }
                        .accessibilityIdentifier("entitySheet.close")
                }
            }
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
                ForEach(Array(actors.enumerated()), id: \.offset) { _, actor in
                    EntityPersonRow(
                        seed: actor,
                        title: actor.displayName,
                        subtitle: actor.name != actor.displayName ? actor.name : nil,
                        identifier: "entitySheet.open.person.\(actor.id)"
                    ) {
                        onOpenEntity(.person(id: actor.id), actor)
                    }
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

private struct EntityAnimeRow: View {
    @Environment(\.appTheme) private var theme
    @AppStorage(SettingsKeys.titleLanguage) private var language: TitleLanguage = .russian
    let item: AnimeListItem
    let role: String?
    let onOpen: () -> Void

    var body: some View {
        Button(action: onOpen) {
            HStack(spacing: 10) {
                Image(systemName: "play.rectangle")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(theme.accent)
                    .frame(width: 24)
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.displayTitle(for: language))
                        .font(.dsBody(13, weight: .semibold))
                        .foregroundStyle(theme.fg)
                    if let role, !role.isEmpty {
                        Text(role)
                            .font(.dsMono(10))
                            .foregroundStyle(theme.fg3)
                    }
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.right")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(theme.fg3)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("entitySheet.anime.\(item.id)")
    }
}

private struct EntityPersonRow: View {
    @Environment(\.appTheme) private var theme
    let seed: AnimeRolePersonREST
    let title: String
    let subtitle: String?
    let identifier: String
    let onOpen: () -> Void

    var body: some View {
        Button(action: onOpen) {
            HStack(spacing: 10) {
                AnimeRoleAvatar(person: seed, size: 32)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.dsBody(13, weight: .semibold))
                        .foregroundStyle(theme.fg)
                    if let subtitle, !subtitle.isEmpty {
                        Text(subtitle)
                            .font(.dsMono(10))
                            .foregroundStyle(theme.fg3)
                    }
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.right")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(theme.fg3)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(identifier)
    }
}

private struct EntityMangaRow: View {
    @Environment(\.appTheme) private var theme
    let manga: AnimePersonWorkMangaREST
    let title: String
    let role: String?
    let configuration: ShikimoriConfiguration

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "book.closed")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(theme.fg2)
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                if let id = manga.id, id > 0,
                   let url = manga.publicURL(configuration: configuration) {
                    Link(destination: url) {
                        Text(title)
                            .font(.dsBody(13, weight: .semibold))
                            .foregroundStyle(theme.fg)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("entitySheet.manga.\(id)")
                } else {
                    Text(title)
                        .font(.dsBody(13, weight: .semibold))
                        .foregroundStyle(theme.fg)
                }
                let subtitle = [manga.typeLabel, role ?? ""]
                    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .filter { !$0.isEmpty }
                    .joined(separator: " · ")
                if !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.dsMono(10))
                        .foregroundStyle(theme.fg3)
                }
            }
            Spacer(minLength: 8)
        }
    }
}

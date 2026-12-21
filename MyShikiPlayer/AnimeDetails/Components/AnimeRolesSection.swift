//
//  AnimeRolesSection.swift
//  MyShikiPlayer
//
//  Lazy cast/staff section for the anime card. Main characters and director
//  stay in the compact block; the full list opens in a searchable sheet.
//

import SwiftUI

struct AnimeRolesSection: View {
    @Environment(\.appTheme) private var theme
    let animeId: Int
    let configuration: ShikimoriConfiguration
    let onOpenAnime: (AnimeListItem) -> Void
    @StateObject private var loader = AnimeRolesLoader()
    @State private var showingAll = false
    @State private var hasAppeared = false
    @State private var entityPresentation: ShikimoriEntityPresentation?

    var body: some View {
        content
            .onScrollVisibilityChange(threshold: 0.01) { visible in
                if visible { hasAppeared = true }
            }
            .task(id: hasAppeared) {
                guard hasAppeared else { return }
                await loader.load(animeId: animeId, configuration: configuration)
            }
            .sheet(isPresented: $showingAll) {
                AnimeRolesListSheet(
                    loader: loader,
                    configuration: configuration,
                    onOpenAnime: { item in
                        showingAll = false
                        onOpenAnime(item)
                    }
                )
                .appTheme(theme)
            }
            .sheet(item: $entityPresentation) { presentation in
                ShikimoriEntitySheet(
                    route: presentation.route,
                    initialSeed: presentation.seed,
                    configuration: configuration,
                    onOpenAnime: { item in
                        entityPresentation = nil
                        onOpenAnime(item)
                    },
                    onClose: { entityPresentation = nil }
                )
                .appTheme(theme)
            }
    }

    @ViewBuilder
    private var content: some View {
        switch loader.state {
        case .idle, .loading:
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Загружаем героев и команду…")
                    .font(.dsBody(12))
                    .foregroundStyle(theme.fg3)
            }
            .padding(.vertical, 8)
            .accessibilityIdentifier("details.roles.loading")
        case .failed(let message):
            VStack(alignment: .leading, spacing: 10) {
                Text(message)
                    .font(.dsBody(12))
                    .foregroundStyle(theme.fg3)
                Button("Повторить") {
                    Task { await loader.retry(animeId: animeId, configuration: configuration) }
                }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("details.roles.retry")
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(theme.card)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(theme.line, lineWidth: 1)
            )
            .accessibilityIdentifier("details.roles.error")
        case .loaded:
            if loader.entries.isEmpty {
                Text("Информации о героях и команде пока нет.")
                    .font(.dsBody(12))
                    .foregroundStyle(theme.fg3)
                    .padding(.vertical, 8)
                    .accessibilityIdentifier("details.roles.empty")
            } else {
                shortContent
            }
        }
    }

    private var shortContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            if !loader.mainCharacters.isEmpty {
                Text("ГЛАВНЫЕ ГЕРОИ")
                    .font(.dsMono(10, weight: .semibold))
                    .tracking(1.2)
                    .foregroundStyle(theme.fg3)
                FlowLayout(spacing: 10, runSpacing: 10) {
                    ForEach(loader.mainCharacters.prefix(6), id: \.stableID) { role in
                        if let character = role.character {
                            AnimeRoleButton(person: character) {
                                entityPresentation = ShikimoriEntityPresentation(
                                    route: .character(id: character.id), seed: character
                                )
                            }
                            .accessibilityIdentifier("details.roles.open.character.\(character.id)")
                        }
                    }
                }
            }
            if !loader.directors.isEmpty {
                Text("РЕЖИССЁР")
                    .font(.dsMono(10, weight: .semibold))
                    .tracking(1.2)
                    .foregroundStyle(theme.fg3)
                FlowLayout(spacing: 10, runSpacing: 10) {
                    ForEach(loader.directors, id: \.stableID) { role in
                        if let person = role.person {
                            AnimeRoleButton(person: person) {
                                entityPresentation = ShikimoriEntityPresentation(
                                    route: .person(id: person.id), seed: person
                                )
                            }
                            .accessibilityIdentifier("details.roles.open.person.\(person.id)")
                        }
                    }
                }
            }
            if loader.mainCharacters.isEmpty && loader.directors.isEmpty {
                Text("Основные роли не указаны.")
                    .font(.dsBody(12))
                    .foregroundStyle(theme.fg3)
            }
            Button {
                showingAll = true
            } label: {
                HStack(spacing: 6) {
                    Text("Все роли и команда (\(loader.entries.count))")
                        .font(.dsMono(11, weight: .semibold))
                        .tracking(0.6)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .semibold))
                }
                .foregroundStyle(theme.accent)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(theme.chipBg)
                )
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("details.roles.all")
        }
    }
}

struct AnimeRoleButton: View {
    @Environment(\.appTheme) private var theme
    let person: AnimeRolePersonREST
    let action: () -> Void

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        Button(action: action) {
            HStack(spacing: 8) {
                AnimeRoleAvatar(person: person, size: 32)
                VStack(alignment: .leading, spacing: 1) {
                    Text(person.displayName)
                        .font(.dsBody(12, weight: .semibold))
                        .foregroundStyle(theme.fg)
                    if !person.name.isEmpty, person.name != person.displayName {
                        Text(person.name)
                            .font(.dsMono(10))
                            .foregroundStyle(theme.fg3)
                    }
                }
                .lineLimit(1)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(theme.chipBg, in: shape)
            .overlay(shape.stroke(theme.line, lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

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
    @StateObject private var loader = AnimeRolesLoader()
    @State private var showingAll = false
    @State private var hasAppeared = false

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
                AnimeRolesListSheet(loader: loader, configuration: configuration)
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
                        if let person = role.displayPerson {
                            HStack(spacing: 8) {
                                AnimeRoleAvatar(person: person, size: 32)
                                Text(role.displayName)
                                    .font(.dsBody(12, weight: .semibold))
                                    .foregroundStyle(theme.fg)
                                    .lineLimit(1)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(theme.chipBg)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .stroke(theme.line, lineWidth: 1)
                            )
                        }
                    }
                }
            }
            if !loader.directors.isEmpty {
                Text("РЕЖИССЁР")
                    .font(.dsMono(10, weight: .semibold))
                    .tracking(1.2)
                    .foregroundStyle(theme.fg3)
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(loader.directors, id: \.stableID) { role in
                        if let person = role.person {
                            HStack(spacing: 8) {
                                AnimeRoleAvatar(person: person, size: 28)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(role.displayName)
                                        .font(.dsBody(12, weight: .semibold))
                                        .foregroundStyle(theme.fg)
                                    if !role.originalName.isEmpty, role.originalName != role.displayName {
                                        Text(role.originalName)
                                            .font(.dsMono(10))
                                            .foregroundStyle(theme.fg3)
                                    }
                                }
                            }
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

struct AnimeRolesListSheet: View {
    @Environment(\.appTheme) private var theme
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var loader: AnimeRolesLoader
    let configuration: ShikimoriConfiguration
    @State private var query = ""
    @State private var expanded: Set<Int> = []

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center) {
                Text("Герои и команда")
                    .font(.dsTitle(20, weight: .bold))
                    .foregroundStyle(theme.fg)
                Spacer()
                Button("Закрыть") { dismiss() }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("details.roles.close")
            }
            .padding(.horizontal, 20)
            .padding(.top, 18)
            .padding(.bottom, 12)

            TextField("Поиск по русскому или оригинальному имени", text: $query)
                .textFieldStyle(.roundedBorder)
                .accessibilityIdentifier("details.roles.search")
                .padding(.horizontal, 20)
                .padding(.bottom, 12)

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
                    let items = loader.entries(matching: query)
                    if items.isEmpty {
                        Text("Ничего не найдено.")
                            .font(.dsBody(12))
                            .foregroundStyle(theme.fg3)
                            .padding(.vertical, 20)
                            .accessibilityIdentifier("details.roles.search.empty")
                    } else {
                        ForEach(items, id: \.stableID) { entry in
                            roleRow(entry)
                        }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 20)
            }
        }
        .frame(minWidth: 620, minHeight: 520)
        .background(theme.bg)
    }

    private func roleRow(_ entry: AnimeRoleREST) -> some View {
        let characterId = entry.character?.id
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 10) {
                if let person = entry.displayPerson {
                    AnimeRoleAvatar(person: person, size: 36)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.displayName)
                        .font(.dsBody(13, weight: .semibold))
                        .foregroundStyle(theme.fg)
                    if !entry.originalName.isEmpty, entry.originalName != entry.displayName {
                        Text(entry.originalName)
                            .font(.dsMono(10))
                            .foregroundStyle(theme.fg3)
                    }
                    if !entry.roleLabelsText.isEmpty {
                        Text(entry.roleLabelsText)
                            .font(.dsMono(10))
                            .foregroundStyle(theme.accent)
                    }
                }
                Spacer(minLength: 8)
                if let characterId, characterId > 0 {
                    Button {
                        toggleCharacter(characterId)
                    } label: {
                        Image(systemName: expanded.contains(characterId) ? "chevron.down" : "chevron.right")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(theme.fg2)
                            .frame(width: 26, height: 26)
                            .background(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(theme.chipBg)
                            )
                    }
                    .buttonStyle(.plain)
                    .help(expanded.contains(characterId) ? "Скрыть актёров озвучки" : "Показать актёров озвучки")
                    .accessibilityLabel(
                        expanded.contains(characterId) ? "Скрыть актёров озвучки" : "Показать актёров озвучки"
                    )
                    .accessibilityIdentifier("details.roles.expand.\(characterId)")
                }
            }
            if let characterId, characterId > 0, expanded.contains(characterId) {
                voiceActorsView(characterId)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(theme.card)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(theme.line, lineWidth: 1)
        )
    }

    private func toggleCharacter(_ characterId: Int) {
        if expanded.contains(characterId) {
            expanded.remove(characterId)
            return
        }
        expanded.insert(characterId)
        Task { await loader.loadVoiceActors(characterId: characterId, configuration: configuration) }
    }

    @ViewBuilder
    private func voiceActorsView(_ characterId: Int) -> some View {
        switch loader.voiceActors[characterId] {
        case .none, .loading:
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Загружаем актёров озвучки…")
                    .font(.dsBody(12))
                    .foregroundStyle(theme.fg3)
            }
            .padding(.vertical, 4)
            .accessibilityIdentifier("details.roles.voice.loading.\(characterId)")
        case .loaded(let actors):
            if actors.isEmpty {
                Text("Актёры озвучки не указаны.")
                    .font(.dsBody(12))
                    .foregroundStyle(theme.fg3)
                    .padding(.vertical, 4)
                    .accessibilityIdentifier("details.roles.voice.empty.\(characterId)")
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    Text("АКТЁРЫ ОЗВУЧКИ")
                        .font(.dsMono(10, weight: .semibold))
                        .tracking(1.2)
                        .foregroundStyle(theme.fg3)
                    FlowLayout(spacing: 8, runSpacing: 8) {
                        ForEach(actors, id: \.id) { actor in
                            HStack(spacing: 6) {
                                AnimeRoleAvatar(person: actor, size: 24)
                                VStack(alignment: .leading, spacing: 0) {
                                    Text(actor.displayName)
                                        .font(.dsBody(12, weight: .semibold))
                                        .foregroundStyle(theme.fg)
                                    if actor.name != actor.displayName {
                                        Text(actor.name)
                                            .font(.dsMono(9))
                                            .foregroundStyle(theme.fg3)
                                    }
                                }
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(theme.chipBg)
                            )
                        }
                    }
                }
                .padding(.top, 2)
                .accessibilityIdentifier("details.roles.voice.\(characterId)")
            }
        case .failed(let message):
            VStack(alignment: .leading, spacing: 8) {
                Text(message)
                    .font(.dsBody(12))
                    .foregroundStyle(theme.fg3)
                Button("Повторить") {
                    Task {
                        await loader.loadVoiceActors(characterId: characterId, configuration: configuration)
                    }
                }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("details.roles.voice.retry.\(characterId)")
            }
            .padding(.top, 2)
            .accessibilityIdentifier("details.roles.voice.error.\(characterId)")
        }
    }
}

private struct AnimeRoleAvatar: View {
    @Environment(\.appTheme) private var theme
    let person: AnimeRolePersonREST
    let size: CGFloat

    var body: some View {
        ZStack {
            if let url = person.avatarURL {
                CachedRemoteImage(
                    url: url,
                    contentMode: .fill,
                    placeholder: { fallback },
                    failure: { fallback }
                )
            } else {
                fallback
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.22, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: size * 0.22, style: .continuous)
                .stroke(theme.line, lineWidth: 1)
        )
    }

    private var fallback: some View {
        ZStack {
            theme.accent
            Text(person.displayName.first.map { String($0).uppercased() } ?? "?")
                .font(.dsTitle(size * 0.45, weight: .heavy))
                .foregroundStyle(Color.white)
        }
    }
}

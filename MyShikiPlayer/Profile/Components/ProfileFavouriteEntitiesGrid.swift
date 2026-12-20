//
//  ProfileFavouriteEntitiesGrid.swift
//  MyShikiPlayer
//
//  Anime posters, character and people cards for both profile screens.
//

import SwiftUI

struct ProfileFavouriteEntitiesGrid: View {
    enum Kind: String {
        case character
        case person
    }

    @Environment(\.appTheme) private var theme
    @State private var presentation: ShikimoriEntityPresentation?
    let anime: [AnimeListItem]
    let characters: [UserFavouriteEntity]
    let people: [UserFavouriteEntity]
    let configuration: ShikimoriConfiguration?
    let onOpenAnime: (Int) -> Void

    private let columns = [
        GridItem(.adaptive(minimum: 190), spacing: 10, alignment: .leading),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if !anime.isEmpty {
                ProfileFavouritesGrid(favourites: anime, onOpen: onOpenAnime)
            }
            if !characters.isEmpty {
                grid(.character, entities: characters)
            }
            if !people.isEmpty {
                grid(.person, entities: people)
            }
        }
        .sheet(item: $presentation) { target in
            if let configuration {
                ShikimoriEntitySheet(
                    route: target.route,
                    initialSeed: target.seed,
                    configuration: configuration.withAccessToken(nil),
                    onOpenAnime: { item in
                        presentation = nil
                        onOpenAnime(item.id)
                    },
                    onClose: { presentation = nil }
                )
                .appTheme(theme)
            }
        }
    }

    @ViewBuilder
    private func grid(_ kind: Kind, entities: [UserFavouriteEntity]) -> some View {
        Text(kind == .character ? "Персонажи" : "Авторы и актёры")
            .font(.dsBody(14, weight: .semibold))
            .foregroundStyle(theme.fg2)

        LazyVGrid(columns: columns, alignment: .leading, spacing: 10) {
            ForEach(entities, id: \.id) { entity in
                let seed = entity.seed
                let route: ShikimoriEntityRoute = kind == .character
                    ? .character(id: entity.id)
                    : .person(id: entity.id)
                Button {
                    presentation = ShikimoriEntityPresentation(route: route, seed: seed)
                } label: {
                    HStack(spacing: 10) {
                        AnimeRoleAvatar(person: seed, size: 36)
                        Text(entity.displayTitle)
                            .font(.dsBody(13, weight: .semibold))
                            .foregroundStyle(theme.fg)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .background(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(theme.chipBg)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .stroke(theme.line, lineWidth: 1)
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(entity.displayTitle)
                .accessibilityIdentifier("profile.favourite.\(kind.rawValue).\(entity.id)")
            }
        }
    }
}

private extension UserFavouriteEntity {
    var seed: AnimeRolePersonREST {
        let imageURLs: AnimeImageURLs? = image.flatMap { raw in
            raw.isEmpty ? nil : AnimeImageURLs(original: raw, preview: raw, x96: raw, x48: raw)
        }
        return AnimeRolePersonREST(
            id: id, name: name ?? displayTitle, russian: russian, image: imageURLs, url: url
        )
    }
}

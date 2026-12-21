import SwiftUI

struct EntityAnimeRow: View {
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

struct EntityPersonRow: View {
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

struct EntityMangaRow: View {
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

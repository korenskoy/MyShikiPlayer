import SwiftUI

struct GuestPosterPlaceholder: View {
    @Environment(\.appTheme) private var theme

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(theme.bg2)
            LinearGradient(
                colors: [theme.accent.opacity(0.22), theme.bg2],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            Image(systemName: "sparkles.tv")
                .font(.system(size: 24, weight: .semibold))
                .foregroundStyle(theme.fg3)
        }
        .accessibilityHidden(true)
    }
}

struct GuestCatalogCard: View {
    @Environment(\.appTheme) private var theme
    let item: AnimeListItem
    let layout: GuestCatalogLayout
    let posterLoader: GuestPosterLoader
    let onOpen: () -> Void

    var body: some View {
        Button(action: onOpen) {
            switch layout {
            case .grid: gridBody
            case .list: listBody
            }
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("guest.card.\(item.id)")
        .accessibilityLabel(title)
    }

    private var title: String {
        item.displayTitle(for: .russian)
    }

    private var alternateTitle: String? {
        item.alternateTitle(for: .russian)
    }

    private var metaText: String {
        var parts: [String] = []
        if let date = item.releasedOn ?? item.airedOn, date.count >= 4 {
            parts.append(String(date.prefix(4)))
        }
        if let kind = item.kind?.uppercased(), !kind.isEmpty {
            parts.append(kind)
        }
        if let episodes = item.episodes, episodes > 0 {
            parts.append("\(episodes) эп")
        }
        if let status = item.statusShortLabel {
            parts.append(status)
        }
        return parts.joined(separator: " · ")
    }

    private var gridBody: some View {
        VStack(alignment: .leading, spacing: 8) {
            GuestPosterImage(loader: posterLoader, itemId: item.id, image: item.image)
                .aspectRatio(2.0 / 3.0, contentMode: .fit)
            Text(title)
                .font(.dsBody(13, weight: .semibold))
                .foregroundStyle(theme.fg)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
            if let alternateTitle {
                Text(alternateTitle)
                    .font(.dsMono(10, weight: .medium))
                    .foregroundStyle(theme.fg3)
                    .lineLimit(1)
            }
            Text(metaText)
                .font(.dsBody(11))
                .foregroundStyle(theme.fg3)
                .lineLimit(1)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(theme.card)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(theme.line, lineWidth: 1)
        )
    }

    private var listBody: some View {
        HStack(alignment: .center, spacing: 14) {
            GuestPosterImage(loader: posterLoader, itemId: item.id, image: item.image)
                .frame(width: 54, height: 80)
            VStack(alignment: .leading, spacing: 4) {
                if let alternateTitle {
                    Text(alternateTitle)
                        .font(.dsMono(10, weight: .medium))
                        .foregroundStyle(theme.fg3)
                        .lineLimit(1)
                }
                Text(title)
                    .font(.dsBody(14, weight: .semibold))
                    .foregroundStyle(theme.fg)
                    .lineLimit(1)
                Text(metaText)
                    .font(.dsBody(11))
                    .foregroundStyle(theme.fg3)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let score = item.score, !score.isEmpty {
                Text(score)
                    .font(.dsMono(12, weight: .semibold))
                    .foregroundStyle(theme.fg2)
            }
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(theme.card)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(theme.line, lineWidth: 1)
        )
    }
}

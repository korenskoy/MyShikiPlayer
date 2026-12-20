//
//  CatalogCard.swift
//  MyShikiPlayer
//
//  Variant A (grid 5x): large poster card with the title below the poster.
//  Equivalent of CatalogCard from screens-catalog.jsx.
//

import SwiftUI

struct CatalogCard: View {
    @Environment(\.appTheme) private var theme
    @AppStorage(SettingsKeys.titleLanguage) private var titleLanguage: TitleLanguage = .russian
    let item: AnimeListItem
    /// Ongoings grid shows "aired / total" on the poster; the catalog doesn't.
    var showsEpisodesBadge: Bool = false
    var progress: PosterProgressBadge?
    var isPinned = false
    var onOpen: () -> Void = {}

    var body: some View {
        Button(action: onOpen) {
            VStack(alignment: .leading, spacing: 6) {
                CatalogPoster(
                    item: item,
                    episodesText: showsEpisodesBadge ? item.episodesBadgeText : nil,
                    showsListStatus: true,
                    progress: progress
                )
                .aspectRatio(2.0/3.0, contentMode: .fit)

                CatalogCardTitle(
                    title: displayTitle,
                    size: 13,
                    isPinned: isPinned,
                    titleIdentifier: "catalog.title.\(item.id)"
                )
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
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var displayTitle: String {
        item.displayTitle(for: titleLanguage)
    }

    // Show the other language only when it differs and is available.
    private var alternateTitle: String? {
        item.alternateTitle(for: titleLanguage)
    }

    private var metaText: String {
        var parts: [String] = []
        if let year { parts.append(year) }
        if let kind = item.kind?.uppercased(), !kind.isEmpty { parts.append(kind) }
        if let ep = item.episodes, ep > 0 { parts.append("\(ep) эп") }
        if let status = item.statusShortLabel { parts.append(status) }
        return parts.joined(separator: " · ")
    }

    private var year: String? {
        (item.releasedOn ?? item.airedOn).flatMap { $0.count >= 4 ? String($0.prefix(4)) : nil }
    }
}

struct CatalogCardTitle: View {
    @Environment(\.appTheme) private var theme

    let title: String
    let size: CGFloat
    let isPinned: Bool
    var titleIdentifier: String = ""

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            if isPinned {
                CardPin()
                    .fill(theme.accent, style: FillStyle(eoFill: true))
                    .frame(width: size + 2, height: size + 2)
                    .rotationEffect(.degrees(42))
                    .alignmentGuide(.firstTextBaseline) { $0.height * 0.75 }
                    .accessibilityHidden(true)
            }

            Text(title)
                .font(.dsBody(size, weight: .semibold))
                .foregroundStyle(theme.fg)
                .accessibilityIdentifier(titleIdentifier)
        }
    }
}

private struct CardPin: Shape {
    func path(in rect: CGRect) -> Path {
        let unit = rect.width / 20
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + x * unit, y: rect.minY + y * unit)
        }

        var path = Path()
        path.move(to: point(6.6, 1))
        path.addLine(to: point(13.4, 1))
        path.addCurve(to: point(13.4, 4.2), control1: point(15.6, 1), control2: point(15.6, 4.2))
        path.addLine(to: point(13.5, 7.8))
        path.addQuadCurve(to: point(16.8, 12), control: point(16.8, 9))
        path.addQuadCurve(to: point(15.8, 13), control: point(16.8, 13))
        path.addLine(to: point(11.1, 13))
        path.addQuadCurve(to: point(10, 20), control: point(11.1, 19))
        path.addQuadCurve(to: point(8.9, 13), control: point(8.9, 19))
        path.addLine(to: point(4.2, 13))
        path.addQuadCurve(to: point(3.2, 12), control: point(3.2, 13))
        path.addQuadCurve(to: point(6.5, 7.8), control: point(3.2, 9))
        path.addLine(to: point(6.6, 4.2))
        path.addCurve(to: point(6.6, 1), control1: point(4.4, 4.2), control2: point(4.4, 1))
        path.closeSubpath()

        // Cut the highlight out of the pin so it follows the card background.
        path.addRoundedRect(
            in: CGRect(origin: point(8.1, 4), size: CGSize(width: 1.6 * unit, height: 4.4 * unit)),
            cornerSize: CGSize(width: 0.8 * unit, height: 0.8 * unit)
        )

        return path
    }
}

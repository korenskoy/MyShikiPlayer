//
//  DensePosterCard.swift
//  MyShikiPlayer
//
//  Variant B (dense 8x): compact card — poster + one-line title + year.
//  "Shikimori-like" style. Equivalent of DensePosterCard from screens-catalog.jsx.
//

import SwiftUI

struct DensePosterCard: View {
    @Environment(\.appTheme) private var theme
    @AppStorage(SettingsKeys.titleLanguage) private var titleLanguage: TitleLanguage = .russian
    let item: AnimeListItem
    /// "watched / out" chip, library screens only.
    var progress: PosterProgressBadge?
    var isPinned = false
    var onOpen: () -> Void = {}

    var body: some View {
        Button(action: onOpen) {
            VStack(alignment: .leading, spacing: 3) {
                CatalogPoster(item: item, cornerRadius: 6, showsListStatus: true, progress: progress)
                    .aspectRatio(2.0/3.0, contentMode: .fit)

                CatalogCardTitle(
                    title: displayTitle,
                    size: 10,
                    isPinned: isPinned,
                    titleIdentifier: "catalog.title.\(item.id)"
                )
                .lineLimit(1)

                Text(metaText)
                    .font(.dsMono(9))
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

    private var metaText: String {
        var parts: [String] = []
        if let year = (item.releasedOn ?? item.airedOn).flatMap({ $0.count >= 4 ? String($0.prefix(4)) : nil }) {
            parts.append(year)
        }
        if let kind = item.kind?.uppercased(), !kind.isEmpty { parts.append(kind) }
        if let status = item.statusShortLabel { parts.append(status) }
        return parts.isEmpty ? "—" : parts.joined(separator: " · ")
    }
}

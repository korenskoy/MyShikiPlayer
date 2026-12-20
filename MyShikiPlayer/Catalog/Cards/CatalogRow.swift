//
//  CatalogRow.swift
//  MyShikiPlayer
//
//  Variant C (rows): horizontal row with poster, title, season,
//  episode count and score. Equivalent of CatalogRow from screens-catalog.jsx.
//

import SwiftUI

struct CatalogRow: View {
    @Environment(\.appTheme) private var theme
    @AppStorage(SettingsKeys.titleLanguage) private var titleLanguage: TitleLanguage = .russian
    let item: AnimeListItem
    /// Library rows show watch progress in the episode column.
    var progress: PosterProgressBadge?
    var isPinned = false
    var onOpen: () -> Void = {}

    var body: some View {
        Button(action: onOpen) {
            HStack(alignment: .center, spacing: 16) {
                CatalogPoster(item: item, cornerRadius: 6, showsScoreBadge: false, showsListStatus: true)
                    .frame(width: 60, height: 90)
                    // The status pill overflows this narrow poster on hover —
                    // keep it above the title column instead of under it.
                    .zIndex(1)

                VStack(alignment: .leading, spacing: 4) {
                    if let alternateTitle {
                        Text(alternateTitle)
                            .dsMonoLabel(size: 9, tracking: 1.2)
                            .foregroundStyle(theme.fg3)
                            .lineLimit(1)
                    }

                    CatalogCardTitle(
                        title: displayTitle,
                        size: 14,
                        isPinned: isPinned,
                        titleIdentifier: "catalog.title.\(item.id)"
                    )
                    .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Text(seasonText)
                    .font(.dsBody(12))
                    .foregroundStyle(theme.fg2)
                    .lineLimit(1)
                    .frame(maxWidth: 180, alignment: .leading)

                Text(progress?.text ?? episodesText)
                    .font(.dsMono(12))
                    .foregroundStyle(progress?.hasNew == true ? theme.accent : theme.fg2)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                    .frame(width: 80, alignment: .leading)

                scoreView
                    .frame(width: 90, alignment: .leading)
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
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var displayTitle: String {
        item.displayTitle(for: titleLanguage)
    }

    private var alternateTitle: String? {
        item.alternateTitle(for: titleLanguage)
    }

    private var seasonText: String {
        let year = (item.releasedOn ?? item.airedOn).map { String($0.prefix(4)) }
        let parts = [year, item.statusShortLabel].compactMap { $0 }
        return parts.isEmpty ? "—" : parts.joined(separator: " · ")
    }

    private var episodesText: String {
        if let ep = item.episodes, ep > 0 { return "\(ep) эп" }
        if let aired = item.episodesAired, aired > 0 { return "\(aired) эп" }
        return "—"
    }

    @ViewBuilder
    private var scoreView: some View {
        if let raw = item.score, !raw.isEmpty, raw != "0.0", raw != "0", let value = Double(raw) {
            HStack(spacing: 4) {
                DSIcon(name: .star, size: 12, weight: .bold)
                    .foregroundStyle(color(for: value))
                Text(String(format: "%.2f", value))
                    .font(.dsMono(12, weight: .semibold))
                    .foregroundStyle(color(for: value))
            }
        } else {
            Text("—")
                .font(.dsMono(12))
                .foregroundStyle(theme.fg3)
        }
    }

    private func color(for value: Double) -> Color {
        if value >= 9 { return theme.accent }
        if value >= 8 { return theme.warn }
        if value >= 7 { return theme.good }
        return theme.fg2
    }
}

//
//  SimilarSection.swift
//  MyShikiPlayer
//
//  5-column "Similar" grid. Reuses CatalogCard.
//

import SwiftUI

struct SimilarSection: View {
    @Environment(\.appTheme) private var theme
    @ObservedObject private var myList = MyListIndex.shared
    let items: [AnimeListItem]
    /// Cap on how many cards to render. Default keeps the long-standing
    /// "Похожее" behavior (10); callers wanting a larger grid (e.g. the
    /// franchise section) pass a higher value.
    var limit: Int = AnimeDetailRepo.relatedLimit
    let onOpen: (AnimeListItem) -> Void
    var accessibilityPrefix: String = "similar"
    var relationLabels: [Int: String] = [:]
    var onSetStatus: ((AnimeListItem, AnimeListViewModel.StatusTab) -> Void)?
    var isStatusUpdating: Bool = false

    private let columns: [GridItem] = Array(
        repeating: GridItem(.flexible(), spacing: 14, alignment: .top),
        count: 5
    )

    var body: some View {
        if items.isEmpty {
            EmptyView()
        } else {
            LazyVGrid(columns: columns, alignment: .leading, spacing: 14) {
                ForEach(items.prefix(limit), id: \.id) { item in
                    VStack(alignment: .leading, spacing: 4) {
                        card(for: item)

                        if let label = relationLabels[item.id] {
                            Text(label)
                                .font(.dsBody(11, weight: .semibold))
                                .foregroundStyle(theme.accent)
                                .fixedSize(horizontal: false, vertical: true)
                                .accessibilityIdentifier("\(accessibilityPrefix).relation.\(item.id)")
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func card(for item: AnimeListItem) -> some View {
        CatalogCard(item: item) { onOpen(item) }
            .accessibilityIdentifier("\(accessibilityPrefix).card.\(item.id)")
            .contextMenu {
                if let onSetStatus {
                    LibraryStatusMenu(
                        currentStatus: myList.status(for: item.id)?.rawValue,
                        isUpdating: isStatusUpdating
                    ) { status in
                        onSetStatus(item, status)
                    }
                }
            }
    }
}

struct RelatedMangaLinks: View {
    @Environment(\.appTheme) private var theme
    let items: [RelatedMangaItem]
    let configuration: ShikimoriConfiguration

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(items) { item in
                if let url = item.publicURL(configuration: configuration) {
                    Link(destination: url) {
                        HStack(spacing: 8) {
                            DSIcon(name: .link, size: 12, weight: .medium)
                                .foregroundStyle(theme.fg2)
                            Text(item.displayTitle)
                                .font(.dsBody(13, weight: .semibold))
                                .foregroundStyle(theme.fg)
                                .lineLimit(1)
                            Text(item.relationLabel)
                                .font(.dsMono(10, weight: .semibold))
                                .foregroundStyle(theme.fg2)
                                .lineLimit(1)
                            Text(item.typeLabel)
                                .font(.dsMono(10, weight: .semibold))
                                .foregroundStyle(theme.fg3)
                                .lineLimit(1)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(theme.chipBg)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .stroke(theme.chipBr, lineWidth: 1)
                        )
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(item.displayTitle), \(item.typeLabel), \(item.relationLabel), Shikimori")
                    .accessibilityIdentifier("details.franchise.manga.\(item.id)")
                }
            }
        }
    }
}

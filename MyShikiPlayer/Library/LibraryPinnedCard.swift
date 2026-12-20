//
//  LibraryPinnedCard.swift
//  MyShikiPlayer
//
//  Library card wrapper for the three views: pin indicator, reorder drag/drop
//  for pinned cards and the existing click/context menu behavior.
//

import SwiftUI

struct LibraryPinnedCard<ContextMenuContent: View>: View {
    let item: AnimeListViewModel.Item
    let layout: CatalogVariant
    let dragPayload: LibraryPinDragPayload?
    let onDrop: (LibraryPinDragPayload) -> Bool
    let onTogglePin: () -> Void
    let onOpen: () -> Void
    @ViewBuilder let contextMenu: () -> ContextMenuContent

    private var isPinned: Bool { dragPayload != nil }

    var body: some View {
        if let dragPayload {
            baseCard
                .draggable(dragPayload)
                .dropDestination(for: LibraryPinDragPayload.self) { payloads, _ in
                    guard payloads.count == 1, let payload = payloads.first else { return false }
                    return onDrop(payload)
                }
        } else {
            baseCard
        }
    }

    private var baseCard: some View {
        Group {
            switch layout {
            case .grid:
                CatalogCard(item: item.asAnimeListItem, progress: item.progressBadge, isPinned: isPinned, onOpen: onOpen)
            case .dense:
                DensePosterCard(item: item.asAnimeListItem, progress: item.progressBadge, isPinned: isPinned, onOpen: onOpen)
            case .rows:
                CatalogRow(item: item.asAnimeListItem, progress: item.progressBadge, isPinned: isPinned, onOpen: onOpen)
            }
        }
        .accessibilityIdentifier("library.card.\(item.shikimoriId)")
        .accessibilityValue(accessibilityValue)
        .contextMenu {
            Button(isPinned ? "Открепить" : "Закрепить") {
                onTogglePin()
            }
            .accessibilityIdentifier("library.menu.pin")
            Divider()
            contextMenu()
        }
    }

    private var accessibilityValue: String {
        let progress = item.progressBadge?.text ?? ""
        guard isPinned else { return progress }
        return progress.isEmpty ? "Закреплено" : "\(progress), Закреплено"
    }
}

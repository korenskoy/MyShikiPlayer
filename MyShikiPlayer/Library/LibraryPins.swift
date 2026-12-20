//
//  LibraryPins.swift
//  MyShikiPlayer
//
//  Local ordered pins for "Мои списки", persisted per user and status tab.
//  Pins are independent of Shikimori favorites and never hit the network.
//

import CoreTransferable
import Foundation
import UniformTypeIdentifiers

struct LibraryPinDragPayload: Codable, Transferable {
    // Invalidate drags on account switches without putting the user ID on the pasteboard.
    let scope: UUID
    let tab: String
    let animeId: Int

    static var transferRepresentation: some TransferRepresentation {
        CodableRepresentation(contentType: .json)
            .visibility(.ownProcess)
    }
}

enum LibraryPins {
    static func storageKey(userId: Int, tab: AnimeListViewModel.StatusTab) -> String {
        "library.pins.v1.u=\(userId)|tab=\(tab.rawValue)"
    }

    static func normalized(_ ids: [Int]) -> [Int] {
        var seen = Set<Int>()
        return ids.filter { $0 > 0 && seen.insert($0).inserted }
    }

    static func save(
        _ ids: [Int],
        userId: Int,
        tab: AnimeListViewModel.StatusTab,
        defaults: UserDefaults
    ) {
        let key = storageKey(userId: userId, tab: tab)
        if ids.isEmpty {
            defaults.removeObject(forKey: key)
        } else {
            defaults.set(ids, forKey: key)
        }
    }

    static func loadAll(userId: Int?, defaults: UserDefaults) -> [AnimeListViewModel.StatusTab: [Int]] {
        guard let userId else { return [:] }
        var result: [AnimeListViewModel.StatusTab: [Int]] = [:]
        for tab in AnimeListViewModel.StatusTab.allCases {
            let key = storageKey(userId: userId, tab: tab)
            let ids = normalized(defaults.array(forKey: key) as? [Int] ?? [])
            if !ids.isEmpty { result[tab] = ids }
        }
        return result
    }

    /// Pinned items first in saved manual order, then the rest in their
    /// current sort order. Pins for items hidden by filters are simply skipped.
    static func ordered(
        _ sorted: [AnimeListViewModel.Item],
        pinnedIds: [Int]
    ) -> [AnimeListViewModel.Item] {
        guard !pinnedIds.isEmpty else { return sorted }
        var byId: [Int: AnimeListViewModel.Item] = [:]
        for item in sorted { byId[item.shikimoriId] = item }
        var pinned: [AnimeListViewModel.Item] = []
        var used = Set<Int>()
        for id in pinnedIds {
            if let item = byId[id], used.insert(id).inserted {
                pinned.append(item)
            }
        }
        guard !pinned.isEmpty else { return sorted }
        return pinned + sorted.filter { !used.contains($0.shikimoriId) }
    }

    /// Reorders only the visible pinned items, leaving hidden pins in their
    /// stored slots. Returns nil when the payload does not describe this list.
    static func reordered(
        stored: [Int],
        visiblePinned: [Int],
        moving source: Int,
        onto target: Int
    ) -> [Int]? {
        guard source != target,
              let from = visiblePinned.firstIndex(of: source),
              let to = visiblePinned.firstIndex(of: target) else { return nil }

        let visibleSet = Set(visiblePinned)
        let slots = stored.indices.filter { visibleSet.contains(stored[$0]) }
        guard slots.map({ stored[$0] }) == visiblePinned else { return nil }

        var visible = visiblePinned
        visible.remove(at: from)
        visible.insert(source, at: to)

        var result = stored
        for (index, id) in zip(slots, visible) {
            result[index] = id
        }

        return result
    }
}

extension AnimeListViewModel {
    func pinnedIds(in tab: StatusTab) -> [Int] {
        libraryPins[tab] ?? []
    }

    func togglePin(for item: Item) {
        guard let userId = activeUserId,
              selectedTab == .all || selectedTab.rawValue == item.status,
              allItems.contains(where: {
                  $0.id == item.id && $0.shikimoriId == item.shikimoriId && $0.status == item.status
              }) else { return }

        var ids = pinnedIds(in: selectedTab)
        if let index = ids.firstIndex(of: item.shikimoriId) {
            ids.remove(at: index)
        } else {
            ids.append(item.shikimoriId)
        }
        savePins(ids, in: selectedTab, userId: userId)
    }

    @discardableResult
    func reorderPinnedItem(
        payload: LibraryPinDragPayload,
        targetAnimeId: Int,
        visiblePinnedIds: [Int]
    ) -> Bool {
        guard let userId = activeUserId,
              payload.scope == pinDragScope,
              payload.tab == selectedTab.rawValue,
              let reordered = LibraryPins.reordered(
                  stored: pinnedIds(in: selectedTab),
                  visiblePinned: visiblePinnedIds,
                  moving: payload.animeId,
                  onto: targetAnimeId
              ) else { return false }

        savePins(reordered, in: selectedTab, userId: userId)
        return true
    }

    func removePins(for animeId: Int) {
        guard let userId = activeUserId else { return }
        for tab in StatusTab.allCases where libraryPins[tab]?.contains(animeId) == true {
            savePins(pinnedIds(in: tab).filter { $0 != animeId }, in: tab, userId: userId)
        }
    }

    func removePinFromStatusTab(animeId: Int, oldStatus: String, newStatus: String) {
        guard oldStatus != newStatus,
              let userId = activeUserId,
              let tab = StatusTab(rawValue: oldStatus),
              tab != .all,
              libraryPins[tab]?.contains(animeId) == true else { return }

        savePins(pinnedIds(in: tab).filter { $0 != animeId }, in: tab, userId: userId)
    }

    func reconcilePinsWithLoadedItems() {
        guard let userId = activeUserId, !libraryPins.isEmpty else { return }

        var statusById: [Int: String] = [:]
        for item in allItems { statusById[item.shikimoriId] = item.status }

        for tab in StatusTab.allCases where tab != .all {
            guard let ids = libraryPins[tab] else { continue }
            let filtered = ids.filter { id in
                guard let status = statusById[id] else { return true }
                return status == tab.rawValue
            }
            if filtered != ids {
                savePins(filtered, in: tab, userId: userId)
            }
        }
    }

    private func savePins(_ ids: [Int], in tab: StatusTab, userId: Int) {
        let normalized = LibraryPins.normalized(ids)
        if normalized.isEmpty {
            libraryPins.removeValue(forKey: tab)
        } else {
            libraryPins[tab] = normalized
        }
        LibraryPins.save(normalized, userId: userId, tab: tab, defaults: defaults)
    }
}

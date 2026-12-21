//
//  StudioPickerVM.swift
//  MyShikiPlayer
//
//  Resolves "which translation should be pre-selected" for the Details
//  screen and persists the user's last pick by studio name (across titles —
//  `translation.id` differs between titles, but the studio title is stable).

import Foundation

@MainActor
struct StudioPickerVM {
    let defaults: UserDefaults

    /// UserDefaults key for the cross-title studio name memory.
    private static let preferredStudioNameKey = "details.preferredStudioName"

    private var persistedStudioName: String {
        get { defaults.string(forKey: Self.preferredStudioNameKey) ?? "" }
        nonmutating set { defaults.set(newValue, forKey: Self.preferredStudioNameKey) }
    }

    func resolvePreferredTranslationId(
        catalogEntries: [KodikCatalogEntry],
        currentlySelected: Int?
    ) -> Int? {
        if let current = currentlySelected,
           catalogEntries.contains(where: { $0.translation.id == current }) {
            return current
        }
        let name = persistedStudioName
        if !name.isEmpty,
           let match = catalogEntries.first(where: { $0.translation.title == name }) {
            return match.translation.id
        }
        return catalogEntries.first?.translation.id
    }

    /// Persist the studio name behind the freshly selected translation id, so
    /// the next title opens with the same dub if available.
    func persistStudioName(forTranslationId id: Int?, in catalogEntries: [KodikCatalogEntry]) {
        guard let id,
              let entry = catalogEntries.first(where: { $0.translation.id == id }) else { return }
        let name = entry.translation.title
        guard !name.isEmpty, persistedStudioName != name else { return }
        persistedStudioName = name
        NetworkLogStore.shared.logUIEvent("details_studio_persisted=\(name)")
    }
}

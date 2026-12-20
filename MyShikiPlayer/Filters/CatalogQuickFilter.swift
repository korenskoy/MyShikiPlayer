import Foundation

/// Temporary catalog slice opened from an anime card. It never persists its
/// filter into the user's catalog scope.
struct CatalogQuickFilter: Identifiable, Equatable, Sendable {
    enum Kind: String, Sendable {
        case genre
        case studio
    }

    let kind: Kind
    let filterId: Int
    let name: String

    var id: String { "\(kind.rawValue).\(filterId)" }

    init(kind: Kind, id: Int, name: String) {
        self.kind = kind
        self.filterId = id
        self.name = name
    }

    var title: String {
        switch kind {
        case .genre: return "Жанр: \(name)"
        case .studio: return "Студия: \(name)"
        }
    }

    @MainActor
    func apply(to filter: AnimeFilterViewModel) {
        filter.reset()
        switch kind {
        case .genre: filter.selectedGenreIds = [filterId]
        case .studio: filter.selectedStudioIds = [filterId]
        }
    }
}

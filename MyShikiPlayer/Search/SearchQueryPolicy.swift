import Foundation

/// Query shaping that is specific to the Search section.
///
/// `FilterCatalog` is fed by the legacy REST `/api/genres`, so the ids the
/// sidebar selects are legacy `Genre` ids. They must go out as the legacy
/// `genre` parameter: `genre_v2` expects GraphQL `GenreV2` ids and silently
/// returns the wrong set. If `FilterCatalog` ever moves to
/// `genres(entryType: Anime)`, drop the remap and send `genreV2` directly.
enum SearchQueryPolicy {
  static func apply(_ query: inout AnimeListQuery) {
    query.genre = query.genreV2
    query.genreV2 = nil
    query.mylist = nil
    // Shikimori ignores `order` when `search` is present; do not fake sorting
    // client-side either.
    query.order = nil
  }
}

import Foundation

/// Query shaping that is specific to the Search section.
enum SearchQueryPolicy {
  static func apply(_ query: inout AnimeListQuery) {
    query.mylist = nil
    // Shikimori ignores `order` when `search` is present; do not fake sorting
    // client-side either.
    query.order = nil
  }
}

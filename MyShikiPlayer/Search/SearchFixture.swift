#if DEBUG
import SwiftUI

/// Local Search UI smoke: no signed-in account and no network.
enum SearchFixture {
  static let enabled = ProcessInfo.processInfo.arguments.contains("-search-ui-test")
  static let alwaysEmpty = ProcessInfo.processInfo.arguments.contains("-search-empty-ui-test")
  static let alwaysFails = ProcessInfo.processInfo.arguments.contains("-search-error-ui-test")

  @MainActor static func search(
    mode: SearchMode,
    query: String
  ) async throws -> [AnimeRolePersonREST]? {
    guard enabled else { return nil }
    if alwaysFails { throw URLError(.notConnectedToInternet) }
    if alwaysEmpty { return [] }
    let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !needle.isEmpty else { return [] }
    switch mode {
    case .anime:
      return []
    case .characters:
      guard needle.localizedCaseInsensitiveContains("naruto") else { return [] }
      return [AnimeRolePersonREST(
        id: 501, name: "Naruto Uzumaki", russian: "Наруто Узумаки", image: nil, url: nil
      )]
    case .people:
      if needle.localizedCaseInsensitiveContains("junko") {
        return [AnimeRolePersonREST(
          id: 601, name: "Junko Takeuchi", russian: "Дзюнко Такэути", image: nil, url: nil
        )]
      }
      if needle.localizedCaseInsensitiveContains("ishizuka") {
        return [AnimeRolePersonREST(
          id: 357, name: "Ishizuka", russian: "Исидзука", image: nil, url: nil
        )]
      }
      return []
    }
  }
}

struct SearchFixtureHost: View {
  let auth: ShikimoriAuthController
  @State private var focusRequested = false
  @State private var openedAnimeId: Int?

  var body: some View {
    SearchView(
      auth: auth,
      focusRequested: $focusRequested,
      isDetailVisible: false,
      onOpenDetails: { openedAnimeId = $0 }
    )
    .frame(minWidth: 1180, minHeight: 720)
    .appTheme(.midnight)
    .overlay(alignment: .bottomTrailing) {
      if let openedAnimeId {
        Text("ANIME \(openedAnimeId)")
          .accessibilityIdentifier("search.fixtureOpenedAnime.\(openedAnimeId)")
      }
    }
  }
}
#endif

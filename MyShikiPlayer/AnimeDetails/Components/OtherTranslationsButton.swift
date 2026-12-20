import SwiftUI

struct OtherTranslationsButton: View {
  let isPrimary: Bool
  let action: () -> Void

  var body: some View {
    DSButton("Другие переводы", variant: isPrimary ? .primary : .secondary, size: isPrimary ? .large : .small, icon: .list, action: action)
      .accessibilityIdentifier("shikicinema.show")
      .help("Найти перевод на Shikicinema или Anime365")
  }
}

struct OtherTranslationsSheet: ViewModifier {
  @Binding var isPresented: Bool
  let playback: PlaybackTranslations
  let auth: ShikimoriAuthController
  let watched: Int
  let episodeCount: Int?
  let onStarted: () -> Void

  func body(content: Content) -> some View {
    let animeId = playback.catalog.animeId
    let userId = auth.profile?.id
    return content.sheet(isPresented: $isPresented) {
      ShikicinemaSheet(
        auth: auth,
        catalog: playback.catalog,
        session: playback.session,
        initialEpisode: watched + 1,
        episodeCount: episodeCount,
        onStarted: onStarted,
        open: { entry in
          ShikicinemaPreference.open(entry, userId: userId, animeId: animeId, using: openURL)
        }
      )
    }
  }

  private func openURL(_ url: URL) -> Bool {
    #if DEBUG
    if ShikicinemaFixture.enabled { return false }
    #endif
    return NSWorkspace.shared.open(url)
  }
}

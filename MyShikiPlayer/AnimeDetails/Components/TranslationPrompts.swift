import SwiftUI

struct TranslationPrompts: ViewModifier {
  @Environment(\.appTheme) private var theme
  @Environment(\.scenePhase) private var scenePhase
  @Bindable var playback: PlaybackTranslations
  let auth: ShikimoriAuthController
  var onSignOut: () -> Void = {}
  var onStarted: () -> Void = {}

  func body(content: Content) -> some View {
    content
      .task(id: scenePhase) {
        if scenePhase == .active { await playback.catalog.subscription.refresh() }
      }
      .task(id: playback.request?.id) {
        guard let request = playback.request else { return }
        await playback.run(request, onStarted: onStarted)
      }
      .sheet(item: $playback.prompt) { prompt in
        switch prompt {
        case .access(let pending):
          SettingsView(
            auth: auth,
            onSignOut: {
              playback.cancel()
              onSignOut()
              auth.signOut()
            },
            onClose: { playback.prompt = nil },
            onAnime365Connected: { playback.connected(pending) }
          )
          .frame(width: 580, height: 580)
          .appTheme(theme)
        case .alternatives(let episode):
          alternatives(for: episode)
        }
      }
      .alert("Не удалось открыть перевод", isPresented: Binding(
        get: { playback.error != nil }, set: { if !$0 { playback.error = nil } }
      )) {
        if playback.retryRequest != nil {
          Button("Повторить") { playback.retryPlayback() }
        }
        Button("Закрыть", role: .cancel) {}
      } message: {
        Text(playback.error ?? "")
      }
      .onDisappear { playback.cancel() }
  }

  private func alternatives(for episode: Int) -> some View {
    let catalog = playback.catalog
    return VStack(alignment: .leading, spacing: 12) {
      HStack {
        Text("Серия \(episode)")
          .font(.dsTitle(18))
          .foregroundStyle(theme.fg)
        Spacer()
        DSButton("Закрыть", variant: .ghost, size: .small) { playback.prompt = nil }
          .keyboardShortcut(.cancelAction)
      }
      Text("Выберите доступный перевод для этой серии.")
        .font(.dsBody(13))
        .foregroundStyle(theme.fg2)
      TranslationChoiceList(
        options: catalog.options(for: episode), selected: nil,
        loading: catalog.loading.contains(episode), failed: catalog.failed.contains(episode),
        kodikLoading: catalog.kodikLoading, kodikFailed: catalog.kodikFailed,
        onRetry: { Task { await catalog.load(episode) } },
        onRetryKodik: { Task { await catalog.retryKodik() } },
        onSelect: { playback.choose($0, episode: episode) }
      )
    }
    .padding(20)
    .background(theme.bg)
    .task(id: catalog.includesAnime365) {
      if !catalog.failed.contains(episode) { await catalog.load(episode) }
    }
  }
}

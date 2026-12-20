#if DEBUG
import AppKit
import Combine
import SwiftUI

/// Local UI-test host for the compact player window: no account, media or network.
enum PlayerCompactFixture {
    static let enabled = ProcessInfo.processInfo.arguments.contains("-player-compact-ui-test")
}

@MainActor
final class PlayerCompactFixtureModel: ObservableObject {
    let session = PlaybackSession(sourceRegistry: SourceRegistry(adapters: [:]))
    let catalog: TranslationCatalog
    let coordinator = PlayerWindowCoordinator()
    let autoWatchStatus = AutoWatchSyncStatus()
    private var didOpen = false

    init() {
        catalog = TranslationCatalog(
            animeId: 1,
            userId: nil,
            client: ShikicinemaFixture(),
            subscription: Anime365Subscription(access: .init(load: { nil }))
        )
    }

    func open(auth: ShikimoriAuthController) {
        guard !didOpen else { return }
        didOpen = true
        coordinator.open(
            session: session,
            catalog: catalog,
            auth: auth,
            autoWatchStatus: autoWatchStatus,
            onRetryAutoWatch: {},
            onClose: {}
        )
    }
}

@MainActor
struct PlayerCompactFixtureHost: View {
    let auth: ShikimoriAuthController
    @StateObject private var fixture: PlayerCompactFixtureModel

    init(auth: ShikimoriAuthController) {
        self.auth = auth
        _fixture = StateObject(wrappedValue: PlayerCompactFixtureModel())
    }

    var body: some View {
        VStack(spacing: 8) {
            Text("Player compact fixture")
                .accessibilityIdentifier("player.fixture.root")
        }
        .frame(minWidth: 360, minHeight: 220)
        .task { fixture.open(auth: auth) }
    }
}
#endif

import Combine
import Foundation

/// Shared by the settings sheet and both native translation menus.
@MainActor
final class Anime365Subscription {
  struct Access {
    var load: () -> String? = KodikTokenStore.anime365.load
    var save: (String) -> Bool = KodikTokenStore.anime365.save
    var clear: () -> Bool = KodikTokenStore.anime365.clear
    var hasSubscription: (String) async throws -> Bool = Anime365PlaybackClient().hasSubscription

    @MainActor static var current: Access {
      #if DEBUG
      if ShikicinemaFixture.enabled { return ShikicinemaFixture.anime365Access }
      #endif
      return Access()
    }
  }

  static let shared = Anime365Subscription(access: .current)

  let access: Access
  @Published private(set) var isActive = false
  private var lastCheck: ContinuousClock.Instant?
  private var check: Task<Void, Never>?

  init(access: Access) {
    self.access = access
  }

  func record(_ active: Bool) {
    check?.cancel()
    check = nil
    lastCheck = .now
    isActive = active
  }

  func refresh() async {
    if let lastCheck, lastCheck.duration(to: .now) < .seconds(300) { return }
    if let check { return await check.value }
    guard let token = access.load(), !token.isEmpty else {
      record(false)
      return
    }

    // Closing a title must not cancel a check shared with another window.
    let task = Task {
      do {
        let active = try await access.hasSubscription(token)
        guard !Task.isCancelled else { return }
        check = nil
        record(active)
      } catch {
        guard !Task.isCancelled else { return }
        check = nil
        lastCheck = nil
        isActive = false
      }
    }
    check = task
    await task.value
  }
}

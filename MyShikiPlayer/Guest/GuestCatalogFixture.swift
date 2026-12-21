#if DEBUG
import Foundation
import SwiftUI

enum GuestCatalogFixture {
    static let enabled = ProcessInfo.processInfo.arguments.contains("-guest-catalog-ui-test")
    static let cancelAuth = ProcessInfo.processInfo.arguments.contains("-guest-catalog-auth-cancel")
    static let pendingAuth = ProcessInfo.processInfo.arguments.contains("-guest-catalog-auth-pending")

    static let items: [AnimeListItem] = [
        AnimeListItem(
            id: 101,
            name: "Guest Offline",
            russian: "Гостевой тайтл",
            image: nil,
            url: nil,
            kind: "tv",
            score: "8.1",
            status: "released",
            episodes: 12,
            episodesAired: 12,
            airedOn: "2024-01-01",
            releasedOn: "2024-01-01"
        ),
        AnimeListItem(
            id: 102,
            name: "Second Offline",
            russian: "Второй гостевой тайтл",
            image: nil,
            url: nil,
            kind: "movie",
            score: "7.5",
            status: "released",
            episodes: 1,
            episodesAired: 1,
            airedOn: "2023-05-01",
            releasedOn: "2023-05-01"
        ),
        AnimeListItem(
            id: 103,
            name: "Restricted Offline",
            russian: "Заблокированный тайтл",
            image: nil,
            url: nil,
            kind: "tv",
            score: "6.0",
            status: "released",
            episodes: 1,
            episodesAired: 1,
            airedOn: "2022-01-01",
            releasedOn: "2022-01-01"
        ),
    ]

    static let details: [Int: AnimeDetail] = {
        var result: [Int: AnimeDetail] = [:]
        if let first = decodeDetail(
            id: 101,
            name: "Guest Offline",
            russian: "Гостевой тайтл",
            kind: "tv",
            score: "8.1",
            episodes: 12,
            rating: "pg_13",
            description: "Локальное описание для гостевого просмотра."
        ) {
            result[101] = first
        }
        if let second = decodeDetail(
            id: 102,
            name: "Second Offline",
            russian: "Второй гостевой тайтл",
            kind: "movie",
            score: "7.5",
            episodes: 1,
            rating: "g",
            description: "Второе локальное описание."
        ) {
            result[102] = second
        }
        if let restricted = decodeDetail(
            id: 103,
            name: "Restricted Offline",
            russian: "Заблокированный тайтл",
            kind: "tv",
            score: "6.0",
            episodes: 1,
            rating: "r",
            description: "Недоступное описание."
        ) {
            result[103] = restricted
        }
        return result
    }()

    private static func decodeDetail(
        id: Int,
        name: String,
        russian: String,
        kind: String,
        score: String,
        episodes: Int,
        rating: String,
        description: String
    ) -> AnimeDetail? {
        let json = """
        {"id":\(id),"name":"\(name)","russian":"\(russian)","kind":"\(kind)",
         "score":"\(score)","status":"released","episodes":\(episodes),
         "episodesAired":\(episodes),"rating":"\(rating)","description":"\(description)"}
        """
        return try? JSONDecoder().decode(AnimeDetail.self, from: Data(json.utf8))
    }
}

final class GuestCatalogFixtureService: GuestCatalogServing, @unchecked Sendable {
    func fetchCatalog(query: AnimeListQuery) async throws -> [AnimeListItem] {
        let items = GuestCatalogFixture.items
        if let search = query.search?.lowercased(), !search.isEmpty {
            return items.filter { item in
                item.name.lowercased().contains(search)
                    || (item.russian ?? "").lowercased().contains(search)
            }
        }
        return (query.page ?? 1) == 1 ? items : []
    }

    func fetchDetail(id: Int) async throws -> AnimeDetail {
        guard let detail = GuestCatalogFixture.details[id] else {
            throw GuestCatalogError.invalidID
        }
        return detail
    }
}

@MainActor
struct GuestCatalogFixtureHost: View {
    @Environment(\.appTheme) private var theme
    @State private var entry = GuestEntryState()
    @State private var signedIn = false
    @State private var isAuthorizing = false
    @State private var guestSessionId = UUID()
    @State private var openedDetailId: Int?
    @State private var authMessage: String?

    var body: some View {
        Group {
            if signedIn {
                appScreen
            } else if entry.isBrowsingCatalog {
                ZStack(alignment: .top) {
                    GuestCatalogView(
                        configuration: .testing(),
                        service: GuestCatalogFixtureService(),
                        isSigningIn: isAuthorizing,
                        onBackToSignIn: {
                            guard !isAuthorizing else { return }
                            entry.leaveGuestCatalog()
                            authMessage = nil
                        },
                        onSignIn: { detailId in
                            handleSignIn(returnToDetailId: detailId)
                        },
                        onCancelSignIn: {
                            cancelPendingSignIn()
                        }
                    )
                    .id(guestSessionId)
                    if let authMessage {
                        Text(authMessage)
                            .font(.dsBody(12, weight: .medium))
                            .foregroundStyle(theme.fg)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(theme.card)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .stroke(theme.line, lineWidth: 1)
                            )
                            .padding(.top, 70)
                            .accessibilityIdentifier("guestFixture.authError")
                    }
                }
            } else {
                authScreen
            }
        }
        .frame(minWidth: 960, minHeight: 640)
        .background(theme.bg)
    }

    private var authScreen: some View {
        VStack(spacing: 14) {
            Text("Вход в Shikimori")
                .font(.dsTitle(22, weight: .bold))
                .foregroundStyle(theme.fg)
                .accessibilityIdentifier("guestFixture.auth")
            Button("Смотреть каталог без входа") {
                guestSessionId = UUID()
                authMessage = nil
                entry.enterGuestCatalog()
            }
            .buttonStyle(.bordered)
            .accessibilityIdentifier("guestFixture.enterCatalog")
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var appScreen: some View {
        VStack(spacing: 14) {
            Text(openedDetailId.map { "AppShell detail \($0)" } ?? "AppShell")
                .font(.dsTitle(22, weight: .bold))
                .foregroundStyle(theme.fg)
                .accessibilityIdentifier("guestFixture.appDetail")
            Button("Выйти") {
                signedIn = false
                openedDetailId = nil
                authMessage = nil
                isAuthorizing = false
                guestSessionId = UUID()
                entry.signedOut()
            }
            .buttonStyle(.bordered)
            .accessibilityIdentifier("guestFixture.signOut")
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func handleSignIn(returnToDetailId detailId: Int?) {
        guard !isAuthorizing else { return }
        entry.requestSignIn(returnToDetailId: detailId)
        if GuestCatalogFixture.pendingAuth {
            isAuthorizing = true
            return
        }
        if GuestCatalogFixture.cancelAuth {
            entry.signInEnded(success: false)
            authMessage = "Вход отменён"
            return
        }
        completeSignIn()
    }

    private func cancelPendingSignIn() {
        guard isAuthorizing else { return }
        isAuthorizing = false
        entry.signInEnded(success: false)
        authMessage = "Вход отменён"
    }

    private func completeSignIn() {
        isAuthorizing = false
        entry.signInEnded(success: true)
        openedDetailId = entry.consumePendingDetailId()
        signedIn = true
        authMessage = nil
    }
}
#endif

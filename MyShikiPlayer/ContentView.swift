//
//  ContentView.swift
//  MyShikiPlayer
//

import AppKit
import SwiftUI

@MainActor
struct ContentView: View {
    private enum StartupPhase: Equatable {
        case loading
        case auth
        case guest
        case app
    }

    @EnvironmentObject private var shikimoriAuth: ShikimoriAuthController
    // Singletons outlive the view, so they are observed, not owned.
    @ObservedObject private var networkLogs = NetworkLogStore.shared
    @ObservedObject private var updates = UpdateCheckService.shared
    @ObservedObject private var redirectConsent = OAuthRedirectConsentCoordinator.shared
    @State private var isLogPanelExpanded = false
    @State private var guestEntry = GuestEntryState()
    @State private var guestSessionId = UUID()
    @AppStorage("app.theme") private var themeId: String = AppTheme.autoOtakuId
    @AppStorage("settings.networkLogsEnabled") private var networkLogsEnabled: Bool = false
    @Environment(\.colorScheme) private var systemScheme

    private var theme: AppTheme {
        AppTheme.resolve(id: themeId, systemScheme: systemScheme)
    }

    private var guestCatalogConfiguration: ShikimoriConfiguration? {
        ShikimoriConfiguration.publicGuest()
    }

    var body: some View {
        Group {
            switch startupPhase {
            case .loading:
                LaunchLogoView()
                    .transition(.opacity)
            case .auth:
                authView
                    .transition(.opacity)
            case .guest:
                guestCatalogView
                    .transition(.opacity)
            case .app:
                AppShellView(
                    auth: shikimoriAuth,
                    updates: updates,
                    initialDetailId: guestEntry.pendingDetailId,
                    onInitialDetailHandled: { _ = guestEntry.consumePendingDetailId() }
                )
                .transition(.opacity)
            }
        }
        .background(theme.bg)
        .appTheme(theme)
        .animation(.easeInOut(duration: 0.2), value: startupPhase)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if networkLogsEnabled, shikimoriAuth.isLoggedIn {
                NetworkLogPanel(
                    logs: networkLogs,
                    isExpanded: $isLogPanelExpanded
                )
            }
        }
        .task {
            await shikimoriAuth.restoreSession()
        }
        .task(id: shikimoriAuth.profile?.id) {
            // List statuses feed the poster stripes on every screen and the
            // "not in my list" filter; one request per signed-in user.
            guard let config = shikimoriAuth.configuration, let userId = shikimoriAuth.profile?.id else { return }
            MyListIndex.shared.loadIfNeeded(configuration: config, userId: userId)
        }
        .task {
            // Run independently of the auth flow: a broken Shikimori session
            // shouldn't hide a release that contains the fix for it.
            await updates.checkInBackground()
        }
        .onDisappear {
            // Closing the main window should not leave OAuth callback wait hanging.
            shikimoriAuth.cancelPendingSignIn()
        }
        .onChange(of: shikimoriAuth.isLoggedIn) { _, isLoggedIn in
            if isLoggedIn {
                guestEntry.signInEnded(success: true)
            } else {
                guestEntry.signedOut()
            }
        }
        .onOpenURL { url in
            shikimoriAuth.handleOAuthCallback(url)
        }
        .alert("Ошибка", isPresented: Binding(
            get: { shikimoriAuth.alertMessage != nil },
            set: { if !$0 { shikimoriAuth.alertMessage = nil } }
        )) {
            Button("OK", role: .cancel) { shikimoriAuth.alertMessage = nil }
        } message: {
            Text(shikimoriAuth.alertMessage ?? "")
        }
        .sheet(item: Binding(
            get: { redirectConsent.pending },
            // Swipe-to-dismiss / programmatic close counts as a refusal.
            set: { if $0 == nil { redirectConsent.deny() } }
        )) { pending in
            OAuthRedirectConsentView(
                pending: pending,
                onApprove: { redirectConsent.approve() },
                onDeny: { redirectConsent.deny() }
            )
            .appTheme(theme)
        }
    }

    private var authView: some View {
        Group {
            if !shikimoriAuth.isConfigured {
                AuthGateView(
                    title: "Shikimori не настроен",
                    message: "В этой сборке вход в аккаунт недоступен.",
                    isBusy: false,
                    buttonTitle: nil,
                    buttonAction: nil,
                    secondaryButtonTitle: guestCatalogButtonTitle,
                    secondaryButtonAction: { enterGuestCatalog() }
                )
            } else if shikimoriAuth.requiresReauth {
                AuthGateView(
                    title: "Сессия истекла",
                    message: "Войдите в Shikimori заново, чтобы продолжить просмотр.",
                    isBusy: shikimoriAuth.isAuthorizing,
                    buttonTitle: "Войти заново",
                    buttonAction: { Task { await shikimoriAuth.signIn() } },
                    secondaryButtonTitle: guestCatalogButtonTitle,
                    secondaryButtonAction: { enterGuestCatalog() }
                )
            } else {
                AuthGateView(
                    title: "Вход в Shikimori",
                    message: "Войдите, чтобы смотреть аниме и вести свои списки. Каталог доступен без входа.",
                    isBusy: shikimoriAuth.isAuthorizing,
                    buttonTitle: "Войти через Shikimori",
                    buttonAction: { Task { await shikimoriAuth.signIn() } },
                    secondaryButtonTitle: guestCatalogButtonTitle,
                    secondaryButtonAction: { enterGuestCatalog() }
                )
            }
        }
    }

    private var guestCatalogButtonTitle: String? {
        guestCatalogConfiguration == nil ? nil : "Смотреть каталог без входа"
    }

    @ViewBuilder
    private var guestCatalogView: some View {
        if let configuration = guestCatalogConfiguration {
            GuestCatalogView(
                configuration: configuration,
                isSigningIn: shikimoriAuth.isAuthorizing,
                onBackToSignIn: { guestEntry.leaveGuestCatalog() },
                onSignIn: { detailId in
                    Task { await requestSignIn(returnToDetailId: detailId) }
                },
                onCancelSignIn: shikimoriAuth.isWaitingForBrowser ? { shikimoriAuth.cancelPendingSignIn() } : nil
            )
            .id(guestSessionId)
        } else {
            authView
        }
    }

    private func enterGuestCatalog() {
        guestSessionId = UUID()
        guestEntry.enterGuestCatalog()
    }

    private func requestSignIn(returnToDetailId: Int?) async {
        guard !shikimoriAuth.isAuthorizing else { return }
        guestEntry.requestSignIn(returnToDetailId: returnToDetailId)
        await shikimoriAuth.signIn()
        guestEntry.signInEnded(success: shikimoriAuth.isLoggedIn)
    }

    private var startupPhase: StartupPhase {
        if shikimoriAuth.isRestoringSession {
            return .loading
        }
        if shikimoriAuth.isLoggedIn {
            return .app
        }
        return guestEntry.isBrowsingCatalog ? .guest : .auth
    }
}

struct UserToolbarProfileView: View {
    let user: CurrentUser

    var body: some View {
        HStack(spacing: 8) {
            avatarView
            Text(user.nickname)
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private var avatarView: some View {
        if let url = avatarURL {
            CachedRemoteImage(
                url: url,
                contentMode: .fill,
                placeholder: {
                    Circle().fill(Color.secondary.opacity(0.2))
                        .overlay {
                            ProgressView().controlSize(.mini)
                        }
                },
                failure: {
                    fallbackAvatar
                }
            )
            .frame(width: 20, height: 20)
            .clipped()
            .clipShape(Circle())
        } else {
            fallbackAvatar
        }
    }

    private var fallbackAvatar: some View {
        Circle()
            .fill(Color.secondary.opacity(0.2))
            .overlay {
                Text(initials)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .frame(width: 20, height: 20)
    }

    private var avatarURL: URL? {
        let raw = user.image?.x48
            ?? user.image?.x64
            ?? user.image?.x80
            ?? user.image?.x160
            ?? user.avatar
        return raw?.shikimoriResolvedURL
    }

    private var initials: String {
        let parts = user.nickname.split(separator: " ")
        if parts.count >= 2 {
            let first = parts[0].prefix(1)
            let second = parts[1].prefix(1)
            return "\(first)\(second)".uppercased()
        }
        return String(user.nickname.prefix(1)).uppercased()
    }
}

private struct NetworkLogPanel: View {
    @ObservedObject var logs: NetworkLogStore
    @Binding var isExpanded: Bool
    @State private var filter: String = ""

    private var trimmedFilter: String {
        filter.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var filteredEntries: [NetworkLogStore.Entry] {
        let needle = trimmedFilter
        guard !needle.isEmpty else { return logs.entries }
        return logs.entries.filter { entry in
            entry.line.range(of: needle, options: .caseInsensitive) != nil
        }
    }

    private var counterLabel: String {
        let total = logs.entries.count
        let shown = filteredEntries.count
        if shown == total {
            return "Сетевые логи (\(total))"
        }
        return "Сетевые логи (\(shown)/\(total))"
    }

    var body: some View {
        VStack(spacing: 0) {
            headerRow
            if isExpanded {
                Divider()
                filterRow
                Divider()
                logList
            }
        }
        .background(.regularMaterial)
        .overlay(alignment: .top) {
            Divider()
        }
    }

    private var headerRow: some View {
        HStack(spacing: 10) {
            Button {
                withAnimation(.easeInOut(duration: 0.15)) {
                    isExpanded.toggle()
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "network")
                    Text(counterLabel)
                    Image(systemName: isExpanded ? "chevron.down" : "chevron.up")
                        .font(.caption2)
                }
            }
            .buttonStyle(.plain)

            Spacer()

            Button("Copy") {
                let text = filteredEntries.map(\.line).joined(separator: "\n")
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(text, forType: .string)
            }
            .disabled(filteredEntries.isEmpty)
            .help(trimmedFilter.isEmpty ? "Copy all log entries" : "Copy entries matching the filter")

            if isExpanded {
                Button("Clear") {
                    logs.clear()
                }
                .disabled(logs.entries.isEmpty)
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 30)
    }

    private var filterRow: some View {
        HStack(spacing: 6) {
            Image(systemName: "line.3.horizontal.decrease.circle")
                .foregroundStyle(.secondary)
            TextField("Фильтр (подстрока, без учёта регистра)", text: $filter)
                .textFieldStyle(.plain)
                .font(.system(size: 11, design: .monospaced))
            if !filter.isEmpty {
                Button {
                    filter = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("Очистить фильтр")
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 28)
    }

    private var logList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 8) {
                    ForEach(filteredEntries) { entry in
                        Text(entry.line)
                            .font(.system(size: 11, weight: .regular, design: .monospaced))
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .id(entry.id)
                    }
                }
                .padding(8)
            }
            .onChange(of: logs.entries.count) { _ in
                // Stick to the bottom only when the newest entry is visible
                // under the current filter; otherwise the user is likely
                // inspecting a filtered slice and a sudden jump is jarring.
                guard let last = logs.entries.last,
                      filteredEntries.contains(where: { $0.id == last.id })
                else { return }
                withAnimation(.linear(duration: 0.1)) {
                    proxy.scrollTo(last.id, anchor: .bottom)
                }
            }
        }
        .frame(height: 170)
    }
}

private struct AuthGateView: View {
    @Environment(\.appTheme) private var theme
    let title: String
    let message: String
    let isBusy: Bool
    let buttonTitle: String?
    let buttonAction: (() -> Void)?
    let secondaryButtonTitle: String?
    let secondaryButtonAction: (() -> Void)?

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "person.crop.circle.badge.key.fill")
                .font(.system(size: 44))
                .foregroundStyle(.tint)

            Text(title)
                .font(.title3.weight(.semibold))

            Text(message)
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .frame(maxWidth: 420)

            if let buttonTitle, let buttonAction {
                Button(action: buttonAction) {
                    Text(buttonTitle)
                        .frame(minWidth: 210)
                }
                .buttonStyle(.accent)
                .disabled(isBusy)
            }

            if let secondaryButtonTitle, let secondaryButtonAction {
                DSButton(variant: .secondary, action: secondaryButtonAction) {
                    Text(secondaryButtonTitle)
                        .frame(minWidth: 210)
                }
                .disabled(isBusy)
                .accessibilityIdentifier("auth.guestCatalog")
            }

            Group {
                if isBusy {
                    ProgressView()
                        .controlSize(.small)
                } else {
                    ProgressView()
                        .controlSize(.small)
                        .hidden()
                }
            }
            .frame(height: 16)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(24)
        .background(theme.bg)
    }
}

private struct LaunchLogoView: View {
    @Environment(\.appTheme) private var theme

    var body: some View {
        VStack {
            Spacer()
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .interpolation(.high)
                .frame(width: 200, height: 200)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(theme.bg)
    }
}

#Preview {
    ContentView()
        .environmentObject(ShikimoriAuthController())
}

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
                NetworkLogPanel(isExpanded: $isLogPanelExpanded)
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

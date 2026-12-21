//
//  PublicProfileSheet.swift
//  MyShikiPlayer
//
//  Read-only profile of a friend or topic author. Uses public ProfileRepo
//  data only: no settings, editing, library jumps, owner history or token.
//

import SwiftUI

struct PublicProfileSheet: View {
    @Environment(\.appTheme) private var theme
    @StateObject private var vm: ProfileViewModel
    @State private var failedToOpenSite = false

    let userId: Int
    let initialNickname: String?
    let currentUserId: Int?
    let configuration: ShikimoriConfiguration
    private let openSite: (URL) -> Bool
    let onOpenAnime: (Int) -> Void
    let onClose: () -> Void

    init(
        userId: Int,
        initialNickname: String?,
        configuration: ShikimoriConfiguration,
        currentUserId: Int? = nil,
        repository: ProfileRepository? = nil,
        openSite: @escaping (URL) -> Bool = { NSWorkspace.shared.open($0) },
        onOpenAnime: @escaping (Int) -> Void,
        onClose: @escaping () -> Void
    ) {
        self.userId = userId
        self.initialNickname = initialNickname
        self.configuration = configuration
        self.currentUserId = currentUserId
        self.openSite = openSite
        self.onOpenAnime = onOpenAnime
        self.onClose = onClose
        _vm = StateObject(wrappedValue: ProfileViewModel(
            repository: repository ?? ProfileRepo(session: URLSession(configuration: .ephemeral), publicOnly: true)
        ))
    }

    var body: some View {
        VStack(spacing: 0) {
            topBar.padding(20)
            ScrollView {
                content
            }
        }
        .alert("Не удалось открыть профиль на Shikimori", isPresented: $failedToOpenSite) {
            Button("Закрыть", role: .cancel) {}
        }
        .onExitCommand(perform: onClose)
        .frame(minWidth: 760, minHeight: 560)
        .background(theme.bg)
        .task(id: userId) {
            await vm.loadPublicProfile(configuration: configuration, userId: userId)
        }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 28) {
            if vm.snapshot == nil, !vm.isLoading, let err = vm.errorMessage {
                errorView(err)
            } else {
                ProfileContent(
                    snapshot: vm.snapshot, isLoading: vm.isLoading,
                    configuration: configuration, onOpenAnime: onOpenAnime, onOpenStatus: nil
                )
            }
            Spacer(minLength: 24)
        }
        .padding(.horizontal, 28)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var displayName: String {
        vm.profile?.nickname ?? initialNickname ?? "Профиль"
    }

    private var manageSiteURL: URL? {
        PublicProfileSiteLink.manageURL(
            profile: vm.profile,
            userId: userId,
            currentUserId: currentUserId,
            configuration: configuration
        )
    }

    private var topBar: some View {
        HStack(alignment: .center) {
            Text("Профиль")
                .font(.dsTitle(22, weight: .bold))
                .tracking(-0.3)
                .foregroundStyle(theme.fg)
                .accessibilityLabel(displayName)
                .accessibilityIdentifier("publicProfile.title")
            Spacer()
            if let siteURL = manageSiteURL {
                Button {
                    failedToOpenSite = !openSite(siteURL)
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "person.2")
                            .font(.system(size: 12, weight: .semibold))
                        Text("Дружба и игнорирование на Shikimori")
                            .font(.dsBody(12, weight: .medium))
                            .lineLimit(1)
                    }
                    .foregroundStyle(theme.accent)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(theme.chipBg)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .stroke(theme.line, lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)
                .help("Открыть профиль на Shikimori, чтобы добавить в друзья или игнорировать")
                .accessibilityLabel("Дружба и игнорирование на Shikimori")
                .accessibilityHint("Откроет профиль на сайте Shikimori в браузере")
                .accessibilityIdentifier("publicProfile.manageOnSite")
            }
            Button(action: onClose) {
                HStack(spacing: 6) {
                    DSIcon(name: .xmark, size: 12, weight: .semibold)
                    Text("Закрыть")
                        .font(.dsBody(12, weight: .medium))
                }
                .foregroundStyle(theme.fg2)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(theme.chipBg)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .stroke(theme.line, lineWidth: 1)
                )
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("publicProfile.close")
        }
    }

    private func errorView(_ message: String) -> some View {
        VStack(spacing: 10) {
            Text("Профиль недоступен")
                .font(.dsTitle(16, weight: .semibold))
                .foregroundStyle(theme.fg)
                .accessibilityIdentifier("publicProfile.error")
            Text(message)
                .font(.dsBody(12))
                .foregroundStyle(theme.fg3)
                .multilineTextAlignment(.center)
            Button("Повторить") {
                Task {
                    await vm.loadPublicProfile(
                        configuration: configuration, userId: userId, forceRefresh: true
                    )
                }
            }
            .buttonStyle(.bordered)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 80)
    }
}

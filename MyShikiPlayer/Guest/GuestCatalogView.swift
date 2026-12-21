//
//  GuestCatalogView.swift
//  MyShikiPlayer
//
//  Lightweight read-only catalog for signed-out browsing. It has its own
//  in-memory model and never touches owner caches, settings or account state.
//

import SwiftUI

enum GuestCatalogLayout: String, CaseIterable, Identifiable {
    case grid
    case list

    var id: String { rawValue }

    var title: String {
        switch self {
        case .grid: return "Сетка"
        case .list: return "Список"
        }
    }
}

@MainActor
struct GuestCatalogView: View {
    @Environment(\.appTheme) private var theme
    @StateObject private var model: GuestCatalogModel
    @State private var searchText: String = ""
    @State private var layout: GuestCatalogLayout = .grid
    @StateObject private var posterLoader: GuestPosterLoader
    private let isSigningIn: Bool
    private let onBackToSignIn: () -> Void
    private let onSignIn: (Int?) -> Void
    private let onCancelSignIn: (() -> Void)?

    init(
        configuration: ShikimoriConfiguration,
        service: GuestCatalogServing? = nil,
        isSigningIn: Bool = false,
        onBackToSignIn: @escaping () -> Void,
        onSignIn: @escaping (Int?) -> Void,
        onCancelSignIn: (() -> Void)? = nil
    ) {
        _model = StateObject(wrappedValue: GuestCatalogModel(
            service: service ?? GuestCatalogClient(configuration: configuration)
        ))
        _posterLoader = StateObject(wrappedValue: GuestPosterLoader(configuration: configuration))
        self.isSigningIn = isSigningIn
        self.onBackToSignIn = onBackToSignIn
        self.onSignIn = onSignIn
        self.onCancelSignIn = onCancelSignIn
    }

    var body: some View {
        ZStack {
            VStack(spacing: 0) {
                topBar
                if let item = model.selectedItem {
                    GuestAnimeDetailView(
                        item: item,
                        detail: model.detail,
                        isLoading: model.isDetailLoading,
                        errorMessage: model.detailErrorMessage,
                        posterLoader: posterLoader,
                        onBack: { model.closeDetail() },
                        onRetry: { model.retryDetail() },
                        onAddToList: { detail in onSignIn(detail.id) }
                    )
                } else {
                    catalogBody
                }
            }
            .disabled(isSigningIn)

            if isSigningIn {
                signingInOverlay
            }
        }
        .frame(minWidth: 650, minHeight: 460)
        .background(theme.bg)
        .task { model.loadInitialIfNeeded() }
        .onDisappear {
            model.cancelAll()
            posterLoader.cancelAll()
        }
    }

    private var signingInOverlay: some View {
        ZStack {
            theme.bg.opacity(0.65)
                .ignoresSafeArea()
            VStack(spacing: 12) {
                ProgressView().controlSize(.small)
                Text("Ожидание входа в Shikimori…")
                    .font(.dsTitle(17, weight: .semibold))
                    .foregroundStyle(theme.fg)
                if let onCancelSignIn {
                    Text("Завершите вход в браузере.")
                        .font(.dsBody(12))
                        .foregroundStyle(theme.fg2)
                    Button("Отменить вход", action: onCancelSignIn)
                        .buttonStyle(.bordered)
                        .keyboardShortcut(.cancelAction)
                        .accessibilityIdentifier("guest.cancelSignIn")
                }
            }
            .padding(22)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(theme.card)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(theme.line, lineWidth: 1)
            )
            .accessibilityIdentifier("guest.signingInOverlay")
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var topBar: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("ГОСТЕВОЙ ПРОСМОТР")
                    .font(.dsLabel(10))
                    .tracking(1.2)
                    .foregroundStyle(theme.fg3)
                Text("Каталог Shikimori")
                    .font(.dsTitle(22, weight: .bold))
                    .foregroundStyle(theme.fg)
            }
            Spacer(minLength: 12)
            DSButton("Назад ко входу", variant: .secondary, size: .small, action: onBackToSignIn)
                .accessibilityIdentifier("guest.backToAuth")
            DSButton("Войти", size: .small) {
                onSignIn(model.confirmedDetailId)
            }
            .accessibilityIdentifier("guest.signIn")
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 14)
        .overlay(alignment: .bottom) {
            Rectangle().fill(theme.line).frame(height: 1)
        }
    }

    private var catalogBody: some View {
        VStack(alignment: .leading, spacing: 16) {
            searchControls
            catalogContent
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var searchControls: some View {
        HStack(spacing: 10) {
            TextField("Поиск по каталогу", text: $searchText)
                .textFieldStyle(.roundedBorder)
                .onSubmit { model.search(searchText) }
                .accessibilityIdentifier("guest.searchField")
            DSButton("Найти", variant: .secondary, size: .small) { model.search(searchText) }
                .accessibilityIdentifier("guest.search")
            if !searchText.isEmpty || !model.submittedSearch.isEmpty {
                DSButton("Сбросить", variant: .ghost, size: .small) {
                    searchText = ""
                    model.search("")
                }
                .accessibilityIdentifier("guest.searchReset")
            }
            Spacer(minLength: 12)
            HStack(spacing: 2) {
                layoutButton(.grid)
                layoutButton(.list)
            }
            .padding(3)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(theme.chipBg)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(theme.chipBr, lineWidth: 1)
            )
        }
    }

    private func layoutButton(_ option: GuestCatalogLayout) -> some View {
        let active = layout == option
        return Button {
            layout = option
        } label: {
            Text(option.title)
                .font(.dsBody(12, weight: .semibold))
                .foregroundStyle(active ? theme.onAccent : theme.fg2)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(active ? theme.accent : Color.clear)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("guest.layout.\(option.rawValue)")
    }

    @ViewBuilder
    private var catalogContent: some View {
        if model.isLoading && model.items.isEmpty {
            VStack(spacing: 10) {
                ProgressView().controlSize(.small)
                Text("Загружаем каталог…")
                    .font(.dsBody(13))
                    .foregroundStyle(theme.fg3)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .accessibilityIdentifier("guest.loading")
        } else if let error = model.errorMessage, model.items.isEmpty {
            VStack(spacing: 10) {
                Text("Не удалось загрузить каталог")
                    .font(.dsTitle(16))
                    .foregroundStyle(theme.fg)
                Text(error)
                    .font(.dsBody(13))
                    .foregroundStyle(theme.fg2)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 480)
                    .accessibilityIdentifier("guest.error")
                Button("Повторить") { model.retry() }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("guest.retry")
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if model.items.isEmpty {
            Text("Ничего не найдено")
                .font(.dsBody(14))
                .foregroundStyle(theme.fg3)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .accessibilityIdentifier("guest.empty")
        } else {
            ScrollView(showsIndicators: true) {
                VStack(alignment: .leading, spacing: 14) {
                    switch layout {
                    case .grid:
                        LazyVGrid(
                            columns: [GridItem(.adaptive(minimum: 180), spacing: 14, alignment: .top)],
                            alignment: .leading,
                            spacing: 14
                        ) {
                            ForEach(model.items, id: \.id) { item in
                                GuestCatalogCard(
                                    item: item,
                                    layout: .grid,
                                    posterLoader: posterLoader
                                ) {
                                    model.select(item)
                                }
                            }
                        }
                    case .list:
                        LazyVStack(alignment: .leading, spacing: 10) {
                            ForEach(model.items, id: \.id) { item in
                                GuestCatalogCard(
                                    item: item,
                                    layout: .list,
                                    posterLoader: posterLoader
                                ) {
                                    model.select(item)
                                }
                            }
                        }
                    }
                    footer
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    @ViewBuilder
    private var footer: some View {
        if let error = model.loadMoreErrorMessage {
            HStack(spacing: 10) {
                Text(error)
                    .font(.dsBody(12))
                    .foregroundStyle(theme.fg3)
                    .accessibilityIdentifier("guest.loadMoreError")
                Button("Повторить") { model.loadNextPage() }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("guest.loadMoreRetry")
            }
            .frame(maxWidth: .infinity, alignment: .center)
            .padding(.top, 8)
        } else if model.isLoadingMore {
            HStack {
                Spacer()
                ProgressView().controlSize(.small)
                Spacer()
            }
            .padding(.top, 10)
        } else if model.reachedEnd {
            Text("Конец списка")
                .font(.dsLabel(10))
                .tracking(1.2)
                .foregroundStyle(theme.fg3)
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(.top, 8)
                .accessibilityIdentifier("guest.end")
        } else if !model.items.isEmpty {
            HStack {
                Spacer()
                DSButton("Загрузить ещё", variant: .secondary, size: .small) { model.loadNextPage() }
                    .accessibilityIdentifier("guest.loadMore")
                Spacer()
            }
            .padding(.top, 8)
        }
    }
}

struct GuestPosterPlaceholder: View {
    @Environment(\.appTheme) private var theme

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(theme.bg2)
            LinearGradient(
                colors: [theme.accent.opacity(0.22), theme.bg2],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            Image(systemName: "sparkles.tv")
                .font(.system(size: 24, weight: .semibold))
                .foregroundStyle(theme.fg3)
        }
        .accessibilityHidden(true)
    }
}

private struct GuestCatalogCard: View {
    @Environment(\.appTheme) private var theme
    let item: AnimeListItem
    let layout: GuestCatalogLayout
    let posterLoader: GuestPosterLoader
    let onOpen: () -> Void

    var body: some View {
        Button(action: onOpen) {
            switch layout {
            case .grid: gridBody
            case .list: listBody
            }
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("guest.card.\(item.id)")
        .accessibilityLabel(title)
    }

    private var title: String {
        item.displayTitle(for: .russian)
    }

    private var alternateTitle: String? {
        item.alternateTitle(for: .russian)
    }

    private var metaText: String {
        var parts: [String] = []
        if let date = item.releasedOn ?? item.airedOn, date.count >= 4 {
            parts.append(String(date.prefix(4)))
        }
        if let kind = item.kind?.uppercased(), !kind.isEmpty {
            parts.append(kind)
        }
        if let episodes = item.episodes, episodes > 0 {
            parts.append("\(episodes) эп")
        }
        if let status = item.statusShortLabel {
            parts.append(status)
        }
        return parts.joined(separator: " · ")
    }

    private var gridBody: some View {
        VStack(alignment: .leading, spacing: 8) {
            GuestPosterImage(loader: posterLoader, itemId: item.id, image: item.image)
                .aspectRatio(2.0 / 3.0, contentMode: .fit)
            Text(title)
                .font(.dsBody(13, weight: .semibold))
                .foregroundStyle(theme.fg)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
            if let alternateTitle {
                Text(alternateTitle)
                    .font(.dsMono(10, weight: .medium))
                    .foregroundStyle(theme.fg3)
                    .lineLimit(1)
            }
            Text(metaText)
                .font(.dsBody(11))
                .foregroundStyle(theme.fg3)
                .lineLimit(1)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(theme.card)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(theme.line, lineWidth: 1)
        )
    }

    private var listBody: some View {
        HStack(alignment: .center, spacing: 14) {
            GuestPosterImage(loader: posterLoader, itemId: item.id, image: item.image)
                .frame(width: 54, height: 80)
            VStack(alignment: .leading, spacing: 4) {
                if let alternateTitle {
                    Text(alternateTitle)
                        .font(.dsMono(10, weight: .medium))
                        .foregroundStyle(theme.fg3)
                        .lineLimit(1)
                }
                Text(title)
                    .font(.dsBody(14, weight: .semibold))
                    .foregroundStyle(theme.fg)
                    .lineLimit(1)
                Text(metaText)
                    .font(.dsBody(11))
                    .foregroundStyle(theme.fg3)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let score = item.score, !score.isEmpty {
                Text(score)
                    .font(.dsMono(12, weight: .semibold))
                    .foregroundStyle(theme.fg2)
            }
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(theme.card)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(theme.line, lineWidth: 1)
        )
    }
}

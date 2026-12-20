import SwiftUI

/// Local temporary catalog slice shown over an anime card. Reuses the regular
/// Explore + filter pipeline with a transient filter that never saves to disk.
struct CatalogQuickSelectionView: View {
    @Environment(\.appTheme) private var theme
    let selection: CatalogQuickFilter
    let configuration: ShikimoriConfiguration
    let onOpenAnime: (AnimeListItem) -> Void
    let onBack: () -> Void
    @StateObject private var model: ExploreViewModel
    @StateObject private var filter: AnimeFilterViewModel

    init(
        selection: CatalogQuickFilter,
        configuration: ShikimoriConfiguration,
        onOpenAnime: @escaping (AnimeListItem) -> Void,
        onBack: @escaping () -> Void
    ) {
        self.selection = selection
        self.configuration = configuration
        self.onOpenAnime = onOpenAnime
        self.onBack = onBack
        let filter = AnimeFilterViewModel(scope: "details.quick", persists: false)
        selection.apply(to: filter)
        _filter = StateObject(wrappedValue: filter)
        #if DEBUG
        _model = StateObject(wrappedValue: ExploreViewModel(pageLoader: ShikicinemaFixture.quickCatalogPageLoader))
        #else
        _model = StateObject(wrappedValue: ExploreViewModel())
        #endif
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Rectangle()
                .fill(theme.line)
                .frame(height: 1)
            content
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(theme.bg)
        .onExitCommand(perform: onBack)
        .task { await reload() }
        .onDisappear { model.clear() }
    }

    private var header: some View {
        HStack(spacing: 12) {
            DSButton("Назад", variant: .secondary, size: .small, action: onBack)
                .keyboardShortcut(.cancelAction)
                .accessibilityIdentifier("quickCatalog.back")
            Text(selection.title)
                .font(.dsTitle(22, weight: .bold))
                .foregroundStyle(theme.fg)
                .accessibilityIdentifier("quickCatalog.title")
            Spacer()
        }
        .padding(.horizontal, 40)
        .padding(.vertical, 14)
    }

    @ViewBuilder
    private var content: some View {
        if model.isLoading && model.items.isEmpty {
            VStack(spacing: 10) {
                ProgressView().controlSize(.small)
                Text("Загружаем подборку…")
                    .font(.dsBody(13))
                    .foregroundStyle(theme.fg3)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let error = model.errorMessage, model.items.isEmpty {
            VStack(spacing: 10) {
                Text("Не удалось загрузить подборку")
                    .font(.dsTitle(16))
                    .foregroundStyle(theme.fg)
                Text(error)
                    .font(.dsBody(13))
                    .foregroundStyle(theme.fg2)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 480)
                DSButton("Повторить", variant: .secondary) {
                    Task { await reload() }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if model.items.isEmpty {
            Text("Ничего не найдено")
                .font(.dsBody(14))
                .foregroundStyle(theme.fg3)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView(showsIndicators: true) {
                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 150, maximum: 190), spacing: 14)],
                    alignment: .leading,
                    spacing: 14
                ) {
                    ForEach(model.items, id: \.id) { item in
                        CatalogCard(item: item) { onOpenAnime(item) }
                            .accessibilityIdentifier("quickCatalog.card.\(item.id)")
                            .onAppear {
                                guard item.id == model.items.last?.id else { return }
                                model.loadMoreIfNeeded(configuration: configuration)
                            }
                    }
                }
                .padding(.horizontal, 40)
                .padding(.vertical, 18)

                if model.errorMessage != nil {
                    DSButton("Повторить загрузку", variant: .secondary) {
                        model.loadMoreIfNeeded(configuration: configuration)
                    }
                    .padding(.bottom, 18)
                } else if model.isLoadingMore {
                    ProgressView()
                        .controlSize(.small)
                        .padding(.bottom, 18)
                }
            }
        }
    }

    private func reload() async {
        await model.reload(configuration: configuration, filter: filter).value
    }
}

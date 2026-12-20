import SwiftUI

struct LibraryRateMenu: View {
    @AppStorage(SettingsKeys.titleLanguage) private var titleLanguage: TitleLanguage = .russian
    let model: AnimeListViewModel
    let item: AnimeListViewModel.Item
    let configuration: ShikimoriConfiguration
    let userId: Int
    @Binding var editor: UserRateEditorViewModel?

    private var editorService: UserRateEditing {
        #if DEBUG
        if LibraryFixture.enabled { return LibraryFixture.rateService }
        #endif

        return UserRateMutationService.shared
    }

    var body: some View {
        let busy = model.isLoading || model.isUpdating || model.hasPendingEpisodes

        Button("Редактировать запись") {
            editor = UserRateEditorViewModel(
                configuration: configuration,
                userId: userId,
                animeId: item.shikimoriId,
                rateId: item.id,
                title: item.displayTitle(for: titleLanguage),
                episodeLimit: item.episodeLimit,
                mutations: editorService
            )
        }
        .disabled(busy)
        .accessibilityIdentifier("library.menu.editRate")

        Divider()

        Button("+1 серия") {
            Task { await model.incrementEpisode(for: item, configuration: configuration, userId: userId) }
        }
        .disabled(!model.canQueueEpisode || item.nextWatchedEpisode == nil)

        LibraryStatusMenu(currentStatus: item.status, isUpdating: busy) { status in
            Task { await model.setStatus(for: item, status: status, configuration: configuration, userId: userId) }
        }

        Menu("Оценить") {
            ForEach(1...10, id: \.self) { value in
                Button("\(value)") {
                    Task { await model.setScore(for: item, score: value, configuration: configuration, userId: userId) }
                }
                .disabled(item.score == value)
            }
            Divider()
            Button("Снять оценку") {
                Task { await model.setScore(for: item, score: 0, configuration: configuration, userId: userId) }
            }
            .disabled(item.score <= 0)
        }
        .disabled(busy)
    }
}

struct LibraryStatusMenu: View {
    let currentStatus: String?
    let isUpdating: Bool
    let onSelect: (AnimeListViewModel.StatusTab) -> Void

    var body: some View {
        Menu("Изменить статус") {
            ForEach(AnimeListViewModel.StatusTab.allCases, id: \.self) { status in
                if status != .all {
                    Button(status.title) {
                        onSelect(status)
                    }
                    .disabled(isUpdating || currentStatus == status.rawValue)
                }
            }
        }
        .disabled(isUpdating)
    }
}

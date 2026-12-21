import SwiftUI

struct ProfileContent: View {
    @Environment(\.appTheme) private var theme
    let snapshot: ProfileRepo.Snapshot?
    let isLoading: Bool
    let configuration: ShikimoriConfiguration?
    let onOpenAnime: (Int) -> Void
    let onOpenStatus: ((AnimeListViewModel.StatusTab) -> Void)?

    var body: some View {
        if let snapshot {
            let stats = ProfileStatistics(stats: snapshot.profile.stats)
            ProfileHero(profile: snapshot.profile)
            HStack(spacing: 14) {
                ProfileStatCard(value: "\(stats.totalTitles)", label: "Тайтлов")
                ProfileStatCard(
                    value: "\(stats.totalWatchedEpisodes)", label: "Серий",
                    caption: onOpenStatus == nil ? nil : "Считаем по просмотренным статусам"
                )
                ProfileStatCard(
                    value: stats.averageScore.map { String(format: "%.2f", $0) } ?? "—",
                    label: "Средняя оценка"
                )
                ProfileStatCard(value: "\(snapshot.favouriteCount)", label: "Избранное")
            }
            if !stats.statusBuckets.isEmpty {
                sectionBlock(title: "Списки") {
                    ProfileStatusBar(buckets: stats.statusBuckets, onSelectStatus: onOpenStatus)
                }
            }
            if let average = stats.averageScore {
                sectionBlock(title: "Оценки") {
                    ProfileRatingChart(bins: stats.ratingHistogram, average: average)
                }
            }
            if snapshot.favouriteCount > 0 {
                sectionBlock(title: "Избранное") {
                    ProfileFavouriteEntitiesGrid(
                        anime: snapshot.favourites, characters: snapshot.favouriteCharacters,
                        people: snapshot.favouritePeople, configuration: configuration,
                        onOpenAnime: onOpenAnime
                    )
                }
            }
        } else if isLoading {
            ProgressView().controlSize(.small)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 80)
        }
    }

    private func sectionBlock<Content: View>(
        title: String,
        @ViewBuilder content: @escaping () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.dsTitle(20, weight: .bold))
                .tracking(-0.3)
                .foregroundStyle(theme.fg)
            content()
                .padding(18)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(theme.card)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(theme.line, lineWidth: 1)
                )
        }
    }
}

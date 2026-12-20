//
//  ScheduleView.swift
//  MyShikiPlayer
//
//  Ongoing calendar: vertical sections per day (Today, Tomorrow, …),
//  each containing a 6-column card grid. Time zone follows the device.
//  Search and list filters work locally over the loaded schedule.
//

import SwiftUI

struct ScheduleView: View {
    @Environment(\.appTheme) private var theme
    @ObservedObject var auth: ShikimoriAuthController
    @ObservedObject private var myList = MyListIndex.shared
    @StateObject private var vm = ScheduleViewModel()
    @State private var query = ""
    @State private var listFilter: ScheduleListFilter = .all
    @FocusState private var isSearchFocused: Bool

    let onOpenDetails: (Int) -> Void

    var body: some View {
        let sections = visibleSections
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                header
                    .padding(.top, 24)
                    .padding(.bottom, 18)

                content(sections)

                Spacer(minLength: 48)
            }
            .padding(.horizontal, 40)
            .frame(maxWidth: 1440)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(theme.bg)
        .task {
            guard let config = auth.configuration else { return }
            loadMyListIfNeeded()
            await vm.reload(configuration: config)
        }
        .onChange(of: myList.resetGeneration) { _, _ in
            loadMyListIfNeeded()
        }
    }

    // MARK: - Header

    private var header: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Расписание онгоингов")
                    .font(.dsTitle(28, weight: .bold))
                    .tracking(-0.4)
                    .foregroundStyle(theme.fg)
                Text("Ближайшие 7 дней · локальное время")
                    .font(.dsBody(12))
                    .foregroundStyle(theme.fg3)
                    .padding(.top, 2)
            }

            HStack(spacing: 12) {
                ScheduleSearchField(text: $query, focused: $isSearchFocused)
                    .frame(maxWidth: 320)

                Spacer(minLength: 8)

                HStack(spacing: 6) {
                    ForEach(ScheduleListFilter.allCases) { item in
                        DSChip(title: item.title, isActive: listFilter == item) {
                            listFilter = item
                        }
                        .accessibilityIdentifier("schedule.filter.\(item.rawValue)")
                        .accessibilityAddTraits(listFilter == item ? .isSelected : [])
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Content

    @ViewBuilder
    private func content(_ sections: [ScheduleDaySection]) -> some View {
        if vm.isLoading && vm.sections.isEmpty {
            loadingState("Загружаем расписание…")
        } else if let message = vm.errorMessage, vm.sections.isEmpty {
            scheduleErrorState(message)
        } else if isWaitingForMyList {
            loadingState("Загружаем ваш список…")
        } else if didFailLoadingMyList {
            myListErrorState
        } else if vm.sections.isEmpty {
            Text("На ближайшую неделю ничего не запланировано.")
                .font(.dsBody(13))
                .foregroundStyle(theme.fg3)
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(.vertical, 60)
        } else if sections.isEmpty {
            noMatchesState
        } else {
            ForEach(sections) { section in
                daySection(section)
            }
        }
    }

    private func daySection(_ section: ScheduleDaySection) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .lastTextBaseline, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    if let kicker = Self.relativeKicker(for: section.day) {
                        Text(kicker)
                            .font(.dsLabel(10, weight: .bold))
                            .tracking(1.8)
                            .foregroundStyle(theme.accent)
                    }
                    Text(Self.titleFor(day: section.day))
                        .font(.dsTitle(20, weight: .bold))
                        .tracking(-0.3)
                        .foregroundStyle(theme.fg)
                }
                Spacer()
                Text("\(section.entries.count) \(Self.episodeWord(section.entries.count))")
                    .font(.dsMono(11))
                    .foregroundStyle(theme.fg3)
            }
            .padding(.top, 28)
            .padding(.bottom, 14)

            LazyVGrid(columns: cols(6), alignment: .leading, spacing: 14) {
                ForEach(section.entries, id: \.anime.id) { entry in
                    ScheduleEntryCard(entry: entry) { onOpenDetails(entry.anime.id) }
                }
            }
        }
    }

    private var noMatchesState: some View {
        VStack(spacing: 10) {
            Text("Ничего не найдено")
                .font(.dsTitle(16, weight: .semibold))
                .foregroundStyle(theme.fg)
            Text("Попробуйте изменить запрос или выбрать другой фильтр.")
                .font(.dsBody(12))
                .foregroundStyle(theme.fg3)
                .multilineTextAlignment(.center)
            DSButton("Сбросить", variant: .secondary, size: .small) {
                query = ""
                listFilter = .all
            }
            .accessibilityIdentifier("schedule.resetFilters")
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 60)
    }

    private func loadingState(_ title: String) -> some View {
        VStack(spacing: 10) {
            ProgressView().controlSize(.small)
            Text(title)
                .font(.dsBody(13))
                .foregroundStyle(theme.fg3)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 60)
    }

    private func scheduleErrorState(_ message: String) -> some View {
        VStack(spacing: 10) {
            Text("Не удалось загрузить расписание")
                .font(.dsTitle(16, weight: .semibold))
                .foregroundStyle(theme.fg)
            Text(message)
                .font(.dsBody(12))
                .foregroundStyle(theme.fg3)
                .multilineTextAlignment(.center)
            DSButton("Повторить", variant: .secondary, size: .small) {
                retrySchedule()
            }
            .accessibilityIdentifier("schedule.retry")
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 60)
    }

    private var myListErrorState: some View {
        VStack(spacing: 10) {
            Text("Не удалось загрузить ваш список")
                .font(.dsTitle(16, weight: .semibold))
                .foregroundStyle(theme.fg)
            Text("Повторите попытку или выберите «Все», чтобы смотреть расписание без фильтра.")
                .font(.dsBody(12))
                .foregroundStyle(theme.fg3)
                .multilineTextAlignment(.center)
            HStack(spacing: 8) {
                DSButton("Повторить", variant: .secondary, size: .small) {
                    loadMyListIfNeeded()
                }
                .accessibilityIdentifier("schedule.retryMyList")
                DSButton("Показать все", variant: .ghost, size: .small) {
                    listFilter = .all
                }
                .accessibilityIdentifier("schedule.showAll")
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 60)
    }

    // MARK: - Data

    private var visibleSections: [ScheduleDaySection] {
        ScheduleFiltering.apply(
            query: query,
            filter: listFilter,
            statuses: myList.statuses,
            to: vm.sections
        )
    }

    private var isWaitingForMyList: Bool {
        listFilter.needsMyList && !myList.isReady && !myList.loadFailed
    }

    private var didFailLoadingMyList: Bool {
        listFilter.needsMyList && !myList.isReady && myList.loadFailed
    }

    private func loadMyListIfNeeded() {
        guard let config = auth.configuration, let userId = auth.profile?.id else { return }
        myList.loadIfNeeded(configuration: config, userId: userId)
    }

    private func retrySchedule() {
        guard let config = auth.configuration else { return }
        Task { await vm.reload(configuration: config, forceRefresh: true) }
    }

    // MARK: - Helpers

    private func cols(_ count: Int) -> [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: 14, alignment: .top), count: count)
    }

    /// "СЕГОДНЯ" / "ЗАВТРА" only. Other days don't get a kicker — the dated
    /// title ("Среда, 23 апреля") is enough on its own.
    private static func relativeKicker(for day: Date) -> String? {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        let diff = calendar.dateComponents([.day], from: today, to: day).day ?? 0
        switch diff {
        case 0: return "СЕГОДНЯ"
        case 1: return "ЗАВТРА"
        default: return nil
        }
    }

    /// "Wednesday, April 23" — full human-readable date.
    private static let dayTitleFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "ru_RU")
        f.dateFormat = "EEEE, d MMMM"
        return f
    }()

    private static func titleFor(day: Date) -> String {
        dayTitleFormatter.string(from: day).capitalizedFirst
    }

    private static func episodeWord(_ count: Int) -> String {
        let rem100 = count % 100
        if rem100 >= 11 && rem100 <= 14 { return "серий" }
        switch count % 10 {
        case 1: return "серия"
        case 2, 3, 4: return "серии"
        default: return "серий"
        }
    }
}

private extension String {
    var capitalizedFirst: String {
        guard let first = first else { return self }
        return String(first).uppercased() + dropFirst()
    }
}

//
//  AnimeFranchiseSection.swift
//  MyShikiPlayer
//
//  Franchise card block: mainline/all-parts toggle, current season marker,
//  nearest unwatched continuation and the existing date-sorted cards.
//

import SwiftUI

enum AnimeFranchiseMode: String, CaseIterable, Identifiable {
    case mainline
    case all
    var id: String { rawValue }
    var title: String {
        switch self {
        case .mainline: return "Основная линия"
        case .all:      return "Все части"
        }
    }
}

struct AnimeFranchiseSection: View {
    @Environment(\.appTheme) private var theme
    @ObservedObject private var myList = MyListIndex.shared
    @StateObject private var loader = AnimeFranchiseLoader()
    @AppStorage(SettingsKeys.titleLanguage) private var language: TitleLanguage = .russian
    @State private var hasAppeared = false
    @State private var mode: AnimeFranchiseMode = .mainline

    let animeId: Int
    let currentTitle: String
    let configuration: ShikimoriConfiguration
    let items: [AnimeListItem]
    let relationLabels: [Int: String]
    let relatedManga: [RelatedMangaItem]
    let onOpen: (AnimeListItem) -> Void
    let onSetStatus: ((AnimeListItem, AnimeListViewModel.StatusTab) -> Void)?
    let isStatusUpdating: Bool

    var body: some View {
        let plan = AnimeFranchisePlan.build(
            currentId: animeId,
            response: loader.response,
            fallbackItems: items
        )
        let source = mode == .mainline ? plan.mainlineItems : AnimeFranchisePlan.sortedByRelease(items)
        let displayedItems = source.filter { $0.id != animeId }

        VStack(alignment: .leading, spacing: 12) {
            if !displayedItems.isEmpty {
                summary(next: plan.nextUnwatched { myList.status(for: $0) })
                modeSwitch(showOptions: plan.isTrustedChain)
                SimilarSection(
                    items: displayedItems,
                    limit: displayedItems.count,
                    onOpen: onOpen,
                    relationLabels: relationLabels,
                    onSetStatus: onSetStatus,
                    isStatusUpdating: isStatusUpdating
                )
            }
            if !relatedManga.isEmpty {
                RelatedMangaLinks(items: relatedManga, configuration: configuration)
                    .padding(.top, displayedItems.isEmpty ? 0 : 12)
            }
        }
        .onScrollVisibilityChange(threshold: 0.01) { visible in
            if visible { hasAppeared = true }
        }
        .task(id: hasAppeared && !items.isEmpty) {
            guard hasAppeared, !items.isEmpty else { return }
            await loader.load(animeId: animeId, configuration: configuration)
        }
    }

    @ViewBuilder
    private func summary(next: AnimeListItem?) -> some View {
        if !currentTitle.isEmpty || next != nil {
            VStack(alignment: .leading, spacing: 6) {
                if !currentTitle.isEmpty {
                    HStack(spacing: 6) {
                        Text("ТЕКУЩИЙ СЕЗОН")
                            .font(.dsMono(10, weight: .semibold))
                            .tracking(1.1)
                            .foregroundStyle(theme.accent)
                        Text(currentTitle)
                            .font(.dsBody(12, weight: .semibold))
                            .foregroundStyle(theme.fg)
                            .lineLimit(1)
                    }
                    .accessibilityIdentifier("details.franchise.current")
                }
                if let next {
                    Button {
                        onOpen(next)
                    } label: {
                        HStack(spacing: 6) {
                            Text("ДАЛЕЕ")
                                .font(.dsMono(10, weight: .semibold))
                                .tracking(1.1)
                                .foregroundStyle(theme.fg3)
                            Text(next.displayTitle(for: language))
                                .font(.dsBody(12, weight: .semibold))
                                .foregroundStyle(theme.accent)
                                .lineLimit(1)
                            Image(systemName: "chevron.right")
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundStyle(theme.accent)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("Ближайшее непросмотренное продолжение")
                    .accessibilityLabel("Ближайшее непросмотренное продолжение: \(next.displayTitle(for: language))")
                    .accessibilityIdentifier("details.franchise.next")
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(theme.chipBg)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(theme.chipBr, lineWidth: 1)
            )
        }
    }

    private func modeSwitch(showOptions: Bool) -> some View {
        HStack(spacing: 8) {
            ForEach(showOptions ? AnimeFranchiseMode.allCases : []) { option in
                let active = mode == option
                Button {
                    mode = option
                } label: {
                    Text(option.title)
                        .font(.dsBody(12, weight: active ? .semibold : .medium))
                        .foregroundStyle(active ? theme.fg : theme.fg2)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(active ? theme.chipBg : Color.clear)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .stroke(active ? theme.chipBr : theme.line, lineWidth: 1)
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(active ? .isSelected : [])
                .accessibilityIdentifier("details.franchise.mode.\(option.rawValue)")
            }
            Spacer(minLength: 8)
            Text("По дате выхода")
                .font(.dsMono(10))
                .foregroundStyle(theme.fg3)
                .accessibilityIdentifier("details.franchise.orderNote")
            if case .failed = loader.state {
                Button("Повторить") {
                    Task { await loader.retry(animeId: animeId, configuration: configuration) }
                }
                .buttonStyle(.plain)
                .font(.dsBody(11, weight: .semibold))
                .foregroundStyle(theme.accent)
                .accessibilityIdentifier("details.franchise.retry")
            }
        }
    }
}

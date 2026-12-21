//
//  DetailsHero.swift
//  MyShikiPlayer
//
//  Top "cinematic" section of the detail screen: blurred backdrop derived
//  from the same poster + gradient into the theme background + poster card
//  on the left, title/chips/meta/buttons on the right.
//

import AppKit
import SwiftUI

struct DetailsHero: View {
    @Environment(\.appTheme) private var theme
    @ObservedObject var vm: AnimeDetailsViewModel
    let onWatch: () -> Void
    let onShowTranslations: () -> Void
    let onToggleFavorite: () -> Void
    let onOpenOnShikimori: () -> Void
    let onCopyLink: () -> Void
    let onOpenTopic: () -> Void
    let onOpenCatalogFilter: (CatalogQuickFilter) -> Void
    let statusButton: AnyView
    let studioButton: AnyView
    let externalLinksButton: AnyView
    @Binding var linkCopiedFlash: Bool

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            backdrop
            gradient
            content
        }
        .frame(minHeight: 440)
        .clipped()
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(theme.line)
                .frame(height: 1)
        }
    }

    // MARK: - Layers

    private var backdrop: some View {
        Group {
            if let url = heroURL {
                CachedRemoteImage(
                    url: url,
                    contentMode: .fill,
                    placeholder: { theme.bg2 },
                    failure: { theme.bg2 }
                )
            } else {
                theme.bg2
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var gradient: some View {
        LinearGradient(
            stops: [
                .init(color: theme.bg, location: 0),
                .init(color: theme.bg.opacity(0.9), location: 0.45),
                .init(color: theme.bg.opacity(0), location: 1),
            ],
            startPoint: .bottom,
            endPoint: .top
        )
    }

    private var content: some View {
        HStack(alignment: .bottom, spacing: 28) {
            posterCard
                .frame(width: 200, height: 300)

            VStack(alignment: .leading, spacing: 0) {
                chipsRow
                    .padding(.bottom, 12)
                romajiLine
                    .padding(.bottom, 6)
                titleText
                    .padding(.bottom, 16)
                metaRow
                    .padding(.bottom, 12)
                catalogFilterRow
                    .padding(.bottom, 16)
                actionsRow
            }
            .padding(.bottom, 10)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 40)
        .padding(.top, 80)
        .padding(.bottom, 28)
        .frame(maxWidth: 1440, alignment: .leading)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private extension DetailsHero {
    // MARK: - Pieces

    private var posterCard: some View {
        Group {
            if let url = heroURL {
                CachedRemoteImage(
                    url: url,
                    contentMode: .fill,
                    placeholder: { theme.bg2 },
                    failure: { theme.bg2 }
                )
            } else {
                theme.bg2
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(Color.white.opacity(0.1), lineWidth: 1)
        )
        .shadow(color: Color.black.opacity(0.5), radius: 20, x: 0, y: 20)
    }

    @ViewBuilder
    private var chipsRow: some View {
        HStack(spacing: 8) {
            if let status = vm.detail?.status, !status.isEmpty {
                DSChip(title: statusLabel(status), isActive: true, size: .small, mono: true)
            }
            if let season = seasonLabel {
                DSChip(title: season, size: .small, mono: true)
            }
            if let rating = vm.detail?.rating, !rating.isEmpty {
                DSChip(title: ratingLabel(rating), size: .small, mono: true)
            }
        }
    }

    @ViewBuilder
    private var romajiLine: some View {
        if !vm.romajiTitle.isEmpty {
            Text(vm.romajiTitle)
                .font(.dsMono(12, weight: .medium))
                .tracking(2)
                .foregroundStyle(theme.fg3)
        }
    }

    private var titleText: some View {
        Text(vm.title)
            .font(.dsDisplay(56, weight: .heavy))
            .tracking(-1.5)
            .foregroundStyle(theme.fg)
            // Long titles shrink to fit (down to ~28pt) and wrap up to 3 lines
            // instead of truncating — the full name always stays readable.
            .lineLimit(3)
            .minimumScaleFactor(0.5)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: 800, alignment: .leading)
    }

    @ViewBuilder
    private var metaRow: some View {
        HStack(spacing: 14) {
            if let score = vm.detail?.score, !score.isEmpty, score != "0.0", score != "0" {
                HStack(spacing: 4) {
                    DSIcon(name: .star, size: 15, weight: .bold)
                        .foregroundStyle(scoreColor(Double(score) ?? 0))
                    Text(score)
                        .font(.dsMono(14, weight: .bold))
                        .foregroundStyle(scoreColor(Double(score) ?? 0))
                }

                Text("·").foregroundStyle(theme.fg3)
            }

            let count = vm.episodeCount
            Text("**\(count)** \(EpisodesLoader.episodeWord(count))")
                .font(.dsBody(14))
                .foregroundStyle(theme.fg2)
            if let duration = vm.detail?.duration, duration > 0 {
                Text("·").foregroundStyle(theme.fg3)
                Text("**\(duration)** мин")
                    .font(.dsBody(14))
                    .foregroundStyle(theme.fg2)
            }
        }
    }

    @ViewBuilder
    private var catalogFilterRow: some View {
        let filters = quickFilters
        if !filters.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(filters) { filter in
                        DSButton(filter.name, variant: .secondary, size: .small) {
                            onOpenCatalogFilter(filter)
                        }
                        .help("Открыть каталог: \(filter.title)")
                        .accessibilityIdentifier("details.\(filter.id)")
                    }
                }
            }
            .frame(maxWidth: 800, alignment: .leading)
        }
    }

    private var quickFilters: [CatalogQuickFilter] {
        let genres = (vm.detail?.genres ?? []).compactMap { genre -> CatalogQuickFilter? in
            guard let id = genre.id, let name = genre.russian?.nilIfEmpty ?? genre.name?.nilIfEmpty else { return nil }
            return CatalogQuickFilter(kind: .genre, id: id, name: name)
        }
        let studios = (vm.detail?.studios ?? []).compactMap { studio -> CatalogQuickFilter? in
            guard let id = studio.id, let name = studio.name?.nilIfEmpty else { return nil }
            return CatalogQuickFilter(kind: .studio, id: id, name: name)
        }
        return genres + studios
    }

    private var actionsRow: some View {
        FlowLayout(spacing: 10, runSpacing: 10) {
            if !vm.isAnons {
                if vm.canWatch {
                    DSButton(
                        vm.isPreparingPlayback
                            ? "Открываем эпизод \(vm.nextEpisodeToWatch)…"
                            : "Смотреть эпизод \(vm.nextEpisodeToWatch)",
                        size: .large,
                        icon: .play,
                        isLoading: vm.isPreparingPlayback,
                        action: onWatch
                    )
                    .accessibilityIdentifier("translation.watch")
                    .help("Открыть плеер")
                } else {
                    OtherTranslationsButton(isPrimary: true, action: onShowTranslations)
                }
            }

            statusButton

            if !vm.isAnons && vm.hasTranslationPicker {
                studioButton
            }

            secondaryActions
        }
    }

    private var secondaryActions: some View {
        HStack(spacing: 10) {
            externalLinksButton

            iconButton(
                name: .heart,
                active: vm.isFavorite,
                disabled: vm.isUpdatingFavorite,
                help: vm.isFavorite ? "Убрать из избранного" : "В избранное",
                action: onToggleFavorite
            )

            iconButton(
                name: linkCopiedFlash ? .check : .link,
                active: linkCopiedFlash,
                disabled: false,
                help: "Скопировать ссылку на тайтл",
                action: onCopyLink
            )

            // Title's discussion topic on Shikimori — opens our in-app
            // Лента / Обсуждение screen. Hidden when the title has no topic
            // (some unreleased / pre-aired entries skip topic creation).
            if vm.detail?.topicId != nil {
                iconButton(
                    name: .bubbles,
                    active: false,
                    disabled: false,
                    help: "Открыть обсуждение",
                    action: onOpenTopic
                )
            }

            iconButton(name: .safari, active: false, disabled: false, help: "Открыть на Shikimori в браузере", action: onOpenOnShikimori)
        }
    }

    private func iconButton(name: DSIconName, active: Bool, disabled: Bool, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            DSIcon(name: name, size: 18, weight: active ? .bold : .medium, filled: active)
                .foregroundStyle(active ? theme.accent : theme.fg2)
                .frame(width: 44, height: 44)
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .stroke(active ? theme.accent : theme.line2, lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .help(help)
    }
}

// MARK: - Helpers

private extension DetailsHero {
    var heroURL: URL? {
        // Take from the VM: it already prefers GraphQL (canonical URLs),
        // falls back to REST, and filters out missing_preview.
        // WARNING: no logUIEvent here — this computed property is called from
        // body (backdrop + posterCard), and publishing into NetworkLogStore
        // triggers "Publishing changes from within view updates" -> freeze.
        vm.posterURL
    }

    var seasonLabel: String? {
        guard let raw = vm.detail?.airedOn ?? vm.detail?.releasedOn, raw.count >= 4 else { return nil }
        return String(raw.prefix(4))
    }

    func statusLabel(_ raw: String) -> String {
        switch raw {
        case "ongoing":  return "Онгоинг"
        case "released": return "Вышло"
        case "anons":    return "Анонс"
        case "latest":   return "Недавно"
        default:         return raw.capitalized
        }
    }

    func ratingLabel(_ raw: String) -> String {
        switch raw.lowercased() {
        case "g":       return "G"
        case "pg":      return "PG"
        case "pg_13":   return "PG-13"
        case "r":       return "R-17"
        case "r_plus":  return "R+"
        case "rx":      return "Rx"
        default:        return raw.uppercased()
        }
    }

    func scoreColor(_ value: Double) -> Color {
        if value >= 9 { return theme.accent }
        if value >= 8 { return theme.warn }
        if value >= 7 { return theme.good }
        return theme.fg2
    }
}

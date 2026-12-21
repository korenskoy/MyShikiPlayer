//
//  GuestAnimeDetailView.swift
//  MyShikiPlayer
//
//  Read-only title card for the guest catalog. Displays only already-validated
//  detail data and never starts translations, playback or list mutations.
//

import SwiftUI

@MainActor
struct GuestAnimeDetailView: View {
    @Environment(\.appTheme) private var theme
    let item: AnimeListItem
    let detail: AnimeDetail?
    let isLoading: Bool
    let errorMessage: String?
    let posterLoader: GuestPosterLoader
    let onBack: () -> Void
    let onRetry: () -> Void
    let onAddToList: (AnimeDetail) -> Void

    var body: some View {
        ScrollView(showsIndicators: true) {
            VStack(alignment: .leading, spacing: 16) {
                Button {
                    onBack()
                } label: {
                    Label("Назад к каталогу", systemImage: "chevron.left")
                }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("guest.detail.back")

                if isLoading && detail == nil {
                    loadingState
                } else if let detail {
                    detailContent(detail)
                } else {
                    errorState
                }
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 18)
            .frame(maxWidth: 980, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var loadingState: some View {
        VStack(spacing: 10) {
            ProgressView().controlSize(.small)
            Text("Загружаем карточку…")
                .font(.dsBody(13))
                .foregroundStyle(theme.fg3)
        }
        .frame(maxWidth: .infinity, minHeight: 220)
        .accessibilityIdentifier("guest.detail.loading")
    }

    private var errorState: some View {
        VStack(spacing: 10) {
            Text("Не удалось открыть карточку")
                .font(.dsTitle(16))
                .foregroundStyle(theme.fg)
            Text(errorMessage ?? "Повторите попытку.")
                .font(.dsBody(13))
                .foregroundStyle(theme.fg2)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 480)
                .accessibilityIdentifier("guest.detail.error")
            DSButton("Повторить", variant: .secondary, size: .small, action: onRetry)
                .accessibilityIdentifier("guest.detail.retry")
        }
        .frame(maxWidth: .infinity, minHeight: 220)
    }

    private func detailContent(_ detail: AnimeDetail) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top, spacing: 18) {
                GuestPosterImage(
                    loader: posterLoader,
                    itemId: item.id,
                    image: detail.image ?? item.image
                )
                .frame(width: 110, height: 165)
                VStack(alignment: .leading, spacing: 8) {
                    Text(displayTitle(for: detail))
                        .font(.dsTitle(26, weight: .bold))
                        .foregroundStyle(theme.fg)
                        .accessibilityIdentifier("guest.detail.title")
                    if let alternate = alternateTitle(for: detail) {
                        Text(alternate)
                            .font(.dsMono(11))
                            .foregroundStyle(theme.fg3)
                    }
                    FlowLayout(spacing: 6) {
                        ForEach(metadata(for: detail), id: \.self) { value in
                            DSChip(title: value, size: .small, mono: true)
                        }
                    }
                    Text("Возрастной рейтинг: \(ratingText(for: detail))")
                        .font(.dsBody(12))
                        .foregroundStyle(theme.fg2)
                        .accessibilityIdentifier("guest.detail.rating")
                }
            }

            if let description = nonEmpty(ShikimoriText.toPlain(nonEmpty(detail.descriptionHtml) ?? detail.description)) {
                Text(description)
                    .font(.dsBody(13))
                    .foregroundStyle(theme.fg2)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            } else {
                Text("Описание отсутствует.")
                    .font(.dsBody(13))
                    .foregroundStyle(theme.fg3)
            }

            Divider().overlay(theme.line)

            HStack(spacing: 12) {
                DSButton("Добавить в список", size: .small) {
                    onAddToList(detail)
                }
                .accessibilityIdentifier("guest.detail.addToList")
                Text("Чтобы добавить тайтл в список, войдите в Shikimori.")
                    .font(.dsBody(12))
                    .foregroundStyle(theme.fg3)
                Spacer(minLength: 0)
            }
        }
    }

    private func displayTitle(for detail: AnimeDetail) -> String {
        nonEmpty(detail.russian) ?? (nonEmpty(detail.name) ?? nonEmpty(item.russian) ?? item.name)
    }

    private func alternateTitle(for detail: AnimeDetail) -> String? {
        guard let russian = nonEmpty(detail.russian), let name = nonEmpty(detail.name),
              russian != name else { return nil }
        return name
    }

    private func metadata(for detail: AnimeDetail) -> [String] {
        var values: [String] = []
        if let kind = nonEmpty(detail.kind)?.uppercased() {
            values.append(kind)
        }
        if let rawStatus = nonEmpty(detail.status),
           let status = AnimeStatus(rawValue: rawStatus) {
            values.append(status.shortLabel)
        }
        if let episodes = detail.episodes, episodes > 0 {
            values.append("\(episodes) эп.")
        }
        if let score = nonEmpty(detail.score) {
            values.append("Оценка \(score)")
        }
        return values
    }

    private func ratingText(for detail: AnimeDetail) -> String {
        guard let raw = nonEmpty(detail.rating) else { return "—" }
        return AnimeRating(rawValue: raw)?.displayName ?? raw
    }

    private func nonEmpty(_ value: String?) -> String? {
        guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else { return nil }
        return trimmed
    }
}

import SwiftUI

extension EpisodeGrid {
    private static let cardColumns = Array(repeating: GridItem(.flexible(), spacing: 10, alignment: .top), count: 3)

    func cardGrid(range: ClosedRange<Int>) -> some View {
        LazyVGrid(columns: Self.cardColumns, alignment: .leading, spacing: 10) {
            ForEach(range, id: \.self) { ep in
                card(for: ep)
                    .episodeTarget(ep, jump: jump, color: theme.accent)
            }
        }
    }

    private func card(for episode: Int) -> some View {
        let watched = isWatched(episode)
        let available = availability.canPlay(episode)
        let reason = gridAvailability.reason(for: episode, availability: availability)
        let current = episode == nextUnwatchedEpisode && !watched && available
        let preview = episodePreviews[episode]

        return episodeButton(episode, watched: watched, available: available, reason: reason) {
            HStack(spacing: 12) {
                thumbnail(preview: preview, watched: watched, current: current, episode: episode)
                    .frame(width: 100)
                    .aspectRatio(16.0/9.0, contentMode: .fit)

                VStack(alignment: .leading, spacing: 4) {
                    Text("Эпизод \(episode)")
                        .font(.dsBody(13, weight: current ? .bold : .semibold))
                        .foregroundStyle(current ? theme.accent : theme.fg)
                        .lineLimit(1)
                    cardStatusText(
                        watched: watched, current: current, available: available,
                        reason: reason, episode: episode
                    )
                    if reason == .notAired, let release = gridAvailability.release(for: episode) {
                        Text(EpisodeReleaseText.string(from: release.date))
                            .font(.dsMono(10))
                            .foregroundStyle(theme.fg3)
                            .lineLimit(1)
                            .accessibilityIdentifier("episode.release.\(episode)")
                    } else if let minutes = episodeDurationMinutes, minutes > 0 {
                        Text("\(minutes) мин")
                            .font(.dsMono(10))
                            .foregroundStyle(theme.fg3)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.trailing, 4)
            }
            .padding(10)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(current ? theme.chipBg : theme.card)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(current ? theme.accent : theme.line, lineWidth: 1)
            )
            .contentShape(Rectangle())
        }
    }

    @ViewBuilder
    private func cardStatusText(
        watched: Bool, current: Bool, available: Bool,
        reason: EpisodeAccessReason?, episode: Int
    ) -> some View {
        if watched {
            Text("ПРОСМОТРЕНО")
                .font(.dsLabel(9))
                .tracking(1.2)
                .foregroundStyle(theme.good)
        } else if current {
            Text("СЕЙЧАС")
                .font(.dsLabel(9))
                .tracking(1.4)
                .foregroundStyle(theme.accent)
        } else if !available {
            Text(reason?.cardLabel ?? "НЕТ ИСТОЧНИКА")
                .font(.dsLabel(9))
                .tracking(0.4)
                .foregroundStyle(reason == .serviceFailed ? theme.accent : theme.fg2)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .accessibilityIdentifier("episode.status.\(episode)")
        }
    }

    @ViewBuilder
    private func thumbnail(preview: URL?, watched: Bool, current: Bool, episode: Int) -> some View {
        ZStack {
            if let preview {
                CachedRemoteImage(
                    url: preview,
                    contentMode: .fill,
                    placeholder: { fallbackThumb(episode: episode) },
                    failure: { fallbackThumb(episode: episode) }
                )
            } else {
                fallbackThumb(episode: episode)
            }

            if watched {
                Color.black.opacity(0.55)
                DSIcon(name: .check, size: 22, weight: .bold)
                    .foregroundStyle(Color.white)
            } else if current {
                Circle()
                    .fill(theme.accent)
                    .frame(width: 30, height: 30)
                DSIcon(name: .play, size: 14, weight: .bold)
                    .foregroundStyle(theme.mode == .dark ? Color(hex: 0x0B0A0D) : Color.white)
                    .offset(x: 1)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .stroke(theme.line, lineWidth: 0.5)
        )
    }

    private func fallbackThumb(episode: Int) -> some View {
        ZStack {
            theme.bg2
            Text(String(format: "%02d", episode))
                .font(.dsMono(18, weight: .bold))
                .foregroundStyle(theme.fg3)
        }
    }
}

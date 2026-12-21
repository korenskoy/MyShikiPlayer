//
//  PlayerTopBar.swift
//  MyShikiPlayer
//
//  Top player bar (variant A): "Back" on the left, compact heading
//  (mono label "ЭП NN" + title) in the center. The background is a black
//  gradient for readability over the video.
//

import SwiftUI

struct PlayerTopBar: View {
    let episodeNumber: Int
    let title: String
    let isAlwaysOnTop: Bool
    let shareContent: PlayerShareContent?
    let shareCurrentTime: () -> Double
    let canSaveEpisode: Bool
    let isSavingEpisode: Bool
    let onSaveEpisode: () -> Void
    let onBack: () -> Void
    let onToggleAlwaysOnTop: () -> Void
    let onToggleCompact: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: 16) {
            Button(action: onBack) {
                HStack(spacing: 6) {
                    DSIcon(name: .chevL, size: 14, weight: .semibold)
                    Text("Назад к аниме")
                        .font(.dsBody(12, weight: .semibold))
                }
                .foregroundStyle(Color.white)
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Закрыть плеер (Esc)")

            VStack(spacing: 2) {
                Text(title)
                    .font(.dsTitle(15))
                    .foregroundStyle(Color.white)
                    .lineLimit(1)
                Text("ЭП \(String(format: "%02d", episodeNumber))")
                    .dsMonoLabel(size: 10, tracking: 1.5)
                    .foregroundStyle(Color.white.opacity(0.55))
            }
            .frame(maxWidth: .infinity)

            // Share and pin controls.
            // Width matches the left "Back" button block so the heading
            // stays visually centered.
            HStack(spacing: 6) {
                Spacer(minLength: 0)
                if canSaveEpisode {
                    Button(action: onSaveEpisode) {
                        PlayerTopBarIcon(name: .download)
                    }
                    .buttonStyle(.plain)
                    .disabled(isSavingEpisode)
                    .help("Сохранить серию…")
                    .accessibilityLabel("Сохранить серию…")
                    .accessibilityIdentifier("player.save.episode")
                }
                PlayerShareMenu(content: shareContent, currentTime: shareCurrentTime)
                Button(action: onToggleAlwaysOnTop) {
                    PlayerTopBarIcon(name: .pin, isActive: isAlwaysOnTop)
                }
                .buttonStyle(.plain)
                .help(isAlwaysOnTop ? "Поверх других окон: вкл" : "Поверх других окон: выкл")
                .accessibilityLabel("Поверх других окон")
                .accessibilityValue(isAlwaysOnTop ? "Включено" : "Выключено")
                Button(action: onToggleCompact) {
                    PlayerTopBarIcon(name: .pip)
                }
                .buttonStyle(.plain)
                .help("Компактное окно поверх других")
                .accessibilityLabel("Компактный режим")
                .accessibilityIdentifier("player.compact.toggle")
            }
            .frame(width: 158)
        }
        // Back button hugs the left edge; trailing stays aligned with the
        // bottom controls (28). The top inset keeps the button below the
        // floating macOS traffic-light buttons while the gradient fills to the
        // very top.
        .padding(.leading, 12)
        .padding(.trailing, 28)
        .padding(.top, 30)
        .padding(.bottom, 18)
        .background(
            LinearGradient(
                colors: [Color.black.opacity(0.65), Color.black.opacity(0)],
                startPoint: .top,
                endPoint: .bottom
            )
            .allowsHitTesting(false)
        )
    }
}

struct PlayerTopBarIcon: View {
    @Environment(\.isEnabled) private var isEnabled
    let name: DSIconName
    var isActive = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 6, style: .continuous)
        DSIcon(name: name, size: 14, weight: .semibold)
            .foregroundStyle(Color.white.opacity(isEnabled ? 0.9 : 0.4))
            .frame(width: 30, height: 30)
            .background(Color.white.opacity(isActive ? 0.24 : 0.06), in: shape)
            .overlay(shape.stroke(Color.white.opacity(isActive ? 0.5 : 0.15), lineWidth: 1))
            .contentShape(Rectangle())
            .animation(.easeInOut(duration: 0.15), value: isActive)
    }
}

//
//  CompactPlayerOverlay.swift
//  MyShikiPlayer
//
//  Minimal always-on-top controls for the compact player window. The full
//  ClassicPlayerOverlay is not rendered in this mode, so no full-size panels
//  can be cropped or cover subtitles.
//

import SwiftUI

struct CompactPlayerOverlay: View {
    @ObservedObject var engine: PlayerEngine
    let isVisible: Bool
    let canSaveEpisode: Bool
    let onSaveEpisode: () -> Void
    let onTogglePlay: () -> Void
    let onExitCompact: () -> Void

    var body: some View {
        ZStack(alignment: .topTrailing) {
            LinearGradient(
                colors: [Color.black.opacity(0.55), Color.black.opacity(0)],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: 64)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .opacity(isVisible ? 1 : 0)
            .allowsHitTesting(false)

            HStack(spacing: 6) {
                if canSaveEpisode {
                    controlButton(
                        symbol: "arrow.down.circle",
                        label: "Сохранить серию…",
                        identifier: "player.save.episode",
                        action: onSaveEpisode
                    )
                }
                controlButton(
                    symbol: engine.isPlaying ? "pause.fill" : "play.fill",
                    label: engine.isPlaying ? "Пауза" : "Возобновить",
                    identifier: "player.compact.playPause",
                    action: onTogglePlay
                )
                controlButton(
                    symbol: "pip.exit",
                    label: "Выйти из компактного режима",
                    identifier: "player.compact.exit",
                    action: onExitCompact
                )
            }
            .padding(.top, 10)
            .padding(.trailing, 10)
            .opacity(isVisible ? 1 : 0)
            .allowsHitTesting(isVisible)
            .accessibilityHidden(!isVisible)
        }
        .animation(.easeInOut(duration: 0.2), value: isVisible)
    }

    private func controlButton(
        symbol: String,
        label: String,
        identifier: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Color.white)
                .frame(width: 34, height: 34)
                .background(Circle().fill(Color.black.opacity(0.55)))
                .overlay(Circle().strokeBorder(Color.white.opacity(0.18), lineWidth: 1))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(label)
        .accessibilityLabel(label)
        .accessibilityIdentifier(identifier)
    }
}

//
//  PlayerBottomBar.swift
//  MyShikiPlayer
//
//  Transport controls drive the engine. Translation changes go through the
//  same catalog and access flow as the title screen.
//

import AppKit
import SwiftUI

struct PlayerBottomBar: View {
    @ObservedObject var session: PlaybackSession
    @ObservedObject var engine: PlayerEngine
    let accent: Color
    let onToggleFullscreen: () -> Void

    @Environment(PlaybackTranslations.self) private var translations

    @State private var showingQuality = false
    @State private var showingSpeed = false
    @State private var showingEpisodes = false

    private static let speedOptions: [Float] = [0.5, 0.75, 1.0, 1.25, 1.4, 1.5, 1.75, 2.0]

    private var currentSource: PlaybackSession.MediaSource? { session.selectedSource }

    private var currentEpisode: Int { currentSource?.episode ?? 1 }

    static func qualityOptions(
        _ sources: [PlaybackSession.MediaSource], for current: PlaybackSession.MediaSource?
    ) -> [PlaybackSession.MediaSource] {
        guard let current else { return [] }
        var seen = Set<String>()

        return sources.filter {
            $0.provider == current.provider && $0.studioId == current.studioId
                && $0.episode == current.episode && seen.insert($0.qualityLabel).inserted
        }
    }

    private var qualityValueText: String {
        currentSource?.qualityLabel ?? "—"
    }

    private var speedValueText: String {
        String(format: "×%g", engine.playbackRate)
    }

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            timecode
                .fixedSize(horizontal: true, vertical: false)

            DSPlayerIconButton(icon: .skip10Back) {
                engine.seek(delta: -10)
            }
            .help("Назад 10 с (←)")

            playPauseButton

            DSPlayerIconButton(icon: .skip10Forward) {
                engine.seek(delta: 10)
            }
            .help("Вперёд 10 с (→)")

            DSPlayerIconButton(icon: .skip80Forward) {
                engine.seek(delta: PlayerSeekStep.long)
            }
            .help("Вперёд 80 с")

            volumeSlider

            Spacer(minLength: 10)

            PlayerTranslationPill(translations: translations, currentSource: currentSource)
                .disabled(translations.switching || session.isPreparing)
            qualityPill
                .disabled(translations.switching || session.isPreparing)
                .fixedSize(horizontal: true, vertical: false)
            speedPill
                .fixedSize(horizontal: true, vertical: false)

            PlayerSubtitleControls()

            episodesButton
                .disabled(translations.switching || session.isPreparing)
                .help("Список эпизодов")

            DSPlayerIconButton(icon: .full, action: onToggleFullscreen)
                .help("Во весь экран (F)")
        }
    }

    // MARK: - Timecode / transport / volume

    private var timecode: some View {
        HStack(spacing: 4) {
            Text(PlayerTimeFormatter.mmss(engine.currentTime))
                .font(.dsTechMono(13, weight: .semibold))
                .foregroundStyle(Color.white)
            Text("/ \(PlayerTimeFormatter.mmss(engine.duration))")
                .font(.dsTechMono(13, weight: .medium))
                .foregroundStyle(Color.white.opacity(0.4))
        }
    }

    private var playPauseButton: some View {
        Button {
            engine.playOrPause()
        } label: {
            DSIcon(name: engine.isPlaying ? .pause : .play, size: 20, weight: .semibold)
                .foregroundStyle(Color(hex: 0x0B0A0D))
                .frame(width: 52, height: 52)
                .background(Circle().fill(accent))
        }
        .buttonStyle(.plain)
        .help(engine.isPlaying ? "Пауза (Space)" : "Играть (Space)")
    }

    private var volumeSlider: some View {
        HStack(spacing: 8) {
            DSIcon(name: .vol, size: 16, weight: .regular)
                .foregroundStyle(Color.white)

            GeometryReader { geo in
                let clamped = CGFloat(max(0, min(1, engine.volume)))
                ZStack(alignment: .leading) {
                    Capsule(style: .continuous)
                        .fill(Color.white.opacity(0.25))
                    Capsule(style: .continuous)
                        .fill(Color.white)
                        .frame(width: geo.size.width * clamped)
                }
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            let fraction = max(0, min(1, value.location.x / geo.size.width))
                            engine.volume = Float(fraction)
                        }
                )
            }
            .frame(height: 3)
            .frame(minWidth: 42, idealWidth: 90, maxWidth: 90)
        }
    }

    // MARK: - Pills & popovers

    private var qualityPill: some View {
        DSPlayerPill(label: qualityValueText, value: nil, icon: nil) {
            showingQuality.toggle()
        }
        .popover(isPresented: $showingQuality, arrowEdge: .top) {
            PlayerChoiceList(
                header: "КАЧЕСТВО",
                items: Self.qualityOptions(session.availableSources, for: currentSource),
                titleFor: { $0.qualityLabel },
                subtitleFor: nil,
                isSelected: { $0.qualityLabel == currentSource?.qualityLabel },
                onSelect: { src in
                    session.select(source: src)
                    session.loadSelectedSource(autoPlay: true)
                    showingQuality = false
                }
            )
        }
    }

    private var speedPill: some View {
        DSPlayerPill(label: speedValueText, value: nil, icon: .speed) {
            showingSpeed.toggle()
        }
        .popover(isPresented: $showingSpeed, arrowEdge: .top) {
            PlayerChoiceList(
                header: "СКОРОСТЬ",
                items: Self.speedOptions,
                titleFor: { String(format: "×%.2f", $0) },
                subtitleFor: nil,
                isSelected: { abs($0 - engine.playbackRate) < 0.001 },
                onSelect: { rate in
                    engine.playbackRate = rate
                    showingSpeed = false
                }
            )
        }
    }

    private var episodesButton: some View {
        DSPlayerIconButton(icon: .list) {
            showingEpisodes.toggle()
        }
        .popover(isPresented: $showingEpisodes, arrowEdge: .top) {
            EpisodeListPopover(
                currentEpisode: currentEpisode,
                availableEpisodes: session.availableEpisodes,
                onSelect: { ep in
                    showingEpisodes = false
                    Task { await session.selectEpisodeAndLoad(ep) }
                }
            )
        }
    }
}

// Keep catalog lookup and label formatting independent of the playback clock.
private struct PlayerTranslationPill: View {
    let translations: PlaybackTranslations
    let currentSource: PlaybackSession.MediaSource?
    @State private var showing = false

    var body: some View {
        let selected = translations.selected
        let source = selected?.sourceTitle ?? currentSource?.provider.rawValue.capitalized ?? "—"
        let summary = selected?.fullTitle ?? source

        ViewThatFits(in: .horizontal) {
            if let selected {
                DSPlayerPill(label: "ПЕРЕВОД", value: "\(source) · \(selected.title)", icon: .mic) {
                    showing.toggle()
                }
            }
            DSPlayerPill(label: source, value: selected?.title, icon: .mic) { showing.toggle() }
        }
        .accessibilityLabel("Перевод")
        .accessibilityValue(summary)
        .accessibilityIdentifier("translation.player")
        .help(summary)
        .popover(isPresented: $showing, arrowEdge: .top) {
            TranslationChoiceList(
                options: translations.options, selected: selected,
                loading: translations.loading, failed: translations.failed,
                kodikLoading: translations.kodikLoading, kodikFailed: translations.kodikFailed,
                onRetry: translations.retry, onRetryKodik: translations.retryKodik,
                onSelect: { option in
                    showing = false
                    translations.select(option)
                },
                inPlayer: true
            )
        }
    }
}

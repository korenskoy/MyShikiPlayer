//
//  PlayerShortcuts.swift
//  MyShikiPlayer
//

import SwiftUI
import AppKit

struct PlayerSeekHUD: View {
    let feedback: PlayerSeekFeedback

    var body: some View {
        VStack(spacing: 2) {
            Text(feedback.positionText)
                .font(.dsTechMono(20, weight: .semibold))
                .foregroundStyle(Color.white)
                .accessibilityIdentifier("player.seek.position")
            Text(feedback.stepText)
                .font(.dsMono(10, weight: .medium))
                .foregroundStyle(Color.white.opacity(0.65))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(
            Capsule()
                .fill(Color.black.opacity(0.72))
        )
        .overlay(
            Capsule()
                .strokeBorder(Color.white.opacity(0.18), lineWidth: 1)
        )
        .accessibilityIdentifier("player.seek.hud")
        .allowsHitTesting(false)
    }
}

struct PlayerSeekFeedback: Equatable {
    let target: Double
    let delta: Double

    var positionText: String { PlayerTimeFormatter.mmss(target) }
    var stepText: String {
        let seconds = Int(abs(delta).rounded())
        return delta < 0 ? "−\(seconds) с" : "+\(seconds) с"
    }
}

enum PlayerSeekDirection {
    case backward
    case forward
}

enum PlayerSeekStep {
    static let short: Double = 10
    static let long: Double = 80

    static func delta(for direction: PlayerSeekDirection, modifiers: EventModifiers) -> Double? {
        guard modifiers.isDisjoint(with: [.command, .control, .option]) else { return nil }
        let magnitude = modifiers.contains(.shift) ? long : short
        return direction == .backward ? -magnitude : magnitude
    }

    static func target(currentTime: Double, duration: Double, delta: Double) -> Double? {
        guard currentTime.isFinite, delta.isFinite else { return nil }
        let requested = max(0, currentTime + delta)
        let target = duration.isFinite && duration > 0 ? min(duration, requested) : requested
        return target.isFinite ? target : nil
    }
}

enum PlayerShortcutRules {
    static func allowsPlainShortcut(_ modifiers: EventModifiers) -> Bool {
        modifiers.isDisjoint(with: [.shift, .command, .control, .option])
    }

    @MainActor
    static func isTextInput(_ responder: NSResponder?) -> Bool {
        guard let responder else { return false }
        return responder is NSText || responder is NSTextField
    }

    @MainActor
    static func shouldHandle(
        keyWindow: NSWindow?,
        playerWindow: NSWindow?,
        responder: NSResponder?
    ) -> Bool {
        guard let keyWindow, let playerWindow, keyWindow === playerWindow else { return false }
        return !isTextInput(responder)
    }
}

struct PlayerShortcuts: ViewModifier {
    @ObservedObject var session: PlaybackSession
    let dismiss: () -> Void
    let onSeekFeedback: (Double, Double) -> Void
    var isCompact: Bool = false

    private func isActiveWindow() -> Bool {
        let keyWindow = NSApp.keyWindow
        return PlayerShortcutRules.shouldHandle(
            keyWindow: keyWindow,
            playerWindow: session.engine.playerHostWindow,
            responder: keyWindow?.firstResponder
        )
    }

    private func performSeek(direction: PlayerSeekDirection, modifiers: EventModifiers) -> KeyPress.Result {
        guard isActiveWindow(),
              let delta = PlayerSeekStep.delta(for: direction, modifiers: modifiers),
              let target = PlayerSeekStep.target(
                  currentTime: session.engine.currentTime,
                  duration: session.engine.duration,
                  delta: delta
              ) else { return .ignored }

        let actualStep = target - session.engine.currentTime
        session.engine.seek(seconds: target)
        onSeekFeedback(target, actualStep)
        return .handled
    }

    func body(content: Content) -> some View {
        content
            .focusable()
            .onKeyPress(keys: [.leftArrow, .rightArrow]) { press in
                performSeek(direction: press.key == .leftArrow ? .backward : .forward, modifiers: press.modifiers)
            }
            .onKeyPress(keys: [.upArrow, .downArrow, .space, .escape, "f", "s"]) { press in
                guard isActiveWindow(), PlayerShortcutRules.allowsPlainShortcut(press.modifiers) else { return .ignored }

                let engine = session.engine
                switch press.key {
                case .upArrow: engine.volume = min(1.0, engine.volume + 0.05)
                case .downArrow: engine.volume = max(0.0, engine.volume - 0.05)
                case .space: engine.playOrPause()
                case .escape: dismiss()
                case "f":
                    if !isCompact { engine.togglePlayerWindowFullScreen() }
                case "s":
                    let now = engine.currentTime
                    let ranges = [session.currentOpeningRangeSeconds, session.currentEndingRangeSeconds]
                    guard let active = ranges.compactMap({ $0 }).first(where: {
                        $0.lowerBound <= now && now < $0.upperBound
                    }) else { return .ignored }

                    engine.seek(seconds: min(active.upperBound, max(engine.duration - 1, 0)))
                default: return .ignored
                }
                return .handled
            }
    }
}

extension View {
    func playerShortcuts(
        session: PlaybackSession,
        onSeekFeedback: @escaping (Double, Double) -> Void,
        dismiss: @escaping () -> Void,
        isCompact: Bool = false
    ) -> some View {
        modifier(PlayerShortcuts(
            session: session, dismiss: dismiss, onSeekFeedback: onSeekFeedback, isCompact: isCompact
        ))
    }
}

//
//  PlayerShare.swift
//  MyShikiPlayer
//
//  Builds the public Shikimori share text for the current episode and opens
//  the standard macOS sharing service picker from the player overlay.
//

import AppKit
import Combine
import SwiftUI

struct PlayerShareContent {
    let url: URL
    let episode: Int

    init?(shikimoriId: Int?, episode: Int?, configuration: ShikimoriConfiguration?) {
        guard let shikimoriId, let episode, episode > 0,
              let url = Self.publicURL(shikimoriId: shikimoriId, configuration: configuration) else { return nil }

        self.url = url
        self.episode = episode
    }

    static func publicURL(
        shikimoriId: Int,
        configuration: ShikimoriConfiguration?
    ) -> URL? {
        guard shikimoriId > 0, let configuration else { return nil }
        let candidate = configuration.webURLForAnime(shikimoriId: shikimoriId)
        guard let components = URLComponents(url: candidate, resolvingAgainstBaseURL: false),
              components.scheme?.lowercased() == "https",
              let host = components.host?.lowercased(),
              ShikimoriHostsStore.knownMirrors.contains(host),
              components.user == nil,
              components.password == nil,
              components.port == nil || components.port == 443,
              components.query == nil,
              components.fragment == nil,
              components.path == "/animes/\(shikimoriId)" else { return nil }
        return URL(string: "https://\(host)/animes/\(shikimoriId)")
    }

    func message(at seconds: Double? = nil) -> String {
        let time: String
        if let seconds, seconds.isFinite, seconds >= 0, seconds < Double(Int.max) {
            time = " — \(PlayerTimeFormatter.mmss(seconds))"
        } else {
            time = ""
        }

        return "Серия \(episode)\(time)\n\(url.absoluteString)"
    }
}

private final class PlayerSharePickerAnchor: NSView, ObservableObject {
    private var picker: NSSharingServicePicker?

    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }

    func present(_ message: String) {
        let picker = NSSharingServicePicker(items: [message])
        self.picker = picker
        picker.show(relativeTo: bounds, of: self, preferredEdge: .minY)
    }
}

private struct PlayerSharePickerAnchorView: NSViewRepresentable {
    let anchor: PlayerSharePickerAnchor

    func makeNSView(context: Context) -> PlayerSharePickerAnchor {
        anchor
    }

    func updateNSView(_ nsView: PlayerSharePickerAnchor, context: Context) {}
}

struct PlayerShareMenu: View {
    let content: PlayerShareContent?
    let currentTime: () -> Double

    @StateObject private var anchor = PlayerSharePickerAnchor()

    var body: some View {
        Menu {
            Button("С текущим временем") { share(includeTime: true) }
                .accessibilityIdentifier("player.share.withTime")
            Button("Без времени") { share(includeTime: false) }
                .accessibilityIdentifier("player.share.withoutTime")
        } label: {
            Image(systemName: "square.and.arrow.up")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Color.white.opacity(content != nil ? 0.7 : 0.3))
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .frame(width: 30, height: 30)
        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .stroke(Color.white.opacity(0.15), lineWidth: 1)
                .allowsHitTesting(false)
        )
        .disabled(content == nil)
        .help(content != nil ? "Поделиться серией" : "Поделиться: нет данных о тайтле")
        .accessibilityLabel("Поделиться")
        .accessibilityIdentifier("player.share.menu")
        .background(PlayerSharePickerAnchorView(anchor: anchor))
    }

    private func share(includeTime: Bool) {
        guard let content else { return }
        anchor.present(content.message(at: includeTime ? currentTime() : nil))
    }
}

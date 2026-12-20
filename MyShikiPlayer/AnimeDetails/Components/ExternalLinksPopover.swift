//
//  ExternalLinksPopover.swift
//  MyShikiPlayer
//
//  "Открыть на…" popover for a title's external links. Loads on open,
//  shows site name + visible domain, and opens a link only on explicit tap.
//

import AppKit
import SwiftUI

struct ExternalLinksButton: View {
    @Environment(\.appTheme) private var theme
    let animeId: Int
    let configuration: ShikimoriConfiguration
    @StateObject private var loader = AnimeExternalLinksLoader()
    @State private var showing = false

    var body: some View {
        Button {
            showing.toggle()
        } label: {
            Image(systemName: "globe")
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(theme.fg2)
                .frame(width: 44, height: 44)
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .stroke(theme.line2, lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
        .help("Открыть на…")
        .accessibilityLabel("Открыть на…")
        .accessibilityIdentifier("details.externalLinks.button")
        .popover(isPresented: $showing, arrowEdge: .top) {
            popoverContent
                .background(theme.card)
                .task(id: animeId) {
                    await loader.load(animeId: animeId, configuration: configuration)
                }
        }
    }

    @ViewBuilder
    private var popoverContent: some View {
        switch loader.state {
        case .idle, .loading:
            VStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Загружаем ссылки…")
                    .font(.dsBody(12))
                    .foregroundStyle(theme.fg2)
            }
            .padding(18)
            .frame(minWidth: 260)
        case .loaded:
            if loader.links.isEmpty {
                Text("Внешних ссылок нет")
                    .font(.dsBody(13))
                    .foregroundStyle(theme.fg2)
                    .padding(18)
                    .frame(minWidth: 260)
                    .accessibilityIdentifier("details.externalLinks.empty")
            } else {
                DetailsChoiceList(
                    header: "ОТКРЫТЬ НА",
                    items: loader.links,
                    titleFor: { $0.siteName },
                    subtitleFor: { $0.domain },
                    isSelected: { _ in false },
                    onSelect: { link in
                        showing = false
                        NSWorkspace.shared.open(link.url)
                    }
                )
            }
        case .failed(let message):
            VStack(spacing: 12) {
                Text(message)
                    .font(.dsBody(12))
                    .foregroundStyle(theme.fg2)
                    .multilineTextAlignment(.center)
                DSButton("Повторить", variant: .secondary, size: .small) {
                    Task { await loader.retry(animeId: animeId, configuration: configuration) }
                }
                .accessibilityIdentifier("details.externalLinks.retry")
            }
            .padding(16)
            .frame(minWidth: 260)
            .accessibilityIdentifier("details.externalLinks.error")
        }
    }
}

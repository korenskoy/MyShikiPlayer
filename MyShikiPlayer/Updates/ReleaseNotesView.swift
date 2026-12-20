//
//  ReleaseNotesView.swift
//  MyShikiPlayer
//
//  Plain-text "Что нового" sheet shared by the top-bar update banner and
//  Settings. No WebView, images or link activation.
//

import SwiftUI

struct ReleaseNotesView: View {
    @Environment(\.appTheme) private var theme
    @Environment(\.dismiss) private var dismiss
    let update: AvailableUpdate

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("ЧТО НОВОГО")
                        .dsMonoLabel(size: 10, tracking: 1.4)
                        .foregroundStyle(theme.fg2)
                    Text("Версия \(update.version)")
                        .font(.dsTitle(18, weight: .semibold))
                        .foregroundStyle(theme.fg)
                }
                Spacer(minLength: 12)
                Button("Закрыть") { dismiss() }
                    .buttonStyle(.bordered)
                    .keyboardShortcut(.cancelAction)
                    .accessibilityIdentifier("update.releaseNotes.close")
            }
            ScrollView {
                Text(verbatim: update.releaseNotes ?? "")
                    .font(.dsBody(13))
                    .foregroundStyle(theme.fg)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityIdentifier("update.releaseNotes.text")
            }
            .frame(minWidth: 360, idealWidth: 420, maxHeight: 320)
        }
        .padding(20)
        .background(theme.bg)
        .accessibilityIdentifier("update.releaseNotes")
    }
}

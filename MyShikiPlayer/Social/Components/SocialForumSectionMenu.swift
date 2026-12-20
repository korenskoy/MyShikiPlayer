//
//  SocialForumSectionMenu.swift
//  MyShikiPlayer
//
//  Section picker for the Discussions tab (Anime & Manga / News / Articles).
//

import SwiftUI

struct SocialForumSectionMenu: View {
    @Environment(\.appTheme) private var theme
    @Binding var selected: DiscussionSection

    var body: some View {
        HStack(spacing: 10) {
            Text("РАЗДЕЛ")
                .font(.dsMono(10, weight: .semibold))
                .tracking(1.2)
                .foregroundStyle(theme.fg3)
            Menu {
                ForEach(DiscussionSection.allCases) { section in
                    Button(section.title) {
                        selected = section
                    }
                }
            } label: {
                HStack(spacing: 8) {
                    Text(selected.title)
                        .font(.dsBody(13, weight: .semibold))
                        .foregroundStyle(theme.fg)
                    DSIcon(name: .chevD, size: 10, weight: .semibold)
                        .foregroundStyle(theme.fg3)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(theme.chipBg)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .stroke(theme.chipBr, lineWidth: 1)
                )
                .contentShape(Rectangle())
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Раздел обсуждений: \(selected.title)")
            .accessibilityLabel("Раздел обсуждений: \(selected.title)")
            .accessibilityIdentifier("social.forum.menu")
            Spacer()
        }
    }
}

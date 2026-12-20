//
//  LibrarySortMenu.swift
//  MyShikiPlayer
//
//  Compact sort control for the Library header. Picking a new option resets
//  direction to descending; picking the active option flips direction, like
//  the Catalog chip row. A single menu keeps the header from overflowing in
//  a narrow window.
//

import SwiftUI

struct LibrarySortMenu: View {
    @Environment(\.appTheme) private var theme

    @Binding var sort: LibrarySort
    @Binding var ascending: Bool

    var body: some View {
        Menu {
            ForEach(LibrarySort.allCases, id: \.self) { option in
                Button(option.title) {
                    select(option)
                }
            }
            Divider()
            Button(ascending ? "Сортировать по убыванию ↓" : "Сортировать по возрастанию ↑") {
                ascending.toggle()
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "arrow.up.arrow.down")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(theme.fg3)
                Text("\(sort.title) \(arrow)")
                    .font(.dsMono(11, weight: .semibold))
                    .foregroundStyle(theme.fg)
                Image(systemName: "chevron.down")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(theme.fg3)
            }
            .lineLimit(1)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(
                Capsule(style: .continuous)
                    .fill(theme.chipBg)
            )
            .overlay(
                Capsule(style: .continuous)
                    .stroke(theme.chipBr, lineWidth: 1)
            )
            .contentShape(Capsule(style: .continuous))
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Сортировка: \(sort.title)")
        .accessibilityLabel("Сортировка: \(sort.title) \(arrow)")
        .accessibilityIdentifier("library.sortMenu")
    }

    private var arrow: String {
        ascending ? "↑" : "↓"
    }

    private func select(_ option: LibrarySort) {
        if sort == option {
            ascending.toggle()
        } else {
            sort = option
            ascending = false
        }
    }
}

//
//  CatalogHeader.swift
//  MyShikiPlayer
//
//  Catalog header: kicker "КАТАЛОГ · KATALOG", title with count,
//  sort chips on the right + variant toggle. Below — the row of
//  active filters.
//

import SwiftUI

struct CatalogHeader: View {
    @Environment(\.appTheme) private var theme

    var title: String = "Весь каталог"
    let totalCount: Int
    @Binding var order: AnimeOrder?
    @Binding var ascending: Bool
    /// Grid/dense/rows switch. Screens with a single card layout pass nil.
    var variant: Binding<CatalogVariant>?
    var orderOptions: [AnimeOrder]? = [.ranked, .airedOn, .popularity]
    let activeFacets: [ActiveFilterFacet]
    let onRemoveFacet: (ActiveFilterFacet) -> Void
    let onResetFilters: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            topRow
            activeFiltersRow
        }
    }

    private var topRow: some View {
        HStack(alignment: .bottom, spacing: 16) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(title)
                    .font(.dsDisplay(28, weight: .bold))
                    .foregroundStyle(theme.fg)
                    .tracking(-0.5)
                Text("· \(totalCount)")
                    .font(.dsTitle(24, weight: .regular))
                    .foregroundStyle(theme.fg3)
            }

            Spacer(minLength: 12)

            HStack(spacing: 8) {
                if let orderOptions {
                    CatalogSortChips(
                        order: $order,
                        ascending: $ascending,
                        options: orderOptions
                    )
                }

                if let variant {
                    if orderOptions != nil {
                        Rectangle()
                            .fill(theme.line)
                            .frame(width: 1, height: 20)
                            .padding(.horizontal, 4)
                    }

                    CatalogVariantToggle(selection: variant)
                }
            }
        }
    }

    @ViewBuilder
    private var activeFiltersRow: some View {
        HStack(alignment: .center, spacing: 6) {
            Text("АКТИВНО:")
                .font(.dsLabel(10))
                .tracking(1.4)
                .foregroundStyle(theme.fg3)

            if activeFacets.isEmpty {
                Text("фильтров не применено")
                    .font(.dsBody(11))
                    .foregroundStyle(theme.fg3)
            } else {
                FlowLayout(spacing: 6) {
                    ForEach(activeFacets) { facet in
                        activeChip(facet)
                    }
                    clearAllButton
                }
            }
            Spacer()
        }
    }

    private func activeChip(_ facet: ActiveFilterFacet) -> some View {
        Button {
            onRemoveFacet(facet)
        } label: {
            HStack(spacing: 6) {
                Text(facet.label)
                    .font(.dsBody(11, weight: .semibold))
                DSIcon(name: .xmark, size: 10, weight: .bold)
            }
            .foregroundStyle(theme.mode == .dark ? Color(hex: 0x0B0A0D) : Color.white)
            .padding(.leading, 10)
            .padding(.trailing, 5)
            .padding(.vertical, 4)
            .background(
                Capsule(style: .continuous)
                    .fill(theme.accent)
            )
            .overlay {
                if facet.isExclusion {
                    Capsule(style: .continuous)
                        .strokeBorder(Color.white.opacity(0.85), lineWidth: 1)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Снять фильтр \(facet.label)")
    }

    private var clearAllButton: some View {
        Button(action: onResetFilters) {
            Text("очистить всё")
                .font(.dsLabel(10))
                .tracking(1.2)
                .foregroundStyle(theme.fg3)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
        }
        .buttonStyle(.plain)
    }

}

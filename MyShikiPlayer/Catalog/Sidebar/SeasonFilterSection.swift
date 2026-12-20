import SwiftUI

struct SeasonFilterSection: View {
    @Environment(\.appTheme) private var theme
    let onAdd: (AnimeSeasonExpression) -> Void

    @State private var rangeStart = ""
    @State private var rangeEnd = ""
    @State private var rangeHint: String?
    @State private var draftSeason: AnimeSeason = .spring
    @State private var seasonYear = ""
    @State private var seasonHint: String?

    var body: some View {
        FilterSectionFrame(title: "Сезон и годы") {
            VStack(alignment: .leading, spacing: 10) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        Text("С")
                            .font(.dsBody(11, weight: .semibold))
                            .foregroundStyle(theme.fg2)
                        TextField("2001", text: $rangeStart)
                            .textFieldStyle(.roundedBorder)
                            .controlSize(.small)
                            .frame(width: 54)
                            .accessibilityLabel("Начальный год")
                            .accessibilityIdentifier("filter.season.range.from")
                            .onSubmit { commitRange() }
                        Text("По")
                            .font(.dsBody(11, weight: .semibold))
                            .foregroundStyle(theme.fg2)
                        TextField("2009", text: $rangeEnd)
                            .textFieldStyle(.roundedBorder)
                            .controlSize(.small)
                            .frame(width: 54)
                            .accessibilityLabel("Конечный год")
                            .accessibilityIdentifier("filter.season.range.to")
                            .onSubmit { commitRange() }
                        addSeasonButton(
                            help: "Добавить диапазон лет",
                            identifier: "filter.season.range.add",
                            action: commitRange
                        )
                    }
                    if let rangeHint {
                        Text(rangeHint)
                            .font(.dsBody(11))
                            .foregroundStyle(theme.fg3)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("filter.season.range.hint")
                    }
                }
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 6) {
                        Picker("Сезон", selection: $draftSeason) {
                            ForEach(AnimeSeason.allCases, id: \.self) { season in
                                Text(season.displayName).tag(season)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.menu)
                        .controlSize(.small)
                        .accessibilityIdentifier("filter.season.picker")
                        TextField("Год", text: $seasonYear)
                            .textFieldStyle(.roundedBorder)
                            .controlSize(.small)
                            .frame(width: 54)
                            .accessibilityIdentifier("filter.season.year")
                            .onSubmit { commitSeason() }
                        addSeasonButton(
                            help: "Добавить сезон года",
                            identifier: "filter.season.add",
                            action: commitSeason
                        )
                    }
                    if let seasonHint {
                        Text(seasonHint)
                            .font(.dsBody(11))
                            .foregroundStyle(theme.fg3)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("filter.season.hint")
                    }
                }
            }
        }
        .onChange(of: rangeStart) { _, _ in rangeHint = nil }
        .onChange(of: rangeEnd) { _, _ in rangeHint = nil }
        .onChange(of: draftSeason) { _, _ in seasonHint = nil }
        .onChange(of: seasonYear) { _, _ in seasonHint = nil }
    }

    private func addSeasonButton(
        help: String,
        identifier: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: "plus")
                .font(.system(size: 11, weight: .semibold))
                .frame(width: 20, height: 20)
        }
        .buttonStyle(.plain)
        .foregroundStyle(theme.accent)
        .accessibilityLabel(help)
        .help(help)
        .accessibilityIdentifier(identifier)
    }

    private func commitRange() {
        switch AnimeSeasonExpression.range(fromText: rangeStart, toText: rangeEnd) {
        case .success(let expression):
            rangeHint = nil
            rangeStart = ""
            rangeEnd = ""
            onAdd(expression)
        case .failure(let error):
            rangeHint = error.message
        }
    }

    private func commitSeason() {
        switch AnimeSeasonExpression.seasonYear(draftSeason, yearText: seasonYear) {
        case .success(let expression):
            seasonHint = nil
            seasonYear = ""
            onAdd(expression)
        case .failure(let error):
            seasonHint = error.message
        }
    }
}

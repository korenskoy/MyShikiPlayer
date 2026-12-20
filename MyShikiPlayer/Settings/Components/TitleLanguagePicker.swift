import SwiftUI

/// Appearance setting shared by Catalog, Library, History and Schedule.
struct TitleLanguagePicker: View {
    @Environment(\.appTheme) private var theme
    @AppStorage(SettingsKeys.titleLanguage) private var language: TitleLanguage = .russian

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Язык названий")
                .font(.dsBody(13, weight: .medium))
                .foregroundStyle(theme.fg)
            Picker("Язык названий", selection: $language) {
                ForEach(TitleLanguage.allCases) { language in
                    Text(language.title).tag(language)
                }
            }
            .pickerStyle(.radioGroup)
            .labelsHidden()
            .accessibilityIdentifier("settings.titleLanguage")
            Text("При отсутствии перевода показывается доступное название. Поиск идёт по обоим написаниям.")
                .font(.dsBody(12))
                .foregroundStyle(theme.fg2)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("settings.titleLanguage.explanation")
        }
    }
}

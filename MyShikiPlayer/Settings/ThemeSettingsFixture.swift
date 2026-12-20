#if DEBUG
import Foundation
import SwiftUI

enum ThemeSettingsFixture {
    static let enabled = ProcessInfo.processInfo.arguments.contains("-theme-settings-ui-test")
    private static let suiteName = "MyShikiPlayer.ThemeSettingsUITests"

    static let defaults: UserDefaults = {
        let defaults = UserDefaults(suiteName: suiteName)!
        if ProcessInfo.processInfo.arguments.contains("-theme-settings-ui-test-reset") {
            defaults.removePersistentDomain(forName: suiteName)
        }
        return defaults
    }()
}

@MainActor
struct ThemeSettingsFixtureHost: View {
    @AppStorage("app.theme") private var themeId: String = AppTheme.autoOtakuId
    @Environment(\.colorScheme) private var systemScheme

    private var theme: AppTheme {
        AppTheme.resolve(id: themeId, systemScheme: systemScheme)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text(themeId)
                    .accessibilityIdentifier("themeSettingsFixture.themeId")
                Text(theme.id)
                    .accessibilityIdentifier("themeSettingsFixture.resolvedId")
            }
            .font(.dsLabel(10))
            .foregroundStyle(.secondary)
            .padding(.vertical, 6)
            Divider()
            SettingsSection(title: "Оформление") {
                SettingsThemePicker()
            }
            .padding(24)
        }
        .background(theme.bg)
        .appTheme(theme)
    }
}
#endif

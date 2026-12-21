#if DEBUG
import Foundation
import SwiftUI

enum SettingsTransferFixture {
    static let enabled = ProcessInfo.processInfo.arguments.contains("-settings-transfer-ui-test")
    private static let suiteName = "MyShikiPlayer.SettingsTransferUITests"

    static let defaults: UserDefaults = {
        let defaults = UserDefaults(suiteName: suiteName)!
        if ProcessInfo.processInfo.arguments.contains("-settings-transfer-ui-test-reset") {
            defaults.removePersistentDomain(forName: suiteName)
        }
        return defaults
    }()

    static let exportURL = FileManager.default.temporaryDirectory
        .appendingPathComponent("MyShikiPlayer-\(UUID().uuidString)-export.json")

    static let sampleURL: URL? = {
        let document = SettingsTransferDocument(
            appTheme: AppTheme.autoPlumPaperId,
            titleLanguage: .romaji,
            autoSkipChapters: true,
            autoWatchSyncMode: .manual,
            autoWatchMissedEpisodes: true,
            subtitles: SettingsTransferSubtitles(
                preferredLanguage: .subEn,
                useStudioStyle: false,
                fontFamily: "Menlo",
                fontSize: 40,
                fontWeight: .bold,
                textColor: "#FFAA00",
                outlineColor: "#112233",
                outlineWidth: 4.0,
                shadowEnabled: false,
                backgroundStyle: .box,
                backgroundOpacity: 0.75,
                verticalPosition: 0.75,
                maxLines: 5
            )
        )
        guard let data = try? SettingsTransfer.encode(document) else { return nil }
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("MyShikiPlayer-\(UUID().uuidString)-sample.json")
        do {
            try data.write(to: url, options: [.atomic])
            return url
        } catch {
            return nil
        }
    }()
}

@MainActor
struct SettingsTransferFixtureHost: View {
    private let subtitleSettings = SubtitleSettings(defaults: SettingsTransferFixture.defaults)

    var body: some View {
        SettingsTransferSection(
            defaults: SettingsTransferFixture.defaults,
            subtitleSettings: subtitleSettings,
            chooseExportURL: { SettingsTransferFixture.exportURL },
            chooseImportURL: { SettingsTransferFixture.sampleURL }
        )
        .padding(24)
        .appTheme(.paper)
    }
}
#endif

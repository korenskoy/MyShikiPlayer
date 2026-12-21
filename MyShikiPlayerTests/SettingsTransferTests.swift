//
//  SettingsTransferTests.swift
//  MyShikiPlayerTests
//

import XCTest
@testable import MyShikiPlayer

@MainActor
final class SettingsTransferTests: XCTestCase {
    private var sourceSuiteName: String!
    private var sourceDefaults: UserDefaults!
    private var destinationSuiteName: String!
    private var destinationDefaults: UserDefaults!
    private var sourceSubtitles: SubtitleSettings!
    private var destinationSubtitles: SubtitleSettings!

    override func setUp() async throws {
        try await super.setUp()
        sourceSuiteName = "SettingsTransferTests.source.\(UUID().uuidString)"
        destinationSuiteName = "SettingsTransferTests.destination.\(UUID().uuidString)"
        sourceDefaults = UserDefaults(suiteName: sourceSuiteName)!
        sourceDefaults.removePersistentDomain(forName: sourceSuiteName)
        destinationDefaults = UserDefaults(suiteName: destinationSuiteName)!
        destinationDefaults.removePersistentDomain(forName: destinationSuiteName)
        sourceSubtitles = SubtitleSettings(defaults: sourceDefaults)
        destinationSubtitles = SubtitleSettings(defaults: destinationDefaults)
    }

    override func tearDown() async throws {
        sourceDefaults.removePersistentDomain(forName: sourceSuiteName)
        destinationDefaults.removePersistentDomain(forName: destinationSuiteName)
        try await super.tearDown()
    }

    func testExportContainsOnlyExplicitTypedSettingsAndNoSecrets() throws {
        let sample = makeDocument()
        seedSource(with: sample)
        seedSecrets(in: sourceDefaults)

        let current = SettingsTransfer.current(
            defaults: sourceDefaults,
            subtitleSettings: sourceSubtitles
        )
        XCTAssertEqual(current, sample)
        for themeId in AppTheme.validIds {
            XCTAssertNoThrow(try SettingsTransfer.encode(makeDocument(appTheme: themeId)))
        }

        let data = try SettingsTransfer.encode(current)
        let root = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(Set(root.keys), SettingsTransferDocument.allowedKeys)
        let subtitles = try XCTUnwrap(root["subtitles"] as? [String: Any])
        XCTAssertEqual(Set(subtitles.keys), SettingsTransferSubtitles.allowedKeys)

        let text = try XCTUnwrap(String(data: data, encoding: .utf8))
        for forbidden in [
            "secret", "token", "private.example", "private-history",
            "private-progress", "/Users/private", "kodik", "oauth", "hosts",
            "history", "networkLogs", "downloads", "localMissedEpisodes"
        ] {
            XCTAssertFalse(text.localizedCaseInsensitiveContains(forbidden), forbidden)
        }
        XCTAssertEqual(try SettingsTransfer.decode(data), current)
    }

    func testImportAppliesExplicitSettingsIntoIsolatedDefaultsAndUpdatesSubtitleCache() throws {
        destinationDefaults.set("keep-me", forKey: "oauth.accessToken")
        destinationDefaults.set(true, forKey: "settings.networkLogsEnabled")
        XCTAssertEqual(destinationSubtitles.fontFamily, "SF Pro Display")
        XCTAssertEqual(destinationSubtitles.fontSize, 28)
        XCTAssertEqual(destinationSubtitles.maxLines, 3)
        XCTAssertEqual(destinationSubtitles.preferredLanguage, .auto)

        let sample = makeDocument()
        try SettingsTransfer.apply(
            sample,
            defaults: destinationDefaults,
            subtitleSettings: destinationSubtitles
        )

        XCTAssertEqual(destinationDefaults.string(forKey: "app.theme"), AppTheme.autoPlumPaperId)
        XCTAssertEqual(
            destinationDefaults.string(forKey: SettingsKeys.titleLanguage),
            TitleLanguage.romaji.rawValue
        )
        XCTAssertTrue(destinationDefaults.bool(forKey: SettingsKeys.autoSkipChapters))
        XCTAssertEqual(
            destinationDefaults.string(forKey: SettingsKeys.autoWatchSyncMode),
            AutoWatchSyncMode.manual.rawValue
        )
        XCTAssertTrue(destinationDefaults.bool(forKey: SettingsKeys.autoWatchMissedEpisodes))
        XCTAssertEqual(destinationDefaults.string(forKey: "oauth.accessToken"), "keep-me")
        XCTAssertTrue(destinationDefaults.bool(forKey: "settings.networkLogsEnabled"))
        assertSubtitles(destinationSubtitles, match: sample.subtitles)
        let fresh = SettingsTransfer.current(
            defaults: destinationDefaults,
            subtitleSettings: destinationSubtitles
        )
        XCTAssertEqual(fresh, sample)
    }

    func testPreviewShowsRussianDifferencesWithoutMutatingValues() {
        let current = SettingsTransfer.current(
            defaults: destinationDefaults,
            subtitleSettings: destinationSubtitles
        )
        let imported = makeDocument()
        let changes = SettingsTransfer.changes(from: current, to: imported)
        XCTAssertEqual(changes.count, 18)

        XCTAssertEqual(change("titleLanguage", in: changes)?.title, "Язык названий")
        XCTAssertEqual(change("titleLanguage", in: changes)?.currentValue, "Русские названия")
        XCTAssertEqual(change("titleLanguage", in: changes)?.importedValue, "Ромадзи")
        XCTAssertEqual(
            change("autoWatchSyncMode", in: changes)?.title,
            "Отметки о просмотре в Shikimori"
        )
        XCTAssertEqual(change("autoWatchSyncMode", in: changes)?.currentValue, "Добавлять при просмотре")
        XCTAssertEqual(change("autoWatchSyncMode", in: changes)?.importedValue, "Вручную")
        XCTAssertEqual(
            change("subtitles.fontSize", in: changes)?.title,
            "Размер шрифта субтитров"
        )
        XCTAssertEqual(change("subtitles.fontSize", in: changes)?.currentValue, "28 pt")
        XCTAssertEqual(change("subtitles.fontSize", in: changes)?.importedValue, "40 pt")
        XCTAssertEqual(change("subtitles.backgroundOpacity", in: changes)?.currentValue, "35%")
        XCTAssertEqual(change("subtitles.backgroundOpacity", in: changes)?.importedValue, "75%")
        XCTAssertEqual(change("subtitles.verticalPosition", in: changes)?.currentValue, "92%")
        XCTAssertEqual(change("subtitles.verticalPosition", in: changes)?.importedValue, "75%")
        XCTAssertTrue(change("appTheme", in: changes)?.importedValue.contains("Авто") == true)
        XCTAssertTrue(SettingsTransfer.changes(from: imported, to: imported).isEmpty)

        XCTAssertNil(destinationDefaults.object(forKey: "app.theme"))
        XCTAssertNil(destinationDefaults.object(forKey: SettingsKeys.titleLanguage))
        XCTAssertEqual(destinationSubtitles.fontSize, 28)
        XCTAssertEqual(destinationSubtitles.preferredLanguage, .auto)
    }

    func testInvalidFilesLeaveStateUntouched() throws {
        seedDestination()
        let sample = makeDocument()
        let beforeRaw = rawState(destinationDefaults)
        let beforeCurrent = SettingsTransfer.current(
            defaults: destinationDefaults,
            subtitleSettings: destinationSubtitles
        )

        func assertRejected(_ label: String, _ data: Data) {
            XCTAssertThrowsError(try SettingsTransfer.decode(data), label) { error in
                XCTAssertTrue(error is SettingsTransferError, label)
            }
            XCTAssertEqual(rawState(destinationDefaults), beforeRaw, label)
            let current = SettingsTransfer.current(defaults: destinationDefaults, subtitleSettings: destinationSubtitles)
            XCTAssertEqual(current, beforeCurrent, label)
        }

        assertRejected("malformed", Data("{".utf8))
        assertRejected("array root", Data("[]".utf8))
        assertRejected("oversized", Data(repeating: 0x20, count: SettingsTransfer.maxFileSize + 1))
        assertRejected("missing subtitles", try mutatedData(sample, top: { $0.removeValue(forKey: "subtitles") }))
        assertRejected("missing version", try mutatedData(sample, top: { $0.removeValue(forKey: "version") }))

        let invalidRoot: [(String, Any)] = [
            ("version", 2), ("version", "1"), ("autoSkipChapters", "true"), ("autoSkipChapters", 1),
            ("apiToken", "secret"), ("appTheme", "auto.unknown"), ("titleLanguage", "klingon"),
            ("autoWatchSyncMode", "automatic")
        ]
        for (key, value) in invalidRoot {
            assertRejected(key, try mutatedData(sample, top: { $0[key] = value }))
        }

        let invalidSubtitles: [(String, Any)] = [
            ("token", "secret"), ("preferredLanguage", "subDe"), ("fontWeight", "ultra"),
            ("backgroundStyle", "outline"), ("fontFamily", "Comic Sans"), ("outlineColor", "red"),
            ("textColor", "#GGGGGG"), ("textColor", "FFFFFF"), ("textColor", "#FFFFFF00"),
            ("textColor", "#ＡＡＡＡＡＡ"), ("fontSize", "40"), ("fontSize", 15), ("fontSize", 57),
            ("outlineWidth", -0.1), ("outlineWidth", 6.1), ("backgroundOpacity", -0.01),
            ("backgroundOpacity", 1.01), ("verticalPosition", 0.49), ("verticalPosition", 0.99),
            ("maxLines", 0), ("maxLines", 6)
        ]
        for (key, value) in invalidSubtitles {
            assertRejected(key, try mutatedData(sample, subtitles: { $0[key] = value }))
        }
    }

    func testInvalidThemeCannotBeAppliedDirectly() {
        seedDestination()
        let beforeRaw = rawState(destinationDefaults)
        let beforeCurrent = SettingsTransfer.current(defaults: destinationDefaults, subtitleSettings: destinationSubtitles)

        XCTAssertThrowsError(try SettingsTransfer.apply(
            makeDocument(appTheme: "unknown"),
            defaults: destinationDefaults,
            subtitleSettings: destinationSubtitles
        ))
        XCTAssertEqual(rawState(destinationDefaults), beforeRaw)
        XCTAssertEqual(
            SettingsTransfer.current(
                defaults: destinationDefaults,
                subtitleSettings: destinationSubtitles
            ),
            beforeCurrent
        )
    }

    func testFileReadWriteRejectsOversizedFileAndReportsWriteFailure() throws {
        let sample = makeDocument()
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("SettingsTransferTests.\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        XCTAssertThrowsError(try SettingsTransfer.read(from: directory))
        let url = directory.appendingPathComponent("settings.json")
        try SettingsTransfer.write(sample, to: url)
        XCTAssertEqual(try SettingsTransfer.read(from: url), sample)

        let oversized = directory.appendingPathComponent("oversized.json")
        try Data(repeating: 0x20, count: SettingsTransfer.maxFileSize + 1).write(to: oversized)
        XCTAssertThrowsError(try SettingsTransfer.read(from: oversized)) { error in
            XCTAssertEqual(error as? SettingsTransferError, .fileTooLarge)
        }

        let missingDirectory = directory.appendingPathComponent("missing/settings.json")
        XCTAssertThrowsError(try SettingsTransfer.write(sample, to: missingDirectory)) { error in
            XCTAssertEqual(error as? SettingsTransferError, .writeFailed)
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: missingDirectory.path))
    }
}

private extension SettingsTransferTests {
    func makeDocument(appTheme: String = AppTheme.autoPlumPaperId) -> SettingsTransferDocument {
        SettingsTransferDocument(
            appTheme: appTheme,
            titleLanguage: .romaji,
            autoSkipChapters: true,
            autoWatchSyncMode: .manual,
            autoWatchMissedEpisodes: true,
            subtitles: SettingsTransferSubtitles(
                preferredLanguage: .subEn, useStudioStyle: false,
                fontFamily: "Menlo", fontSize: 40, fontWeight: .bold,
                textColor: "#FFAA00", outlineColor: "#112233",
                outlineWidth: 4, shadowEnabled: false, backgroundStyle: .box,
                backgroundOpacity: 0.75, verticalPosition: 0.75, maxLines: 5
            )
        )
    }

    func seedSource(with document: SettingsTransferDocument) {
        sourceDefaults.set(document.appTheme, forKey: "app.theme")
        sourceDefaults.set(document.titleLanguage.rawValue, forKey: SettingsKeys.titleLanguage)
        sourceDefaults.set(document.autoSkipChapters, forKey: SettingsKeys.autoSkipChapters)
        sourceDefaults.set(
            document.autoWatchSyncMode.rawValue,
            forKey: SettingsKeys.autoWatchSyncMode
        )
        sourceDefaults.set(
            document.autoWatchMissedEpisodes,
            forKey: SettingsKeys.autoWatchMissedEpisodes
        )
        let subtitles = document.subtitles
        sourceSubtitles.preferredLanguage = subtitles.preferredLanguage
        sourceSubtitles.useStudioStyle = subtitles.useStudioStyle
        sourceSubtitles.fontFamily = subtitles.fontFamily
        sourceSubtitles.fontSize = subtitles.fontSize
        sourceSubtitles.fontWeight = subtitles.fontWeight
        sourceSubtitles.textColor = SubtitleColorCodec.decode(subtitles.textColor)!
        sourceSubtitles.outlineColor = SubtitleColorCodec.decode(subtitles.outlineColor)!
        sourceSubtitles.outlineWidth = subtitles.outlineWidth
        sourceSubtitles.shadowEnabled = subtitles.shadowEnabled
        sourceSubtitles.backgroundStyle = subtitles.backgroundStyle
        sourceSubtitles.backgroundOpacity = subtitles.backgroundOpacity
        sourceSubtitles.verticalPosition = subtitles.verticalPosition
        sourceSubtitles.maxLines = subtitles.maxLines
    }

    func seedSecrets(in defaults: UserDefaults) {
        defaults.set("secret-kodik-token", forKey: "kodik.token")
        defaults.set("secret-access-token", forKey: "oauth.accessToken")
        defaults.set("https://private.example", forKey: "settings.hosts.shikimori.oauth")
        defaults.set("private-history", forKey: "history.entry")
        defaults.set("private-progress", forKey: "localMissedEpisodes.42.100")
        defaults.set("/Users/private/movie.mkv", forKey: "downloads.latestPath")
        defaults.set(true, forKey: "settings.networkLogsEnabled")
    }

    func seedDestination() {
        destinationDefaults.set(AppTheme.autoOtakuId, forKey: "app.theme")
        destinationDefaults.set(TitleLanguage.russian.rawValue, forKey: SettingsKeys.titleLanguage)
        destinationDefaults.set(false, forKey: SettingsKeys.autoSkipChapters)
        destinationDefaults.set(
            AutoWatchSyncMode.listedOnly.rawValue,
            forKey: SettingsKeys.autoWatchSyncMode
        )
        destinationDefaults.set(false, forKey: SettingsKeys.autoWatchMissedEpisodes)
        destinationDefaults.set("keep-me", forKey: "oauth.accessToken")
        destinationDefaults.set(true, forKey: "settings.networkLogsEnabled")
        destinationDefaults.set("private", forKey: "history.entry")
        destinationSubtitles.preferredLanguage = .subRu
        destinationSubtitles.fontFamily = "Helvetica Neue"
        destinationSubtitles.fontSize = 30
        destinationSubtitles.maxLines = 2
    }

    func rawState(_ defaults: UserDefaults) -> [String: String] {
        let keys = [
            "app.theme",
            "oauth.accessToken",
            "settings.networkLogsEnabled",
            "history.entry",
            SettingsKeys.titleLanguage,
            SettingsKeys.autoSkipChapters,
            SettingsKeys.autoWatchSyncMode,
            SettingsKeys.autoWatchMissedEpisodes,
        ]
        var values: [String: String] = [:]
        for key in keys {
            if let value = defaults.object(forKey: key) {
                values[key] = "\(type(of: value)):\(value)"
            }
        }
        return values
    }

    func mutatedData(
        _ document: SettingsTransferDocument,
        top: (inout [String: Any]) -> Void = { _ in },
        subtitles: (inout [String: Any]) -> Void = { _ in }
    ) throws -> Data {
        let encoded = try SettingsTransfer.encode(document)
        var root = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        var nested = try XCTUnwrap(root["subtitles"] as? [String: Any])
        subtitles(&nested)
        root["subtitles"] = nested
        top(&root)
        return try JSONSerialization.data(withJSONObject: root)
    }

    func change(
        _ id: String,
        in changes: [SettingsTransferChange]
    ) -> SettingsTransferChange? {
        changes.first { $0.id == id }
    }

    func assertSubtitles(
        _ settings: SubtitleSettings,
        match expected: SettingsTransferSubtitles
    ) {
        XCTAssertEqual(settings.preferredLanguage, expected.preferredLanguage)
        XCTAssertEqual(settings.useStudioStyle, expected.useStudioStyle)
        XCTAssertEqual(settings.fontFamily, expected.fontFamily)
        XCTAssertEqual(settings.fontSize, expected.fontSize, accuracy: 0.0001)
        XCTAssertEqual(settings.fontWeight, expected.fontWeight)
        XCTAssertEqual(
            settings.textColor.hexString.uppercased(),
            expected.textColor.uppercased()
        )
        XCTAssertEqual(
            settings.outlineColor.hexString.uppercased(),
            expected.outlineColor.uppercased()
        )
        XCTAssertEqual(settings.outlineWidth, expected.outlineWidth, accuracy: 0.0001)
        XCTAssertEqual(settings.shadowEnabled, expected.shadowEnabled)
        XCTAssertEqual(settings.backgroundStyle, expected.backgroundStyle)
        XCTAssertEqual(settings.backgroundOpacity, expected.backgroundOpacity, accuracy: 0.0001)
        XCTAssertEqual(settings.verticalPosition, expected.verticalPosition, accuracy: 0.0001)
        XCTAssertEqual(settings.maxLines, expected.maxLines)
    }
}

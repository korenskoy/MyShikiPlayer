//
//  SettingsTransfer.swift
//  MyShikiPlayer
//
//  Explicit, versioned export/import of selected user preferences.
//  Only allowlisted typed values are serialized; validation runs before writes.
//

import Foundation
import SwiftUI

enum SettingsTransferError: Error, LocalizedError, Equatable {
    case fileTooLarge
    case unsupportedVersion(Int)
    case invalidFile
    case invalidValue(String)
    case readFailed
    case writeFailed

    var errorDescription: String? {
        switch self {
        case .fileTooLarge:
            return "Файл настроек слишком большой (допустимо не более 64 КБ)."
        case .unsupportedVersion(let version):
            return "Версия файла настроек \(version) не поддерживается."
        case .invalidFile:
            return "Файл не является корректным файлом настроек MyShikiPlayer."
        case .invalidValue(let message):
            return message
        case .readFailed:
            return "Не удалось прочитать выбранный файл."
        case .writeFailed:
            return "Не удалось сохранить файл настроек."
        }
    }
}

struct SettingsTransferDocument: Codable, Equatable, Sendable {
    static let currentVersion = 1

    private(set) var version: Int = SettingsTransferDocument.currentVersion
    let appTheme: String
    let titleLanguage: TitleLanguage
    let autoSkipChapters: Bool
    let autoWatchSyncMode: AutoWatchSyncMode
    let autoWatchMissedEpisodes: Bool
    let subtitles: SettingsTransferSubtitles

    enum CodingKeys: String, CodingKey, CaseIterable {
        case version
        case appTheme
        case titleLanguage
        case autoSkipChapters
        case autoWatchSyncMode
        case autoWatchMissedEpisodes
        case subtitles
    }

    static let allowedKeys = Set(CodingKeys.allCases.map(\.rawValue))
}

struct SettingsTransferSubtitles: Codable, Equatable, Sendable {
    let preferredLanguage: SubtitlePreferredLanguage
    let useStudioStyle: Bool
    let fontFamily: String
    let fontSize: Double
    let fontWeight: SubtitleFontWeight
    let textColor: String
    let outlineColor: String
    let outlineWidth: Double
    let shadowEnabled: Bool
    let backgroundStyle: SubtitleBackgroundStyle
    let backgroundOpacity: Double
    let verticalPosition: Double
    let maxLines: Int

    enum CodingKeys: String, CodingKey, CaseIterable {
        case preferredLanguage
        case useStudioStyle
        case fontFamily
        case fontSize
        case fontWeight
        case textColor
        case outlineColor
        case outlineWidth
        case shadowEnabled
        case backgroundStyle
        case backgroundOpacity
        case verticalPosition
        case maxLines
    }

    static let allowedKeys = Set(CodingKeys.allCases.map(\.rawValue))
}

struct SettingsTransferChange: Identifiable, Equatable, Sendable {
    let id: String
    let title: String
    let currentValue: String
    let importedValue: String
}

enum SettingsTransfer {
    static let defaultFilename = "MyShikiPlayer-settings.json"
    static let maxFileSize = 64 * 1024
    private static let themeKey = "app.theme"
    private static let documentKeys = SettingsTransferDocument.allowedKeys
    private static let subtitleKeys = SettingsTransferSubtitles.allowedKeys
}

// MARK: - Validation

extension SettingsTransferDocument {
    func validate() throws {
        guard version == Self.currentVersion else {
            throw SettingsTransferError.unsupportedVersion(version)
        }
        guard AppTheme.validIds.contains(appTheme) else {
            throw SettingsTransferError.invalidValue("Тема интерфейса не поддерживается.")
        }
        try subtitles.validate()
    }
}

extension SettingsTransferSubtitles {
    func validate() throws {
        guard SubtitleSettings.availableFontFamilies.contains(fontFamily) else {
            throw SettingsTransferError.invalidValue("Шрифт субтитров не поддерживается.")
        }
        guard fontSize.isFinite, (16...56).contains(fontSize) else {
            throw SettingsTransferError.invalidValue("Размер шрифта субтитров должен быть от 16 до 56 pt.")
        }
        guard outlineWidth.isFinite, (0...6).contains(outlineWidth) else {
            throw SettingsTransferError.invalidValue("Ширина обводки субтитров должна быть от 0 до 6 pt.")
        }
        guard backgroundOpacity.isFinite, (0...1).contains(backgroundOpacity) else {
            throw SettingsTransferError.invalidValue("Прозрачность фона субтитров должна быть от 0 до 1.")
        }
        guard verticalPosition.isFinite, (0.5...0.98).contains(verticalPosition) else {
            throw SettingsTransferError.invalidValue("Положение субтитров должно быть от 50% до 98%.")
        }
        guard (1...5).contains(maxLines) else {
            throw SettingsTransferError.invalidValue("Максимум строк субтитров должен быть от 1 до 5.")
        }
        guard Self.isValidHexColor(textColor) else {
            throw SettingsTransferError.invalidValue("Цвет текста субтитров должен быть в формате #RRGGBB.")
        }
        guard Self.isValidHexColor(outlineColor) else {
            throw SettingsTransferError.invalidValue("Цвет обводки субтитров должен быть в формате #RRGGBB.")
        }
    }

    private static func isValidHexColor(_ raw: String) -> Bool {
        guard raw.count == 7, raw.hasPrefix("#") else { return false }
        return raw.dropFirst().allSatisfy { $0.isASCII && $0.isHexDigit }
    }
}

// MARK: - File and JSON

extension SettingsTransfer {
    static func encode(_ document: SettingsTransferDocument) throws -> Data {
        try document.validate()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        do {
            return try encoder.encode(document)
        } catch {
            throw SettingsTransferError.writeFailed
        }
    }

    static func decode(_ data: Data) throws -> SettingsTransferDocument {
        guard data.count <= maxFileSize else {
            throw SettingsTransferError.fileTooLarge
        }
        guard let object = try? JSONSerialization.jsonObject(with: data),
              let root = object as? [String: Any],
              Set(root.keys).isSubset(of: documentKeys),
              let subtitles = root["subtitles"] as? [String: Any],
              Set(subtitles.keys).isSubset(of: subtitleKeys) else {
            throw SettingsTransferError.invalidFile
        }
        let document: SettingsTransferDocument
        do {
            document = try JSONDecoder().decode(SettingsTransferDocument.self, from: data)
        } catch {
            throw SettingsTransferError.invalidFile
        }
        try document.validate()
        return document
    }

    static func read(from url: URL) throws -> SettingsTransferDocument {
        guard url.isFileURL,
              let values = try? url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey]),
              values.isRegularFile == true else { throw SettingsTransferError.readFailed }
        guard let size = values.fileSize, size <= maxFileSize else {
            throw SettingsTransferError.fileTooLarge
        }

        let data: Data
        do {
            let file = try FileHandle(forReadingFrom: url)
            defer { try? file.close() }
            data = try file.read(upToCount: maxFileSize + 1) ?? Data()
        } catch {
            throw SettingsTransferError.readFailed
        }

        return try decode(data)
    }

    static func write(_ document: SettingsTransferDocument, to url: URL) throws {
        let data = try encode(document)
        do {
            try data.write(to: url, options: [.atomic])
        } catch {
            throw SettingsTransferError.writeFailed
        }
    }
}

// MARK: - Current values and application

extension SettingsTransfer {
    @MainActor
    static func current(
        defaults: UserDefaults = .standard,
        subtitleSettings: SubtitleSettings
    ) -> SettingsTransferDocument {
        let storedTheme = defaults.string(forKey: themeKey) ?? AppTheme.autoOtakuId
        let language = TitleLanguage(
            rawValue: defaults.string(forKey: SettingsKeys.titleLanguage) ?? ""
        ) ?? .russian
        let subtitles = SettingsTransferSubtitles(
            preferredLanguage: subtitleSettings.preferredLanguage,
            useStudioStyle: subtitleSettings.useStudioStyle,
            fontFamily: subtitleSettings.fontFamily,
            fontSize: subtitleSettings.fontSize,
            fontWeight: subtitleSettings.fontWeight,
            textColor: subtitleSettings.textColor.hexString,
            outlineColor: subtitleSettings.outlineColor.hexString,
            outlineWidth: subtitleSettings.outlineWidth,
            shadowEnabled: subtitleSettings.shadowEnabled,
            backgroundStyle: subtitleSettings.backgroundStyle,
            backgroundOpacity: subtitleSettings.backgroundOpacity,
            verticalPosition: subtitleSettings.verticalPosition,
            maxLines: subtitleSettings.maxLines
        )
        return SettingsTransferDocument(
            appTheme: AppTheme.normalizedId(storedTheme),
            titleLanguage: language,
            autoSkipChapters: defaults.bool(forKey: SettingsKeys.autoSkipChapters),
            autoWatchSyncMode: AutoWatchSyncMode.load(from: defaults),
            autoWatchMissedEpisodes: defaults.bool(forKey: SettingsKeys.autoWatchMissedEpisodes),
            subtitles: subtitles
        )
    }

    @MainActor
    static func apply(
        _ document: SettingsTransferDocument,
        defaults: UserDefaults = .standard,
        subtitleSettings: SubtitleSettings
    ) throws {
        try document.validate()
        guard let textColor = Color(hexString: document.subtitles.textColor),
              let outlineColor = Color(hexString: document.subtitles.outlineColor) else {
            throw SettingsTransferError.invalidValue("Цвет субтитров должен быть в формате #RRGGBB.")
        }

        defaults.set(document.appTheme, forKey: themeKey)
        defaults.set(document.titleLanguage.rawValue, forKey: SettingsKeys.titleLanguage)
        defaults.set(document.autoSkipChapters, forKey: SettingsKeys.autoSkipChapters)
        defaults.set(document.autoWatchSyncMode.rawValue, forKey: SettingsKeys.autoWatchSyncMode)
        defaults.set(document.autoWatchMissedEpisodes, forKey: SettingsKeys.autoWatchMissedEpisodes)

        let subtitles = document.subtitles
        subtitleSettings.preferredLanguage = subtitles.preferredLanguage
        subtitleSettings.useStudioStyle = subtitles.useStudioStyle
        subtitleSettings.fontFamily = subtitles.fontFamily
        subtitleSettings.fontSize = subtitles.fontSize
        subtitleSettings.fontWeight = subtitles.fontWeight
        subtitleSettings.textColor = textColor
        subtitleSettings.outlineColor = outlineColor
        subtitleSettings.outlineWidth = subtitles.outlineWidth
        subtitleSettings.shadowEnabled = subtitles.shadowEnabled
        subtitleSettings.backgroundStyle = subtitles.backgroundStyle
        subtitleSettings.backgroundOpacity = subtitles.backgroundOpacity
        subtitleSettings.verticalPosition = subtitles.verticalPosition
        subtitleSettings.maxLines = subtitles.maxLines
    }
}

// MARK: - Difference preview

extension SettingsTransfer {
    static func changes(
        from current: SettingsTransferDocument,
        to imported: SettingsTransferDocument
    ) -> [SettingsTransferChange] {
        var changes: [SettingsTransferChange] = []
        func add<T: Equatable>(
            _ id: String,
            _ title: String,
            _ old: T,
            _ new: T,
            format: (T) -> String
        ) {
            guard old != new else { return }
            changes.append(SettingsTransferChange(
                id: id,
                title: title,
                currentValue: format(old),
                importedValue: format(new)
            ))
        }

        add("appTheme", "Тема интерфейса", current.appTheme, imported.appTheme, format: AppTheme.displayName)
        add("titleLanguage", "Язык названий", current.titleLanguage, imported.titleLanguage) { $0.title }
        add("autoSkipChapters", "Автопропуск опенинга и эндинга",
            current.autoSkipChapters, imported.autoSkipChapters, format: boolTitle)
        add("autoWatchSyncMode", "Отметки о просмотре в Shikimori",
            current.autoWatchSyncMode, imported.autoWatchSyncMode) { $0.title }
        add("autoWatchMissedEpisodes", "Пропущенные серии",
            current.autoWatchMissedEpisodes, imported.autoWatchMissedEpisodes, format: boolTitle)

        let old = current.subtitles
        let new = imported.subtitles
        add("subtitles.preferredLanguage", "Язык субтитров", old.preferredLanguage, new.preferredLanguage, format: subtitleLanguageTitle)
        add("subtitles.useStudioStyle", "Студийный стиль субтитров", old.useStudioStyle, new.useStudioStyle, format: boolTitle)
        add("subtitles.fontFamily", "Шрифт субтитров", old.fontFamily, new.fontFamily) { $0 }
        add("subtitles.fontSize", "Размер шрифта субтитров", old.fontSize, new.fontSize) { "\($0.formatted()) pt" }
        add("subtitles.fontWeight", "Насыщенность шрифта субтитров", old.fontWeight, new.fontWeight, format: fontWeightTitle)
        add("subtitles.textColor", "Цвет текста субтитров", old.textColor.uppercased(), new.textColor.uppercased()) { $0 }
        add("subtitles.outlineColor", "Цвет обводки субтитров", old.outlineColor.uppercased(), new.outlineColor.uppercased()) { $0 }
        add("subtitles.outlineWidth", "Ширина обводки субтитров", old.outlineWidth, new.outlineWidth) { "\($0.formatted()) pt" }
        add("subtitles.shadowEnabled", "Тень текста субтитров", old.shadowEnabled, new.shadowEnabled, format: boolTitle)
        add("subtitles.backgroundStyle", "Фон субтитров", old.backgroundStyle, new.backgroundStyle, format: backgroundStyleTitle)
        add("subtitles.backgroundOpacity", "Прозрачность фона субтитров", old.backgroundOpacity, new.backgroundOpacity, format: percent)
        add("subtitles.verticalPosition", "Положение субтитров по вертикали", old.verticalPosition, new.verticalPosition, format: percent)
        add("subtitles.maxLines", "Максимум строк субтитров", old.maxLines, new.maxLines) { "\($0)" }

        return changes
    }

    private static func boolTitle(_ value: Bool) -> String {
        value ? "Включено" : "Выключено"
    }

    private static func percent(_ value: Double) -> String {
        "\((value * 100).formatted(.number.precision(.fractionLength(0...3))))%"
    }

    private static func subtitleLanguageTitle(_ value: SubtitlePreferredLanguage) -> String {
        switch value {
        case .auto: return "Авто (язык системы)"
        case .subRu: return "Русские"
        case .subEn: return "Английские"
        case .off: return "Не подбирать автоматически"
        }
    }

    private static func fontWeightTitle(_ value: SubtitleFontWeight) -> String {
        switch value {
        case .regular: return "Обычная"
        case .medium: return "Средняя"
        case .semibold: return "Полужирная"
        case .bold: return "Жирная"
        case .heavy: return "Очень жирная"
        }
    }

    private static func backgroundStyleTitle(_ value: SubtitleBackgroundStyle) -> String {
        switch value {
        case .none: return "Нет"
        case .shadow: return "Тень"
        case .box: return "Плашка"
        }
    }
}

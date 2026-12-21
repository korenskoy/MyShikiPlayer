//
//  SettingsTransferPanels.swift
//  MyShikiPlayer
//
//  User-selected-file panels for local settings JSON export/import.
//

import AppKit
import UniformTypeIdentifiers

@MainActor
enum SettingsTransferPanels {
    static func chooseExportURL() async -> URL? {
        let panel = NSSavePanel()
        panel.title = "Экспорт настроек"
        panel.prompt = "Экспортировать"
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = SettingsTransfer.defaultFilename
        panel.isExtensionHidden = false
        panel.canCreateDirectories = true
        let response = await withCheckedContinuation { continuation in
            panel.begin { continuation.resume(returning: $0) }
        }
        return response == .OK ? panel.url : nil
    }

    static func chooseImportURL() async -> URL? {
        let panel = NSOpenPanel()
        panel.title = "Импорт настроек"
        panel.prompt = "Импортировать"
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        let response = await withCheckedContinuation { continuation in
            panel.begin { continuation.resume(returning: $0) }
        }
        return response == .OK ? panel.url : nil
    }
}

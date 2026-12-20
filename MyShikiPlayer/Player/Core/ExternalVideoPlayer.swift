//
//  ExternalVideoPlayer.swift
//  MyShikiPlayer
//
//  Validates the locally saved MP4 and opens it with a user-selected
//  macOS application through NSWorkspace. No URLs or paths are logged.
//

import AppKit
import Foundation

struct ExternalVideoPlayer: Equatable, Identifiable, Sendable {
    let name: String
    let applicationURL: URL

    var id: String { applicationURL.standardizedFileURL.path }
}

enum SavedEpisodeFilePolicy {
    static func isValid(_ url: URL) -> Bool {
        guard url.isFileURL, url.host?.isEmpty != false, url.pathExtension.lowercased() == "mp4" else { return false }
        let path = url.path
        guard !path.isEmpty,
              let attributes = try? FileManager.default.attributesOfItem(atPath: path),
              let type = attributes[.type] as? FileAttributeType, type == .typeRegular,
              let size = attributes[.size] as? NSNumber, size.int64Value > 0,
              (try? FileManager.default.destinationOfSymbolicLink(atPath: path)) == nil,
              let values = try? url.resourceValues(forKeys: [
                  .isSymbolicLinkKey, .isAliasFileKey, .isRegularFileKey, .isDirectoryKey,
              ]),
              values.isSymbolicLink != true,
              values.isAliasFile != true,
              values.isRegularFile == true,
              values.isDirectory != true else { return false }
        return true
    }
}

enum EpisodeExternalPlayerLauncher {
    static func availablePlayers(for fileURL: URL) -> [ExternalVideoPlayer] {
        guard SavedEpisodeFilePolicy.isValid(fileURL) else { return [] }
        let ownApp = Bundle.main.bundleURL.standardizedFileURL.path
        var seen = Set<String>()
        return NSWorkspace.shared.urlsForApplications(toOpen: fileURL)
            .compactMap { appURL -> ExternalVideoPlayer? in
                guard appURL.pathExtension.lowercased() == "app" else { return nil }
                let path = appURL.standardizedFileURL.path
                guard path != ownApp, seen.insert(path).inserted else { return nil }
                return ExternalVideoPlayer(name: displayName(for: appURL), applicationURL: appURL)
            }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    static func open(_ fileURL: URL, with player: ExternalVideoPlayer) async -> Bool {
        guard SavedEpisodeFilePolicy.isValid(fileURL),
              player.applicationURL.isFileURL,
              player.applicationURL.pathExtension.lowercased() == "app",
              availablePlayers(for: fileURL).contains(player) else { return false }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        return await withCheckedContinuation { continuation in
            NSWorkspace.shared.open(
                [fileURL],
                withApplicationAt: player.applicationURL,
                configuration: configuration
            ) { _, error in
                continuation.resume(returning: error == nil)
            }
        }
    }

    private static func displayName(for appURL: URL) -> String {
        let bundle = Bundle(url: appURL)
        let names: [String?] = [
            bundle?.localizedInfoDictionary?["CFBundleDisplayName"] as? String,
            bundle?.localizedInfoDictionary?["CFBundleName"] as? String,
            bundle?.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String,
            bundle?.object(forInfoDictionaryKey: "CFBundleName") as? String,
            appURL.deletingPathExtension().lastPathComponent,
        ]
        for name in names {
            if let trimmed = name?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty {
                return trimmed
            }
        }
        return "Видеоплеер"
    }
}

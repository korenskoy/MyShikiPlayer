//
//  SupportActions.swift
//  MyShikiPlayer
//
//  Help-menu actions: open the public GitHub issue form and copy the short
//  app version/build line. Nothing runs until the user picks a command.
//

import AppKit
import Foundation

enum SupportActions {
    static let feedbackURL = URL(string: "https://github.com/korenskoy/MyShikiPlayer/issues/new")!

    static func versionAndBuild(from bundle: Bundle = .main) -> String {
        versionAndBuild(
            version: bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
            build: bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String
        )
    }

    static func versionAndBuild(version: String?, build: String?) -> String {
        let normalizedVersion = version?.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedBuild = build?.trimmingCharacters(in: .whitespacesAndNewlines)
        let versionText = normalizedVersion.flatMap { $0.isEmpty ? nil : $0 } ?? "0.0.0"
        let buildText = normalizedBuild.flatMap { $0.isEmpty ? nil : $0 } ?? "0"
        return "MyShikiPlayer \(versionText) (\(buildText))"
    }

    @MainActor
    static func copyVersionAndBuild(to pasteboard: NSPasteboard) {
        pasteboard.clearContents()
        pasteboard.setString(versionAndBuild(), forType: .string)
    }
}

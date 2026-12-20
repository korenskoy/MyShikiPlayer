//
//  SettingsKeys.swift
//  MyShikiPlayer
//
//  Single source of truth for UserDefaults keys shared between the Settings
//  UI (@AppStorage) and the runtime that reads the same value (PlaybackSession,
//  diagnostics, etc.). Hand-typed strings on both sides drift silently — a
//  misspelled key compiles fine and quietly disables the feature.
//

import Foundation

enum SettingsKeys {
    /// Auto-skip both opening and ending chapters when the source provides
    /// time-coded ranges. Default is `false` so the toggle is fully opt-in.
    /// Renamed from the original `settings.autoSkipIntros` because the toggle
    /// covers ending too — the legacy key was never user-visible (default off,
    /// no production data) so the rename is a no-op for existing installs.
    static let autoSkipChapters = "settings.autoSkipChapters"

    /// How playback reports watched progress to Shikimori after crossing the
    /// watched threshold. Missing/invalid values behave as `.addWhileWatching`.
    static let autoWatchSyncMode = "settings.autoWatchSyncMode"

    /// Opt-in local handling of episodes watched past a gap. Missing/invalid
    /// values behave as `false`, preserving the existing sync behaviour.
    static let autoWatchMissedEpisodes = "settings.autoWatchMissedEpisodes"

    /// Preferred language for anime titles: `russian` or `romaji`.
    /// Missing/invalid values behave as `.russian`.
    static let titleLanguage = "settings.titleLanguage"

    // MARK: - Subtitles

    static let subtitlesPreferredLanguage = "subtitlesPreferredLanguage"
    static let subtitlesUseStudioStyle = "subtitlesUseStudioStyle"
    static let subtitlesFontFamily = "subtitlesFontFamily"
    static let subtitlesFontSize = "subtitlesFontSize"
    static let subtitlesFontWeight = "subtitlesFontWeight"
    static let subtitlesTextColor = "subtitlesTextColor"
    static let subtitlesOutlineColor = "subtitlesOutlineColor"
    static let subtitlesOutlineWidth = "subtitlesOutlineWidth"
    static let subtitlesShadowEnabled = "subtitlesShadowEnabled"
    static let subtitlesBackgroundStyle = "subtitlesBackgroundStyle"
    static let subtitlesBackgroundOpacity = "subtitlesBackgroundOpacity"
    static let subtitlesVerticalPosition = "subtitlesVerticalPosition"
    static let subtitlesMaxLines = "subtitlesMaxLines"
}

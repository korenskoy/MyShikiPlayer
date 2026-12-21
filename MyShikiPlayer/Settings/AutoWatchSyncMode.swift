import SwiftUI

/// Policy for automatic Shikimori episode marks triggered by playback.
/// Local watch position and manual episode marks are independent of this mode.
enum AutoWatchSyncMode: String, CaseIterable, Identifiable, Equatable, Codable, Sendable {
    case manual
    case listedOnly
    case addWhileWatching

    var id: String { rawValue }

    var title: String {
        switch self {
        case .manual: return "Вручную"
        case .listedOnly: return "Только для моих списков"
        case .addWhileWatching: return "Добавлять при просмотре"
        }
    }

    var explanation: String {
        switch self {
        case .manual:
            return "Отмечайте просмотр в Shikimori самостоятельно."
        case .listedOnly:
            return "После просмотра 85% серии прогресс обновится, если тайтл уже есть в списке."
        case .addWhileWatching:
            return "После просмотра 85% серии плеер обновит прогресс и при необходимости добавит тайтл в список."
        }
    }

    func allowsAutoMark(hasExistingRate: Bool) -> Bool {
        switch self {
        case .manual: return false
        case .listedOnly: return hasExistingRate
        case .addWhileWatching: return true
        }
    }

    static func load(from defaults: UserDefaults = .standard) -> AutoWatchSyncMode {
        guard let raw = defaults.string(forKey: SettingsKeys.autoWatchSyncMode),
              let mode = AutoWatchSyncMode(rawValue: raw) else { return .addWhileWatching }
        return mode
    }
}

struct AutoWatchSyncPicker: View {
    @Environment(\.appTheme) private var theme
    @AppStorage(SettingsKeys.autoWatchSyncMode) private var mode: AutoWatchSyncMode = .addWhileWatching
    @AppStorage(SettingsKeys.autoWatchMissedEpisodes) private var missedEpisodes = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Отметки о просмотре в Shikimori")
                .font(.dsBody(13, weight: .medium))
                .foregroundStyle(theme.fg)
            Picker("Отметки о просмотре в Shikimori", selection: $mode) {
                ForEach(AutoWatchSyncMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            .pickerStyle(.radioGroup)
            .labelsHidden()
            .accessibilityIdentifier("settings.autoWatchMode")
            Text(mode.explanation)
                .font(.dsBody(12))
                .foregroundStyle(theme.fg2)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("settings.autoWatchMode.explanation")

            Divider().padding(.vertical, 4)
            Toggle("Учитывать пропущенные серии", isOn: $missedEpisodes)
                .toggleStyle(.switch)
                .font(.dsBody(13))
                .foregroundStyle(theme.fg)
                .accessibilityIdentifier("settings.autoWatchMissedEpisodes")
            Text("Плеер запомнит просмотренные серии на этом Mac. Прогресс в Shikimori обновится после просмотра пропущенных серий.")
                .font(.dsBody(12))
                .foregroundStyle(theme.fg2)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("settings.autoWatchMissedEpisodes.explanation")
        }
    }
}

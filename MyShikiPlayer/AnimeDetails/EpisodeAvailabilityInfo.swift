import Foundation

struct EpisodeRelease: Equatable, Sendable {
    let episode: Int
    let date: Date
}

enum EpisodeAccessReason: Equatable, Sendable {
    case notAired
    case noTranslation
    case serviceFailed

    var compactLabel: String {
        switch self {
        case .notAired: return "скоро"
        case .noTranslation: return "нет перевода"
        case .serviceFailed: return "сбой сервиса"
        }
    }

    var cardLabel: String { compactLabel.uppercased() }

    var explanation: String {
        switch self {
        case .notAired: return "Серия ещё не вышла"
        case .noTranslation: return "Перевода пока нет"
        case .serviceFailed:
            return "Сервис не ответил. Откройте список переводов и нажмите «Повторить»."
        }
    }
}

struct EpisodeGridAvailability: Equatable, Sendable {
    let airedEpisodeCount: Int?
    let nextRelease: EpisodeRelease?
    let failedEpisodes: Set<Int>
    let kodikFailed: Bool

    static let empty = EpisodeGridAvailability(
        airedEpisodeCount: nil, nextRelease: nil, failedEpisodes: [], kodikFailed: false
    )

    func reason(for episode: Int, availability: EpisodeAvailability) -> EpisodeAccessReason? {
        guard !availability.canPlay(episode) else { return nil }
        if let aired = airedEpisodeCount, episode > aired { return .notAired }
        if failedEpisodes.contains(episode) || kodikFailed { return .serviceFailed }
        return .noTranslation
    }

    func release(for episode: Int) -> EpisodeRelease? {
        guard let nextRelease, nextRelease.episode == episode else { return nil }
        return nextRelease
    }

    func failedService(for episode: Int) -> String? {
        let anime365 = failedEpisodes.contains(episode)
        if anime365 && kodikFailed { return "Anime365 и Kodik" }
        if anime365 { return "Anime365" }
        if kodikFailed { return "Kodik" }
        return nil
    }

    func displayedEpisodeCount(_ base: Int) -> Int {
        min(10_000, max(1, base, airedEpisodeCount ?? 0, nextRelease?.episode ?? 0))
    }
}

enum EpisodeReleaseText {
    static func string(from date: Date, timeZone: TimeZone = .current) -> String {
        var format = Date.FormatStyle.dateTime.day().month(.abbreviated).hour().minute().locale(Locale(identifier: "ru_RU"))
        format.timeZone = timeZone
        return date.formatted(format)
    }
}

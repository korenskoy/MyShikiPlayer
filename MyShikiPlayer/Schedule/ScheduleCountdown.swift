//
//  ScheduleCountdown.swift
//  MyShikiPlayer
//
//  Pure formatting for the "через 45 мин" line on schedule cards.
//  Works on absolute intervals, so midnight and DST don't affect the result.
//

import Foundation

enum ScheduleCountdown {
    /// Compact Russian countdown to `airDate`, or `nil` once the air time
    /// has arrived. Rounds up to the next minute so an upcoming episode
    /// never reads "через 0 мин".
    static func text(for airDate: Date, now: Date) -> String? {
        let remaining = airDate.timeIntervalSince(now)
        guard remaining > 0 else { return nil }
        let totalMinutes = max(1, Int(ceil(remaining / 60)))
        let days = totalMinutes / (24 * 60)
        let hours = (totalMinutes % (24 * 60)) / 60
        let minutes = totalMinutes % 60
        var parts: [String] = []

        if days > 0 {
            parts.append("\(days) д")
        }
        if hours > 0 {
            parts.append("\(hours) ч")
        }
        if minutes > 0 || parts.isEmpty {
            parts.append("\(minutes) мин")
        }
        return "через \(parts.joined(separator: " "))"
    }
}

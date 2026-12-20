//
//  ScheduleCountdownLabel.swift
//  MyShikiPlayer
//
//  Per-card minute countdown. The TimelineView lives inside each card, so
//  only cards currently materialized by the lazy grid refresh. Its schedule
//  is anchored to the air time and stops ticking once the air moment passes.
//

import SwiftUI

struct ScheduleCountdownLabel: View {
    @Environment(\.appTheme) private var theme
    let airDate: Date

    var body: some View {
        TimelineView(ScheduleCountdownSchedule(airDate: airDate)) { context in
            if let text = ScheduleCountdown.text(for: airDate, now: context.date) {
                Text(text)
                    .font(.dsMono(10, weight: .semibold))
                    .foregroundStyle(theme.accent)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
        }
    }
}

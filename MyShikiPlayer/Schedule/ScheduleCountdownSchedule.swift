//
//  ScheduleCountdownSchedule.swift
//  MyShikiPlayer
//
//  Timeline schedule anchored to the air time: renders once on appear,
//  then ticks on minute boundaries measured back from the broadcast,
//  including one final tick at the air moment and none afterwards.
//

import SwiftUI

struct ScheduleCountdownSchedule: TimelineSchedule {
    let airDate: Date

    func entries(from startDate: Date, mode: TimelineScheduleMode) -> Entries {
        Entries(airDate: airDate, startDate: startDate)
    }

    struct Entries: Sequence {
        let airDate: Date
        let startDate: Date

        func makeIterator() -> Iterator {
            Iterator(airDate: airDate, startDate: startDate)
        }
    }

    struct Iterator: IteratorProtocol {
        let airDate: Date
        private var initialDate: Date?
        private var nextBoundary: Date?

        init(airDate: Date, startDate: Date) {
            self.airDate = airDate
            initialDate = startDate
            if startDate < airDate {
                let remaining = airDate.timeIntervalSince(startDate)
                let minutesUntilBoundary = max(0, Int(ceil(remaining / 60)) - 1)
                nextBoundary = airDate.addingTimeInterval(-Double(minutesUntilBoundary) * 60)
            }
        }

        mutating func next() -> Date? {
            if let initialDate {
                self.initialDate = nil
                return initialDate
            }
            guard let boundary = nextBoundary else { return nil }
            if boundary >= airDate {
                nextBoundary = nil
                return boundary
            }
            nextBoundary = boundary.addingTimeInterval(60)
            return boundary
        }
    }
}

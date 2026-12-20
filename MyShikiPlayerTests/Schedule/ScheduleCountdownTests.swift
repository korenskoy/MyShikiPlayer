//
//  ScheduleCountdownTests.swift
//  MyShikiPlayerTests
//

import SwiftUI
import XCTest
@testable import MyShikiPlayer

/// Covers the Russian countdown shown next to the air time on schedule cards.
final class ScheduleCountdownTests: XCTestCase {

    private var utcCalendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }

    func testMinutesUntilBroadcast() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        XCTAssertEqual(ScheduleCountdown.text(for: now.addingTimeInterval(45 * 60), now: now), "через 45 мин")
    }

    func testRoundsUpToNearestMinute() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        XCTAssertEqual(ScheduleCountdown.text(for: now.addingTimeInterval(1), now: now), "через 1 мин")
        XCTAssertEqual(ScheduleCountdown.text(for: now.addingTimeInterval(59), now: now), "через 1 мин")
        XCTAssertEqual(ScheduleCountdown.text(for: now.addingTimeInterval(60), now: now), "через 1 мин")
        XCTAssertEqual(ScheduleCountdown.text(for: now.addingTimeInterval(61), now: now), "через 2 мин")
        XCTAssertEqual(ScheduleCountdown.text(for: now.addingTimeInterval(119), now: now), "через 2 мин")
    }

    func testCountsAcrossMidnight() {
        let calendar = utcCalendar
        let now = calendar.date(from: DateComponents(year: 2026, month: 1, day: 1, hour: 23, minute: 50))!
        let air = calendar.date(from: DateComponents(year: 2026, month: 1, day: 2, hour: 0, minute: 10))!
        XCTAssertEqual(ScheduleCountdown.text(for: air, now: now), "через 20 мин")
    }

    func testHoursAndDays() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        XCTAssertEqual(ScheduleCountdown.text(for: now.addingTimeInterval(2 * 3600), now: now), "через 2 ч")
        XCTAssertEqual(ScheduleCountdown.text(for: now.addingTimeInterval(2 * 3600 + 5 * 60), now: now), "через 2 ч 5 мин")
        XCTAssertEqual(ScheduleCountdown.text(for: now.addingTimeInterval(24 * 3600), now: now), "через 1 д")
        XCTAssertEqual(ScheduleCountdown.text(for: now.addingTimeInterval(50 * 3600), now: now), "через 2 д 2 ч")
    }

    func testDayCountdownKeepsMinutePrecision() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        XCTAssertEqual(
            ScheduleCountdown.text(for: now.addingTimeInterval(24 * 3600 + 59 * 60), now: now),
            "через 1 д 59 мин"
        )
        XCTAssertEqual(
            ScheduleCountdown.text(for: now.addingTimeInterval(24 * 3600 + 2 * 3600 + 5 * 60), now: now),
            "через 1 д 2 ч 5 мин"
        )
    }

    func testHidesAtAirMomentAndAfter() {
        let air = Date(timeIntervalSince1970: 1_800_000_000)
        XCTAssertNil(ScheduleCountdown.text(for: air, now: air))
        XCTAssertNil(ScheduleCountdown.text(for: air, now: air.addingTimeInterval(1)))
    }

    func testScheduleTicksOnMinuteBoundariesRelativeToAirTime() {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let air = start.addingTimeInterval(2670)
        let dates = Array(ScheduleCountdownSchedule(airDate: air).entries(from: start, mode: .normal))

        XCTAssertEqual(dates.first, start)
        XCTAssertEqual(dates[1], air.addingTimeInterval(-44 * 60))
        XCTAssertEqual(dates[1].timeIntervalSince(start), 30, accuracy: 0.001)
        XCTAssertEqual(dates.last, air)
        XCTAssertEqual(dates.count, 46)
        for (previous, next) in zip(dates.dropFirst(), dates.dropFirst(2)) {
            XCTAssertEqual(next.timeIntervalSince(previous), 60, accuracy: 0.001)
        }
        XCTAssertEqual(ScheduleCountdown.text(for: air, now: dates[0]), "через 45 мин")
        XCTAssertEqual(ScheduleCountdown.text(for: air, now: dates[1]), "через 44 мин")
        XCTAssertNil(ScheduleCountdown.text(for: air, now: dates.last!))
    }

    func testScheduleEndsAtAirMomentWithoutTicksAfterwards() {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let air = start.addingTimeInterval(30)
        let before = Array(ScheduleCountdownSchedule(airDate: air).entries(from: start, mode: .normal))
        XCTAssertEqual(before, [start, air])
        XCTAssertEqual(ScheduleCountdown.text(for: air, now: before[0]), "через 1 мин")

        let afterStart = air.addingTimeInterval(300)
        let after = Array(ScheduleCountdownSchedule(airDate: air).entries(from: afterStart, mode: .normal))
        XCTAssertEqual(after, [afterStart])
        XCTAssertNil(ScheduleCountdown.text(for: air, now: after[0]))
    }
}

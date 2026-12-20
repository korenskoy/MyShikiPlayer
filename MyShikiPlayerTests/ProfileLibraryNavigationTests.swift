//
//  ProfileLibraryNavigationTests.swift
//  MyShikiPlayerTests
//

import SwiftUI
import XCTest
@testable import MyShikiPlayer

@MainActor
final class ProfileLibraryNavigationTests: XCTestCase {
    func testStatusBarRowsReuseStatusTabsAndHandleZeroBuckets() {
        let buckets = [
            makeBucket("watching", count: 2),
            makeBucket("on_hold", count: 1),
            makeBucket("completed", count: 0),
            makeBucket("unknown", count: 5),
        ]

        let rows = ProfileStatusBar.normalizedBuckets(from: buckets) { _ in .clear }

        XCTAssertEqual(rows.map(\.status), [.watching, .onHold, .completed])
        XCTAssertEqual(rows.map(\.label), ["Смотрю", "Отложено", "Просмотрено"])
        XCTAssertEqual(rows.map(\.count), [2, 1, 0])
        XCTAssertTrue(ProfileStatusBar.normalizedBuckets(
            from: [makeBucket("watching", count: 0)],
            colorFor: { _ in .clear }
        ).isEmpty)
    }

    func testFilterNoticeExplainsCountDiscrepancyAndStaysQuietWhenEqual() {
        let notice = LibraryFiltering.hiddenByFiltersNotice(
            shown: 1, total: 2, labels: ["Вышло"]
        )
        XCTAssertEqual(notice, "Показано 1 из 2 · Фильтры — Вышло")
        XCTAssertNil(LibraryFiltering.hiddenByFiltersNotice(shown: 2, total: 2, labels: ["Вышло"]))
        XCTAssertNil(LibraryFiltering.hiddenByFiltersNotice(shown: 1, total: 2, labels: []))
        XCTAssertNil(LibraryFiltering.hiddenByFiltersNotice(shown: 0, total: 0, labels: ["Вышло"]))
    }

    func testProfileShortcutPreservesSavedListFiltersUntilManualSelection() {
        let scope = "test.profile.library.\(UUID())"
        defer { UserDefaults.standard.removeObject(forKey: "animeFilter.v1.\(scope)") }
        let filter = AnimeFilterViewModel(scope: scope)
        filter.selectedMyListStatuses = [.planned, .onHold]
        filter.selectedYears = [2024]
        filter.flushPersistence()

        filter.suspendListStatuses()
        XCTAssertTrue(filter.selectedMyListStatuses.isEmpty)
        filter.selectedKinds = [.tv]
        filter.flushPersistence()

        let restored = AnimeFilterViewModel(scope: scope)
        XCTAssertEqual(restored.selectedMyListStatuses, [.planned, .onHold])
        XCTAssertEqual(restored.selectedYears, [2024])
        XCTAssertEqual(restored.selectedKinds, [.tv])

        filter.selectedMyListStatuses = [.completed]
        filter.flushPersistence()
        XCTAssertEqual(AnimeFilterViewModel(scope: scope).selectedMyListStatuses, [.completed])
    }

    func testHistoryReturnsFromLibraryToProfileAndForward() throws {
        let suite = "ProfileLibraryNavigationTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let history = NavigationHistoryStore(defaults: defaults)

        history.push(.branch(.profile))
        history.push(.branch(.myLists))

        XCTAssertEqual(history.goBack(), .branch(.profile))
        XCTAssertEqual(history.goForward(), .branch(.myLists))
    }

    private func makeBucket(_ key: String, count: Int) -> UserStatBucket {
        UserStatBucket(id: nil, groupedId: key, name: key, size: count, value: nil, type: nil)
    }
}

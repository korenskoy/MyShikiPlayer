//
//  AppThemeTests.swift
//  MyShikiPlayerTests
//

import SwiftUI
import XCTest
@testable import MyShikiPlayer

final class AppThemeTests: XCTestCase {
    func testLegacyFixedAndAutoThemesRemainValid() {
        for id in ["midnight", "plum", "paper", "slate"] {
            XCTAssertEqual(AppTheme.resolve(id: id, systemScheme: .dark).id, id)
            XCTAssertEqual(AppTheme.resolve(id: id, systemScheme: .light).id, id)
            XCTAssertTrue(AppTheme.validIds.contains(id))
        }

        XCTAssertEqual(AppTheme.resolve(id: AppTheme.autoOtakuId, systemScheme: .dark).id, "midnight")
        XCTAssertEqual(AppTheme.resolve(id: AppTheme.autoOtakuId, systemScheme: .light).id, "paper")
        XCTAssertEqual(AppTheme.resolve(id: AppTheme.autoPlumId, systemScheme: .dark).id, "plum")
        XCTAssertEqual(AppTheme.resolve(id: AppTheme.autoPlumId, systemScheme: .light).id, "slate")
        XCTAssertEqual(AppTheme.autoId(darkId: "midnight", lightId: "paper"), AppTheme.autoOtakuId)
        XCTAssertEqual(AppTheme.autoId(darkId: "plum", lightId: "slate"), AppTheme.autoPlumId)
    }

    func testCustomDayNightPairsSwitchWithSystemScheme() {
        XCTAssertEqual(AppTheme.autoId(darkId: "midnight", lightId: "slate"), AppTheme.autoMidnightSlateId)
        XCTAssertEqual(AppTheme.autoId(darkId: "plum", lightId: "paper"), AppTheme.autoPlumPaperId)
        XCTAssertEqual(
            AppTheme.resolve(id: AppTheme.autoMidnightSlateId, systemScheme: .dark).id,
            "midnight"
        )
        XCTAssertEqual(
            AppTheme.resolve(id: AppTheme.autoMidnightSlateId, systemScheme: .light).id,
            "slate"
        )
        XCTAssertEqual(
            AppTheme.resolve(id: AppTheme.autoPlumPaperId, systemScheme: .dark).id,
            "plum"
        )
        XCTAssertEqual(
            AppTheme.resolve(id: AppTheme.autoPlumPaperId, systemScheme: .light).id,
            "paper"
        )
        XCTAssertEqual(AppTheme.allLight.map(\.id), ["paper", "slate"])
        XCTAssertEqual(AppTheme.allDark.map(\.id), ["midnight", "plum"])
    }

    func testValidIdsStayInOnePlaceAndInvalidValuesUseDefaultPair() {
        XCTAssertEqual(AppTheme.validIds, AppTheme.allFixed.map(\.id) + AppTheme.autoIds)
        XCTAssertEqual(Set(AppTheme.validIds).count, AppTheme.validIds.count)
        XCTAssertEqual(AppTheme.autoIds.count, 4)

        for invalid in ["", "unknown", "auto.unknown", "Midnight", "auto.otaku "] {
            XCTAssertEqual(AppTheme.normalizedId(invalid), AppTheme.autoOtakuId)
            XCTAssertEqual(AppTheme.resolve(id: invalid, systemScheme: .dark).id, "midnight")
            XCTAssertEqual(AppTheme.resolve(id: invalid, systemScheme: .light).id, "paper")
        }
        XCTAssertEqual(AppTheme.byId("unknown").id, "midnight")
        XCTAssertEqual(
            AppTheme.displayName(for: "unknown"),
            AppTheme.displayName(for: AppTheme.autoOtakuId)
        )
        XCTAssertNotNil(AppTheme.autoPair(for: AppTheme.autoOtakuId))
        XCTAssertNil(AppTheme.autoPair(for: AppTheme.midnight.id))
    }
}

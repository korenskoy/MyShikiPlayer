//
//  SupportActionsTests.swift
//  MyShikiPlayerTests
//

import AppKit
import XCTest
@testable import MyShikiPlayer

final class SupportActionsTests: XCTestCase {
    func testVersionAndBuildStringIsShortAndUsesBundleValues() {
        XCTAssertEqual(
            SupportActions.versionAndBuild(version: "1.2.3", build: "45"),
            "MyShikiPlayer 1.2.3 (45)"
        )
        XCTAssertEqual(
            SupportActions.versionAndBuild(version: nil, build: nil),
            "MyShikiPlayer 0.0.0 (0)"
        )
        XCTAssertEqual(
            SupportActions.versionAndBuild(version: " 2.0 ", build: " 7 "),
            "MyShikiPlayer 2.0 (7)"
        )
        let fromMainBundle = SupportActions.versionAndBuild()
        XCTAssertTrue(fromMainBundle.hasPrefix("MyShikiPlayer "))
        XCTAssertFalse(fromMainBundle.contains("\n"))
        XCTAssertFalse(fromMainBundle.contains("@"))
    }

    @MainActor
    func testCopyWritesOnlyVersionToPrivatePasteboard() {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        board.setString("Before", forType: .string)

        SupportActions.copyVersionAndBuild(to: board)

        XCTAssertEqual(board.string(forType: .string), SupportActions.versionAndBuild())
        XCTAssertEqual(board.pasteboardItems?.count, 1)
    }

    func testFeedbackLinkIsExactPublicGitHubIssueFormWithoutQuery() throws {
        let url = SupportActions.feedbackURL
        XCTAssertEqual(
            url.absoluteString,
            "https://github.com/korenskoy/MyShikiPlayer/issues/new"
        )
        XCTAssertEqual(url.scheme, "https")
        XCTAssertEqual(url.host, "github.com")
        XCTAssertEqual(url.path, "/korenskoy/MyShikiPlayer/issues/new")
        XCTAssertNil(url.query)
        XCTAssertNil(url.fragment)
        XCTAssertNil(url.user)
        XCTAssertNil(url.password)
    }
}

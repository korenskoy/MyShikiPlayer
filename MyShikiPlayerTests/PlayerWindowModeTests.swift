//
//  PlayerWindowModeTests.swift
//  MyShikiPlayerTests
//
//  Exercises player window chrome without ever ordering a window on screen.
//

import AppKit
import XCTest
@testable import MyShikiPlayer

@MainActor
final class PlayerWindowModeTests: XCTestCase {
    func testCompactModeChangesWindowChromeAndRestoresIt() {
        let visible = NSRect(x: 0, y: 0, width: 1_440, height: 900)
        let original = NSRect(x: 80, y: 60, width: 1_280, height: 800)
        let window = makeWindow(frame: original)
        window.minSize = PlayerWindowModeController.normalMinSize
        window.collectionBehavior.insert(.fullScreenPrimary)
        let controller = PlayerWindowModeController(visibleFrameProvider: { _ in visible })
        controller.attach(to: window)

        XCTAssertFalse(controller.isCompact)
        XCTAssertEqual(controller.minimumContentSize, PlayerWindowModeController.normalMinSize)
        XCTAssertTrue(controller.enterCompact())
        XCTAssertTrue(controller.isCompact)
        XCTAssertEqual(controller.minimumContentSize, PlayerWindowModeController.compactMinSize)
        XCTAssertEqual(window.minSize, PlayerWindowModeController.compactMinSize)
        XCTAssertTrue(window.collectionBehavior.contains(.fullScreenNone))
        XCTAssertEqual(window.level, .floating)
        XCTAssertFalse(window.collectionBehavior.contains(.fullScreenPrimary))
        XCTAssertEqual(window.frame.width, PlayerWindowModeController.compactSize.width, accuracy: 0.5)
        XCTAssertEqual(window.frame.height, PlayerWindowModeController.compactSize.height, accuracy: 0.5)
        assertInside(window.frame, visible)

        controller.syncWindowLevel(alwaysOnTop: false, isPlaying: false)
        XCTAssertEqual(window.level, .floating)

        XCTAssertTrue(controller.exitCompact())
        XCTAssertFalse(controller.isCompact)
        XCTAssertEqual(controller.minimumContentSize, PlayerWindowModeController.normalMinSize)
        XCTAssertEqual(window.minSize, PlayerWindowModeController.normalMinSize)
        XCTAssertEqual(window.level, .normal)
        XCTAssertTrue(window.collectionBehavior.contains(.fullScreenPrimary))
        XCTAssertEqual(window.frame.origin.x, original.origin.x, accuracy: 0.5)
        XCTAssertEqual(window.frame.origin.y, original.origin.y, accuracy: 0.5)
        XCTAssertEqual(window.frame.width, original.width, accuracy: 0.5)
        XCTAssertEqual(window.frame.height, original.height, accuracy: 0.5)
    }

    func testRepeatedRestoresKeepFrameAndContentMinimumsSeparate() {
        let visible = NSRect(x: 0, y: 0, width: 1_440, height: 900)
        let window = makeWindow(frame: NSRect(x: 80, y: 60, width: 1_280, height: 800))
        let frameMinimum = NSSize(width: 960, height: 652)
        window.minSize = frameMinimum
        let controller = PlayerWindowModeController(visibleFrameProvider: { _ in visible })
        controller.attach(to: window)

        for _ in 1...3 {
            XCTAssertTrue(controller.enterCompact())
            XCTAssertTrue(controller.exitCompact())
            XCTAssertEqual(window.minSize, frameMinimum)
            XCTAssertEqual(controller.minimumContentSize, PlayerWindowModeController.normalMinSize)
        }
    }

    func testRestoreClampsOffscreenFrameIntoVisibleScreen() {
        let visible = NSRect(x: 0, y: 0, width: 1_200, height: 700)
        let original = NSRect(x: 900, y: 500, width: 1_000, height: 760)
        let window = makeWindow(frame: original)
        window.minSize = PlayerWindowModeController.normalMinSize
        let controller = PlayerWindowModeController(visibleFrameProvider: { _ in visible })
        controller.attach(to: window)

        XCTAssertTrue(controller.enterCompact())
        assertInside(window.frame, visible)
        XCTAssertTrue(controller.exitCompact())

        assertInside(window.frame, visible)
        XCTAssertEqual(window.frame.width, 1_000, accuracy: 0.5)
        XCTAssertEqual(window.frame.height, 700, accuracy: 0.5)
    }

    func testCompactFrameIsBottomTrailingAndFullScreenEntryIsBlocked() {
        let visible = NSRect(x: 100, y: 50, width: 1_000, height: 700)
        let frame = PlayerWindowModeController.compactFrame(
            visibleFrame: visible,
            compactSize: PlayerWindowModeController.compactSize
        )

        XCTAssertEqual(
            frame.maxX,
            visible.maxX - PlayerWindowModeController.compactMargin,
            accuracy: 0.5
        )
        XCTAssertEqual(
            frame.minY,
            visible.minY + PlayerWindowModeController.compactMargin,
            accuracy: 0.5
        )
        assertInside(frame, visible)
        XCTAssertFalse(PlayerWindowModeController.canEnterCompact(isFullScreen: true))
        XCTAssertTrue(PlayerWindowModeController.canEnterCompact(isFullScreen: false))
    }

    private func makeWindow(frame: NSRect) -> NSWindow {
        let window = NSWindow(
            contentRect: frame,
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: true
        )
        window.isReleasedWhenClosed = false
        window.setFrame(frame, display: false)
        return window
    }

    private func assertInside(
        _ frame: NSRect,
        _ container: NSRect,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        XCTAssertGreaterThanOrEqual(frame.minX, container.minX - 0.5, file: file, line: line)
        XCTAssertGreaterThanOrEqual(frame.minY, container.minY - 0.5, file: file, line: line)
        XCTAssertLessThanOrEqual(frame.maxX, container.maxX + 0.5, file: file, line: line)
        XCTAssertLessThanOrEqual(frame.maxY, container.maxY + 0.5, file: file, line: line)
    }
}

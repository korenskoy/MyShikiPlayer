//
//  PlayerShortcutTests.swift
//  MyShikiPlayerTests
//

import AppKit
import SwiftUI
import XCTest
@testable import MyShikiPlayer

@MainActor
final class PlayerShortcutTests: XCTestCase {
    func testArrowAndShiftArrowSteps() {
        XCTAssertEqual(PlayerSeekStep.delta(for: .backward, modifiers: []), -10)
        XCTAssertEqual(PlayerSeekStep.delta(for: .forward, modifiers: []), 10)
        XCTAssertEqual(PlayerSeekStep.delta(for: .backward, modifiers: [.shift]), -80)
        XCTAssertEqual(PlayerSeekStep.delta(for: .forward, modifiers: [.shift]), 80)
        XCTAssertNil(PlayerSeekStep.delta(for: .forward, modifiers: [.shift, .command]))
        XCTAssertNil(PlayerSeekStep.delta(for: .backward, modifiers: [.option]))
        XCTAssertNil(PlayerSeekStep.delta(for: .forward, modifiers: [.control]))
    }

    func testSeekTargetClampsBoundsAndHandlesUnknownDuration() {
        XCTAssertEqual(PlayerSeekStep.target(currentTime: 5, duration: 100, delta: -10), 0)
        XCTAssertEqual(PlayerSeekStep.target(currentTime: 95, duration: 120, delta: 80), 120)
        XCTAssertEqual(PlayerSeekStep.target(currentTime: 30, duration: 0, delta: 80), 110)
        XCTAssertEqual(PlayerSeekStep.target(currentTime: 30, duration: 0, delta: -80), 0)
        XCTAssertNil(PlayerSeekStep.target(currentTime: .nan, duration: 100, delta: 10))
        XCTAssertNil(PlayerSeekStep.target(currentTime: 10, duration: 100, delta: .infinity))
    }

    func testForeignModifiersAreNotIntercepted() {
        XCTAssertTrue(PlayerShortcutRules.allowsPlainShortcut([]))
        XCTAssertFalse(PlayerShortcutRules.allowsPlainShortcut([.command]))
        XCTAssertFalse(PlayerShortcutRules.allowsPlainShortcut([.shift]))
        XCTAssertFalse(PlayerShortcutRules.allowsPlainShortcut([.option]))
        XCTAssertFalse(PlayerShortcutRules.allowsPlainShortcut([.control]))
    }

    func testTextInputsAndOtherWindowsAreIgnored() {
        let playerWindow = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 100, height: 100),
            styleMask: [.titled], backing: .buffered, defer: true
        )
        let otherWindow = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 100, height: 100),
            styleMask: [.titled], backing: .buffered, defer: true
        )

        XCTAssertTrue(PlayerShortcutRules.shouldHandle(
            keyWindow: playerWindow, playerWindow: playerWindow, responder: nil
        ))
        XCTAssertFalse(PlayerShortcutRules.shouldHandle(
            keyWindow: otherWindow, playerWindow: playerWindow, responder: nil
        ))
        XCTAssertFalse(PlayerShortcutRules.shouldHandle(
            keyWindow: nil, playerWindow: playerWindow, responder: nil
        ))
        XCTAssertFalse(PlayerShortcutRules.shouldHandle(
            keyWindow: playerWindow, playerWindow: nil, responder: nil
        ))
        XCTAssertTrue(PlayerShortcutRules.isTextInput(NSTextView()))
        XCTAssertTrue(PlayerShortcutRules.isTextInput(NSTextField()))
        XCTAssertFalse(PlayerShortcutRules.isTextInput(NSResponder()))
        XCTAssertFalse(PlayerShortcutRules.shouldHandle(
            keyWindow: playerWindow, playerWindow: playerWindow, responder: NSTextView()
        ))
    }

    func testSeekFeedbackFormatsPositionAndStep() {
        let forward = PlayerSeekFeedback(target: 80, delta: 80)
        XCTAssertEqual(forward.positionText, "01:20")
        XCTAssertEqual(forward.stepText, "+80 с")
        let backward = PlayerSeekFeedback(target: 0, delta: -10)
        XCTAssertEqual(backward.positionText, "00:00")
        XCTAssertEqual(backward.stepText, "−10 с")
        let nearStart = PlayerSeekFeedback(target: 0, delta: -4.99999)
        XCTAssertEqual(nearStart.stepText, "−5 с")
        XCTAssertEqual(PlayerSeekFeedback(target: 3_780, delta: 80).positionText, "1:03:00")
    }
}

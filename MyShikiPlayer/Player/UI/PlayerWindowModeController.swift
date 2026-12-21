//
//  PlayerWindowModeController.swift
//  MyShikiPlayer
//
//  Owns compact-window geometry and level for the single player NSWindow.
//  PlaybackSession, AVPlayer and the close callback stay untouched.
//

import AppKit
import Combine

@MainActor
final class PlayerWindowModeController: ObservableObject {
    static let normalMinSize = NSSize(width: 960, height: 620)
    static let compactSize = NSSize(width: 480, height: 270)
    static let compactMinSize = NSSize(width: 320, height: 180)
    static let compactMargin: CGFloat = 24

    @Published private(set) var isCompact = false

    private weak var window: NSWindow?
    private var normalFrame: NSRect?
    private var savedNormalMinSize: NSSize
    private var normalLevel: NSWindow.Level = .normal
    private var normalCollectionBehavior: NSWindow.CollectionBehavior?
    private let visibleFrameProvider: @MainActor (NSWindow) -> NSRect

    init(
        visibleFrameProvider: @escaping @MainActor (NSWindow) -> NSRect = { window in
            window.screen?.visibleFrame
                ?? NSScreen.main?.visibleFrame
                ?? NSScreen.screens.first?.visibleFrame
                ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        }
    ) {
        self.savedNormalMinSize = Self.normalMinSize
        self.visibleFrameProvider = visibleFrameProvider
    }

    var minimumContentSize: NSSize {
        // NSWindow.minSize includes the title bar. Feeding it back to SwiftUI
        // would add another title bar to the minimum height on every restore.
        isCompact ? Self.compactMinSize : Self.normalMinSize
    }

    func attach(to window: NSWindow) {
        self.window = window
        if window.minSize.width > 0, window.minSize.height > 0 {
            savedNormalMinSize = window.minSize
        }
        normalLevel = window.level
        normalCollectionBehavior = window.collectionBehavior
        isCompact = false
    }

    func detach(from window: NSWindow) {
        guard self.window === window else { return }
        self.window = nil
        normalFrame = nil
    }

    func toggleCompact() {
        if isCompact { exitCompact() } else { enterCompact() }
    }

    @discardableResult
    func enterCompact() -> Bool {
        guard let window, !isCompact,
              Self.canEnterCompact(isFullScreen: window.styleMask.contains(.fullScreen)) else {
            return false
        }
        let visibleFrame = visibleFrameProvider(window)
        normalFrame = window.frame
        savedNormalMinSize = window.minSize
        normalLevel = window.level
        normalCollectionBehavior = window.collectionBehavior
        isCompact = true
        window.minSize = Self.compactMinSize
        var behavior = window.collectionBehavior
        behavior.subtract([.fullScreenPrimary, .fullScreenAuxiliary])
        behavior.insert(.fullScreenNone)
        window.collectionBehavior = behavior
        window.level = .floating
        apply(
            Self.compactFrame(visibleFrame: visibleFrame, compactSize: Self.compactSize),
            to: window,
            expectingCompact: true
        )
        return true
    }

    @discardableResult
    func exitCompact() -> Bool {
        guard let window, isCompact else { return false }
        let visibleFrame = visibleFrameProvider(window)
        let target = Self.restoredFrame(
            normalFrame ?? window.frame,
            visibleFrame: visibleFrame,
            minimumSize: savedNormalMinSize
        )
        normalFrame = nil
        isCompact = false
        window.minSize = savedNormalMinSize
        if let normalCollectionBehavior {
            window.collectionBehavior = normalCollectionBehavior
        } else {
            window.collectionBehavior.insert(.fullScreenPrimary)
        }
        window.level = normalLevel
        apply(target, to: window, expectingCompact: false)
        return true
    }

    func syncWindowLevel(alwaysOnTop: Bool, isPlaying: Bool) {
        guard let window else { return }
        if isCompact {
            window.level = .floating
        } else {
            window.level = alwaysOnTop && isPlaying ? .floating : .normal
        }
    }

    static func canEnterCompact(isFullScreen: Bool) -> Bool {
        !isFullScreen
    }

    static func compactFrame(visibleFrame: NSRect, compactSize: NSSize) -> NSRect {
        let size = clampedSize(compactSize, to: visibleFrame)
        let origin = NSPoint(
            x: visibleFrame.maxX - size.width - compactMargin,
            y: visibleFrame.minY + compactMargin
        )
        return clamp(NSRect(origin: origin, size: size), to: visibleFrame)
    }

    static func restoredFrame(
        _ original: NSRect,
        visibleFrame: NSRect,
        minimumSize: NSSize
    ) -> NSRect {
        guard visibleFrame.width > 0, visibleFrame.height > 0 else {
            return NSRect(
                origin: original.origin,
                size: NSSize(
                    width: max(original.width, minimumSize.width),
                    height: max(original.height, minimumSize.height)
                )
            )
        }
        let width = min(max(original.width, minimumSize.width), visibleFrame.width)
        let height = min(max(original.height, minimumSize.height), visibleFrame.height)
        return clamp(
            NSRect(origin: original.origin, size: NSSize(width: width, height: height)),
            to: visibleFrame
        )
    }

    static func clamp(_ frame: NSRect, to visibleFrame: NSRect) -> NSRect {
        guard visibleFrame.width > 0, visibleFrame.height > 0 else { return frame }
        let size = clampedSize(frame.size, to: visibleFrame)
        let x = min(max(frame.origin.x, visibleFrame.minX), visibleFrame.maxX - size.width)
        let y = min(max(frame.origin.y, visibleFrame.minY), visibleFrame.maxY - size.height)
        return NSRect(x: x, y: y, width: size.width, height: size.height)
    }

    private static func clampedSize(_ size: NSSize, to visibleFrame: NSRect) -> NSSize {
        NSSize(
            width: min(max(size.width, 0), visibleFrame.width),
            height: min(max(size.height, 0), visibleFrame.height)
        )
    }

    private func apply(_ frame: NSRect, to window: NSWindow, expectingCompact: Bool) {
        window.setFrame(frame, display: true)
        // SwiftUI's dynamic minWidth/minHeight constraint updates on the next
        // layout pass; re-apply once after that pass so the window can shrink.
        DispatchQueue.main.async { [weak self, weak window] in
            guard let self, let window, self.window === window,
                  self.isCompact == expectingCompact else { return }
            window.setFrame(frame, display: true)
        }
    }
}

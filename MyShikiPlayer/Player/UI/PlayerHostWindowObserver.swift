//
//  PlayerHostWindowObserver.swift
//  MyShikiPlayer
//

import AppKit
import Combine
import SwiftUI

struct PlayerHostWindowObserver: NSViewRepresentable {
    var onWindow: (NSWindow?) -> Void
    var onKeyStatus: (Bool) -> Void

    func makeNSView(context: Context) -> NSView {
        let view = ObserverView()
        view.onWindow = onWindow
        view.onKeyStatus = onKeyStatus
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        guard let view = nsView as? ObserverView else { return }
        view.onWindow = onWindow
        view.onKeyStatus = onKeyStatus
    }

    final class ObserverView: NSView {
        var onWindow: ((NSWindow?) -> Void)?
        var onKeyStatus: ((Bool) -> Void)?

        private var keyObserver: AnyCancellable?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            keyObserver = nil
            onWindow?(window)
            guard let window else {
                onKeyStatus?(false)
                return
            }
            let center = NotificationCenter.default
            keyObserver = center.publisher(for: NSWindow.didBecomeKeyNotification, object: window)
                .merge(with: center.publisher(for: NSWindow.didResignKeyNotification, object: window))
                .sink { [weak self] _ in self?.keyChanged() }
            keyChanged()
        }

        private func keyChanged() {
            onKeyStatus?(window?.isKeyWindow == true)
        }
    }
}

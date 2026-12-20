//
//  ImageLightboxSupport.swift
//  MyShikiPlayer
//
//  Full-resolution image loading, export, and system sharing helpers for
//  the screenshot lightbox.
//

import AppKit
import Combine
import SwiftUI

@MainActor
final class ImageLightboxLoader: ObservableObject {
    @Published private(set) var image: NSImage?
    @Published private(set) var activeURL: URL?
    @Published private(set) var isLoading = false
    @Published private(set) var failed = false

    private(set) var token = UUID()
    private let loadImage: @MainActor (URL) async -> NSImage?

    init(loadImage: (@MainActor (URL) async -> NSImage?)? = nil) {
        self.loadImage = loadImage ?? { await ImageCacheStore.shared.image(for: $0) }
    }

    func load(url: URL?) async {
        invalidate()
        guard let url, ImageCacheStore.isAllowedRemoteURL(url) else { return }
        activeURL = url
        isLoading = true
        let requestToken = token
        let loaded = await loadImage(url)
        guard requestToken == token else { return }
        if Task.isCancelled {
            activeURL = nil
            isLoading = false
            return
        }
        isLoading = false
        image = loaded
        failed = loaded == nil
    }

    func invalidate() {
        token = UUID()
        image = nil
        activeURL = nil
        isLoading = false
        failed = false
    }

    func image(for url: URL?) -> NSImage? {
        guard let url, url == activeURL, !isLoading, !failed else { return nil }
        return image
    }

    func hasFailed(for url: URL?) -> Bool {
        guard let url else { return false }
        return url == activeURL && failed
    }
}

@MainActor
enum ImageLightboxExporter {
    enum SaveOutcome: Equatable {
        case saved
        case cancelled
        case failed
        case stale
    }

    static let defaultFilename = "screenshot.png"

    static func pngData(from image: NSImage) -> Data? {
        guard let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            return nil
        }
        return NSBitmapImageRep(cgImage: cgImage).representation(using: .png, properties: [:])
    }

    static func save(
        image: NSImage,
        chooseDestination: @MainActor () async -> URL?,
        isStillCurrent: @MainActor () -> Bool,
        write: @MainActor (Data, URL) throws -> Void = { try $0.write(to: $1, options: .atomic) }
    ) async -> SaveOutcome {
        guard isStillCurrent() else { return .stale }
        guard let destination = await chooseDestination() else { return .cancelled }
        guard isStillCurrent() else { return .stale }
        guard destination.isFileURL, destination.pathExtension.lowercased() == "png",
              let data = pngData(from: image) else { return .failed }

        do {
            try write(data, destination)
            return .saved
        } catch {
            return .failed
        }
    }
}

final class ImageSharePickerAnchor: NSView {
    private var picker: NSSharingServicePicker?

    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }

    func present(image: NSImage) {
        let picker = NSSharingServicePicker(items: [image])
        self.picker = picker
        picker.show(relativeTo: bounds, of: self, preferredEdge: .minY)
    }
}

struct ImageSharePickerAnchorView: NSViewRepresentable {
    let anchor: ImageSharePickerAnchor

    func makeNSView(context: Context) -> ImageSharePickerAnchor {
        anchor
    }

    func updateNSView(_ nsView: ImageSharePickerAnchor, context: Context) {}
}

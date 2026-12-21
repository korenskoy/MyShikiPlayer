//
//  ImageLightbox.swift
//  MyShikiPlayer
//
//  Full-screen screenshot viewer overlaid on AnimeDetailsView. Background is
//  a dimmer; click outside the image / Esc closes; ← / → keys paginate.
//

import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct ImageLightbox: View {
    @Environment(\.appTheme) private var theme
    let urls: [URL?]
    var previews: [URL?] = []
    @Binding var selectedIndex: Int?
    @StateObject private var loader = ImageLightboxLoader()
    @State private var actionTask: Task<Void, Never>?
    @State private var feedback: String?
    @State private var shareAnchor = ImageSharePickerAnchor()
    @FocusState private var focused: Bool

    private func goPrevious() {
        guard let idx = selectedIndex, idx > 0 else { return }
        selectedIndex = idx - 1
    }

    private func goNext() {
        guard let idx = selectedIndex, idx < urls.count - 1 else { return }
        selectedIndex = idx + 1
    }

    private var currentIndex: Int? {
        guard let index = selectedIndex, urls.indices.contains(index) else { return nil }
        return index
    }

    private var currentURL: URL? {
        guard let index = currentIndex, let url = urls[index],
              ImageCacheStore.isAllowedRemoteURL(url) else { return nil }
        return url
    }

    private var displayURL: URL? {
        if let currentURL { return currentURL }
        guard let index = currentIndex, previews.indices.contains(index) else { return nil }

        return previews[index]
    }

    private var frameKey: String {
        "\(currentIndex ?? -1)|\(displayURL?.absoluteString ?? "")"
    }

    private var hasCurrentImage: Bool {
        loader.image(for: currentURL) != nil
    }

    var body: some View {
        if let index = selectedIndex, urls.indices.contains(index) {
            ZStack {
                Color.black.opacity(0.88).ignoresSafeArea()
                    .onTapGesture { selectedIndex = nil }

                imageContent
                    .padding(48)

                VStack {
                    VStack(spacing: 8) {
                        HStack {
                            HStack(spacing: 8) {
                                actionButton(
                                    systemName: "doc.on.doc",
                                    help: "Скопировать изображение",
                                    identifier: "lightbox.copy"
                                ) { copyCurrentImage() }
                                actionButton(
                                    systemName: "square.and.arrow.down",
                                    help: "Сохранить как…",
                                    identifier: "lightbox.save"
                                ) { saveCurrentImage() }
                                shareButton
                            }
                            Spacer()
                            Button {
                                selectedIndex = nil
                            } label: {
                                DSIcon(name: .xmark, size: 20, weight: .bold)
                                    .foregroundStyle(Color.white)
                                    .frame(width: 44, height: 44)
                                    .background(
                                        Circle().fill(Color.white.opacity(0.15))
                                            .background(.ultraThinMaterial, in: Circle())
                                    )
                            }
                            .buttonStyle(.plain)
                            .keyboardShortcut(.cancelAction)
                        }
                        if let feedback = feedback ?? previewMessage {
                            Text(feedback)
                                .font(.dsBody(12, weight: .semibold))
                                .foregroundStyle(Color.white)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .background(
                                    Capsule(style: .continuous)
                                        .fill(Color.black.opacity(0.72))
                                )
                                .accessibilityIdentifier("lightbox.message")
                        }
                    }
                    .padding(16)
                    Spacer()
                    if urls.count > 1 {
                        HStack {
                            navButton(
                                icon: .chevL, disabled: index == 0, action: goPrevious,
                                identifier: "lightbox.previous"
                            )
                            Spacer()
                            Text("\(index + 1) / \(urls.count)")
                                .font(.dsMono(12, weight: .medium))
                                .foregroundStyle(Color.white.opacity(0.7))
                                .accessibilityIdentifier("lightbox.counter")
                            Spacer()
                            navButton(
                                icon: .chevR, disabled: index >= urls.count - 1, action: goNext,
                                identifier: "lightbox.next"
                            )
                        }
                        .padding(20)
                    }
                }
            }
            .transition(.opacity)
            .zIndex(100)
            .focusable()
            .focused($focused)
            .focusEffectDisabled()
            .task(id: frameKey) {
                actionTask?.cancel()
                actionTask = nil
                feedback = nil
                focused = true
                await loader.load(url: displayURL)
            }
            .onDisappear {
                actionTask?.cancel()
                actionTask = nil
                feedback = nil
                loader.invalidate()
            }
            .onKeyPress(.leftArrow) {
                goPrevious()
                return .handled
            }
            .onKeyPress(.rightArrow) {
                goNext()
                return .handled
            }
            .onKeyPress(.escape) {
                selectedIndex = nil
                return .handled
            }
        }
    }

    private var previewMessage: String? {
        currentURL == nil && loader.image(for: displayURL) != nil ? "Доступна только миниатюра" : nil
    }

    @ViewBuilder
    private var imageContent: some View {
        if let url = displayURL {
            if let image = loader.image(for: url) {
                Image(nsImage: image)
                    .resizable()
                    .scaledToFit()
            } else if loader.hasFailed(for: url) {
                failureView(text: "Не удалось загрузить", identifier: "lightbox.failure")
            } else {
                ProgressView().controlSize(.large).tint(.white)
            }
        } else {
            failureView(text: "Изображение недоступно", identifier: "lightbox.unavailable")
        }
    }

    private func failureView(text: String, identifier: String) -> some View {
        VStack(spacing: 8) {
            DSIcon(name: .xmark, size: 22, weight: .bold)
                .foregroundStyle(Color.white.opacity(0.7))
            Text(text)
                .font(.dsBody(13))
                .foregroundStyle(Color.white.opacity(0.7))
                .accessibilityIdentifier(identifier)
        }
    }

    private func actionButton(
        systemName: String,
        help: String,
        identifier: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Color.white.opacity(hasCurrentImage ? 1 : 0.3))
                .frame(width: 44, height: 44)
                .background(
                    Circle().fill(Color.white.opacity(0.15))
                        .background(.ultraThinMaterial, in: Circle())
                )
        }
        .buttonStyle(.plain)
        .disabled(!hasCurrentImage)
        .help(help)
        .accessibilityLabel(help)
        .accessibilityIdentifier(identifier)
    }

    private var shareButton: some View {
        actionButton(
            systemName: "square.and.arrow.up",
            help: "Поделиться",
            identifier: "lightbox.share",
            action: shareCurrentImage
        )
        .background(ImageSharePickerAnchorView(anchor: shareAnchor))
    }

    private func navButton(
        icon: DSIconName,
        disabled: Bool,
        action: @escaping () -> Void,
        identifier: String
    ) -> some View {
        Button(action: action) {
            DSIcon(name: icon, size: 18, weight: .bold)
                .foregroundStyle(Color.white.opacity(disabled ? 0.3 : 1))
                .frame(width: 44, height: 44)
                .background(
                    Circle().fill(Color.white.opacity(0.15))
                        .background(.ultraThinMaterial, in: Circle())
                )
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .accessibilityIdentifier(identifier)
    }
}

// MARK: - Export

private extension ImageLightbox {
    private func copyCurrentImage() {
        guard let url = currentURL, let image = loader.image(for: url) else {
            feedback = "Изображение ещё не загружено."
            return
        }
        feedback = nil
        guard let data = ImageLightboxExporter.pngData(from: image) else {
            feedback = "Не удалось скопировать изображение."
            return
        }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        feedback = pasteboard.setData(data, forType: .png)
            ? "Изображение скопировано"
            : "Не удалось скопировать изображение."
    }

    private func saveCurrentImage() {
        guard let url = currentURL, let image = loader.image(for: url) else {
            feedback = "Изображение ещё не загружено."
            return
        }
        let token = loader.token
        feedback = nil
        actionTask?.cancel()
        actionTask = Task { @MainActor in
            let outcome = await ImageLightboxExporter.save(
                image: image,
                chooseDestination: { await Self.chooseSaveDestination() },
                isStillCurrent: { !Task.isCancelled && loader.token == token }
            )
            guard !Task.isCancelled, loader.token == token else { return }
            switch outcome {
            case .saved, .cancelled, .stale:
                break
            case .failed:
                feedback = "Не удалось сохранить изображение."
            }
        }
    }

    private func shareCurrentImage() {
        guard let url = currentURL, let image = loader.image(for: url) else {
            feedback = "Изображение ещё не загружено."
            return
        }
        feedback = nil
        shareAnchor.present(image: image)
    }

    @MainActor
    private static func chooseSaveDestination() async -> URL? {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.nameFieldStringValue = ImageLightboxExporter.defaultFilename
        panel.isExtensionHidden = false
        panel.canCreateDirectories = true
        let response = await withCheckedContinuation { continuation in
            panel.begin { response in
                continuation.resume(returning: response)
            }
        }
        return response == .OK ? panel.url : nil
    }
}

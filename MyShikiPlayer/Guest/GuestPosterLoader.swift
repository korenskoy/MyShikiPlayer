//
//  GuestPosterLoader.swift
//  MyShikiPlayer
//
//  In-memory poster cache for the guest branch. It only accepts validated
//  /system/animes/<own-id> URLs on standard Shikimori hosts and downloads
//  through an ephemeral session without cookies or URL caching.
//

import AppKit
import Combine
import Foundation
import SwiftUI

@MainActor
final class GuestPosterLoader: ObservableObject {
    private let images = NSCache<NSURL, NSImage>()
    private(set) var failedURLs: Set<URL> = []

    private let session: URLSession
    private let userAgent: String
    private let baseURL: URL
    private var tasks: [URL: Task<Data?, Never>] = [:]

    init(configuration: ShikimoriConfiguration, session: URLSession? = nil) {
        let clean = configuration.sanitizedForGuest()
        self.baseURL = clean.oauthBaseURL
        self.userAgent = clean.userAgentHeaderValue
        self.session = session ?? GuestCatalogClient.makeEphemeralSession()
        images.countLimit = 96
    }

    func posterURL(for image: AnimeImageURLs?, itemId: Int) -> URL? {
        GuestCatalogPolicy.posterURL(for: image, itemId: itemId, baseURL: baseURL)
    }

    func image(for url: URL) -> NSImage? {
        images.object(forKey: url as NSURL)
    }

    func load(_ url: URL) async {
        guard image(for: url) == nil, !failedURLs.contains(url) else { return }
        if tasks[url] == nil {
            let session = self.session
            let userAgent = self.userAgent
            tasks[url] = Task {
                var request = URLRequest(url: url)
                request.httpMethod = "GET"
                request.cachePolicy = .reloadIgnoringLocalCacheData
                request.httpShouldHandleCookies = false
                request.timeoutInterval = 20
                request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
                do {
                    let (data, response) = try await session.boundedData(for: request, limit: ResponseSizeLimit.image)
                    guard let http = response as? HTTPURLResponse,
                          (200..<300).contains(http.statusCode) else { return nil }
                    return data
                } catch {
                    return nil
                }
            }
        }
        guard let task = tasks[url] else { return }
        let data = await task.value
        guard !task.isCancelled, image(for: url) == nil, !failedURLs.contains(url) else { return }
        tasks[url] = nil
        if let data,
           let image = NSImage(data: data),
           image.size.width > 0,
           image.size.height > 0 {
            images.setObject(image, forKey: url as NSURL)
        } else {
            failedURLs.insert(url)
        }
    }

    func cancelAll() {
        tasks.values.forEach { $0.cancel() }
        tasks.removeAll()
    }
}

@MainActor
struct GuestPosterImage: View {
    @Environment(\.appTheme) private var theme
    @State private var displayed: (url: URL, image: NSImage)?
    let loader: GuestPosterLoader
    let itemId: Int
    let image: AnimeImageURLs?

    private var posterURL: URL? {
        loader.posterURL(for: image, itemId: itemId)
    }

    var body: some View {
        Color.clear.overlay {
            if let displayed, displayed.url == posterURL {
                Image(nsImage: displayed.image)
                    .resizable()
                    .scaledToFill()
            } else {
                GuestPosterPlaceholder()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(theme.line, lineWidth: 1)
        )
        .task(id: posterURL) {
            if let posterURL {
                await loader.load(posterURL)
                guard !Task.isCancelled, let loaded = loader.image(for: posterURL) else { return }
                displayed = (posterURL, loaded)
            }
        }
        .accessibilityHidden(true)
    }
}

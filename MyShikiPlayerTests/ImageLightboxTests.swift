//
//  ImageLightboxTests.swift
//  MyShikiPlayerTests
//

import AppKit
import XCTest
@testable import MyShikiPlayer

@MainActor
final class ImageLightboxTests: XCTestCase {
    func testScreenshotURLsRejectFileScheme() {
        XCTAssertNil(ScreenshotsSection.urlFor(raw: "file:///tmp/shot.png"))
        XCTAssertNil(ScreenshotsSection.urlFor(raw: "file:/tmp/shot.png"))
        XCTAssertNil(ScreenshotsSection.urlFor(raw: "data:image/png;base64,AAAA"))
        XCTAssertNil(ScreenshotsSection.urlFor(raw: "   "))
        let valid = ScreenshotsSection.urlFor(raw: "https://cdn.test/shot.jpg?1")
        XCTAssertEqual(valid?.absoluteString, "https://cdn.test/shot.jpg?1")
        XCTAssertTrue(ImageCacheStore.isAllowedRemoteURL(valid!))
        XCTAssertFalse(ImageCacheStore.isAllowedRemoteURL(URL(fileURLWithPath: "/tmp/shot.png")))
    }

    func testExporterWritesFullSizePNGWithVisibleExtension() async throws {
        let image = makeImage(width: 7, height: 5)
        let png = try XCTUnwrap(ImageLightboxExporter.pngData(from: image))
        XCTAssertEqual(Array(png.prefix(8)), [137, 80, 78, 71, 13, 10, 26, 10])
        let bitmap = try XCTUnwrap(NSBitmapImageRep(data: png))
        XCTAssertEqual(bitmap.pixelsWide, 7)
        XCTAssertEqual(bitmap.pixelsHigh, 5)
        XCTAssertEqual(ImageLightboxExporter.defaultFilename, "screenshot.png")

        var writtenData: Data?
        var writtenURL: URL?
        let outcome = await ImageLightboxExporter.save(
            image: image,
            chooseDestination: { URL(fileURLWithPath: "/tmp/shot.png") },
            isStillCurrent: { true },
            write: { data, url in
                writtenData = data
                writtenURL = url
            }
        )

        XCTAssertEqual(outcome, .saved)
        XCTAssertEqual(writtenURL?.lastPathComponent, "shot.png")
        XCTAssertEqual(writtenData, png)
    }

    func testExporterDistinguishesCancelFailureAndStaleFrame() async {
        let image = makeImage(width: 7, height: 5)
        var writes = 0
        let cancelled = await ImageLightboxExporter.save(
            image: image,
            chooseDestination: { nil },
            isStillCurrent: { true },
            write: { _, _ in writes += 1 }
        )
        XCTAssertEqual(cancelled, .cancelled)

        let failed = await ImageLightboxExporter.save(
            image: image,
            chooseDestination: { URL(fileURLWithPath: "/tmp/shot.png") },
            isStillCurrent: { true },
            write: { _, _ in throw URLError(.cannotWriteToFile) }
        )
        XCTAssertEqual(failed, .failed)

        let unexpectedType = await ImageLightboxExporter.save(
            image: image,
            chooseDestination: { URL(fileURLWithPath: "/tmp/shot.jpg") },
            isStillCurrent: { true },
            write: { _, _ in writes += 1 }
        )
        XCTAssertEqual(unexpectedType, .failed)

        var current = true
        let stale = await ImageLightboxExporter.save(
            image: image,
            chooseDestination: {
                current = false
                return URL(fileURLWithPath: "/tmp/shot.png")
            },
            isStillCurrent: { current },
            write: { _, _ in writes += 1 }
        )
        XCTAssertEqual(stale, .stale)
        XCTAssertEqual(writes, 0)
    }

    func testLoaderDropsPreviousFrameAndRejectsFileURL() async {
        let firstURL = URL(string: "https://cdn.test/first.png")!
        let secondURL = URL(string: "https://cdn.test/second.png")!
        let firstImage = makeImage(width: 4, height: 4)
        let secondImage = makeImage(width: 8, height: 8)
        let started = expectation(description: "First image request started")
        var continuation: CheckedContinuation<NSImage?, Never>?
        let loader = ImageLightboxLoader { url in
            if url == firstURL {
                return await withCheckedContinuation { pending in
                    continuation = pending
                    started.fulfill()
                }
            }
            return secondImage
        }

        let firstTask = Task { await loader.load(url: firstURL) }
        await fulfillment(of: [started], timeout: 2)
        XCTAssertNil(loader.image(for: firstURL))

        await loader.load(url: secondURL)
        XCTAssertNil(loader.image(for: firstURL))
        XCTAssertNotNil(loader.image(for: secondURL))

        continuation?.resume(returning: firstImage)
        await firstTask.value
        XCTAssertNil(loader.image(for: firstURL))
        XCTAssertNotNil(loader.image(for: secondURL))

        let fileURL = URL(fileURLWithPath: "/tmp/shot.png")
        await loader.load(url: fileURL)
        XCTAssertNil(loader.image(for: fileURL))
        XCTAssertNil(loader.image(for: secondURL))
    }

    func testLoaderInvalidationOnCloseDiscardsInFlightImage() async {
        let url = URL(string: "https://cdn.test/shot.png")!
        let started = expectation(description: "Image request started")
        var continuation: CheckedContinuation<NSImage?, Never>?
        let loader = ImageLightboxLoader { _ in
            return await withCheckedContinuation { pending in
                continuation = pending
                started.fulfill()
            }
        }

        let task = Task { await loader.load(url: url) }
        await fulfillment(of: [started], timeout: 2)
        loader.invalidate()
        continuation?.resume(returning: makeImage(width: 3, height: 3))
        await task.value

        XCTAssertNil(loader.image(for: url))
        XCTAssertFalse(loader.isLoading)
        XCTAssertFalse(loader.hasFailed(for: url))
    }

    private func makeImage(width: Int, height: Int) -> NSImage {
        let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        )!
        let image = NSImage(size: NSSize(width: width, height: height))
        image.addRepresentation(rep)
        return image
    }
}

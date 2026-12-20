//
//  UpdateReleaseNotesTests.swift
//  MyShikiPlayerTests
//

import XCTest
@testable import MyShikiPlayer

@MainActor
final class UpdateReleaseNotesTests: XCTestCase {
    func testFormatterPreservesParagraphsBulletsAndDropsMarkupAndLinks() {
        let html = """
        <p>Первый &amp; абзац</p>
        <p>Строка<br>вторая</p>
        <ul><li>Один</li><li><a href="https://evil.example/x">Два</a></li></ul>
        <ol><li>Шаг</li></ol>
        <script>bad()</script>
        """
        let text = ReleaseNotesFormatter.plainText(from: html)

        XCTAssertEqual(text, """
        Первый & абзац

        Строка
        вторая

        • Один
        • Два

        1. Шаг
        """)
        XCTAssertFalse(text.contains("<"))
        XCTAssertFalse(text.contains("evil.example"))
        XCTAssertEqual(ReleaseNotesFormatter.plainText(from: "<p>   </p>"), "")
        XCTAssertEqual(ReleaseNotesFormatter.plainText(from: nil), "")
    }

    func testReleaseHeadingAndEmptyListItemsDoNotRepeatInSheet() {
        let html = """
        <h2>Что нового в v1.4.0</h2>
        <ul><li><img src="https://example.invalid"/></li><li>Обновили <b>плеер</b> &copy;</li></ul>
        """
        XCTAssertEqual(ReleaseNotesFormatter.plainText(from: html, version: "1.4.0"), "• Обновили плеер ©")
        let longNotes = ReleaseNotesFormatter.plainText(from: String(repeating: "а", count: 4_020))
        XCTAssertEqual(longNotes.count, 4_000)
        XCTAssertTrue(longNotes.hasSuffix("…"))
    }

    func testServiceParsesEscapedHTMLAndCDATAIntoPlainNotes() async throws {
        let cases: [(String, String)] = [
            (
                #"<content>Описание<link href="https://example.invalid/releases/tag/v10000.0.0"/></content>"#,
                "Описание"
            ),
            (
                #"<content type="html"><![CDATA[<p>Новое &amp; важно</p><ul><li>Пункт</li></ul>]]></content>"#,
                "Новое & важно\n\n• Пункт"
            ),
            (
                #"<content type="html">&lt;p&gt;Новое &amp;amp; важно&lt;/p&gt;&lt;ul&gt;&lt;li&gt;Пункт&lt;/li&gt;&lt;/ul&gt;</content>"#,
                "Новое & важно\n\n• Пункт"
            ),
        ]
        for (contentXML, expected) in cases {
            let suite = "UpdateReleaseNotesTests.\(UUID().uuidString)"
            let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
            defer { defaults.removePersistentDomain(forName: suite) }
            let feed = makeFeed(tag: "v9999.0.0", contentXML: contentXML)
            let session = MockURLSession.make { request in
                (updateHTTPResponse(request), feed)
            }
            let service = UpdateCheckService(session: session, userDefaults: defaults)

            await service.checkInBackground(force: true)

            let update = try XCTUnwrap(service.availableUpdate)
            XCTAssertEqual(update.version, "9999.0.0")
            XCTAssertEqual(update.releaseURL.host, "github.com")
            XCTAssertEqual(update.releaseNotes, expected)
        }
    }

    func testEmptyNotesHiddenAndSkipAndNewerVersionBehaviorPreserved() async throws {
        let suite = "UpdateReleaseNotesTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let emptyFeed = makeFeed(tag: "v9999.0.0", contentXML: "")
        let session = MockURLSession.make { request in
            (updateHTTPResponse(request), emptyFeed)
        }
        let service = UpdateCheckService(session: session, userDefaults: defaults)

        await service.checkInBackground(force: true)
        XCTAssertNotNil(service.availableUpdate)
        XCTAssertNil(service.availableUpdate?.releaseNotes)

        service.skipCurrentlyOffered()
        XCTAssertNil(service.availableUpdate)
        XCTAssertEqual(defaults.string(forKey: "updates.skippedVersion"), "9999.0.0")
        await service.checkInBackground(force: true)
        XCTAssertNil(service.availableUpdate)

        let newerFeed = makeFeed(tag: "v10000.0.0", contentXML: #"<content type="html">Fixed</content>"#)
        let newerSession = MockURLSession.make { request in
            (updateHTTPResponse(request), newerFeed)
        }
        let newerService = UpdateCheckService(session: newerSession, userDefaults: defaults)
        await newerService.checkInBackground(force: true)
        XCTAssertEqual(newerService.availableUpdate?.version, "10000.0.0")
        XCTAssertEqual(newerService.availableUpdate?.releaseNotes, "Fixed")
    }

    func testUntrustedURLAndNetworkFailureDoNotOfferUpdate() async throws {
        let suite = "UpdateReleaseNotesTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let untrustedFeed = makeFeed(
            tag: "v9999.0.0",
            link: "https://evil.example/releases/tag/v9999.0.0",
            contentXML: #"<content type="html">Текст</content>"#
        )
        let untrustedSession = MockURLSession.make { request in
            (updateHTTPResponse(request), untrustedFeed)
        }
        let untrusted = UpdateCheckService(session: untrustedSession, userDefaults: defaults)
        await untrusted.checkInBackground(force: true)
        XCTAssertNil(untrusted.availableUpdate)

        let offlineSession = MockURLSession.make { _ in throw URLError(.notConnectedToInternet) }
        let offline = UpdateCheckService(session: offlineSession, userDefaults: defaults)
        await offline.checkInBackground(force: true)
        XCTAssertNil(offline.availableUpdate)
    }

    private func makeFeed(
        tag: String,
        link: String? = nil,
        contentXML: String
    ) -> Data {
        let url = link ?? "https://github.com/korenskoy/MyShikiPlayer/releases/tag/\(tag)"
        return Data("""
        <?xml version="1.0" encoding="UTF-8"?>
        <feed xmlns="http://www.w3.org/2005/Atom">
          <entry>
            <id>tag:github.com,2008:Repository/1/\(tag)</id>
            <updated>2026-12-20T12:00:00Z</updated>
            <link rel="alternate" type="text/html" href="\(url)"/>
            <title>Release \(tag)</title>
            \(contentXML)
          </entry>
        </feed>
        """.utf8)
    }
}

private func updateHTTPResponse(_ request: URLRequest) -> HTTPURLResponse {
    HTTPURLResponse(
        url: request.url!, statusCode: 200, httpVersion: nil,
        headerFields: ["Content-Type": "application/atom+xml"]
    )!
}

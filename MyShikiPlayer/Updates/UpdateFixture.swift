#if DEBUG
import Foundation
import SwiftUI

private final class UpdateFixtureURLProtocol: URLProtocol {
    private static let feedData = Data("""
    <?xml version="1.0" encoding="UTF-8"?>
    <feed xmlns="http://www.w3.org/2005/Atom">
      <entry>
        <id>tag:github.com,2008:Repository/1/v9999.0.0</id>
        <updated>2026-12-20T12:00:00Z</updated>
        <link rel="alternate" type="text/html"
              href="https://github.com/korenskoy/MyShikiPlayer/releases/tag/v9999.0.0"/>
        <title>Локальное обновление</title>
        <content type="html"><![CDATA[
          <p>Главное в обновлении &amp; исправления:</p>
          <ul>
            <li>Первый пункт списка</li>
            <li>Второй пункт списка</li>
          </ul>
          <p><a href="https://example.invalid/hidden">Текст ссылки без перехода</a></p>
        ]]></content>
      </entry>
    </feed>
    """.utf8)

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let response = HTTPURLResponse(
            url: request.url!, statusCode: 200, httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": "application/atom+xml"]
        )!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Self.feedData)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

enum UpdateFixture {
    static let enabled = ProcessInfo.processInfo.arguments.contains("-update-ui-test")

    @MainActor
    static func makeService() -> UpdateCheckService {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [UpdateFixtureURLProtocol.self]
        let defaults = UserDefaults(suiteName: "UpdateFixture.\(UUID().uuidString)")!
        return UpdateCheckService(
            session: URLSession(configuration: configuration),
            userDefaults: defaults
        )
    }
}

@MainActor
struct UpdateFixtureHost: View {
    let auth: ShikimoriAuthController
    @StateObject private var service: UpdateCheckService

    init(auth: ShikimoriAuthController) {
        self.auth = auth
        _service = StateObject(wrappedValue: UpdateFixture.makeService())
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Spacer()
                UpdateBannerButton(service: service)
                    .padding(12)
            }
            Divider()
            SettingsView(
                auth: auth,
                onSignOut: {},
                onClose: {},
                updateService: service
            )
        }
        .frame(minWidth: 640, minHeight: 760)
        .task {
            await service.checkInBackground(force: true)
        }
    }
}
#endif

import XCTest
@testable import MyShikiPlayer

final class SettingsHostsModelTests: XCTestCase {
  @MainActor
  func testKodikAPIPresetsAndCustomDomainUseTheSameSetting() throws {
    let suiteName = "SettingsHostsModelTests.\(UUID().uuidString)"
    let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
    defer { defaults.removePersistentDomain(forName: suiteName) }
    let customDomain = "proxy.example.com"
    defaults.set(customDomain, forKey: KodikHostsStore.Keys.api)
    let model = SettingsHostsModel(defaults: defaults)
    XCTAssertEqual(model.kodikAPIDraft, customDomain)

    let presetDomains = ["kodik-api.com", "v1.kod-api.com"]
    XCTAssertEqual(SettingsHostsModel.kodikAPIPresets, presetDomains)
    for domain in presetDomains.reversed() {
      model.selectKodikAPIHost(domain)
      XCTAssertEqual(model.kodikAPIDraft, domain)
      XCTAssertEqual(KodikConfiguration.current(defaults).apiHost, domain)
      XCTAssertEqual(SettingsHostsModel(defaults: defaults).kodikAPIDraft, domain)
    }

    model.kodikAPIDraft = customDomain
    model.commit(.kodikAPI)
    XCTAssertEqual(KodikConfiguration.current(defaults).apiHost, customDomain)
  }
}

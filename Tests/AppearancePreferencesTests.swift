import XCTest
@testable import WatchWorkoutPro

final class AppearancePreferencesTests: XCTestCase {
    @MainActor func testThemeDefaultsPersistenceAndUnknownValueRecovery() {
        let name = "AppearanceTests-\(UUID())"
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        XCTAssertEqual(AppearancePreferences(defaults: defaults).theme, .standard)
        for theme in AppColorTheme.allCases {
            AppearancePreferences(defaults: defaults).theme = theme
            XCTAssertEqual(AppearancePreferences(defaults: defaults).theme, theme)
        }
        defaults.set("retired-theme", forKey: AppearancePreferences.key)
        XCTAssertEqual(AppearancePreferences(defaults: defaults).theme, .standard)
    }

    @MainActor func testIconSuccessRestoresDefaultAndReadsSystemSelection() async {
        let app = FakeIconApplication()
        let preferences = AppIconPreferences(application: app)
        await preferences.select(.ocean)
        XCTAssertEqual(preferences.selectedName, AppIconChoice.ocean.iconName)
        XCTAssertEqual(AppIconPreferences(application: app).selectedName, preferences.selectedName)
        await preferences.select(.standard)
        XCTAssertNil(preferences.selectedName)
        XCTAssertNil(preferences.error)
        XCTAssertFalse(preferences.changing)
    }

    @MainActor func testSuccessUsesConfirmedChoiceWhenSystemPropertyUpdateLags() async {
        let app = FakeIconApplication()
        app.reportsChangesImmediately = false
        let preferences = AppIconPreferences(application: app)
        await preferences.select(.ocean)
        XCTAssertNil(app.alternateIconName)
        XCTAssertEqual(preferences.selectedName, AppIconChoice.ocean.iconName)
        app.alternateIconName = AppIconChoice.ocean.iconName
        preferences.refresh()
        XCTAssertEqual(preferences.selectedName, AppIconChoice.ocean.iconName)
    }

    @MainActor func testIconFailureRetainsActualSelectionAndAllowsRetry() async {
        let app = FakeIconApplication()
        app.alternateIconName = AppIconChoice.forest.iconName
        app.fails = true
        let preferences = AppIconPreferences(application: app)
        await preferences.select(.rose)
        XCTAssertEqual(preferences.selectedName, AppIconChoice.forest.iconName)
        XCTAssertNotNil(preferences.error)
        XCTAssertFalse(preferences.changing)
        app.fails = false
        preferences.error = nil
        await preferences.select(.rose)
        XCTAssertEqual(preferences.selectedName, AppIconChoice.rose.iconName)
        XCTAssertNil(preferences.error)
    }

    @MainActor func testUnsupportedAndAlreadySelectedIconsDoNotCallAPI() async {
        let app = FakeIconApplication()
        let preferences = AppIconPreferences(application: app)
        await preferences.select(.standard)
        XCTAssertEqual(app.calls, 0)
        app.supportsAlternateIcons = false
        await preferences.select(.ocean)
        XCTAssertEqual(app.calls, 0)
        XCTAssertNotNil(preferences.error)
        XCTAssertNil(preferences.selectedName)
    }

    @MainActor func testEveryAlternateIconIsBundledForPhoneAndPad() throws {
        // Bundle.infoDictionary resolves device-specific keys for the current device.
        // Read the packaged plist to validate both phone and iPad declarations.
        let data = try Data(contentsOf: Bundle.main.bundleURL.appendingPathComponent("Info.plist"))
        let info = try XCTUnwrap(PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
        for key in ["CFBundleIcons", "CFBundleIcons~ipad"] {
            let icons = try XCTUnwrap(info[key] as? [String: Any])
            let alternates = try XCTUnwrap(icons["CFBundleAlternateIcons"] as? [String: Any])
            for choice in AppIconChoice.allCases where choice != .standard {
                XCTAssertNotNil(alternates[choice.iconName!])
            }
        }
    }
}

@MainActor private final class FakeIconApplication: AppIconApplication {
    var supportsAlternateIcons = true
    var alternateIconName: String?
    var reportsChangesImmediately = true
    var fails = false
    var calls = 0
    func changeIcon(to name: String?) async throws {
        calls += 1
        if fails { throw NSError(domain: "IconTest", code: 1, userInfo: [NSLocalizedDescriptionKey: "Temporary failure"]) }
        if reportsChangesImmediately { alternateIconName = name }
    }
}

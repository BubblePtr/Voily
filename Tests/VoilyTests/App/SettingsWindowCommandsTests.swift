import XCTest
@testable import Voily
@testable import VoilyCore

final class SettingsWindowCommandsTests: XCTestCase {
    func testSettingsCommandTitleUsesExplicitInterfaceLanguage() {
        XCTAssertEqual(
            SettingsCommandLocalization.settingsTitle(languageCode: AppInterfaceLanguage.japanese.rawValue),
            "設定…"
        )
    }

    func testAppBundleProvidesInterfaceLocalizationResources() {
        XCTAssertEqual(
            AppLocalization.localized("界面语言", languageCode: AppInterfaceLanguage.english.rawValue),
            "Interface Language"
        )
        XCTAssertEqual(
            AppLocalization.localized("界面语言", languageCode: AppInterfaceLanguage.traditionalChinese.rawValue),
            "介面語言"
        )
        XCTAssertEqual(
            AppLocalization.localized("界面语言", languageCode: AppInterfaceLanguage.japanese.rawValue),
            "表示言語"
        )
    }
}

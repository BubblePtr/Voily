import SwiftUI
import VoilyCore

@main
struct VoilyApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        Window("Voily", id: SettingsWindowSceneID.settings) {
            appDelegate.appController.makeSettingsWindowSceneView()
        }
        .defaultSize(width: 1120, height: 760)
        .commands {
            SettingsWindowCommands(
                appController: appDelegate.appController,
                settings: appDelegate.appController.appSettings
            )
        }
    }
}

enum SettingsCommandLocalization {
    static func settingsTitle(languageCode: String) -> String {
        AppLocalization.localized("Settings...", languageCode: languageCode)
    }
}

private struct SettingsWindowCommands: Commands {
    let appController: AppController
    let settings: AppSettings

    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        registerOpenSettingsWindowAction()
        let settingsTitle = SettingsCommandLocalization.settingsTitle(
            languageCode: settings.appInterfaceLanguageCode
        )

        return CommandGroup(replacing: .appSettings) {
            Button(settingsTitle) {
                appController.showSettingsWindow()
            }
            .keyboardShortcut(",", modifiers: .command)
        }
    }

    private func registerOpenSettingsWindowAction() {
        appController.registerOpenSettingsWindowAction {
            openWindow(id: SettingsWindowSceneID.settings)
        }
    }
}

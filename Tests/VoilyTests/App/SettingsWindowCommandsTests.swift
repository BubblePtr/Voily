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

    func testMicrophoneLevelMeterUsesCompactWidth() {
        XCTAssertEqual(MicrophoneLevelMeterStyle.width, 260)
    }

    @MainActor
    func testMicrophoneLevelTestModelDoesNotRetainItselfThroughProbeCallback() {
        let probe = RetainingMicrophoneLevelProbe()
        weak var weakModel: MicrophoneLevelTestModel?

        do {
            let model = MicrophoneLevelTestModel(levelProbe: probe)
            weakModel = model
            model.start(preferredMicrophoneUID: nil)

            XCTAssertTrue(model.isTestingLevel)
            XCTAssertNotNil(probe.onLevel)
        }

        XCTAssertNil(weakModel)
        XCTAssertEqual(probe.stopCallCount, 2)
    }

    func testFeedbackPreviewActionLocalizations() {
        XCTAssertEqual(
            AppLocalization.localized("复制为 Markdown", languageCode: AppInterfaceLanguage.english.rawValue),
            "Copy as Markdown"
        )
        XCTAssertEqual(
            AppLocalization.localized("在 GitHub 创建 Issue", languageCode: AppInterfaceLanguage.traditionalChinese.rawValue),
            "在 GitHub 建立 Issue"
        )
        XCTAssertEqual(
            AppLocalization.localized("显示附件", languageCode: AppInterfaceLanguage.english.rawValue),
            "Show Attachment"
        )
        XCTAssertEqual(
            AppLocalization.localized("匿名诊断分析", languageCode: AppInterfaceLanguage.english.rawValue),
            "Anonymous Diagnostics"
        )
        XCTAssertTrue(
            AppLocalization
                .localized(
                    "默认关闭；开启后仅发送匿名结构化事件和分桶状态，用于分析录音链路是否卡在权限、麦克风输入、ASR 或文本注入；不会发送音频、转写文本、剪贴板内容、API key 或设备 UID。",
                    languageCode: AppInterfaceLanguage.english.rawValue
                )
                .contains("Disabled by default")
        )
    }

    func testFeedbackSheetPayloadCarriesContextAndMarkdownTogether() {
        let context = DiagnosticReportContext(
            generatedAt: Date(timeIntervalSince1970: 1_779_993_600),
            app: ["Version": "0.1.6"],
            system: ["Architecture": "arm64"],
            permissions: [:],
            settings: [:],
            microphone: [:],
            recentEvents: []
        )
        let reportFileURL = URL(fileURLWithPath: "/tmp/Voily-Diagnostic-20260528-184000.md")

        let payload = DiagnosticFeedbackSheetPayload(context: context, reportFileURL: reportFileURL)

        XCTAssertEqual(payload.context, context)
        XCTAssertEqual(payload.markdown, DiagnosticReportFormatter.markdown(for: context))
        XCTAssertEqual(payload.reportFileURL, reportFileURL)
        XCTAssertEqual(payload.preview.generatedAt, "2026-05-28T18:40:00Z")
    }

    func testFeedbackSheetPayloadEqualityIgnoresGeneratedIdentity() {
        let context = DiagnosticReportContext(
            generatedAt: Date(timeIntervalSince1970: 1_779_993_600),
            app: ["Version": "0.1.6"],
            system: ["Architecture": "arm64"],
            permissions: [:],
            settings: [:],
            microphone: [:],
            recentEvents: []
        )
        let reportFileURL = URL(fileURLWithPath: "/tmp/Voily-Diagnostic-20260528-184000.md")

        let lhs = DiagnosticFeedbackSheetPayload(context: context, reportFileURL: reportFileURL)
        let rhs = DiagnosticFeedbackSheetPayload(context: context, reportFileURL: reportFileURL)

        XCTAssertNotEqual(lhs.id, rhs.id)
        XCTAssertEqual(lhs, rhs)
    }

    func testDiagnosticPreviewAppSectionUsesWindowIcon() {
        XCTAssertEqual(DiagnosticPreviewSectionStyle.iconName(for: "App"), "macwindow")
    }

    func testTelemetryDiagnosticsClientDoesNotInitializeTransportWhileDisabled() {
        let transport = RecordingTelemetryDeckSignalTransport()
        let client = TelemetryDeckDiagnosticsClient(appID: "test-app-id", transport: transport)

        client.configure(isEnabled: false)
        client.recordDiagnosticEvent(
            DiagnosticEvent(severity: .info, category: "AppLifecycle", message: "app_controller_started")
        )

        XCTAssertEqual(transport.initializedAppIDs, [])
        XCTAssertEqual(transport.signals, [])
    }

    func testTelemetryDiagnosticsClientInitializesAndSendsWhenEnabled() {
        let transport = RecordingTelemetryDeckSignalTransport()
        let client = TelemetryDeckDiagnosticsClient(appID: "test-app-id", transport: transport)

        client.configure(isEnabled: true)
        client.recordDiagnosticEvent(
            DiagnosticEvent(severity: .info, category: "AppLifecycle", message: "app_controller_started")
        )

        XCTAssertEqual(transport.initializedAppIDs, ["test-app-id"])
        XCTAssertEqual(
            transport.signals,
            [
                RecordingTelemetryDeckSignal(
                    name: "voily.app_lifecycle.app_controller_started",
                    parameters: [
                        "category": "AppLifecycle",
                        "message": "app_controller_started",
                        "severity": "info",
                    ]
                ),
            ]
        )
    }

    func testTelemetryDiagnosticsClientStopsSendingAfterDisable() {
        let transport = RecordingTelemetryDeckSignalTransport()
        let client = TelemetryDeckDiagnosticsClient(appID: "test-app-id", transport: transport)

        client.configure(isEnabled: true)
        client.recordDiagnosticEvent(
            DiagnosticEvent(severity: .info, category: "AppLifecycle", message: "app_controller_started")
        )

        client.configure(isEnabled: false)
        client.recordDiagnosticEvent(
            DiagnosticEvent(severity: .info, category: "AudioCapture", message: "recording_started")
        )

        XCTAssertEqual(transport.initializedAppIDs, ["test-app-id"])
        XCTAssertEqual(transport.signals.map(\.name), ["voily.app_lifecycle.app_controller_started"])
    }
}

private struct RecordingTelemetryDeckSignal: Equatable {
    let name: String
    let parameters: [String: String]
}

private final class RetainingMicrophoneLevelProbe: MicrophoneLevelProbeControlling, @unchecked Sendable {
    var isRunning = false
    var onLevel: ((Float) -> Void)?
    var stopCallCount = 0

    func start(inputDeviceUID: String?, onLevel: @escaping (Float) -> Void) throws {
        self.onLevel = onLevel
        isRunning = true
    }

    func stop() {
        stopCallCount += 1
        isRunning = false
    }
}

private final class RecordingTelemetryDeckSignalTransport: TelemetryDeckSignalTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var recordedInitializedAppIDs: [String] = []
    private var recordedSignals: [RecordingTelemetryDeckSignal] = []

    var initializedAppIDs: [String] {
        lock.withLock { recordedInitializedAppIDs }
    }

    var signals: [RecordingTelemetryDeckSignal] {
        lock.withLock { recordedSignals }
    }

    func initialize(appID: String) {
        lock.withLock {
            recordedInitializedAppIDs.append(appID)
        }
    }

    func signal(_ name: String, parameters: [String: String]) {
        lock.withLock {
            recordedSignals.append(RecordingTelemetryDeckSignal(name: name, parameters: parameters))
        }
    }
}

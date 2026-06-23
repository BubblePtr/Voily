import XCTest
@testable import Voily
@testable import VoilyCore

@MainActor
final class DiagnosticFeedbackComposerTests: XCTestCase {
    func testReportContextUsesSanitizedSettingsAndMicrophoneSummary() {
        let settings = AppSettings(defaults: makeDefaults())
        settings.selectedASRProvider = .qwenASR
        settings.selectedASRConfig = ASRProviderConfig(
            executablePath: "",
            modelPath: "",
            additionalArguments: "",
            baseURL: "wss://dashscope.aliyuncs.com/api-ws/v1/realtime",
            apiKey: "sk-secret",
            model: "qwen3-asr-flash-realtime",
            appID: ""
        )
        settings.textRefinementEnabled = true
        settings.selectedTextProvider = .deepSeek
        settings.interruptSystemMediaPlayback = true
        settings.triggerKey = .rightCommand
        settings.preferredMicrophoneUID = "usb-sensitive-uid"

        let context = DiagnosticFeedbackComposer.makeReportContext(
            settings: settings,
            versionInfo: AppVersionInfo(displayName: "Voily", shortVersion: "0.1.6", buildNumber: "6"),
            updateCheckConfigured: true,
            permissionSnapshot: SettingsPermissionSnapshot(microphone: .granted, accessibility: .needsSettings),
            inputDevices: [
                AudioInputDevice(uid: "usb-sensitive-uid", name: "Alice USB Mic", isDefault: true, transport: .usb),
            ],
            systemInfo: DiagnosticSystemInfo(
                macOSVersion: "15.5",
                systemBuild: "24F74",
                architecture: "arm64",
                isAppleSilicon: true
            ),
            recentEvents: [
                DiagnosticEvent(
                    severity: .warning,
                    category: "Permissions",
                    message: "accessibility_missing"
                ),
            ]
        )

        XCTAssertEqual(context.app["Version"], "0.1.6")
        XCTAssertEqual(context.app["Build"], "6")
        XCTAssertEqual(context.system["Architecture"], "arm64")
        XCTAssertEqual(context.permissions["Microphone"], "granted")
        XCTAssertEqual(context.settings["ASR Provider"], "Qwen ASR")
        XCTAssertEqual(context.settings["ASR Mode"], "cloud")
        XCTAssertEqual(context.settings["ASR Model"], "qwen3-asr-flash-realtime")
        XCTAssertEqual(context.settings["Text Refinement"], "enabled")
        XCTAssertEqual(context.settings["System Audio Muting"], "enabled")
        XCTAssertEqual(context.settings["Trigger Key"], "rightCommand")
        XCTAssertEqual(context.microphone["Selection"], "manual")
        XCTAssertEqual(context.microphone["Selected Input"], "USB Microphone")
        XCTAssertNil(context.settings["API Key"])
        XCTAssertNil(context.microphone["Device UID"])

        let markdown = DiagnosticReportFormatter.markdown(for: context)
        XCTAssertFalse(markdown.contains("sk-secret"))
        XCTAssertFalse(markdown.contains("usb-sensitive-uid"))
        XCTAssertFalse(markdown.contains("Alice USB Mic"))
        XCTAssertTrue(markdown.contains("USB Microphone"))
        XCTAssertTrue(markdown.contains("accessibility_missing"))
    }

    func testReportPreparerRunsSlowSourcesOffMainThread() async {
        let settings = AppSettings(defaults: makeDefaults())
        settings.selectedASRProvider = .senseVoice
        let settingsSnapshot = DiagnosticFeedbackSettingsSnapshot(settings: settings)
        let recorder = ThreadRecordingDiagnosticSource()
        let reportURL = URL(fileURLWithPath: "/tmp/Voily-Diagnostic-20260528-184000.md")

        let preparer = DiagnosticFeedbackReportPreparer(
            loadInputDevices: {
                recorder.record("inputDevices")
                return [
                    AudioInputDevice(uid: "builtin", name: "MacBook Pro Microphone", isDefault: true, transport: .builtIn),
                ]
            },
            loadSystemInfo: {
                recorder.record("systemInfo")
                return DiagnosticSystemInfo(
                    macOSVersion: "15.5",
                    systemBuild: "24F74",
                    architecture: "arm64",
                    isAppleSilicon: true
                )
            },
            writeReport: { markdown, _ in
                recorder.record("writeReport")
                recorder.markdown = markdown
                return reportURL
            }
        )

        let preparation = await preparer.prepare(
            settingsSnapshot: settingsSnapshot,
            versionInfo: AppVersionInfo(displayName: "Voily", shortVersion: "0.1.6", buildNumber: "6"),
            updateCheckConfigured: true,
            permissionSnapshot: .allGranted,
            recentEvents: []
        )

        XCTAssertEqual(preparation.reportFileURL, reportURL)
        XCTAssertNil(preparation.fileWriteErrorType)
        XCTAssertTrue(recorder.markdown.contains("## 环境信息"))
        XCTAssertEqual(recorder.records.map(\.label), ["inputDevices", "systemInfo", "writeReport"])
        XCTAssertTrue(recorder.records.allSatisfy { !$0.isMainThread })
    }

    func testIssueDraftTargetsBugIntakeLabels() {
        let draft = DiagnosticFeedbackComposer.makeIssueDraft(reportBody: "body")

        XCTAssertEqual(draft.title, "[Bug] Voily feedback")
        XCTAssertEqual(draft.body, "body")
        XCTAssertEqual(draft.labels, ["bug", "needs-triage"])
    }

    func testReportFileWriterCreatesStableMarkdownAttachment() throws {
        let directory = try makeTemporaryDirectory()
        let generatedAt = Date(timeIntervalSince1970: 1_779_993_600)
        let markdown = "## 最近诊断事件\n- event"

        let fileURL = try DiagnosticReportFileWriter.write(
            markdown: markdown,
            generatedAt: generatedAt,
            directory: directory
        )

        XCTAssertEqual(fileURL.lastPathComponent, "Voily-Diagnostic-20260528-184000.md")
        XCTAssertEqual(try String(contentsOf: fileURL, encoding: .utf8), markdown)
    }

    func testIssueDraftForAttachmentKeepsURLBodyShort() {
        let longReport = String(repeating: "- event\n", count: 200)

        let draft = DiagnosticFeedbackComposer.makeIssueDraft(
            attachmentFilename: "Voily-Diagnostic-20260528-184000.md"
        )
        let fullDraft = DiagnosticFeedbackComposer.makeIssueDraft(reportBody: longReport)

        XCTAssertTrue(draft.body.contains("Voily-Diagnostic-20260528-184000.md"))
        XCTAssertTrue(draft.body.contains("上传或拖入"))
        XCTAssertFalse(draft.body.contains(longReport))
        XCTAssertLessThan(draft.body.count, fullDraft.body.count)
    }

    private func makeDefaults(
        file: StaticString = #filePath,
        line: UInt = #line
    ) -> UserDefaults {
        let suiteName = "dev.kieranzhang.voily.diagnostic-feedback-tests.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suiteName) else {
            XCTFail("Failed to create isolated defaults", file: file, line: line)
            return .standard
        }
        defaults.removePersistentDomain(forName: suiteName)
        return defaults
    }

    private func makeTemporaryDirectory() throws -> URL {
        let directory = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("VoilyDiagnosticFeedbackComposerTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }
}

private final class ThreadRecordingDiagnosticSource: @unchecked Sendable {
    private let lock = NSLock()
    private var recordedRecords: [(label: String, isMainThread: Bool)] = []
    private var recordedMarkdown = ""

    var records: [(label: String, isMainThread: Bool)] {
        lock.withLock { recordedRecords }
    }

    var markdown: String {
        get { lock.withLock { recordedMarkdown } }
        set {
            lock.withLock {
                recordedMarkdown = newValue
            }
        }
    }

    func record(_ label: String) {
        lock.withLock {
            recordedRecords.append((label: label, isMainThread: Thread.isMainThread))
        }
    }
}

import XCTest
@testable import VoilyCore

final class DiagnosticFeedbackReportTests: XCTestCase {
    func testDiagnosticEventStorePersistsBoundedEventsAcrossInstances() throws {
        let eventsURL = try makeTemporaryEventsURL()
        let firstStore = DiagnosticEventStore(limit: 3, persistenceURL: eventsURL)

        firstStore.record(category: "AudioCapture", message: "old_event")
        firstStore.record(category: "AudioCapture", message: "first_recent_event")
        firstStore.record(category: "AudioCapture", message: "second_recent_event")
        firstStore.record(category: "AudioCapture", message: "third_recent_event")

        let secondStore = DiagnosticEventStore(limit: 3, persistenceURL: eventsURL)

        XCTAssertEqual(
            secondStore.recentEvents().map(\.message),
            ["first_recent_event", "second_recent_event", "third_recent_event"]
        )
    }

    func testDiagnosticEventStoreRemoveAllClearsPersistedEvents() throws {
        let eventsURL = try makeTemporaryEventsURL()
        let firstStore = DiagnosticEventStore(limit: 3, persistenceURL: eventsURL)

        firstStore.record(category: "AudioCapture", message: "recording_failed")
        firstStore.removeAll()

        let secondStore = DiagnosticEventStore(limit: 3, persistenceURL: eventsURL)

        XCTAssertTrue(secondStore.recentEvents().isEmpty)
    }

    func testDiagnosticEventStoreNotifiesInstalledSinksAfterRecording() {
        let store = DiagnosticEventStore(limit: 3)
        let sink = RecordingDiagnosticEventSink()
        store.setEventSinks([sink])

        store.record(category: "AudioCapture", message: "recording_started", metadata: ["provider": "senseVoice"])

        XCTAssertEqual(sink.events.map(\.message), ["recording_started"])
    }

    func testOnlineTelemetryMapperKeepsOnlyWhitelistedOperationalFields() throws {
        let signal = try XCTUnwrap(
            DiagnosticOnlineTelemetryMapper.signal(
                for: DiagnosticEvent(
                    timestamp: Date(timeIntervalSince1970: 1_779_993_610),
                    severity: .warning,
                    category: "AudioCapture",
                    message: "input_level_silent",
                    metadata: [
                        "apiKey": "sk-secret",
                        "levelBucket": "silent",
                        "provider": "senseVoice",
                        "transcript": "用户刚说的话",
                    ]
                )
            )
        )

        XCTAssertEqual(signal.name, "voily.audio_capture.input_level_silent")
        XCTAssertEqual(signal.parameters["category"], "AudioCapture")
        XCTAssertEqual(signal.parameters["severity"], "warning")
        XCTAssertEqual(signal.parameters["message"], "input_level_silent")
        XCTAssertEqual(signal.parameters["levelBucket"], "silent")
        XCTAssertEqual(signal.parameters["provider"], "senseVoice")
        XCTAssertNil(signal.parameters["apiKey"])
        XCTAssertNil(signal.parameters["transcript"])
    }

    func testOnlineTelemetryMapperDropsUnknownCategories() {
        let signal = DiagnosticOnlineTelemetryMapper.signal(
            for: DiagnosticEvent(
                severity: .info,
                category: "Unexpected",
                message: "custom_user_supplied_message",
                metadata: ["provider": "senseVoice"]
            )
        )

        XCTAssertNil(signal)
    }

    func testOnlineTelemetryMapperDropsSensitiveMessages() {
        let signal = DiagnosticOnlineTelemetryMapper.signal(
            for: DiagnosticEvent(
                severity: .warning,
                category: "AudioCapture",
                message: "engine_start_failed at /Users/alice/private-model",
                metadata: ["provider": "senseVoice"]
            )
        )

        XCTAssertNil(signal)
    }

    func testDiagnosticReportMarkdownIncludesSafeSystemAndSettingsSummary() {
        let report = DiagnosticReportContext(
            generatedAt: Date(timeIntervalSince1970: 1_779_993_600),
            app: [
                "Version": "0.1.6",
                "Build": "6",
            ],
            system: [
                "macOS": "15.5",
                "Architecture": "arm64",
            ],
            permissions: [
                "Microphone": "granted",
                "Accessibility": "needsSettings",
            ],
            settings: [
                "ASR Provider": "SenseVoice Small",
                "Text Refinement": "disabled",
            ],
            microphone: [
                "Selection": "automatic",
                "Selected Input": "Built-in Microphone",
            ],
            recentEvents: [
                DiagnosticEvent(
                    timestamp: Date(timeIntervalSince1970: 1_779_993_610),
                    severity: .error,
                    category: "AudioCapture",
                    message: "engine_start_failed",
                    metadata: ["provider": "SenseVoice Small"]
                )
            ]
        )

        let markdown = DiagnosticReportFormatter.markdown(for: report)

        XCTAssertTrue(markdown.contains("## 环境信息"))
        XCTAssertTrue(markdown.contains("- Version: 0.1.6"))
        XCTAssertTrue(markdown.contains("- macOS: 15.5"))
        XCTAssertTrue(markdown.contains("- ASR Provider: SenseVoice Small"))
        XCTAssertTrue(markdown.contains("- Selected Input: Built-in Microphone"))
        XCTAssertTrue(markdown.contains("[error] AudioCapture: engine_start_failed"))
    }

    func testDiagnosticReportMarkdownRedactsSensitiveMetadata() {
        let report = DiagnosticReportContext(
            generatedAt: Date(timeIntervalSince1970: 1_779_993_600),
            app: ["Version": "0.1.6"],
            system: [:],
            permissions: [:],
            settings: [
                "API Key": "sk-secret",
                "Model Path": "/Users/alice/private/model",
                "ASR Provider": "Qwen ASR",
            ],
            microphone: [
                "Device UID": "AppleHDAEngineInput:1B,0,1,0:1",
            ],
            recentEvents: [
                DiagnosticEvent(
                    timestamp: Date(timeIntervalSince1970: 1_779_993_610),
                    severity: .info,
                    category: "TextInjection",
                    message: "clipboard_restore_failed",
                    metadata: [
                        "clipboard": "secret clipboard",
                        "transcript": "用户刚说的话",
                        "error": "pasteboard unavailable",
                    ]
                )
            ]
        )

        let markdown = DiagnosticReportFormatter.markdown(for: report)

        XCTAssertFalse(markdown.contains("sk-secret"))
        XCTAssertFalse(markdown.contains("/Users/alice"))
        XCTAssertFalse(markdown.contains("AppleHDAEngineInput"))
        XCTAssertFalse(markdown.contains("secret clipboard"))
        XCTAssertFalse(markdown.contains("用户刚说的话"))
        XCTAssertTrue(markdown.contains("ASR Provider: Qwen ASR"))
        XCTAssertTrue(markdown.contains("error=pasteboard unavailable"))
    }

    func testDiagnosticReportAllowsRedactedOperationalMetadata() {
        let report = DiagnosticReportContext(
            generatedAt: Date(timeIntervalSince1970: 1_779_993_600),
            app: ["Version": "0.1.6"],
            system: [:],
            permissions: [:],
            settings: [:],
            microphone: [:],
            recentEvents: [
                DiagnosticEvent(
                    timestamp: Date(timeIntervalSince1970: 1_779_993_610),
                    severity: .warning,
                    category: "AudioCapture",
                    message: "input_level_silent",
                    metadata: [
                        "audioPreview": "raw waveform sample",
                        "deviceUID": "AppleHDAEngineInput:1B,0,1,0:1",
                        "inputFingerprint": "sha256:6f1a8d9c",
                        "levelBucket": "low",
                    ]
                )
            ]
        )

        let markdown = DiagnosticReportFormatter.markdown(for: report)

        XCTAssertTrue(markdown.contains("inputFingerprint=sha256:6f1a8d9c"))
        XCTAssertTrue(markdown.contains("levelBucket=low"))
        XCTAssertFalse(markdown.contains("raw waveform sample"))
        XCTAssertFalse(markdown.contains("AppleHDAEngineInput"))
    }

    func testDiagnosticReportPreviewUsesSanitizedConcreteSections() throws {
        let report = DiagnosticReportContext(
            generatedAt: Date(timeIntervalSince1970: 1_779_993_600),
            app: [
                "Version": "0.1.6",
                "Bundle Path": "/Users/alice/Voily.app",
            ],
            system: [
                "Architecture": "arm64",
            ],
            permissions: [:],
            settings: [
                "ASR Provider": "Qwen ASR",
                "API Key": "sk-secret",
            ],
            microphone: [
                "Selected Input": "USB Microphone",
                "Device UID": "usb-sensitive-uid",
            ],
            recentEvents: [
                DiagnosticEvent(
                    timestamp: Date(timeIntervalSince1970: 1_779_993_610),
                    severity: .warning,
                    category: "AudioCapture",
                    message: "input_level_silent",
                    metadata: [
                        "reason": "noSamples",
                        "transcript": "用户刚说的话",
                    ]
                ),
            ]
        )

        let preview = DiagnosticReportPreview.make(for: report)

        XCTAssertEqual(preview.generatedAt, "2026-05-28T18:40:00Z")
        XCTAssertEqual(preview.sections.map(\.title), ["App", "System", "Settings", "Microphone"])
        XCTAssertEqual(
            try XCTUnwrap(preview.sections.first { $0.title == "Settings" }).rows,
            [DiagnosticReportPreviewRow(key: "ASR Provider", value: "Qwen ASR")]
        )
        XCTAssertEqual(
            preview.recentEvents,
            ["2026-05-28T18:40:10Z [warning] AudioCapture: input_level_silent (reason=noSamples)"]
        )

        let allVisibleText = ([preview.generatedAt] + preview.sections.flatMap { section in
            [section.title] + section.rows.flatMap { [$0.key, $0.value] }
        } + preview.recentEvents).joined(separator: "\n")
        XCTAssertFalse(allVisibleText.contains("sk-secret"))
        XCTAssertFalse(allVisibleText.contains("/Users/alice"))
        XCTAssertFalse(allVisibleText.contains("usb-sensitive-uid"))
        XCTAssertFalse(allVisibleText.contains("用户刚说的话"))
    }

    func testDiagnosticFeedbackIssueURLPrefillsGitHubIssue() throws {
        let draft = DiagnosticIssueDraft(
            title: "[Bug] Voily 录音没有声音",
            body: "## 问题描述\n录音没有声音",
            labels: ["bug", "needs-triage"]
        )

        let url = try XCTUnwrap(
            DiagnosticIssueURLBuilder.issueURL(
                repositoryURL: URL(string: "https://github.com/BubblePtr/Voily")!,
                draft: draft
            )
        )
        let components = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false))

        XCTAssertEqual(components.scheme, "https")
        XCTAssertEqual(components.host, "github.com")
        XCTAssertEqual(components.path, "/BubblePtr/Voily/issues/new")
        XCTAssertEqual(
            components.queryItems?.first(where: { $0.name == "title" })?.value,
            draft.title
        )
        XCTAssertEqual(
            components.queryItems?.first(where: { $0.name == "body" })?.value,
            draft.body
        )
        XCTAssertEqual(
            components.queryItems?.first(where: { $0.name == "labels" })?.value,
            "bug,needs-triage"
        )
    }

    private func makeTemporaryEventsURL() throws -> URL {
        let directory = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("VoilyDiagnosticFeedbackTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory.appendingPathComponent("diagnostic-events.json")
    }
}

private final class RecordingDiagnosticEventSink: DiagnosticEventSink, @unchecked Sendable {
    private let lock = NSLock()
    private var recordedEvents: [DiagnosticEvent] = []

    var events: [DiagnosticEvent] {
        lock.withLock { recordedEvents }
    }

    func recordDiagnosticEvent(_ event: DiagnosticEvent) {
        lock.withLock {
            recordedEvents.append(event)
        }
    }
}

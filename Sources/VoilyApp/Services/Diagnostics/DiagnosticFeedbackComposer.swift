import AVFoundation
import Darwin
import Foundation
import VoilyCore

struct DiagnosticSystemInfo: Equatable, Sendable {
    let macOSVersion: String
    let systemBuild: String
    let architecture: String
    let isAppleSilicon: Bool

    static func live() -> DiagnosticSystemInfo {
        DiagnosticSystemInfo(
            macOSVersion: ProcessInfo.processInfo.operatingSystemVersionString,
            systemBuild: readSystemBuild(),
            architecture: architectureName,
            isAppleSilicon: architectureName == "arm64"
        )
    }

    private static var architectureName: String {
        #if arch(arm64)
        return "arm64"
        #elseif arch(x86_64)
        return "x86_64"
        #else
        return "unknown"
        #endif
    }

    private static func readSystemBuild() -> String {
        var size = 0
        guard sysctlbyname("kern.osversion", nil, &size, nil, 0) == 0, size > 0 else {
            return "unknown"
        }

        var value = [CChar](repeating: 0, count: size)
        guard sysctlbyname("kern.osversion", &value, &size, nil, 0) == 0 else {
            return "unknown"
        }

        let bytes = value.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }
        return String(decoding: bytes, as: UTF8.self)
    }
}

struct DiagnosticFeedbackSettingsSnapshot: Equatable, Sendable {
    let asrProviderName: String
    let asrMode: String
    let asrModel: String
    let textRefinementEnabled: Bool
    let textProviderName: String
    let textModel: String
    let systemAudioMutingEnabled: Bool
    let triggerKey: String
    let enabledSkills: String
    let preferredMicrophoneUID: String?

    @MainActor
    init(settings: AppSettings) {
        let selectedASRProvider = settings.selectedASRProvider
        let selectedASRConfig = settings.selectedASRConfig
        let selectedTextProvider = settings.selectedTextProvider
        let selectedTextConfig = settings.textRefinementConfig(for: selectedTextProvider)

        self.asrProviderName = selectedASRProvider.displayName
        self.asrMode = selectedASRProvider.category.rawValue
        self.asrModel = selectedASRConfig.safeModelSummary(for: selectedASRProvider)
        self.textRefinementEnabled = settings.textRefinementEnabled
        self.textProviderName = selectedTextProvider.displayName
        self.textModel = selectedTextConfig.model.diagnosticTrimmedNonEmpty ?? "-"
        self.systemAudioMutingEnabled = settings.interruptSystemMediaPlayback
        self.triggerKey = settings.triggerKey.rawValue
        self.enabledSkills = settings.enabledDictationSkills.map(\.rawValue).sorted().joined(separator: ", ").diagnosticTrimmedNonEmpty ?? "none"
        self.preferredMicrophoneUID = settings.preferredMicrophoneUID
    }
}

struct DiagnosticFeedbackReportPreparation: Equatable, Sendable {
    let context: DiagnosticReportContext
    let markdown: String
    let reportFileURL: URL?
    let fileWriteErrorType: String?
}

struct DiagnosticFeedbackReportPreparer: Sendable {
    typealias InputDeviceLoader = @Sendable () -> [AudioInputDevice]
    typealias SystemInfoLoader = @Sendable () -> DiagnosticSystemInfo
    typealias ReportWriter = @Sendable (_ markdown: String, _ generatedAt: Date) throws -> URL

    private let loadInputDevices: InputDeviceLoader
    private let loadSystemInfo: SystemInfoLoader
    private let writeReport: ReportWriter

    init(
        loadInputDevices: @escaping InputDeviceLoader = { AudioInputDeviceCatalog().availableInputDevices() },
        loadSystemInfo: @escaping SystemInfoLoader = { DiagnosticSystemInfo.live() },
        writeReport: @escaping ReportWriter = { markdown, generatedAt in
            try DiagnosticReportFileWriter.write(markdown: markdown, generatedAt: generatedAt)
        }
    ) {
        self.loadInputDevices = loadInputDevices
        self.loadSystemInfo = loadSystemInfo
        self.writeReport = writeReport
    }

    func prepare(
        settingsSnapshot: DiagnosticFeedbackSettingsSnapshot,
        versionInfo: AppVersionInfo,
        updateCheckConfigured: Bool,
        permissionSnapshot: SettingsPermissionSnapshot,
        recentEvents: [DiagnosticEvent]
    ) async -> DiagnosticFeedbackReportPreparation {
        await Task.detached(priority: .userInitiated) {
            let context = DiagnosticFeedbackComposer.makeReportContext(
                settingsSnapshot: settingsSnapshot,
                versionInfo: versionInfo,
                updateCheckConfigured: updateCheckConfigured,
                permissionSnapshot: permissionSnapshot,
                inputDevices: loadInputDevices(),
                systemInfo: loadSystemInfo(),
                recentEvents: recentEvents
            )
            let markdown = DiagnosticReportFormatter.markdown(for: context)

            do {
                let reportFileURL = try writeReport(markdown, context.generatedAt)
                return DiagnosticFeedbackReportPreparation(
                    context: context,
                    markdown: markdown,
                    reportFileURL: reportFileURL,
                    fileWriteErrorType: nil
                )
            } catch {
                return DiagnosticFeedbackReportPreparation(
                    context: context,
                    markdown: markdown,
                    reportFileURL: nil,
                    fileWriteErrorType: String(describing: type(of: error))
                )
            }
        }.value
    }
}

enum DiagnosticFeedbackComposer {
    static let repositoryURL = URL(string: "https://github.com/BubblePtr/Voily")!

    @MainActor
    static func makeReportContext(
        settings: AppSettings,
        versionInfo: AppVersionInfo,
        updateCheckConfigured: Bool,
        permissionSnapshot: SettingsPermissionSnapshot,
        inputDevices: [AudioInputDevice],
        systemInfo: DiagnosticSystemInfo,
        recentEvents: [DiagnosticEvent]
    ) -> DiagnosticReportContext {
        makeReportContext(
            settingsSnapshot: DiagnosticFeedbackSettingsSnapshot(settings: settings),
            versionInfo: versionInfo,
            updateCheckConfigured: updateCheckConfigured,
            permissionSnapshot: permissionSnapshot,
            inputDevices: inputDevices,
            systemInfo: systemInfo,
            recentEvents: recentEvents
        )
    }

    static func makeReportContext(
        settingsSnapshot: DiagnosticFeedbackSettingsSnapshot,
        versionInfo: AppVersionInfo,
        updateCheckConfigured: Bool,
        permissionSnapshot: SettingsPermissionSnapshot,
        inputDevices: [AudioInputDevice],
        systemInfo: DiagnosticSystemInfo,
        recentEvents: [DiagnosticEvent]
    ) -> DiagnosticReportContext {
        return DiagnosticReportContext(
            app: [
                "Name": versionInfo.displayName,
                "Version": versionInfo.shortVersion,
                "Build": versionInfo.buildNumber.isEmpty ? "-" : versionInfo.buildNumber,
                "Bundle ID": Bundle.main.bundleIdentifier ?? "unknown",
                "Sparkle Updates": updateCheckConfigured ? "configured" : "notConfigured",
            ],
            system: [
                "macOS": systemInfo.macOSVersion,
                "System Build": systemInfo.systemBuild,
                "Architecture": systemInfo.architecture,
                "Apple Silicon": systemInfo.isAppleSilicon ? "yes" : "no",
            ],
            permissions: [
                "Microphone": permissionSnapshot.microphone.diagnosticValue,
                "Accessibility": permissionSnapshot.accessibility.diagnosticValue,
            ],
            settings: [
                "ASR Provider": settingsSnapshot.asrProviderName,
                "ASR Mode": settingsSnapshot.asrMode,
                "ASR Model": settingsSnapshot.asrModel,
                "Text Refinement": settingsSnapshot.textRefinementEnabled ? "enabled" : "disabled",
                "Text Provider": settingsSnapshot.textProviderName,
                "Text Model": settingsSnapshot.textModel,
                "System Audio Muting": settingsSnapshot.systemAudioMutingEnabled ? "enabled" : "disabled",
                "Trigger Key": settingsSnapshot.triggerKey,
                "Enabled Skills": settingsSnapshot.enabledSkills,
            ],
            microphone: microphoneSummary(
                preferredUID: settingsSnapshot.preferredMicrophoneUID,
                inputDevices: inputDevices
            ),
            recentEvents: recentEvents
        )
    }

    static func makeIssueDraft(reportBody: String) -> DiagnosticIssueDraft {
        DiagnosticIssueDraft(
            title: "[Bug] Voily feedback",
            body: reportBody,
            labels: ["bug", "needs-triage"]
        )
    }

    static func makeIssueDraft(attachmentFilename: String?) -> DiagnosticIssueDraft {
        let attachmentLine: String
        if let attachmentFilename, !attachmentFilename.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            attachmentLine = "请上传或拖入本地生成的诊断文件：`\(attachmentFilename)`"
        } else {
            attachmentLine = "诊断文件生成失败，请描述复现步骤并补充截图或日志。"
        }

        return DiagnosticIssueDraft(
            title: "[Bug] Voily feedback",
            body: [
                "## 问题描述",
                "",
                "<!-- 请描述你遇到的问题。不要粘贴 API Key、剪贴板内容、音频或转写原文。 -->",
                "",
                "## 复现步骤",
                "",
                "1. ",
                "2. ",
                "3. ",
                "",
                "## 诊断附件",
                "",
                attachmentLine,
            ].joined(separator: "\n"),
            labels: ["bug", "needs-triage"]
        )
    }

    static func makeIssueURL(reportBody: String) -> URL? {
        DiagnosticIssueURLBuilder.issueURL(
            repositoryURL: repositoryURL,
            draft: makeIssueDraft(reportBody: reportBody)
        )
    }

    static func makeIssueURL(attachmentFilename: String?) -> URL? {
        DiagnosticIssueURLBuilder.issueURL(
            repositoryURL: repositoryURL,
            draft: makeIssueDraft(attachmentFilename: attachmentFilename)
        )
    }

    private static func microphoneSummary(
        preferredUID: String?,
        inputDevices: [AudioInputDevice]
    ) -> [String: String] {
        let selectedDevice: AudioInputDevice?
        let selection: String

        if let preferredUID {
            selection = inputDevices.contains(where: { $0.uid == preferredUID }) ? "manual" : "manualMissing"
            selectedDevice = inputDevices.first(where: { $0.uid == preferredUID })
        } else {
            selection = "automatic"
            selectedDevice = AudioInputDeviceCatalog().automaticallySelectedInputDevice(from: inputDevices)
        }

        var summary: [String: String] = [
            "Selection": selection,
            "Available Inputs": "\(inputDevices.count)",
        ]

        if let selectedDevice {
            summary["Selected Input"] = selectedDevice.transport.diagnosticLabel
            summary["Selected Input Default"] = selectedDevice.isDefault ? "yes" : "no"
        } else {
            summary["Selected Input"] = "none"
        }

        if let defaultDevice = inputDevices.first(where: \.isDefault) {
            summary["Default Input"] = defaultDevice.transport.diagnosticLabel
        }

        return summary
    }
}

enum DiagnosticReportFileWriter {
    static func write(
        markdown: String,
        generatedAt: Date,
        directory: URL = defaultDirectory()
    ) throws -> URL {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let fileURL = directory.appendingPathComponent(fileName(generatedAt: generatedAt))
        try markdown.write(to: fileURL, atomically: true, encoding: .utf8)
        return fileURL
    }

    static func defaultDirectory() -> URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)
            .first?
            .appendingPathComponent("Voily", isDirectory: true)
            .appendingPathComponent("Diagnostics", isDirectory: true)
            .appendingPathComponent("Reports", isDirectory: true)
            ?? FileManager.default.temporaryDirectory.appendingPathComponent("Voily-Diagnostics", isDirectory: true)
    }

    private static func fileName(generatedAt: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        return "Voily-Diagnostic-\(formatter.string(from: generatedAt)).md"
    }
}

private extension SettingsPermissionState {
    var diagnosticValue: String {
        switch self {
        case .granted:
            return "granted"
        case .needsRequest:
            return "needsRequest"
        case .needsSettings:
            return "needsSettings"
        case .restricted:
            return "restricted"
        case .unknown:
            return "unknown"
        }
    }
}

extension AVAuthorizationStatus {
    var diagnosticValue: String {
        switch self {
        case .authorized:
            return "authorized"
        case .notDetermined:
            return "notDetermined"
        case .denied:
            return "denied"
        case .restricted:
            return "restricted"
        @unknown default:
            return "unknown"
        }
    }
}

private extension ASRProviderConfig {
    func safeModelSummary(for provider: ASRProvider) -> String {
        switch provider.category {
        case .local:
            return provider.displayName
        case .cloud:
            return model.diagnosticTrimmedNonEmpty ?? provider.displayName
        }
    }
}

private extension String {
    var diagnosticTrimmedNonEmpty: String? {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

private extension AudioInputDevice.Transport {
    var diagnosticLabel: String {
        switch self {
        case .usb:
            return "USB Microphone"
        case .builtIn:
            return "Built-in Microphone"
        case .bluetooth:
            return "Bluetooth Microphone"
        case .other:
            return "Other Microphone"
        }
    }
}

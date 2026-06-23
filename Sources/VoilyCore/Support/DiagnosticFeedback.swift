import Foundation

public enum DiagnosticEventSeverity: String, Codable, Sendable {
    case info
    case warning
    case error
}

public struct DiagnosticEvent: Codable, Equatable, Sendable {
    public let timestamp: Date
    public let severity: DiagnosticEventSeverity
    public let category: String
    public let message: String
    public let metadata: [String: String]

    public init(
        timestamp: Date = Date(),
        severity: DiagnosticEventSeverity,
        category: String,
        message: String,
        metadata: [String: String] = [:]
    ) {
        self.timestamp = timestamp
        self.severity = severity
        self.category = category
        self.message = message
        self.metadata = metadata
    }
}

public protocol DiagnosticEventSink: Sendable {
    func recordDiagnosticEvent(_ event: DiagnosticEvent)
}

public struct DiagnosticOnlineTelemetrySignal: Equatable, Sendable {
    public let name: String
    public let parameters: [String: String]

    public init(name: String, parameters: [String: String]) {
        self.name = name
        self.parameters = parameters
    }
}

public struct DiagnosticReportContext: Equatable, Sendable {
    public let generatedAt: Date
    public let app: [String: String]
    public let system: [String: String]
    public let permissions: [String: String]
    public let settings: [String: String]
    public let microphone: [String: String]
    public let recentEvents: [DiagnosticEvent]

    public init(
        generatedAt: Date = Date(),
        app: [String: String],
        system: [String: String],
        permissions: [String: String],
        settings: [String: String],
        microphone: [String: String],
        recentEvents: [DiagnosticEvent]
    ) {
        self.generatedAt = generatedAt
        self.app = app
        self.system = system
        self.permissions = permissions
        self.settings = settings
        self.microphone = microphone
        self.recentEvents = recentEvents
    }
}

public struct DiagnosticReportPreviewRow: Equatable, Sendable {
    public let key: String
    public let value: String

    public init(key: String, value: String) {
        self.key = key
        self.value = value
    }
}

public struct DiagnosticReportPreviewSection: Equatable, Sendable {
    public let title: String
    public let rows: [DiagnosticReportPreviewRow]

    public init(title: String, rows: [DiagnosticReportPreviewRow]) {
        self.title = title
        self.rows = rows
    }
}

public struct DiagnosticReportPreview: Equatable, Sendable {
    public let generatedAt: String
    public let sections: [DiagnosticReportPreviewSection]
    public let recentEvents: [String]

    public init(
        generatedAt: String,
        sections: [DiagnosticReportPreviewSection],
        recentEvents: [String]
    ) {
        self.generatedAt = generatedAt
        self.sections = sections
        self.recentEvents = recentEvents
    }

    public static func make(for context: DiagnosticReportContext) -> DiagnosticReportPreview {
        var sections: [DiagnosticReportPreviewSection] = []
        appendSection(title: "App", values: context.app, to: &sections)
        appendSection(title: "System", values: context.system, to: &sections)
        appendSection(title: "Permissions", values: context.permissions, to: &sections)
        appendSection(title: "Settings", values: context.settings, to: &sections)
        appendSection(title: "Microphone", values: context.microphone, to: &sections)

        let recentEvents = context.recentEvents.compactMap(DiagnosticReportSanitizer.eventSummary)
        return DiagnosticReportPreview(
            generatedAt: DiagnosticReportSanitizer.formatTimestamp(context.generatedAt),
            sections: sections,
            recentEvents: recentEvents.isEmpty ? ["暂无可导出的诊断事件。"] : recentEvents
        )
    }

    private static func appendSection(
        title: String,
        values: [String: String],
        to sections: inout [DiagnosticReportPreviewSection]
    ) {
        let rows = DiagnosticReportSanitizer.sanitizedEntries(from: values)
            .map { DiagnosticReportPreviewRow(key: $0.key, value: $0.value) }
        guard !rows.isEmpty else { return }
        sections.append(DiagnosticReportPreviewSection(title: title, rows: rows))
    }
}

public final class DiagnosticEventStore: @unchecked Sendable {
    public static let shared = DiagnosticEventStore(persistenceURL: defaultPersistenceURL())

    private let limit: Int
    private let persistenceURL: URL?
    private let queue = DispatchQueue(label: "Voily.DiagnosticEventStore")
    private var events: [DiagnosticEvent]
    private var eventSinks: [any DiagnosticEventSink] = []

    public init(limit: Int = 200, persistenceURL: URL? = nil) {
        self.limit = max(1, limit)
        self.persistenceURL = persistenceURL
        self.events = Self.loadEvents(from: persistenceURL, limit: self.limit)
    }

    public func record(_ event: DiagnosticEvent) {
        let sinks = queue.sync {
            events.append(event)
            trimEvents()
            persistEvents()
            return eventSinks
        }

        for sink in sinks {
            sink.recordDiagnosticEvent(event)
        }
    }

    public func record(
        severity: DiagnosticEventSeverity = .info,
        category: String,
        message: String,
        metadata: [String: String] = [:],
        timestamp: Date = Date()
    ) {
        record(
            DiagnosticEvent(
                timestamp: timestamp,
                severity: severity,
                category: category,
                message: message,
                metadata: metadata
            )
        )
    }

    public func recentEvents() -> [DiagnosticEvent] {
        queue.sync { events }
    }

    public func setEventSinks(_ sinks: [any DiagnosticEventSink]) {
        queue.sync {
            eventSinks = sinks
        }
    }

    public func removeAll() {
        queue.sync {
            events.removeAll()
            persistEvents()
        }
    }

    private func trimEvents() {
        if events.count > limit {
            events.removeFirst(events.count - limit)
        }
    }

    private func persistEvents() {
        guard let persistenceURL else { return }

        do {
            try FileManager.default.createDirectory(
                at: persistenceURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(events)
            try data.write(to: persistenceURL, options: [.atomic])
        } catch {
            debugLog("DiagnosticEventStore.persistEvents failed: \(error.localizedDescription)")
        }
    }

    private static func loadEvents(from persistenceURL: URL?, limit: Int) -> [DiagnosticEvent] {
        guard let persistenceURL,
              let data = try? Data(contentsOf: persistenceURL)
        else {
            return []
        }

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let decodedEvents = try? decoder.decode([DiagnosticEvent].self, from: data) else {
            return []
        }

        return Array(decodedEvents.suffix(limit))
    }

    private static func defaultPersistenceURL() -> URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)
            .first?
            .appendingPathComponent("Voily", isDirectory: true)
            .appendingPathComponent("Diagnostics", isDirectory: true)
            .appendingPathComponent("diagnostic-events.json")
    }
}

public enum DiagnosticReportFormatter {
    public static func markdown(for context: DiagnosticReportContext) -> String {
        var lines: [String] = [
            "## 问题描述",
            "",
            "<!-- 请描述你遇到的问题。不要粘贴 API Key、剪贴板内容、音频或转写原文。 -->",
            "",
            "## 期望行为",
            "",
            "<!-- 请描述你原本预期 Voily 做什么。 -->",
            "",
            "## 复现步骤",
            "",
            "1. ",
            "2. ",
            "3. ",
            "",
            "## 环境信息",
            "",
            "- Generated At: \(DiagnosticReportSanitizer.formatTimestamp(context.generatedAt))",
        ]

        appendSection(title: "App", values: context.app, to: &lines)
        appendSection(title: "System", values: context.system, to: &lines)
        appendSection(title: "Permissions", values: context.permissions, to: &lines)
        appendSection(title: "Settings", values: context.settings, to: &lines)
        appendSection(title: "Microphone", values: context.microphone, to: &lines)

        lines.append("")
        lines.append("## 最近诊断事件")
        lines.append("")

        let sanitizedEvents = context.recentEvents.compactMap(DiagnosticReportSanitizer.markdownEventLine)
        if sanitizedEvents.isEmpty {
            lines.append("- 暂无可导出的诊断事件。")
        } else {
            lines.append(contentsOf: sanitizedEvents)
        }

        return lines.joined(separator: "\n")
    }

    private static func appendSection(title: String, values: [String: String], to lines: inout [String]) {
        let visibleEntries = DiagnosticReportSanitizer.sanitizedEntries(from: values)
        guard !visibleEntries.isEmpty else { return }

        lines.append("")
        lines.append("### \(title)")
        lines.append("")
        for (key, value) in visibleEntries {
            lines.append("- \(key): \(value)")
        }
    }
}

public enum DiagnosticOnlineTelemetryMapper {
    private static let allowedCategories = Set([
        "AppLifecycle",
        "Permissions",
        "TriggerKey",
        "AudioCapture",
        "ASR",
        "TextInjection",
        "Feedback",
    ])

    private static let allowedMetadataKeys = Set([
        "bufferCount",
        "channelCount",
        "errorType",
        "frameLength",
        "granted",
        "levelBucket",
        "mode",
        "provider",
        "reason",
        "result",
        "sampleRate",
        "source",
        "status",
        "trusted",
    ])

    public static func signal(for event: DiagnosticEvent) -> DiagnosticOnlineTelemetrySignal? {
        guard allowedCategories.contains(event.category),
              let sanitizedCategory = DiagnosticReportSanitizer.sanitizedValue(event.category),
              let sanitizedMessage = DiagnosticReportSanitizer.sanitizedValue(event.message),
              let categoryComponent = signalComponent(sanitizedCategory),
              let messageComponent = signalComponent(sanitizedMessage)
        else {
            return nil
        }

        var parameters: [String: String] = [
            "category": sanitizedCategory,
            "message": sanitizedMessage,
            "severity": event.severity.rawValue,
        ]

        for entry in DiagnosticReportSanitizer.sanitizedEntries(from: event.metadata) where allowedMetadataKeys.contains(entry.key) {
            parameters[entry.key] = entry.value
        }

        return DiagnosticOnlineTelemetrySignal(
            name: "voily.\(categoryComponent).\(messageComponent)",
            parameters: parameters
        )
    }

    private static func signalComponent(_ value: String) -> String? {
        var output = ""
        var previousWasSeparator = false
        var previousWasLowercaseOrDigit = false

        for scalar in value.unicodeScalars {
            if CharacterSet.uppercaseLetters.contains(scalar) {
                if previousWasLowercaseOrDigit, !previousWasSeparator {
                    output.append("_")
                }
                output.append(String(scalar).lowercased())
                previousWasSeparator = false
                previousWasLowercaseOrDigit = true
            } else if CharacterSet.lowercaseLetters.contains(scalar) || CharacterSet.decimalDigits.contains(scalar) {
                output.append(String(scalar).lowercased())
                previousWasSeparator = false
                previousWasLowercaseOrDigit = true
            } else if !previousWasSeparator {
                output.append("_")
                previousWasSeparator = true
                previousWasLowercaseOrDigit = false
            }
        }

        let normalized = output.trimmingCharacters(in: CharacterSet(charactersIn: "_"))
        return normalized.isEmpty ? nil : normalized
    }
}

private enum DiagnosticReportSanitizer {
    static func eventSummary(_ event: DiagnosticEvent) -> String? {
        guard let category = sanitizedValue(event.category),
              let message = sanitizedValue(event.message)
        else {
            return nil
        }

        let metadata = sanitizedEntries(from: event.metadata)
            .map { "\($0.key)=\($0.value)" }
            .joined(separator: ", ")
        let metadataSuffix = metadata.isEmpty ? "" : " (\(metadata))"
        return "\(formatTimestamp(event.timestamp)) [\(event.severity.rawValue)] \(category): \(message)\(metadataSuffix)"
    }

    static func markdownEventLine(_ event: DiagnosticEvent) -> String? {
        eventSummary(event).map { "- \($0)" }
    }

    static func sanitizedEntries(from values: [String: String]) -> [(key: String, value: String)] {
        values
            .compactMap { key, value -> (String, String)? in
                guard !isSensitiveKey(key),
                      let sanitizedKey = sanitizedValue(key),
                      let sanitizedValue = sanitizedValue(value)
                else {
                    return nil
                }
                return (sanitizedKey, sanitizedValue)
            }
            .sorted { $0.0.localizedStandardCompare($1.0) == .orderedAscending }
    }

    static func sanitizedValue(_ value: String) -> String? {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let lowercased = trimmed.lowercased()
        let sensitiveFragments = [
            "authorization:",
            "bearer ",
            "sk-",
            "/users/",
            "\\users\\",
        ]
        guard !sensitiveFragments.contains(where: lowercased.contains) else {
            return nil
        }

        return trimmed
    }

    private static func isSensitiveKey(_ key: String) -> Bool {
        let normalized = key.lowercased()
        let sensitiveFragments = [
            "api key",
            "apikey",
            "audio",
            "authorization",
            "auth",
            "clipboard",
            "credential",
            "device uid",
            "home",
            "path",
            "password",
            "secret",
            "serial",
            "token",
            "transcript",
            "uid",
        ]
        return sensitiveFragments.contains(where: normalized.contains)
    }

    static func formatTimestamp(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.string(from: date)
    }
}

public struct DiagnosticIssueDraft: Equatable, Sendable {
    public let title: String
    public let body: String
    public let labels: [String]

    public init(title: String, body: String, labels: [String] = []) {
        self.title = title
        self.body = body
        self.labels = labels
    }
}

public enum DiagnosticIssueURLBuilder {
    public static func issueURL(repositoryURL: URL, draft: DiagnosticIssueDraft) -> URL? {
        guard repositoryURL.scheme == "https",
              repositoryURL.host == "github.com"
        else {
            return nil
        }

        var components = URLComponents(url: repositoryURL, resolvingAgainstBaseURL: false)
        let repositoryPath = repositoryURL.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard !repositoryPath.isEmpty else { return nil }

        components?.path = "/\(repositoryPath)/issues/new"
        components?.queryItems = [
            URLQueryItem(name: "title", value: draft.title),
            URLQueryItem(name: "body", value: draft.body),
        ]

        if !draft.labels.isEmpty {
            components?.queryItems?.append(URLQueryItem(name: "labels", value: draft.labels.joined(separator: ",")))
        }

        return components?.url
    }
}

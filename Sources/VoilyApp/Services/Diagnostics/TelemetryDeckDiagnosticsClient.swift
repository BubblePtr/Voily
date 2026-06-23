import Foundation
import TelemetryDeck
import VoilyCore

enum VoilyTelemetryConfiguration {
    static let appID = "EAB49810-7A83-4CB4-A6E6-878B5C5A266F"
}

protocol TelemetryDeckSignalTransport: Sendable {
    func initialize(appID: String)
    func signal(_ name: String, parameters: [String: String])
}

struct LiveTelemetryDeckSignalTransport: TelemetryDeckSignalTransport {
    func initialize(appID: String) {
        TelemetryDeck.initialize(config: TelemetryDeck.Config(appID: appID))
    }

    func signal(_ name: String, parameters: [String: String]) {
        TelemetryDeck.signal(name, parameters: parameters)
    }
}

final class TelemetryDeckDiagnosticsClient: DiagnosticEventSink, @unchecked Sendable {
    private let appID: String
    private let transport: any TelemetryDeckSignalTransport
    private let lock = NSLock()
    private var hasInitialized = false
    private var isEnabled = false

    init(
        appID: String = VoilyTelemetryConfiguration.appID,
        transport: any TelemetryDeckSignalTransport = LiveTelemetryDeckSignalTransport()
    ) {
        self.appID = appID
        self.transport = transport
    }

    func configure(isEnabled: Bool) {
        let shouldInitialize: Bool
        lock.lock()
        self.isEnabled = isEnabled
        shouldInitialize = isEnabled && !hasInitialized
        if shouldInitialize {
            hasInitialized = true
        }
        lock.unlock()

        guard shouldInitialize else { return }

        transport.initialize(appID: appID)
    }

    func recordDiagnosticEvent(_ event: DiagnosticEvent) {
        lock.lock()
        let shouldSend = isEnabled
        lock.unlock()

        guard shouldSend,
              let signal = DiagnosticOnlineTelemetryMapper.signal(for: event)
        else {
            return
        }

        transport.signal(signal.name, parameters: signal.parameters)
    }
}

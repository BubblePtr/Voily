import AVFoundation
import CoreAudio
import VoilyCore

struct AudioInputDevice: Identifiable, Equatable, Sendable {
    enum Transport: Equatable, Sendable {
        case usb
        case builtIn
        case bluetooth
        case other

        var automaticSelectionPriority: Int {
            switch self {
            case .usb:
                return 0
            case .builtIn:
                return 1
            case .bluetooth:
                return 2
            case .other:
                return 3
            }
        }
    }

    let uid: String
    let name: String
    let isDefault: Bool
    let transport: Transport

    var id: String { uid }
}

struct AudioInputDeviceCatalog {
    func availableInputDevices() -> [AudioInputDevice] {
        let defaultDeviceID = defaultInputDeviceID()

        return allInputDeviceIDs().compactMap { deviceID in
            guard let uid = stringProperty(
                for: deviceID,
                selector: kAudioDevicePropertyDeviceUID,
                scope: kAudioObjectPropertyScopeGlobal
            ) else {
                return nil
            }

            let rawName = stringProperty(
                for: deviceID,
                selector: kAudioObjectPropertyName,
                scope: kAudioObjectPropertyScopeGlobal
            )
            let manufacturer = stringProperty(
                for: deviceID,
                selector: kAudioObjectPropertyManufacturer,
                scope: kAudioObjectPropertyScopeGlobal
            )
            let modelName = stringProperty(
                for: deviceID,
                selector: kAudioObjectPropertyModelName,
                scope: kAudioObjectPropertyScopeGlobal
            )
            let modelUID = stringProperty(
                for: deviceID,
                selector: kAudioDevicePropertyModelUID,
                scope: kAudioObjectPropertyScopeGlobal
            )
            let transportType = transportType(for: deviceID)

            return AudioInputDevice(
                uid: uid,
                name: Self.makeDisplayName(
                    rawName: rawName,
                    manufacturer: manufacturer,
                    modelName: modelName,
                    modelUID: modelUID,
                    fallbackUID: uid
                ),
                isDefault: deviceID == defaultDeviceID,
                transport: Self.transport(from: transportType)
            )
        }
        .sorted(by: sortDevices)
    }

    func deviceID(forUID uid: String) -> AudioDeviceID? {
        allInputDeviceIDs().first {
            stringProperty(
                for: $0,
                selector: kAudioDevicePropertyDeviceUID,
                scope: kAudioObjectPropertyScopeGlobal
            ) == uid
        }
    }

    func defaultInputDeviceID() -> AudioDeviceID? {
        property(
            objectID: AudioObjectID(kAudioObjectSystemObject),
            selector: kAudioHardwarePropertyDefaultInputDevice,
            scope: kAudioObjectPropertyScopeGlobal
        )
    }

    func automaticallySelectedInputDevice(from devices: [AudioInputDevice]? = nil) -> AudioInputDevice? {
        let candidates = devices ?? availableInputDevices()
        return candidates.min(by: automaticSelectionSort)
    }

    private func allInputDeviceIDs() -> [AudioDeviceID] {
        let systemObjectID = AudioObjectID(kAudioObjectSystemObject)
        guard
            var devices = deviceIDsProperty(
                objectID: systemObjectID,
                selector: kAudioHardwarePropertyDevices,
                scope: kAudioObjectPropertyScopeGlobal
            )
        else {
            return []
        }

        devices.removeAll { inputChannelCount(for: $0) == 0 }
        return devices
    }

    private func inputChannelCount(for deviceID: AudioDeviceID) -> Int {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyStreamConfiguration,
            mScope: kAudioDevicePropertyScopeInput,
            mElement: kAudioObjectPropertyElementMain
        )
        var dataSize: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(deviceID, &address, 0, nil, &dataSize) == noErr else {
            return 0
        }

        let bufferListPointer = UnsafeMutableRawPointer.allocate(
            byteCount: Int(dataSize),
            alignment: MemoryLayout<AudioBufferList>.alignment
        )
        defer { bufferListPointer.deallocate() }

        guard AudioObjectGetPropertyData(deviceID, &address, 0, nil, &dataSize, bufferListPointer) == noErr else {
            return 0
        }

        let audioBufferList = bufferListPointer.assumingMemoryBound(to: AudioBufferList.self)
        let buffers = UnsafeMutableAudioBufferListPointer(audioBufferList)
        return buffers.reduce(0) { partialResult, buffer in
            partialResult + Int(buffer.mNumberChannels)
        }
    }

    private func transportType(for deviceID: AudioDeviceID) -> UInt32? {
        property(
            objectID: deviceID,
            selector: kAudioDevicePropertyTransportType,
            scope: kAudioObjectPropertyScopeGlobal
        )
    }

    private func stringProperty(
        for objectID: AudioObjectID,
        selector: AudioObjectPropertySelector,
        scope: AudioObjectPropertyScope
    ) -> String? {
        var address = AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: scope,
            mElement: kAudioObjectPropertyElementMain
        )
        var value: Unmanaged<CFString>?
        var dataSize = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)

        guard AudioObjectGetPropertyData(objectID, &address, 0, nil, &dataSize, &value) == noErr else {
            return nil
        }

        return value?.takeUnretainedValue() as String?
    }

    private func property<Value>(
        objectID: AudioObjectID,
        selector: AudioObjectPropertySelector,
        scope: AudioObjectPropertyScope
    ) -> Value? {
        var address = AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: scope,
            mElement: kAudioObjectPropertyElementMain
        )
        var dataSize = UInt32(MemoryLayout<Value>.size)
        let valuePointer = UnsafeMutableRawPointer.allocate(
            byteCount: MemoryLayout<Value>.size,
            alignment: MemoryLayout<Value>.alignment
        )
        defer { valuePointer.deallocate() }

        guard AudioObjectGetPropertyData(objectID, &address, 0, nil, &dataSize, valuePointer) == noErr else {
            return nil
        }

        return valuePointer.load(as: Value.self)
    }

    private func deviceIDsProperty(
        objectID: AudioObjectID,
        selector: AudioObjectPropertySelector,
        scope: AudioObjectPropertyScope
    ) -> [AudioDeviceID]? {
        var address = AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: scope,
            mElement: kAudioObjectPropertyElementMain
        )
        var dataSize: UInt32 = 0

        guard AudioObjectGetPropertyDataSize(objectID, &address, 0, nil, &dataSize) == noErr else {
            return nil
        }

        let count = Int(dataSize) / MemoryLayout<AudioDeviceID>.stride
        var values = Array(repeating: AudioDeviceID(0), count: count)

        guard AudioObjectGetPropertyData(objectID, &address, 0, nil, &dataSize, &values) == noErr else {
            return nil
        }

        return values
    }

    private func sortDevices(_ lhs: AudioInputDevice, _ rhs: AudioInputDevice) -> Bool {
        if lhs.transport.automaticSelectionPriority != rhs.transport.automaticSelectionPriority {
            return lhs.transport.automaticSelectionPriority < rhs.transport.automaticSelectionPriority
        }
        if lhs.isDefault != rhs.isDefault {
            return lhs.isDefault
        }
        return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
    }

    private func automaticSelectionSort(_ lhs: AudioInputDevice, _ rhs: AudioInputDevice) -> Bool {
        if lhs.transport.automaticSelectionPriority != rhs.transport.automaticSelectionPriority {
            return lhs.transport.automaticSelectionPriority < rhs.transport.automaticSelectionPriority
        }
        if lhs.isDefault != rhs.isDefault {
            return lhs.isDefault
        }
        return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
    }

    private static func transport(from rawValue: UInt32?) -> AudioInputDevice.Transport {
        switch rawValue {
        case kAudioDeviceTransportTypeUSB:
            return .usb
        case kAudioDeviceTransportTypeBuiltIn:
            return .builtIn
        case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE:
            return .bluetooth
        default:
            return .other
        }
    }

    static func makeDisplayName(
        rawName: String?,
        manufacturer: String?,
        modelName: String?,
        modelUID: String?,
        fallbackUID: String
    ) -> String {
        let manufacturer = normalizeManufacturer(manufacturer)
        let rawName = normalizeComponent(rawName)
        let modelName = normalizeComponent(modelName)
        let modelUID = normalizeComponent(modelUID)

        if let rawName, !isGenericDeviceName(rawName) {
            return rawName
        }

        let base = modelName ?? modelUID ?? rawName ?? fallbackUID

        guard let manufacturer, !manufacturer.isEmpty else {
            return base
        }

        if base.localizedCaseInsensitiveContains(manufacturer) {
            return base
        }

        if manufacturer == "Apple" {
            return base
        }

        return "\(manufacturer) \(base)"
    }

    private static func normalizeManufacturer(_ value: String?) -> String? {
        guard let normalized = normalizeComponent(value) else {
            return nil
        }

        let suffixes = [" Inc.", " Inc", ", Inc.", ", Inc", " Corporation", " Corp."]
        for suffix in suffixes where normalized.hasSuffix(suffix) {
            return String(normalized.dropLast(suffix.count))
        }
        return normalized
    }

    private static func normalizeComponent(_ value: String?) -> String? {
        guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return nil
        }
        if trimmed == "-" || trimmed == "?" {
            return nil
        }
        return trimmed
    }

    private static func isGenericDeviceName(_ value: String) -> Bool {
        let normalized = value.lowercased()
        let genericNames = [
            "usb audio device",
            "usb microphone",
            "microphone",
            "external microphone",
            "wireless microphone",
            "bluetooth microphone",
        ]
        return genericNames.contains(normalized)
    }
}

final class AudioInputDeviceMonitor {
    private let systemObjectID = AudioObjectID(kAudioObjectSystemObject)
    private let queue = DispatchQueue(label: "Voily.AudioInputDeviceMonitor")
    private let selectors: [AudioObjectPropertySelector] = [
        kAudioHardwarePropertyDevices,
        kAudioHardwarePropertyDefaultInputDevice,
    ]

    private var listenerBlocks: [AudioObjectPropertySelector: AudioObjectPropertyListenerBlock] = [:]
    private var isMonitoring = false

    func start(onChange: @escaping @MainActor () -> Void) {
        stop()

        for selector in selectors {
            var address = AudioObjectPropertyAddress(
                mSelector: selector,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            let block: AudioObjectPropertyListenerBlock = { _, _ in
                Task { @MainActor in
                    onChange()
                }
            }
            let status = AudioObjectAddPropertyListenerBlock(systemObjectID, &address, queue, block)
            guard status == noErr else {
                debugLog("Audio input monitor add listener failed selector=\(selector) status=\(status)")
                continue
            }
            listenerBlocks[selector] = block
        }

        isMonitoring = !listenerBlocks.isEmpty
    }

    func stop() {
        guard isMonitoring else { return }

        for selector in selectors {
            guard let block = listenerBlocks[selector] else { continue }
            var address = AudioObjectPropertyAddress(
                mSelector: selector,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            let status = AudioObjectRemovePropertyListenerBlock(systemObjectID, &address, queue, block)
            if status != noErr {
                debugLog("Audio input monitor remove listener failed selector=\(selector) status=\(status)")
            }
        }

        listenerBlocks.removeAll()
        isMonitoring = false
    }

    deinit {
        stop()
    }
}

extension AudioInputDeviceCatalog {
    func configureInputDevice(for inputNode: AVAudioInputNode, preferredUID: String?) {
        if let preferredUID, !preferredUID.isEmpty {
            if let preferredDeviceID = deviceID(forUID: preferredUID) {
                do {
                    try inputNode.auAudioUnit.setDeviceID(preferredDeviceID)
                    return
                } catch {
                    debugLog("Preferred microphone selection failed uid=\(preferredUID) error=\(error.localizedDescription)")
                }
            } else {
                debugLog("Preferred microphone unavailable uid=\(preferredUID) fallback=true")
            }
        }

        if let automaticDevice = automaticallySelectedInputDevice(),
           let automaticDeviceID = deviceID(forUID: automaticDevice.uid) {
            do {
                try inputNode.auAudioUnit.setDeviceID(automaticDeviceID)
                debugLog("Automatic microphone selected uid=\(automaticDevice.uid) name=\(automaticDevice.name)")
                return
            } catch {
                debugLog("Automatic microphone selection failed uid=\(automaticDevice.uid) error=\(error.localizedDescription)")
            }
        }

        guard let defaultDeviceID = defaultInputDeviceID() else {
            debugLog("Automatic microphone fallback unavailable")
            return
        }

        do {
            try inputNode.auAudioUnit.setDeviceID(defaultDeviceID)
            debugLog("Automatic microphone fallback chose system default")
        } catch {
            debugLog("Default microphone selection failed error=\(error.localizedDescription)")
        }
    }
}

enum AudioLevelMeter {
    static func normalizedRMS(buffer: AVAudioPCMBuffer) -> Float {
        guard let channelData = buffer.floatChannelData else { return 0 }

        let channel = channelData[0]
        let frameCount = Int(buffer.frameLength)
        guard frameCount > 0 else { return 0 }

        var sum: Float = 0
        for index in 0 ..< frameCount {
            let value = channel[index]
            sum += value * value
        }

        let rms = sqrt(sum / Float(frameCount))
        return min(max(rms * 10, 0), 1)
    }
}

struct AudioCaptureDiagnosticsContext: Equatable {
    let mode: String
    let provider: String

    var metadata: [String: String] {
        [
            "mode": mode,
            "provider": provider,
        ]
    }
}

struct AudioCaptureFormatSummary: Equatable {
    let sampleRate: Double
    let channelCount: Int

    var metadata: [String: String] {
        [
            "channelCount": "\(channelCount)",
            "sampleRate": Self.format(sampleRate),
        ]
    }

    private static func format(_ value: Double) -> String {
        let rounded = value.rounded()
        if abs(value - rounded) < 0.001 {
            return "\(Int(rounded))"
        }
        return String(format: "%.1f", value)
    }
}

struct AudioCaptureBufferSummary: Equatable {
    let frameLength: Int
    let level: Float
}

struct AudioCaptureDiagnosticsTracker {
    private let audibleLevelThreshold: Float
    private var bufferCount = 0
    private var maxLevel: Float = 0
    private var didReportFirstBuffer = false
    private var didReportAudibleLevel = false
    private var didReportFirstPartial = false

    init(audibleLevelThreshold: Float = 0.06) {
        self.audibleLevelThreshold = audibleLevelThreshold
    }

    mutating func reset() {
        bufferCount = 0
        maxLevel = 0
        didReportFirstBuffer = false
        didReportAudibleLevel = false
        didReportFirstPartial = false
    }

    func recordingStarted(
        format: AudioCaptureFormatSummary,
        context: AudioCaptureDiagnosticsContext
    ) -> DiagnosticEvent {
        makeEvent(
            category: "AudioCapture",
            message: "audio_engine_started",
            metadata: context.metadata.merging(format.metadata) { _, new in new }
        )
    }

    mutating func observeAudioBuffer(
        _ buffer: AudioCaptureBufferSummary,
        context: AudioCaptureDiagnosticsContext
    ) -> [DiagnosticEvent] {
        bufferCount += 1
        maxLevel = max(maxLevel, buffer.level)

        var events: [DiagnosticEvent] = []
        if !didReportFirstBuffer {
            didReportFirstBuffer = true
            events.append(
                makeEvent(
                    category: "AudioCapture",
                    message: "first_audio_buffer",
                    metadata: context.metadata.merging([
                        "frameLength": "\(buffer.frameLength)",
                        "levelBucket": Self.levelBucket(buffer.level),
                    ]) { _, new in new }
                )
            )
        }

        if !didReportAudibleLevel, maxLevel >= audibleLevelThreshold {
            didReportAudibleLevel = true
            events.append(
                makeEvent(
                    category: "AudioCapture",
                    message: "input_level_observed",
                    metadata: context.metadata.merging([
                        "bufferCount": "\(bufferCount)",
                        "levelBucket": Self.levelBucket(maxLevel),
                    ]) { _, new in new }
                )
            )
        }

        return events
    }

    mutating func observePartialResult(context: AudioCaptureDiagnosticsContext) -> DiagnosticEvent? {
        guard !didReportFirstPartial else { return nil }
        didReportFirstPartial = true
        return makeEvent(
            category: "ASR",
            message: "first_partial_received",
            metadata: context.metadata
        )
    }

    func finish(context: AudioCaptureDiagnosticsContext) -> DiagnosticEvent? {
        guard bufferCount == 0 || maxLevel < audibleLevelThreshold else { return nil }
        return makeEvent(
            severity: .warning,
            category: "AudioCapture",
            message: "input_level_silent",
            metadata: context.metadata.merging([
                "bufferCount": "\(bufferCount)",
                "levelBucket": Self.levelBucket(maxLevel),
                "reason": bufferCount == 0 ? "noBuffers" : "belowThreshold",
            ]) { _, new in new }
        )
    }

    private func makeEvent(
        severity: DiagnosticEventSeverity = .info,
        category: String,
        message: String,
        metadata: [String: String]
    ) -> DiagnosticEvent {
        DiagnosticEvent(
            severity: severity,
            category: category,
            message: message,
            metadata: metadata
        )
    }

    private static func levelBucket(_ level: Float) -> String {
        switch max(level, 0) {
        case ..<0.01:
            return "silent"
        case ..<0.03:
            return "veryLow"
        case ..<0.06:
            return "low"
        case ..<0.20:
            return "audible"
        case ..<0.50:
            return "loud"
        default:
            return "clipped"
        }
    }
}

final class MicrophoneLevelProbe: @unchecked Sendable {
    enum MicrophoneLevelProbeError: Error {
        case unavailableInput
    }

    private let engine = AVAudioEngine()
    private let deviceCatalog = AudioInputDeviceCatalog()
    private(set) var isRunning = false

    func start(inputDeviceUID: String?, onLevel: @escaping (Float) -> Void) throws {
        guard !isRunning else { return }

        let inputNode = engine.inputNode
        deviceCatalog.configureInputDevice(for: inputNode, preferredUID: inputDeviceUID)
        let format = inputNode.inputFormat(forBus: 0)
        guard format.sampleRate > 0 else {
            throw MicrophoneLevelProbeError.unavailableInput
        }

        inputNode.removeTap(onBus: 0)
        inputNode.installTap(onBus: 0, bufferSize: 2048, format: format) { buffer, _ in
            onLevel(AudioLevelMeter.normalizedRMS(buffer: buffer))
        }

        engine.prepare()
        do {
            try engine.start()
            isRunning = true
            debugLog("Microphone level probe started")
        } catch {
            inputNode.removeTap(onBus: 0)
            throw error
        }
    }

    func stop() {
        guard isRunning else { return }
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        isRunning = false
        debugLog("Microphone level probe stopped")
    }
}

final class AudioCaptureService {
    enum AudioCaptureError: Error {
        case unavailableInput
    }

    private let engine = AVAudioEngine()
    private let deviceCatalog = AudioInputDeviceCatalog()
    private var isRunning = false
    private var activeFormatSummary: AudioCaptureFormatSummary?

    func start(
        inputDeviceUID: String?,
        onBuffer: @escaping (AVAudioPCMBuffer) -> Void,
        onLevel: @escaping (AudioCaptureBufferSummary) -> Void
    ) throws -> AudioCaptureFormatSummary {
        if isRunning, let activeFormatSummary {
            return activeFormatSummary
        }

        let inputNode = engine.inputNode
        deviceCatalog.configureInputDevice(for: inputNode, preferredUID: inputDeviceUID)
        let format = inputNode.inputFormat(forBus: 0)
        guard format.sampleRate > 0 else {
            throw AudioCaptureError.unavailableInput
        }
        let formatSummary = AudioCaptureFormatSummary(
            sampleRate: format.sampleRate,
            channelCount: Int(format.channelCount)
        )

        inputNode.removeTap(onBus: 0)
        inputNode.installTap(onBus: 0, bufferSize: 2048, format: format) { buffer, _ in
            onBuffer(buffer)

            let rms = AudioLevelMeter.normalizedRMS(buffer: buffer)
            onLevel(AudioCaptureBufferSummary(frameLength: Int(buffer.frameLength), level: rms))
        }

        engine.prepare()
        do {
            try engine.start()
        } catch {
            inputNode.removeTap(onBus: 0)
            throw error
        }
        isRunning = true
        activeFormatSummary = formatSummary
        return formatSummary
    }

    func stop() {
        guard isRunning else { return }
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        isRunning = false
        activeFormatSummary = nil
    }
}

import XCTest
import AVFoundation
@testable import Voily
@testable import VoilyCore

final class AudioSupportTests: XCTestCase {
    func testAudioPCMConverterProducesPCM16MonoData() throws {
        let format = try XCTUnwrap(
            AVAudioFormat(
                commonFormat: .pcmFormatFloat32,
                sampleRate: 16_000,
                channels: 1,
                interleaved: false
            )
        )
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 4))
        buffer.frameLength = 4
        let samples: [Float] = [0.25, -0.25, 0.5, -0.5]
        for (index, sample) in samples.enumerated() {
            buffer.floatChannelData?[0][index] = sample
        }

        let data = try AudioPCMConverter.pcm16MonoData(from: buffer, targetSampleRate: 16_000)

        XCTAssertEqual(data.count, 8)
        XCTAssertEqual(Array(data), [255, 31, 0, 224, 255, 63, 0, 192])
    }

    func testAudioLevelMeterNormalizesFloatBufferRMS() throws {
        let format = try XCTUnwrap(
            AVAudioFormat(
                commonFormat: .pcmFormatFloat32,
                sampleRate: 16_000,
                channels: 1,
                interleaved: false
            )
        )
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 4))
        buffer.frameLength = 4
        let samples: [Float] = [0.025, -0.025, 0.025, -0.025]
        for (index, sample) in samples.enumerated() {
            buffer.floatChannelData?[0][index] = sample
        }

        let level = AudioLevelMeter.normalizedRMS(buffer: buffer)

        XCTAssertEqual(level, 0.25, accuracy: 0.000001)
    }

    func testMicrophoneLevelProbeStartsIdle() {
        let probe = MicrophoneLevelProbe()

        XCTAssertFalse(probe.isRunning)
    }

    func testAutomaticMicrophoneSelectionPrefersUSBThenBuiltInThenBluetooth() {
        let catalog = AudioInputDeviceCatalog()
        let devices = [
            AudioInputDevice(uid: "bluetooth", name: "AirPods Pro", isDefault: true, transport: .bluetooth),
            AudioInputDevice(uid: "builtin", name: "MacBook Pro Microphone", isDefault: false, transport: .builtIn),
            AudioInputDevice(uid: "usb", name: "Shure MV7", isDefault: false, transport: .usb),
        ]

        XCTAssertEqual(catalog.automaticallySelectedInputDevice(from: devices)?.uid, "usb")
        XCTAssertEqual(catalog.automaticallySelectedInputDevice(from: Array(devices.dropLast()))?.uid, "builtin")
        XCTAssertEqual(catalog.automaticallySelectedInputDevice(from: [devices[0]])?.uid, "bluetooth")
    }

    func testDisplayNamePrefersExistingReadableShortName() {
        XCTAssertEqual(
            AudioInputDeviceCatalog.makeDisplayName(
                rawName: "DJI Mic Mini",
                manufacturer: "SZ DJI Technology Co., Ltd.",
                modelName: "Wireless Microphone Transmitter",
                modelUID: "DJI Mic Mini Transmitter",
                fallbackUID: "dji-mic"
            ),
            "DJI Mic Mini"
        )
    }

    func testAudioCaptureDiagnosticsReportsSilentSessionWithoutRawAudio() {
        var tracker = AudioCaptureDiagnosticsTracker()
        let context = AudioCaptureDiagnosticsContext(mode: "dictation", provider: "senseVoice")

        let started = tracker.recordingStarted(
            format: AudioCaptureFormatSummary(sampleRate: 16_000, channelCount: 1),
            context: context
        )
        let bufferEvents = tracker.observeAudioBuffer(
            AudioCaptureBufferSummary(frameLength: 2048, level: 0.002),
            context: context
        )
        let finished = tracker.finish(context: context)

        XCTAssertEqual(started.category, "AudioCapture")
        XCTAssertEqual(started.message, "audio_engine_started")
        XCTAssertEqual(started.metadata["sampleRate"], "16000")
        XCTAssertEqual(started.metadata["channelCount"], "1")
        XCTAssertEqual(bufferEvents.map(\.message), ["first_audio_buffer"])
        XCTAssertEqual(finished?.severity, .warning)
        XCTAssertEqual(finished?.category, "AudioCapture")
        XCTAssertEqual(finished?.message, "input_level_silent")
        XCTAssertEqual(finished?.metadata["reason"], "belowThreshold")
        XCTAssertEqual(finished?.metadata["bufferCount"], "1")
        XCTAssertEqual(finished?.metadata["levelBucket"], "silent")
        XCTAssertNil(finished?.metadata["audio"])
        XCTAssertNil(finished?.metadata["transcript"])
    }

    func testAudioCaptureDiagnosticsReportsAudibleLevelOnce() {
        var tracker = AudioCaptureDiagnosticsTracker()
        let context = AudioCaptureDiagnosticsContext(mode: "dictation", provider: "qwenASR")

        let firstEvents = tracker.observeAudioBuffer(
            AudioCaptureBufferSummary(frameLength: 2048, level: 0.08),
            context: context
        )
        let secondEvents = tracker.observeAudioBuffer(
            AudioCaptureBufferSummary(frameLength: 2048, level: 0.12),
            context: context
        )

        XCTAssertEqual(firstEvents.map(\.message), ["first_audio_buffer", "input_level_observed"])
        XCTAssertTrue(secondEvents.isEmpty)
        XCTAssertNil(tracker.finish(context: context))
    }

    func testAudioCaptureDiagnosticsReportsFirstPartialOnceWithoutText() {
        var tracker = AudioCaptureDiagnosticsTracker()
        let context = AudioCaptureDiagnosticsContext(mode: "dictation", provider: "doubao")

        let first = tracker.observePartialResult(context: context)
        let second = tracker.observePartialResult(context: context)

        XCTAssertEqual(first?.category, "ASR")
        XCTAssertEqual(first?.message, "first_partial_received")
        XCTAssertEqual(first?.metadata["provider"], "doubao")
        XCTAssertNil(first?.metadata["text"])
        XCTAssertNil(first?.metadata["transcript"])
        XCTAssertNil(second)
    }
}

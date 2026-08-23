import AVFoundation
import AudioToolbox
import CoreAudio
import Foundation

struct AudioDeviceInfo: Identifiable, Equatable {
    let id: AudioDeviceID
    let uid: String
    let name: String
}

enum AudioOutputRuntimeState: Equatable {
    case unconfigured
    case idle
    case running
    case failed
}

enum CoreAudioDeviceCatalog {
    static func outputDevices() -> [AudioDeviceInfo] {
        devices(scope: kAudioDevicePropertyScopeOutput)
    }

    static func inputDevices() -> [AudioDeviceInfo] {
        devices(scope: kAudioDevicePropertyScopeInput)
    }

    /// UID of the current system default input device, or `nil` if none is set.
    /// Read only — the app never changes the system default input.
    static func defaultInputDeviceUID() -> String? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultInputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var deviceID = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            0,
            nil,
            &size,
            &deviceID
        ) == noErr, deviceID != 0 else { return nil }
        return stringProperty(deviceID, selector: kAudioDevicePropertyDeviceUID)
    }

    private static func devices(scope: AudioObjectPropertyScope) -> [AudioDeviceInfo] {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            0,
            nil,
            &size
        ) == noErr else { return [] }

        let count = Int(size) / MemoryLayout<AudioDeviceID>.size
        var deviceIDs = Array(repeating: AudioDeviceID(0), count: count)
        guard AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            0,
            nil,
            &size,
            &deviceIDs
        ) == noErr else { return [] }

        return deviceIDs.compactMap { deviceID in
            guard channelCount(for: deviceID, scope: scope) > 0,
                  let uid = stringProperty(deviceID, selector: kAudioDevicePropertyDeviceUID),
                  let name = stringProperty(deviceID, selector: kAudioObjectPropertyName)
            else { return nil }
            return AudioDeviceInfo(id: deviceID, uid: uid, name: name)
        }
        .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private static func stringProperty(
        _ objectID: AudioObjectID,
        selector: AudioObjectPropertySelector
    ) -> String? {
        var address = AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(
            objectID,
            &address,
            0,
            nil,
            &size,
            &value
        ) == noErr else { return nil }
        return value?.takeUnretainedValue() as String?
    }

    private static func channelCount(
        for deviceID: AudioDeviceID,
        scope: AudioObjectPropertyScope
    ) -> Int {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyStreamConfiguration,
            mScope: scope,
            mElement: kAudioObjectPropertyElementMain
        )
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(deviceID, &address, 0, nil, &size) == noErr,
              size >= UInt32(MemoryLayout<AudioBufferList>.size)
        else { return 0 }

        let raw = UnsafeMutableRawPointer.allocate(
            byteCount: Int(size),
            alignment: MemoryLayout<AudioBufferList>.alignment
        )
        defer { raw.deallocate() }
        guard AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, raw) == noErr else {
            return 0
        }
        let bufferList = UnsafeMutableAudioBufferListPointer(
            raw.assumingMemoryBound(to: AudioBufferList.self)
        )
        return bufferList.reduce(0) { $0 + Int($1.mNumberChannels) }
    }
}

final class VirtualAudioOutput {
    private var engine: AVAudioEngine?
    private var player: AVAudioPlayerNode?
    private var engineConfigurationObserver: NSObjectProtocol?
    private var engineConfigurationGeneration: UInt64 = 0
    private var sessionActive = false
    private let diagnostics: AudioPathDiagnostics
    private let sourceFormat = AVAudioFormat(
        commonFormat: .pcmFormatFloat32,
        sampleRate: 16_000,
        channels: 1,
        interleaved: false
    )!

    private(set) var selectedDevice: AudioDeviceInfo?
    private(set) var status = "未选择语音输出设备"
    private(set) var runtimeState: AudioOutputRuntimeState = .unconfigured
    var onConfigurationChange: (() -> Void)?
    var onRuntimeStateChange: ((AudioOutputRuntimeState) -> Void)?

    init(diagnostics: AudioPathDiagnostics = AudioPathDiagnostics()) {
        self.diagnostics = diagnostics
    }

    /// Current output routing, used by the local-microphone feedback-loop guard.
    /// A paused engine remains configured and can be resumed when the next voice
    /// session begins; idle readiness must not require keeping audio hardware open.
    var currentOutput: (uid: String, isConfigured: Bool) {
        (selectedDevice?.uid ?? "", isConfigured)
    }

    @discardableResult
    func configure(deviceUID: String) -> Bool {
        stop()
        guard !deviceUID.isEmpty else {
            status = "未选择语音输出设备"
            return false
        }
        guard let device = CoreAudioDeviceCatalog.outputDevices().first(where: { $0.uid == deviceUID }) else {
            status = "所选语音输出设备不可用"
            updateRuntimeState(.failed)
            return false
        }

        let engine = AVAudioEngine()
        engine.isAutoShutdownEnabled = true
        let player = AVAudioPlayerNode()
        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: sourceFormat)

        guard let outputUnit = engine.outputNode.audioUnit else {
            status = "无法打开 CoreAudio 输出单元"
            updateRuntimeState(.failed)
            return false
        }
        var deviceID = device.id
        let result = AudioUnitSetProperty(
            outputUnit,
            kAudioOutputUnitProperty_CurrentDevice,
            kAudioUnitScope_Global,
            0,
            &deviceID,
            UInt32(MemoryLayout<AudioDeviceID>.size)
        )
        guard result == noErr else {
            status = "无法选择音频设备（错误 \(result)）"
            updateRuntimeState(.failed)
            return false
        }

        engine.prepare()
        self.engine = engine
        self.player = player
        selectedDevice = device
        observeConfigurationChanges(for: engine)
        status = "语音输出：\(device.name)"
        updateRuntimeState(.idle)
        // Log de-identified: the device name/UID is shown in the UI status
        // above but must never be written to the on-disk log.
        AppLogger.shared.write("AUDIO READY state=paused")
        return true
    }

    private var isConfigured: Bool {
        selectedDevice != nil && engine != nil && player != nil
    }

    var isReadyForTestTone: Bool {
        isConfigured
    }

    /// Starts the configured engine for an explicit voice/test session. The
    /// engine remains prepared while idle, so resume does not need to rediscover
    /// or rebind the selected CoreAudio device.
    @discardableResult
    func start() -> Bool {
        guard let engine, let player, selectedDevice != nil else { return false }
        do {
            if !engine.isRunning {
                try engine.start()
            }
            if !player.isPlaying {
                player.play()
            }
            sessionActive = true
            updateRuntimeState(.running)
            AppLogger.shared.write("AUDIO ENGINE resumed")
            return true
        } catch {
            sessionActive = false
            status = "启动音频输出失败：\(error.localizedDescription)"
            updateRuntimeState(.failed)
            AppLogger.shared.write("AUDIO ERROR start_failed=\(error.localizedDescription)")
            return false
        }
    }

    /// Releases the audio hardware after a completed session while preserving
    /// the selected device and prepared graph for the next `start()`.
    func pause() {
        guard let engine, let player else { return }
        sessionActive = false
        player.stop()
        player.reset()
        if engine.isRunning {
            engine.pause()
        }
        updateRuntimeState(.idle)
        AppLogger.shared.write("AUDIO ENGINE paused")
    }

    /// Releases CoreAudio's prepared hardware resources for an actual system
    /// sleep, while retaining this engine's graph and selected device for the
    /// next voice session. Normal voice-session completion continues to use
    /// `pause()` so it stays on the low-latency hot path.
    func suspendForSystemSleep() {
        sessionActive = false
        player?.stop()
        player?.reset()
        engine?.stop()
        updateRuntimeState(isConfigured ? .idle : .unconfigured)
        AppLogger.shared.write("AUDIO ENGINE suspended_for_system_sleep")
    }

    /// Schedules the test tone and reports actual playback completion via `scheduleBuffer`'s
    /// `.dataPlayedBack` callback rather than a fixed timer. `completion` receives `true` only
    /// when the tone finished sounding; `false` if it was cut short (device torn down, real
    /// voice preempted it, etc.). Returns `false` immediately if scheduling never happened.
    @discardableResult
    func playTestTone(completion: @escaping (Bool) -> Void) -> Bool {
        guard let player,
              let buffer = makeBuffer(samples: TestToneGenerator.samples(sampleRate: sourceFormat.sampleRate)),
              start()
        else { return false }
        player.scheduleBuffer(
            buffer,
            at: nil,
            options: [],
            completionCallbackType: .dataPlayedBack
        ) { callbackType in
            completion(callbackType == .dataPlayedBack)
        }
        return true
    }

    /// Flushes any buffer currently queued on the player node (including an in-flight test
    /// tone) so real RC003 voice audio scheduled right after this call is not delayed behind it.
    func cancelTestTone() {
        flushPlayer()
    }

    private func makeBuffer(samples: [Int16]) -> AVAudioPCMBuffer? {
        guard !samples.isEmpty,
              let buffer = AVAudioPCMBuffer(
                pcmFormat: sourceFormat,
                frameCapacity: AVAudioFrameCount(samples.count)
              ),
              let channel = buffer.floatChannelData?[0]
        else { return nil }

        for index in samples.indices {
            channel[index] = Float(samples[index]) / Float(Int16.max)
        }
        buffer.frameLength = AVAudioFrameCount(samples.count)
        return buffer
    }

    @discardableResult
    func enqueue(
        samples: [Int16],
        diagnosticsSession: AudioPathDiagnostics.Session? = nil
    ) -> Bool {
        guard let player, engine?.isRunning == true, let buffer = makeBuffer(samples: samples) else {
            if let diagnosticsSession {
                diagnostics.recordQueueRejected(for: diagnosticsSession)
            }
            return false
        }
        guard let diagnosticsSession else {
            player.scheduleBuffer(buffer)
            return true
        }
        diagnostics.recordQueueAccepted(samples: samples, for: diagnosticsSession)
        if let watermark = diagnostics.requestPlaybackWatermark(for: diagnosticsSession) {
            player.scheduleBuffer(
                buffer,
                at: nil,
                options: [],
                completionCallbackType: .dataPlayedBack
            ) { [weak self] callbackType in
                guard callbackType == .dataPlayedBack else { return }
                self?.diagnostics.recordPlaybackWatermarkCompleted(watermark)
            }
        } else {
            player.scheduleBuffer(buffer)
        }
        return true
    }

    func endSession(diagnosticsSession: AudioPathDiagnostics.Session) {
        diagnostics.endSession(diagnosticsSession)
        pause()
    }

    /// Flushes shared playback when no RC003 diagnostic session owns it (for
    /// example the test-tone helper). It deliberately cannot update the remote
    /// diagnostics, so local audio never contaminates RC003 status.
    func endSession() {
        pause()
    }

    /// Flushes PCM already queued on the player node — used when the local
    /// microphone session ends or is preempted so no residual local audio plays
    /// after RC003 takes over.
    func flushPending() {
        flushPlayer()
    }

    private func flushPlayer() {
        guard let player, engine?.isRunning == true else { return }
        player.stop()
        player.reset()
        player.play()
    }

    private func observeConfigurationChanges(for engine: AVAudioEngine) {
        engineConfigurationGeneration &+= 1
        let generation = engineConfigurationGeneration
        engineConfigurationObserver = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange,
            object: engine,
            queue: .main
        ) { [weak self, weak engine] _ in
            guard let self,
                  let engine,
                  self.engine === engine,
                  self.engineConfigurationGeneration == generation
            else { return }

            if let selectedDevice = self.selectedDevice,
               CoreAudioDeviceCatalog.outputDevices().contains(where: { $0.uid == selectedDevice.uid }),
               self.currentOutputDeviceID() == selectedDevice.id,
               (!self.sessionActive || engine.isRunning) {
                AppLogger.shared.write("AUDIO ENGINE configuration_ignored reason=still_bound")
                return
            }
            AppLogger.shared.write("AUDIO ENGINE configuration_changed")
            self.onConfigurationChange?()
        }
    }

    private func removeEngineConfigurationObserver() {
        if let engineConfigurationObserver {
            NotificationCenter.default.removeObserver(engineConfigurationObserver)
            self.engineConfigurationObserver = nil
        }
        engineConfigurationGeneration &+= 1
    }

    private func currentOutputDeviceID() -> AudioDeviceID? {
        guard let outputUnit = engine?.outputNode.audioUnit else { return nil }
        var deviceID = AudioDeviceID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        guard AudioUnitGetProperty(
            outputUnit,
            kAudioOutputUnitProperty_CurrentDevice,
            kAudioUnitScope_Global,
            0,
            &deviceID,
            &size
        ) == noErr else { return nil }
        return deviceID
    }

    func stop() {
        removeEngineConfigurationObserver()
        sessionActive = false
        player?.stop()
        engine?.stop()
        player = nil
        engine = nil
        selectedDevice = nil
        updateRuntimeState(.unconfigured)
    }

    private func updateRuntimeState(_ state: AudioOutputRuntimeState) {
        guard runtimeState != state else { return }
        runtimeState = state
        onRuntimeStateChange?(state)
    }
}

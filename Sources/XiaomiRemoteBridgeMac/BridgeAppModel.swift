import AppKit
import Combine
import Foundation

enum HIDRuntimeState: Equatable {
    case native
    case listening
    case permissionRequired
    case unavailable
    case unsupported
}

enum VoiceMappingRuntimeState: Equatable {
    case waitingForModel
    case waitingForDevice
    case hardwareFn
    case custom(String)
    case disabled
    case failed
    case unsupported
}

struct RemoteActionFeedback: Equatable {
    let source: String
    let actionName: String
    let shortcutName: String
    let focusStatus: String
    let result: String
    let succeeded: Bool
}

final class BridgeAppModel: ObservableObject, XiaomiBluetoothBridgeDelegate {
    let settings = AppSettings()
    let launchAtLoginManager = LaunchAtLoginManager.shared
    /// Read-only cross-platform catalog. Phase 0 deliberately does not feed
    /// this into the live RC003/DJI adapter selection or connection path.
    let deviceProfileCatalog = DeviceProfileCatalog.loadBundled()

    @Published private(set) var connectionStatus = "正在初始化蓝牙"
    @Published private(set) var bluetoothState: BluetoothBridgeState = .stopped
    @Published private(set) var hidStatus = "按键映射未启用"
    @Published private(set) var audioStatus = "未选择语音输出设备"
    @Published private(set) var audioOutputState: AudioOutputRuntimeState = .unconfigured
    @Published private(set) var isStreaming = false
    /// UI-only mirror of macOS's tap-to-toggle voice mode. It never starts,
    /// stops, routes, or queues the product audio path.
    @Published private(set) var isVoicePresentationActive = false
    @Published private(set) var audioDevices: [AudioDeviceInfo] = []
    @Published private(set) var audioInputDevices: [AudioDeviceInfo] = []
    @Published private(set) var compatibilityAudioStatus = "正在检查豆包兼容音频设备"
    @Published private(set) var testToneStatus = "未选择语音输出设备"
    @Published private(set) var isPlayingTestTone = false
    /// An event-scoped UI snapshot of the audio boundaries this application can
    /// actually observe. It intentionally contains no claim about input-method
    /// consumption or text insertion, and it is never refreshed repeatedly while
    /// the RC003 voice path is idle.
    @Published private(set) var audioPathSnapshot = AudioPathSnapshot.empty
    @Published private(set) var voiceShortcutStatus = "正在准备遥控器 Fn 硬件映射"
    @Published private(set) var voiceMappingState: VoiceMappingRuntimeState = .waitingForModel
    @Published private(set) var localMicStatus = "兼容 Mac 键盘 Fn：已关闭"
    @Published private(set) var microphonePermission: MicrophoneAuthorization = .notDetermined
    /// Non-`.none` asks the app delegate to show an explicit setup reminder.
    /// macOS alone can grant these TCC permissions; this app can only guide the
    /// user to the correct system page and restart its HID pipeline afterwards.
    @Published private(set) var pendingHIDPermissionReminder: HIDPermissionRequest = .none
    /// Runtime bridge on/off state. Defaults to enabled on every launch and is
    /// intentionally NOT persisted, so a forgotten "off" can never look like a
    /// broken device after a restart.
    @Published private(set) var bridgeEnabled = true
    @Published private(set) var bridgeRuntimeStatus = "桥接已启用"
    @Published private(set) var detectedXiaomiModelNumber: String?
    @Published private(set) var codexCommandDiagnostic = CodexCommandDiagnostic.notCodexAction
    @Published private(set) var latestActionFeedback: RemoteActionFeedback?
    @Published private(set) var configurationStatus = "可导入或导出按键与 Codex 配置"

    var djiMic2Status: String {
        audioInputDevices.contains { ExternalMicrophoneProfile.isDJIMic2(displayName: $0.name) }
            ? "已发现 DJI Mic 2 系统输入，可直接作为麦克风使用"
            : "未发现 DJI Mic 2 音频输入（仅蓝牙配对不代表已连接）"
    }

    var djiMic2InputDevices: [AudioDeviceInfo] {
        audioInputDevices.filter { ExternalMicrophoneProfile.isDJIMic2(displayName: $0.name) }
    }

    var hidRuntimeState: HIDRuntimeState {
        guard settings.selectedDeviceProfile == .xiaomiRC003 else { return .unsupported }
        guard settings.customMappingEnabled else { return .native }
        guard HIDRemoteMonitor.isInputMonitoringGranted,
              KeyboardInjector.isAccessibilityTrusted
        else { return .permissionRequired }
        return hidMonitor.isReadingRemoteKeys ? .listening : .unavailable
    }

    private let audioPathDiagnostics = AudioPathDiagnostics()
    private lazy var audioOutput = VirtualAudioOutput(diagnostics: audioPathDiagnostics)
    /// The diagnostics are intentionally scoped to a live RC003 voice stream.
    /// Local physical-Fn audio shares the output node but never affects these
    /// remote PCM / queue / playback indicators.
    private var remoteAudioDiagnosticsSession: AudioPathDiagnostics.Session?
    /// Read-only meter used after a short Fn tap, when macOS owns the continuing
    /// voice session and the RC003 stream has already closed. Samples feed only
    /// UI diagnostics and are never sent to `audioOutput`.
    private let voicePresentationCapture = LocalMicrophoneCapture()
    private var voicePresentationDiagnosticsSession: AudioPathDiagnostics.Session?
    private var voicePresentationCaptureToken: UInt64 = 0
    private let voiceFunctionMapper = RemoteVoiceFunctionMapper()
    private let localMicBridge = LocalMicrophoneBridge()
    private let remoteVoiceKeyMonitor = RemoteVoiceKeyMonitor()
    private var testToneGeneration = 0
    /// Tracks a real TCC loss across the trip to System Settings. This lets us
    /// reopen the HID manager exactly once when both grants return, instead of
    /// restarting it every time the app merely becomes active.
    private var hidPermissionsWereMissing = false
    /// A privacy pane can return focus before macOS refreshes its TCC decision.
    /// Do not repeatedly interrupt the user with the same setup alert in one
    /// launch; the next launch always rechecks it from scratch.
    private var suppressedHIDPermissionReminderForCurrentLaunch: HIDPermissionRequest?
    private var voiceFunctionKeyLatch = VoiceFunctionKeyLatch()
    private var remoteVoiceKeyIsDown = false
    /// Recognises the RC003 voice-key double-click from independent HID and ATVV
    /// sources. Neither source delays or consumes the hold-to-talk path.
    private var toggleCoordinator = RemoteBridgeToggleCoordinator()
    private var voicePresentationGesture = VoicePresentationGesture()
    /// True when the last disable could not restore the F5→Fn system mapping, so
    /// the bridge stays in a failed-disabled state with a visible warning.
    private var mappingRestoreFailed = false
    private var codexDiagnosticGeneration: UInt64 = 0
    private lazy var bluetoothBridge = XiaomiBluetoothBridge(settings: settings, delegate: self)
    private lazy var hidMonitor: HIDRemoteMonitor = {
        let monitor = HIDRemoteMonitor(settings: settings)
        monitor.onStatus = { [weak self] value in
            self?.hidStatus = value
        }
        // When custom mapping is ON this monitor already reads the RC003 device,
        // so it supplies the microphone-key edge (the standalone observer stays
        // off to avoid double-opening / contending with its seize). The edge feeds
        // both the local-mic pre-marker and the double-click bridge toggle.
        monitor.onVoiceKeyEdge = { [weak self] edge in
            self?.handleRemoteVoiceKeyEdge(edge)
        }
        // A forced balancing `.up` or an adopted-device generation change from this
        // reader must drop only the in-flight double-click, synchronously and BEFORE
        // the balancing `.up` arrives — so a synthetic `.up` cannot falsely toggle
        // the bridge while the local-mic arbiter still receives that `.up`.
        monitor.onGestureInvalidate = { [weak self] in
            self?.handleReaderLifecycleInvalidation()
        }
        monitor.onDeviceAvailable = { [weak self] in
            self?.handleHIDDeviceAvailable()
        }
        // Re-select the single F5 reader whenever the HID monitor actually starts
        // or stops reading (open success, permission revocation, teardown), so the
        // choice tracks real reader health at runtime, not the mapping checkbox.
        monitor.onReaderHealthChange = { [weak self] in
            self?.updateRemoteVoiceKeyObservation()
        }
        monitor.onActionFeedback = { [weak self] button, binding, feedback in
            self?.recordActionFeedback(
                source: button.displayName,
                binding: binding,
                feedback: feedback
            )
        }
        monitor.canAdoptDevice = { [weak self] in
            self?.prepareVoiceMappingForHIDAdoption() ?? false
        }
        return monitor
    }()
    private var started = false
    private var activeDeviceProfile: MacDeviceProfile?
    private var terminationObserver: NSObjectProtocol?
    private var workspaceWakeObserver: NSObjectProtocol?
    private var workspaceSleepObserver: NSObjectProtocol?
    private var systemSleepLifecycle = SystemSleepLifecycle()
    private var voiceMappingRetryWorkItem: DispatchWorkItem?
    private var audioRecoveryWorkItem: DispatchWorkItem?
    private var audioRecoveryGeneration: UInt64 = 0
    private lazy var audioDiagnosticsRefreshController = AudioDiagnosticsRefreshController {
        [weak self] in self?.refreshAudioPathSnapshot()
    }

    func reconcileLaunchAtLogin() {
        launchAtLoginManager.apply(desiredEnabled: settings.launchAtLoginEnabled)
    }

    func setLaunchAtLoginEnabled(_ enabled: Bool) {
        settings.launchAtLoginEnabled = enabled
        launchAtLoginManager.apply(desiredEnabled: enabled)
    }

    func refreshLaunchAtLoginStatus() {
        launchAtLoginManager.refreshStatus()
    }

    func startIfNeeded() {
        guard !started else { return }
        started = true
        audioOutput.onConfigurationChange = { [weak self] in
            self?.scheduleAudioRecovery(reason: "engine_configuration_change")
        }
        audioOutput.onRuntimeStateChange = { [weak self] state in
            guard let self else { return }
            if Thread.isMainThread {
                self.audioOutputState = state
            } else {
                DispatchQueue.main.async { [weak self] in self?.audioOutputState = state }
            }
        }
        audioOutputState = audioOutput.runtimeState
        refreshAudioDevices()
        refreshMicrophonePermission()
        activeDeviceProfile = settings.selectedDeviceProfile
        switch settings.selectedDeviceProfile {
        case .xiaomiRC003:
            bluetoothState = .scanning
            startObservingSystemWake()
            configureLocalMicBridge()
            applyAudioSettings()
            localMicBridge.configure(
                enabled: settings.localFnMicEnabled,
                inputUID: settings.localMicInputUID
            )
            hidStatus = "等待识别遥控器型号"
            voiceShortcutStatus = "等待识别遥控器型号"
            voiceMappingState = .waitingForModel
            localMicBridge.setRemoteSourceReaderReady(false)
            bluetoothBridge.start()
        case .djiMic2:
            bluetoothState = .stopped
            connectionStatus = djiMic2Status
            hidStatus = "DJI Mic 2 无可用的 macOS HID 按键映射"
            audioStatus = "由 macOS 系统输入直接管理"
            voiceShortcutStatus = "不注入 RC003 Fn 映射"
            voiceMappingState = .unsupported
            localMicStatus = "DJI Mic 2 独立设备模式"
        }
        terminationObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.stop()
        }
        let version = Bundle.main.object(
            forInfoDictionaryKey: "CFBundleShortVersionString"
        ) as? String ?? "development"
        AppLogger.shared.write("APP START version=\(version)")
    }

    private func startObservingSystemWake() {
        if workspaceSleepObserver == nil {
            workspaceSleepObserver = NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.willSleepNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                self?.handleSystemWillSleep()
            }
        }
        if workspaceWakeObserver == nil {
            workspaceWakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.didWakeNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                self?.handleSystemWake()
            }
        }
    }

    private func stopObservingSystemWake() {
        if let workspaceWakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(workspaceWakeObserver)
            self.workspaceWakeObserver = nil
        }
        if let workspaceSleepObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(workspaceSleepObserver)
            self.workspaceSleepObserver = nil
        }
        systemSleepLifecycle.reset()
    }

    private func handleSystemWillSleep() {
        guard started,
              activeDeviceProfile == .xiaomiRC003,
              systemSleepLifecycle.suspend()
        else { return }

        cancelTestToneIfNeeded(statusMessage: "系统休眠，测试音已取消", logReason: "system_sleep")
        voiceMappingRetryWorkItem?.cancel()
        voiceMappingRetryWorkItem = nil
        audioRecoveryGeneration &+= 1
        audioRecoveryWorkItem?.cancel()
        audioRecoveryWorkItem = nil
        localMicBridge.suspendForSystemSleep()
        resetVoicePresentation()
        endRemoteAudioDiagnosticsSession()
        bluetoothBridge.stop()
        audioOutput.suspendForSystemSleep()
        updateVoiceFunctionKeyState(streaming: false)
        isStreaming = false
        AppLogger.shared.write("SYSTEM SLEEP suspended_runtime")
    }

    private func handleSystemWake() {
        guard started, activeDeviceProfile == .xiaomiRC003 else { return }
        if systemSleepLifecycle.resume() {
            localMicBridge.refreshAfterSystemSettingsChange()
            bluetoothBridge.start()
            AppLogger.shared.write("SYSTEM WAKE resumed_runtime")
        }
        _ = reconcileVoiceFunctionMapping(reason: "system_wake")
        // The IOHID event service may be rebuilt after the workspace wake event.
        // A single delayed audit is only a fallback; device matching is the
        // authoritative trigger and also reconciles immediately when it arrives.
        scheduleVoiceMappingReconciliation(after: 1, reason: "system_wake_settled")
    }

    private func handleHIDDeviceAvailable() {
        guard started, activeDeviceProfile == .xiaomiRC003 else { return }
        if !reconcileVoiceFunctionMapping(reason: "hid_device_available") {
            // IOHIDManager can report the device one run-loop turn before the
            // event-system service accepts UserKeyMapping. Retry once, bounded.
            scheduleVoiceMappingReconciliation(after: 1, reason: "hid_device_settled")
        }
    }

    private func scheduleVoiceMappingReconciliation(after delay: TimeInterval, reason: String) {
        voiceMappingRetryWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self,
                  self.started,
                  self.activeDeviceProfile == .xiaomiRC003
            else { return }
            _ = self.reconcileVoiceFunctionMapping(reason: reason)
            self.voiceMappingRetryWorkItem = nil
        }
        voiceMappingRetryWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    func stop() {
        guard started else { return }
        cancelTestToneIfNeeded(statusMessage: "应用已停止", logReason: "app_stop")
        // Drop any in-flight double-click so a late edge cannot complete an old
        // toggle across teardown.
        toggleCoordinator.reset()
        resetVoicePresentation()
        if activeDeviceProfile == .xiaomiRC003 {
            stopObservingSystemWake()
            voiceMappingRetryWorkItem?.cancel()
            voiceMappingRetryWorkItem = nil
            remoteVoiceKeyMonitor.stop()
            localMicBridge.teardown()
            bluetoothBridge.stop()
            updateVoiceFunctionKeyState(streaming: false)
            hidMonitor.stop()
            resetRemoteAudioDiagnostics()
            audioRecoveryGeneration &+= 1
            audioRecoveryWorkItem?.cancel()
            audioRecoveryWorkItem = nil
            audioOutput.stop()
            voiceFunctionMapper.restore()
        }
        if let terminationObserver {
            NotificationCenter.default.removeObserver(terminationObserver)
            self.terminationObserver = nil
        }
        started = false
        bluetoothState = .stopped
        activeDeviceProfile = nil
        AppLogger.shared.write("APP STOP")
    }

    func selectDeviceProfile(_ profile: MacDeviceProfile) {
        guard profile != settings.selectedDeviceProfile else { return }
        let wasStarted = started
        if wasStarted { stop() }
        settings.selectedDeviceProfile = profile
        bridgeEnabled = true
        mappingRestoreFailed = false
        if wasStarted { startIfNeeded() }
        AppLogger.shared.write("DEVICE PROFILE selected=\(profile.rawValue)")
    }

    func reconnect() {
        guard settings.selectedDeviceProfile == .xiaomiRC003 else {
            refreshAudioDevices()
            connectionStatus = djiMic2Status
            return
        }
        bluetoothBridge.reconnectNow()
    }

    func refreshAudioDevices() {
        audioDevices = CoreAudioDeviceCatalog.outputDevices()
        audioInputDevices = CoreAudioDeviceCatalog.inputDevices()
        compatibilityAudioStatus = CodexWandBlackHoleAudioDevice.status(in: audioDevices)
    }

    var hasCodexWandBlackHoleDevice: Bool {
        CodexWandBlackHoleAudioDevice.find(in: audioDevices) != nil
    }

    var defaultAudioInputName: String {
        guard let uid = CoreAudioDeviceCatalog.defaultInputDeviceUID() else {
            return "系统默认麦克风"
        }
        return audioInputDevices.first(where: { $0.uid == uid })?.name ?? "系统默认麦克风"
    }

    func selectCodexWandBlackHoleDevice() {
        guard let device = CodexWandBlackHoleAudioDevice.find(in: audioDevices) else {
            compatibilityAudioStatus = "未检测到 \(CodexWandBlackHoleAudioDevice.name)，请先运行 DMG 内的安装包"
            return
        }
        settings.selectedAudioDeviceUID = device.uid
        applyAudioSettings()
        compatibilityAudioStatus = "已选择 \(device.name) 作为遥控器语音输出"
    }

    func openCompatibilityDriverInstructions() {
        guard let instructions = Bundle.main.url(
            forResource: "豆包输入法兼容说明",
            withExtension: "txt"
        ) else { return }
        NSWorkspace.shared.open(instructions)
    }

    func applyAudioSettings(preserveRemoteAudioSession: Bool = false) {
        cancelTestToneIfNeeded(statusMessage: "设备已更新，测试音已取消", logReason: "device_reconfigure")
        if !preserveRemoteAudioSession {
            resetRemoteAudioDiagnostics()
        }
        let configured = audioOutput.configure(deviceUID: settings.selectedAudioDeviceUID)
        if configured, preserveRemoteAudioSession {
            _ = audioOutput.start()
        }
        audioStatus = audioOutput.status
        testToneStatus = audioOutput.isReadyForTestTone
            ? "可发送测试音"
            : "未选择语音输出设备或设备不可用"
        localMicBridge.refreshReadiness()
    }

    private func scheduleAudioRecovery(reason: String) {
        DispatchQueue.main.async { [weak self] in
            guard let self, self.started else { return }
            guard !self.settings.selectedAudioDeviceUID.isEmpty else { return }

            self.audioRecoveryGeneration &+= 1
            let generation = self.audioRecoveryGeneration
            self.audioRecoveryWorkItem?.cancel()
            let work = DispatchWorkItem { [weak self] in
                guard let self,
                      self.started,
                      self.audioRecoveryGeneration == generation
                else { return }
                AppLogger.shared.write("AUDIO RECOVERY begin reason=\(reason)")
                self.refreshAudioDevices()
                self.applyAudioSettings(preserveRemoteAudioSession: self.isStreaming)
                AppLogger.shared.write(
                    "AUDIO RECOVERY completed reason=\(reason) ready=\(self.audioOutput.isReadyForTestTone)"
                )
                self.audioRecoveryWorkItem = nil
            }
            self.audioRecoveryWorkItem = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: work)
            AppLogger.shared.write("AUDIO RECOVERY scheduled reason=\(reason)")
        }
    }

    // MARK: Local Mac-keyboard Fn microphone compatibility

    private func configureLocalMicBridge() {
        voicePresentationCapture.onSamples = { [weak self] samples, token in
            DispatchQueue.main.async {
                guard let self,
                      token == self.voicePresentationCaptureToken,
                      let session = self.voicePresentationDiagnosticsSession
                else { return }
                self.audioPathDiagnostics.recordDecoded(samples: samples, for: session)
            }
        }
        localMicBridge.sampleSink = { [weak self] samples in
            self?.audioOutput.enqueue(samples: samples)
        }
        localMicBridge.startOutput = { [weak self] in
            self?.audioOutput.start() ?? false
        }
        localMicBridge.flushOutput = { [weak self] in
            self?.audioOutput.flushPending()
        }
        localMicBridge.pauseOutput = { [weak self] in
            self?.audioOutput.pause()
        }
        localMicBridge.outputContextProvider = { [weak self] in
            let output = self?.audioOutput.currentOutput
            return LocalMicrophoneBridge.OutputContext(
                deviceUID: output?.uid ?? "",
                isConfigured: output?.isConfigured ?? false
            )
        }
        localMicBridge.gainProvider = { [weak self] in
            self?.settings.gainDB ?? 0
        }
        localMicBridge.onStatus = { [weak self] value in
            guard let self, self.localMicStatus != value else { return }
            self.localMicStatus = value
        }
        remoteVoiceKeyMonitor.onVoiceKeyEdge = { [weak self] edge in
            self?.handleRemoteVoiceKeyEdge(edge)
        }
        // Same forced-release/generation-change contract as the HID reader: reset
        // only the toggle detector, synchronously and before the balancing `.up`.
        remoteVoiceKeyMonitor.onGestureInvalidate = { [weak self] in
            self?.handleReaderLifecycleInvalidation()
        }
        // Re-select the reader and re-push readerReady whenever the standalone
        // observer's health flips from a source the coordinator did not drive: a
        // match open-failure, a device removal that clears an unreadable block, or
        // a runtime Input Monitoring revoke/restore. This is what makes a runtime
        // revocation fail the local mic closed even if the Fn monitor recovers
        // independently, and lets a genuine reopen re-admit it.
        remoteVoiceKeyMonitor.onReaderHealthChange = { [weak self] in
            self?.updateRemoteVoiceKeyObservation()
        }
    }

    /// Selects the single RC003 microphone-key (F5) pre-marker reader from the HID
    /// monitor's *actual* reading state — never from the `customMappingEnabled`
    /// checkbox. When `hidMonitor` is truly open and reading (custom mapping ON
    /// with permissions granted) it supplies the edge and the standalone observer
    /// stays off (no double-open, no seize contention). Otherwise — custom mapping
    /// off, or on but the HID monitor is not actually reading (first install
    /// without Accessibility, runtime revocation, HID open failure) — the
    /// standalone non-seize observer is the fallback reader. `readerReady` is the
    /// selected reader's real *health* (for the standalone: observing AND Input
    /// Monitoring granted AND no unreadable device), not a bare "manager open"
    /// bool — so a match failure or runtime revoke pushes `readerReady=false` and
    /// fails the local mic closed. Re-run whenever the feature toggles, mapping
    /// changes, or either monitor's health flips; it only reads HID health and
    /// starts/stops the standalone reader (never calls back into `HIDRemoteMonitor`
    /// or self-notifies from those calls), so it does not recurse unboundedly.
    private func updateRemoteVoiceKeyObservation() {
        // A reader re-selection or health flip can drop edges mid-gesture, so clear
        // any in-flight double-click here: a stale edge (reader unhealthy, device
        // generation change, permission loss) must never complete an old toggle.
        toggleCoordinator.reset()
        let hidReading = hidMonitor.isReadingRemoteKeys
        let target = RemoteSourceReaderPolicy.targetReader(
            localFnMicEnabled: settings.localFnMicEnabled,
            doubleClickEnabled: settings.doubleClickToggleEnabled,
            hidMonitorReading: hidReading
        )
        switch target {
        case .none, .hidMonitor:
            // Feature off, or the HID monitor already owns the device: the
            // standalone observer must be off so exactly one reader is live.
            remoteVoiceKeyMonitor.stop()
        case .standalone:
            // Start only when not already observing. A match-failure or
            // permission-revoke unhealthy state keeps the observer *observing*, so
            // this guard cannot restart it in a loop — health drives readerReady
            // below, and the observer self-heals (device removal / permission
            // reopen) and re-notifies.
            if !remoteVoiceKeyMonitor.isObserving {
                _ = remoteVoiceKeyMonitor.start()
            }
        }
        let ready = RemoteSourceReaderPolicy.readerReady(
            target: target,
            hidMonitorReading: hidReading,
            standaloneHealthy: remoteVoiceKeyMonitor.isHealthy
        )
        localMicBridge.setRemoteSourceReaderReady(ready)
        // Refresh the disabled-bridge suppression hint: whether ordinary keys are
        // fully suppressed depends on the reader's exclusive (seize) state, which
        // this re-selection may have changed.
        updateBridgeRuntimeStatus()
    }

    func setLocalFnMicEnabled(_ enabled: Bool) {
        settings.localFnMicEnabled = enabled
        refreshMicrophonePermission()
        localMicBridge.setEnabled(enabled)
        if enabled {
            // The toggle is an explicit user action. Ask only at that moment;
            // the default-on preference itself never triggers a launch prompt.
            if microphonePermission != .authorized {
                requestMicrophonePermission()
            }
            // Re-sync the ATVV preempt state in case RC003 is already streaming.
            localMicBridge.noteRemoteVoice(active: isStreaming)
        }
        updateRemoteVoiceKeyObservation()
    }

    func setLocalMicInput(_ uid: String) {
        settings.localMicInputUID = uid
        localMicBridge.setInputUID(uid)
    }

    // MARK: RC003 voice-key double-click bridge toggle

    /// The single sink for the RC003 voice-key (F5) edge from whichever reader is
    /// active. It feeds the local-mic pre-marker (RC003 priority — unchanged by the
    /// bridge switch, so physical-Fn behaviour is unaffected) and the double-click
    /// detector. The detector only *observes* the edge, so hold-to-talk voice
    /// startup keeps its original latency — no waiting for a possible second tap.
    private func handleRemoteVoiceKeyEdge(_ edge: RemoteEventEdge) {
        remoteVoiceKeyIsDown = edge == .down
        if edge == .down, isVoicePresentationActive {
            stopVoicePresentationMeter()
        }
        isVoicePresentationActive = voicePresentationGesture.handle(
            edge,
            nowMs: Self.monotonicMillis()
        )
        if edge == .up {
            if isVoicePresentationActive {
                startVoicePresentationMeterIfNeeded()
            } else {
                stopVoicePresentationMeter()
            }
        }
        localMicBridge.noteRemoteSource(edge)
        handleBridgeToggleEdge(edge, source: .hid)
    }

    private func handleBridgeToggleEdge(
        _ edge: RemoteEventEdge,
        source: RemoteBridgeToggleSource
    ) {
        guard settings.doubleClickToggleEnabled else { return }
        AppLogger.shared.write("VOICE GESTURE edge=\(edge) source=\(source.rawValue)")
        if toggleCoordinator.handle(edge, source: source, nowMs: Self.monotonicMillis()) {
            AppLogger.shared.write("VOICE GESTURE double_click source=\(source.rawValue)")
            setBridgeEnabled(!bridgeEnabled, source: "double_click")
        }
    }

    /// Invoked synchronously by either reader on a forced balancing `.up` or an
    /// adopted-device generation change (successful match / removal), AFTER the
    /// reader has updated its `activeDevice` / seize state. It (1) resets ONLY the
    /// toggle detector — kept first so a synthetic `.up` that follows cannot toggle —
    /// and (2) refreshes `bridgeRuntimeStatus`, whose disabled-state native-key
    /// warning depends on the reader's exclusive/monitored mode. That mode can flip
    /// on reconnect WITHOUT a reader-health flip (so `updateRemoteVoiceKeyObservation`
    /// is not called), which would otherwise leave a disabled bridge showing a stale
    /// status that falsely omits the warning. It only reads reader state and sets a
    /// status string — it never restarts or re-selects a reader, so it cannot recurse.
    private func handleReaderLifecycleInvalidation() {
        toggleCoordinator.reset()
        resetVoicePresentation()
        updateBridgeRuntimeStatus()
    }

    func setDoubleClickToggleEnabled(_ enabled: Bool) {
        settings.doubleClickToggleEnabled = enabled
        toggleCoordinator.reset()
        // The reader may now be needed (or no longer needed) purely for gestures.
        updateRemoteVoiceKeyObservation()
    }

    /// Explicit toggle used by the Settings button and the menu bar — a
    /// double-click-free recovery path.
    func toggleBridgeEnabled(source: String) {
        setBridgeEnabled(!bridgeEnabled, source: source)
    }

    func setBridgeEnabled(_ enabled: Bool, source: String) {
        guard enabled != bridgeEnabled else { return }
        bridgeEnabled = enabled
        toggleCoordinator.reset()
        applyBridgeRuntimeState(source: source)
    }

    /// Reconciles every subsystem to the current runtime state. Disabling gates
    /// voice, suppresses HID actions, cleans up any in-flight voice/latch/arbiter/
    /// audio state, and restores the F5 system mapping; enabling reverses this and
    /// re-applies the F5→Fn mapping only when the health gate (device present) is met.
    private func applyBridgeRuntimeState(source: String) {
        if bridgeEnabled {
            mappingRestoreFailed = false
            hidMonitor.setActionsSuppressed(false)
            bluetoothBridge.setVoiceBridgingEnabled(true)
            // Re-apply F5→Fn only if the health gate is satisfied; apply() matches
            // no service (and stays "waiting") when the device is absent.
            reconcileVoiceFunctionMapping(reason: "bridge_enabled")
        } else {
            hidMonitor.setActionsSuppressed(true)
            // Stops any active stream and closes the mic; the delegate stop path
            // clears isStreaming, releases the Fn latch, and flushes the output.
            bluetoothBridge.setVoiceBridgingEnabled(false)
            // Deliver the remote release/stop to the local-mic arbiter without
            // disabling the user's separate physical-Fn compatibility feature.
            localMicBridge.noteRemoteVoice(active: false)
            localMicBridge.noteRemoteSource(.up)
            // Explicitly release the hardware Fn latch and restore F5's system
            // mapping so the remote no longer injects Fn/Globe while disabled.
            updateVoiceFunctionKeyState(streaming: false)
            mappingRestoreFailed = !voiceFunctionMapper.restore()
            voiceMappingState = mappingRestoreFailed ? .failed : .disabled
            // Flush any residual PCM already queued on the output.
            resetRemoteAudioDiagnostics()
        }
        updateBridgeRuntimeStatus()
        AppLogger.shared.write(
            "BRIDGE RUNTIME enabled=\(bridgeEnabled) source=\(source) " +
                "restore_ok=\(!mappingRestoreFailed)"
        )
    }

    private func updateBridgeRuntimeStatus() {
        let value = BridgeRuntimeStatusText.text(
            enabled: bridgeEnabled,
            mappingRestoreFailed: mappingRestoreFailed,
            customMappingEnabled: settings.customMappingEnabled,
            exclusivelyReading: hidMonitor.isExclusivelyReading
        )
        if bridgeRuntimeStatus != value { bridgeRuntimeStatus = value }
    }

    private static func monotonicMillis() -> UInt64 {
        DispatchTime.now().uptimeNanoseconds / 1_000_000
    }

    func refreshMicrophonePermission() {
        let current = MicrophonePermission.status
        if microphonePermission != current { microphonePermission = current }
    }

    /// Read-only refresh after returning from System Settings. This updates the
    /// visible TCC state and retries a blocked Fn listener once without prompting.
    func refreshPrivacyPermissionState() {
        refreshMicrophonePermission()
        localMicBridge.refreshAfterSystemSettingsChange()
    }

    func requestMicrophonePermission() {
        let current = MicrophonePermission.status
        guard MicrophonePermissionNextStep.resolve(for: current) == .requestAccess else {
            // Already decided: the system will not reprompt. "查看" for an
            // authorised app and "请求权限" for a denied app must both open the
            // same privacy pane instead of silently doing nothing.
            refreshMicrophonePermission()
            openPrivacyPane("Privacy_Microphone")
            return
        }
        MicrophonePermission.request { [weak self] granted in
            guard let self else { return }
            self.microphonePermission = MicrophonePermission.status
            self.localMicBridge.refreshReadiness()
            AppLogger.shared.write("LOCAL MIC PERMISSION granted=\(granted)")
        }
    }

    var canSendTestTone: Bool {
        TestToneGate.canPlay(
            hasSelectedDevice: audioOutput.isReadyForTestTone,
            isStreaming: isStreaming,
            isPlaying: isPlayingTestTone
        )
    }

    func sendTestTone() {
        guard TestToneGate.canPlay(
            hasSelectedDevice: audioOutput.isReadyForTestTone,
            isStreaming: isStreaming,
            isPlaying: isPlayingTestTone
        ) else {
            if isStreaming {
                testToneStatus = "RC003 语音进行中，已拒绝测试音"
                AppLogger.shared.write("AUDIO TEST_TONE rejected_streaming")
            } else if isPlayingTestTone {
                testToneStatus = "测试音正在播放中"
            } else {
                testToneStatus = "未选择语音输出设备或设备不可用"
            }
            return
        }

        testToneGeneration &+= 1
        let generation = testToneGeneration
        let started = audioOutput.playTestTone { [weak self] finished in
            DispatchQueue.main.async {
                self?.handleTestToneCompletion(generation: generation, finished: finished)
            }
        }
        guard started else {
            testToneStatus = "测试音发送失败：设备未就绪"
            return
        }
        isPlayingTestTone = true
        testToneStatus = "正在播放约 1 秒测试音"
        AppLogger.shared.write("AUDIO TEST_TONE played")
    }

    private func handleTestToneCompletion(generation: Int, finished: Bool) {
        guard generation == testToneGeneration, isPlayingTestTone else { return }
        isPlayingTestTone = false
        audioOutput.endSession()
        testToneStatus = finished ? "测试音已完成" : "测试音已取消"
        AppLogger.shared.write("AUDIO TEST_TONE \(finished ? "finished" : "cut_short")")
    }

    private func cancelTestToneIfNeeded(statusMessage: String, logReason: String) {
        guard isPlayingTestTone else { return }
        testToneGeneration &+= 1
        isPlayingTestTone = false
        audioOutput.endSession()
        testToneStatus = statusMessage
        AppLogger.shared.write("AUDIO TEST_TONE cancelled reason=\(logReason)")
    }

    func applyHIDSettings() {
        guard let modelNumber = detectedXiaomiModelNumber,
              XiaomiRemoteVariant.detected(fromModelNumber: modelNumber) != nil
        else {
            remoteVoiceKeyMonitor.stop()
            hidMonitor.stop()
            localMicBridge.setRemoteSourceReaderReady(false)
            hidStatus = "等待识别遥控器型号"
            return
        }
        requestNextHIDPermissionIfNeeded()
        // Release the standalone observer first so it never holds the RC003
        // device while HIDRemoteMonitor (re)opens and may seize it. The observer
        // is then restarted only if custom mapping is now off (device is free).
        remoteVoiceKeyMonitor.stop()
        hidMonitor.start()
        // A restart re-opens the monitor with actions un-gated; re-assert the
        // current runtime gate so a disabled bridge keeps suppressing injection.
        hidMonitor.setActionsSuppressed(!bridgeEnabled)
        hidStatus = hidMonitor.status
        updateRemoteVoiceKeyObservation()
    }

    /// Re-evaluates permissions after launch and after the user returns from
    /// System Settings. A locally re-signed update can make macOS revoke either
    /// grant, so never assume a previously saved choice remains usable.
    func refreshHIDPermissionReminder() {
        guard settings.selectedDeviceProfile == .xiaomiRC003,
              settings.customMappingEnabled
        else {
            pendingHIDPermissionReminder = .none
            hidPermissionsWereMissing = false
            suppressedHIDPermissionReminderForCurrentLaunch = nil
            return
        }
        let request = HIDPermissionGate.nextPermissionRequest(
            mappingEnabled: settings.customMappingEnabled,
            inputMonitoringGranted: HIDRemoteMonitor.isInputMonitoringGranted,
            accessibilityGranted: KeyboardInjector.isAccessibilityTrusted
        )
        if request != .none {
            hidPermissionsWereMissing = true
            pendingHIDPermissionReminder = request == suppressedHIDPermissionReminderForCurrentLaunch
                ? .none
                : request
        } else {
            pendingHIDPermissionReminder = .none
            suppressedHIDPermissionReminderForCurrentLaunch = nil
            guard hidPermissionsWereMissing else { return }
            hidPermissionsWereMissing = false
            // A permission change takes effect only after the HID manager is
            // reopened, so recover automatically when the user returns.
            applyHIDSettings()
        }
    }

    func dismissHIDPermissionReminder() {
        suppressedHIDPermissionReminderForCurrentLaunch = pendingHIDPermissionReminder
        pendingHIDPermissionReminder = .none
    }

    private func requestNextHIDPermissionIfNeeded() {
        let request = HIDPermissionGate.nextPermissionRequest(
            mappingEnabled: settings.customMappingEnabled,
            inputMonitoringGranted: HIDRemoteMonitor.isInputMonitoringGranted,
            accessibilityGranted: KeyboardInjector.isAccessibilityTrusted
        )
        switch request {
        case .none:
            break
        case .inputMonitoring:
            _ = HIDRemoteMonitor.requestInputMonitoringAccess()
        case .accessibility:
            _ = KeyboardInjector.requestAccessibilityAccess()
        }
    }

    func requestInputMonitoringPermission() {
        _ = HIDRemoteMonitor.requestInputMonitoringAccess()
        openPrivacyPane("Privacy_ListenEvent")
    }

    func requestAccessibilityPermission() {
        _ = KeyboardInjector.requestAccessibilityAccess()
        openPrivacyPane("Privacy_Accessibility")
    }

    func openLogFolder() {
        NSWorkspace.shared.activateFileViewerSelecting([AppLogger.shared.logURL])
    }

    func openProjectFolder() {
        let executable = URL(fileURLWithPath: CommandLine.arguments[0]).standardizedFileURL
        var candidate = executable.deletingLastPathComponent()
        if candidate.path.contains(".app/Contents/MacOS") {
            candidate.deleteLastPathComponent()
            candidate.deleteLastPathComponent()
            candidate.deleteLastPathComponent()
        }
        NSWorkspace.shared.open(candidate)
    }

    func openSoundInputSettings() {
        let candidates = [
            "x-apple.systempreferences:com.apple.Sound-Settings.extension?input",
            "x-apple.systempreferences:com.apple.preference.sound?input",
        ]
        for candidate in candidates {
            if let url = URL(string: candidate), NSWorkspace.shared.open(url) {
                return
            }
        }
    }

    private func openPrivacyPane(_ pane: String) {
        guard let url = URL(
            string: "x-apple.systempreferences:com.apple.preference.security?\(pane)"
        ) else { return }
        NSWorkspace.shared.open(url)
    }

    func bluetoothBridge(
        _ bridge: XiaomiBluetoothBridge,
        didChange state: BluetoothBridgeState
    ) {
        guard settings.selectedDeviceProfile == .xiaomiRC003 else { return }
        bluetoothState = state
        if case .ready = state {
            _ = reconcileVoiceFunctionMapping(reason: "ble_ready")
        } else {
            // BLE/ATVV and HID are independent transports. Keep the HID watcher
            // and its device-scoped mapping alive across transient reconnect and
            // sleep/wake states; explicit app/feature teardown restores it.
            toggleCoordinator.reset()
            updateVoiceFunctionKeyState(streaming: false)
        }
        connectionStatus = state.displayText
    }

    func bluetoothBridge(
        _ bridge: XiaomiBluetoothBridge,
        didDetectModelNumber modelNumber: String
    ) {
        guard settings.selectedDeviceProfile == .xiaomiRC003 else { return }
        let normalized = modelNumber
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .uppercased()
        detectedXiaomiModelNumber = normalized
        if let detectedVariant = XiaomiRemoteVariant.detected(fromModelNumber: normalized) {
            settings.xiaomiRemoteVariant = detectedVariant
            // Reconcile the device-scoped F5 mapping BEFORE opening the HID
            // action pipeline. A saved custom voice chord must never become
            // injectable until F5→Fn restoration has succeeded.
            _ = reconcileVoiceFunctionMapping(reason: "model_confirmed")
            applyHIDSettings()
            refreshHIDPermissionReminder()
        } else {
            remoteVoiceKeyMonitor.stop()
            hidMonitor.stop()
            localMicBridge.setRemoteSourceReaderReady(false)
            _ = voiceFunctionMapper.restore()
            hidStatus = "当前小米遥控器型号不受支持"
            voiceShortcutStatus = "未修改不受支持设备的语音键"
            voiceMappingState = .unsupported
        }
    }

    func bluetoothBridgeDidStartVoice(_ bridge: XiaomiBluetoothBridge) {
        guard settings.selectedDeviceProfile == .xiaomiRC003 else { return }
        stopVoicePresentationMeter()
        // RC003 always wins: stop any local-mic capture before the remote PCM
        // starts flowing to the shared output.
        localMicBridge.noteRemoteVoice(active: true)
        cancelTestToneIfNeeded(statusMessage: "RC003 语音进行中，已拒绝测试音", logReason: "voice_start")
        if !audioOutput.start() {
            audioStatus = audioOutput.status
            scheduleAudioRecovery(reason: "voice_session_start_failed")
        }
        remoteAudioDiagnosticsSession = audioPathDiagnostics.beginSession()
        audioDiagnosticsRefreshController.beginActiveSession()
        updateVoiceFunctionKeyState(streaming: true)
        isStreaming = true
    }

    func bluetoothBridgeDidStopVoice(_ bridge: XiaomiBluetoothBridge) {
        guard settings.selectedDeviceProfile == .xiaomiRC003 else { return }
        updateVoiceFunctionKeyState(streaming: false)
        isStreaming = false
        endRemoteAudioDiagnosticsSession()
        localMicBridge.noteRemoteVoice(active: false)
        startVoicePresentationMeterIfNeeded()
    }

    func bluetoothBridge(
        _ bridge: XiaomiBluetoothBridge,
        didObserveVoiceKey edge: RemoteEventEdge
    ) {
        guard settings.selectedDeviceProfile == .xiaomiRC003 else { return }
        // ATVV is gesture fallback only. The local-microphone pre-marker must
        // continue to use the earlier raw HID edge so a remapped physical Fn can
        // never open the Mac microphone before RC003 preemption is known.
        handleBridgeToggleEdge(edge, source: .atvv)
    }

    func bluetoothBridge(_ bridge: XiaomiBluetoothBridge, didDecode samples: [Int16]) {
        guard settings.selectedDeviceProfile == .xiaomiRC003 else { return }
        guard let session = remoteAudioDiagnosticsSession else { return }
        audioPathDiagnostics.recordDecoded(samples: samples, for: session)
        audioOutput.enqueue(samples: samples, diagnosticsSession: session)
    }

    private func endRemoteAudioDiagnosticsSession() {
        guard let session = remoteAudioDiagnosticsSession else {
            audioOutput.endSession()
            return
        }
        remoteAudioDiagnosticsSession = nil
        audioOutput.endSession(diagnosticsSession: session)
        audioDiagnosticsRefreshController.endActiveSession()
    }

    private func resetRemoteAudioDiagnostics() {
        stopVoicePresentationMeter()
        remoteAudioDiagnosticsSession = nil
        audioDiagnosticsRefreshController.reset(refreshNow: false)
        audioPathDiagnostics.reset()
        audioOutput.endSession()
        refreshAudioPathSnapshot()
    }

    private func startVoicePresentationMeterIfNeeded() {
        guard isVoicePresentationActive,
              !isStreaming,
              !remoteVoiceKeyIsDown,
              voicePresentationDiagnosticsSession == nil,
              MicrophonePermission.status.isAuthorized
        else { return }

        voicePresentationCaptureToken &+= 1
        let token = voicePresentationCaptureToken
        let session = audioPathDiagnostics.beginSession()
        voicePresentationDiagnosticsSession = session
        guard voicePresentationCapture.start(
            // Native tap-to-toggle voice mode follows macOS's current input.
            // The app's local-Fn source may intentionally be the bridge output,
            // which would make a presentation-only meter read digital silence.
            inputDeviceID: nil,
            gainDB: settings.gainDB,
            session: token
        ) else {
            voicePresentationDiagnosticsSession = nil
            audioPathDiagnostics.endSession(session)
            refreshAudioPathSnapshot()
            return
        }
        audioDiagnosticsRefreshController.beginActiveSession()
    }

    private func stopVoicePresentationMeter() {
        voicePresentationCaptureToken &+= 1
        voicePresentationCapture.stop()
        guard let session = voicePresentationDiagnosticsSession else { return }
        voicePresentationDiagnosticsSession = nil
        audioPathDiagnostics.endSession(session)
        audioDiagnosticsRefreshController.endActiveSession()
    }

    private func resetVoicePresentation() {
        voicePresentationGesture.reset()
        isVoicePresentationActive = false
        stopVoicePresentationMeter()
    }

    private func refreshAudioPathSnapshot() {
        let snapshot = audioPathDiagnostics.snapshot()
        guard snapshot != audioPathSnapshot else { return }
        audioPathSnapshot = snapshot
    }

    @discardableResult
    private func reconcileVoiceFunctionMapping(reason: String) -> Bool {
        // While the bridge is disabled the F5 key must stay native (its system
        // mapping was restored on disable); do not re-map it even if the device
        // (re)connects. Re-enabling re-applies the mapping through this same path.
        guard bridgeEnabled else {
            voiceMappingState = .disabled
            return true
        }
        guard let modelNumber = detectedXiaomiModelNumber else {
            voiceMappingState = .waitingForModel
            return true
        }
        guard XiaomiRemoteVariant.detected(fromModelNumber: modelNumber) != nil else {
            voiceMappingState = .unsupported
            return true
        }
        let binding = settings.binding(for: .microphone)
        if case .hardwareFn = binding {
            // Keep the proven device-scoped F5→Fn path for the default voice
            // behaviour. Custom microphone chords are injected from raw HID
            // down/up edges instead, so restore this mapping first to avoid
            // delivering both Fn and the chosen chord.
        } else {
            _ = voiceFunctionKeyLatch.transition(streaming: false)
            guard voiceFunctionMapper.prepareForCustom() else {
                _ = fallBackToHardwareFn(reason: "live_mapping_audit_failed")
                return false
            }
            voiceShortcutStatus = "语音键使用自定义快捷键：\(binding.displayName)"
            voiceMappingState = .custom(binding.displayName)
            return true
        }
        let applied = voiceFunctionMapper.apply()
        AppLogger.shared.write("VOICE FN RECONCILE reason=\(reason) applied=\(applied)")
        switch voiceFunctionMapper.applyState {
        case .applied:
            voiceMappingState = .hardwareFn
        case .waitingForDevice, .idle:
            voiceMappingState = .waitingForDevice
        case .failed:
            voiceMappingState = .failed
        }
        if !isStreaming {
            switch voiceMappingState {
            case .hardwareFn:
                voiceShortcutStatus = "遥控器语音键已硬件映射为 Fn"
            case .failed:
                voiceShortcutStatus = "遥控器 Fn 映射写入后校验失败"
            default:
                voiceShortcutStatus = "等待遥控器 Fn 硬件映射"
            }
        }
        return applied
    }

    /// Rechecks the actual IOHID service at device-adoption time. A custom
    /// microphone binding is allowed only after a stale project-owned F5→Fn has
    /// been removed and read back successfully. Any ambiguity falls back to the
    /// proven hardware-Fn mode before ordinary HID reports can be consumed.
    private func prepareVoiceMappingForHIDAdoption() -> Bool {
        guard bridgeEnabled else { return true }
        guard case .hardwareFn = settings.binding(for: .microphone) else {
            guard voiceFunctionMapper.prepareForCustom(requirePresentTarget: true) else {
                return fallBackToHardwareFn(reason: "device_adoption_audit_failed")
            }
            return true
        }
        return true
    }

    @discardableResult
    private func fallBackToHardwareFn(reason: String) -> Bool {
        settings.setBinding(.hardwareFn, for: .microphone)
        let reconciled = voiceFunctionMapper.apply()
        switch voiceFunctionMapper.applyState {
        case .applied:
            voiceMappingState = .hardwareFn
        case .waitingForDevice, .idle:
            voiceMappingState = .waitingForDevice
        case .failed:
            voiceMappingState = .failed
        }
        voiceShortcutStatus = reconciled
            ? "自定义语音键未通过安全校验；已恢复硬件 Fn"
            : "语音键映射安全校验失败；已停止读取遥控器"
        AppLogger.shared.write(
            "VOICE CUSTOM MAPPING rejected reason=\(reason) fallback_fn=\(reconciled)"
        )
        return reconciled
    }

    @discardableResult
    func setVoiceKeyBinding(_ binding: ButtonBinding) -> Bool {
        guard VoiceBindingChangeGate.canChange(
            isStreaming: isStreaming,
            physicalKeyDown: remoteVoiceKeyIsDown
        ) else {
            voiceShortcutStatus = "语音键仍在按住或语音进行中；松开并结束后再修改"
            return false
        }
        guard settings.binding(for: .microphone) != binding else { return true }

        // Close the injector first. The gate above proves there is no live
        // physical/custom hold to strand while the device mapping changes.
        hidMonitor.stop()
        settings.setBinding(binding, for: .microphone)
        if case .hardwareFn = binding {
        } else {
            settings.customMappingEnabled = true
        }
        let accepted = reconcileVoiceFunctionMapping(reason: "binding_changed")
        applyHIDSettings()
        return accepted
    }

    @discardableResult
    func resetButtonBindings() -> Bool {
        guard VoiceBindingChangeGate.canChange(
            isStreaming: isStreaming,
            physicalKeyDown: remoteVoiceKeyIsDown
        ) else {
            voiceShortcutStatus = "语音键仍在按住或语音进行中；结束后再恢复默认"
            return false
        }
        hidMonitor.stop()
        settings.resetBindings()
        _ = reconcileVoiceFunctionMapping(reason: "bindings_reset")
        applyHIDSettings()
        return true
    }

    @discardableResult
    func setButtonBinding(_ binding: ButtonBinding, for button: RemoteButton) -> Bool {
        if case let .hostCommand(.codex(command)) = binding {
            settings.recordRecent(command)
            refreshCodexDiagnostic(command: command, installIfNeeded: true)
        }
        if button == .microphone {
            return setVoiceKeyBinding(binding)
        }
        settings.setBinding(binding, for: button)
        if case .hostCommand = binding {
        } else {
            codexCommandDiagnostic = .notCodexAction
        }
        return true
    }

    func refreshCodexDiagnostic(for button: RemoteButton) {
        guard case let .hostCommand(.codex(command)) = settings.binding(for: button) else {
            codexDiagnosticGeneration &+= 1
            codexCommandDiagnostic = .notCodexAction
            return
        }
        refreshCodexDiagnostic(command: command, installIfNeeded: false)
    }

    func testButtonBinding(for button: RemoteButton) {
        let binding = settings.binding(for: button)
        if case let .hostCommand(.codex(command)) = binding {
            settings.recordRecent(command)
            let readiness = CodexKeybindingStore.assess(
                command,
                installIfNeeded: true,
                codexLaunchDate: CodexInstallation.current()?.launchDate
            )
            refreshCodexDiagnostic(command: command, installIfNeeded: false)
            guard case .effective = readiness else {
                let diagnostic = CodexCommandDiagnostic.resolved(
                    command: command,
                    readiness: readiness,
                    installation: CodexInstallation.current(),
                    commandExists: nil
                )
                recordActionFeedback(
                    source: "测试 \(button.displayName)",
                    binding: binding,
                    feedback: ActionExecutionFeedback(
                        actionName: binding.displayName,
                        shortcutName: readiness.chord?.displayName,
                        focusStatus: "未聚焦",
                        result: diagnostic.detail,
                        succeeded: false
                    )
                )
                return
            }
        }
        _ = KeyboardInjector.send(binding) { [weak self] feedback in
            self?.recordActionFeedback(
                source: "测试 \(button.displayName)",
                binding: binding,
                feedback: feedback
            )
        }
    }

    func openCodexKeyboardShortcutSettings() {
        let command = CodexCommand.keyboardShortcuts
        let readiness = CodexKeybindingStore.assess(
            command,
            installIfNeeded: true,
            codexLaunchDate: CodexInstallation.current()?.launchDate
        )
        refreshCodexDiagnostic(command: command, installIfNeeded: false)
        guard case .effective = readiness else {
            let diagnostic = CodexCommandDiagnostic.resolved(
                command: command,
                readiness: readiness,
                installation: CodexInstallation.current(),
                commandExists: nil
            )
            latestActionFeedback = RemoteActionFeedback(
                source: "快捷键设置",
                actionName: command.displayName,
                shortcutName: readiness.chord?.displayName ?? "—",
                focusStatus: "未聚焦",
                result: diagnostic.detail,
                succeeded: false
            )
            return
        }
        let binding = ButtonBinding.hostCommand(.codex(command))
        _ = KeyboardInjector.send(binding) { [weak self] feedback in
            self?.recordActionFeedback(
                source: "快捷键设置",
                binding: binding,
                feedback: feedback
            )
        }
    }

    func restartCodexAndVerify(for button: RemoteButton) {
        guard let installation = CodexInstallation.current() else {
            codexCommandDiagnostic = CodexCommandDiagnostic(
                state: .unavailable,
                command: nil,
                shortcut: nil,
                detail: "未安装 Codex"
            )
            return
        }
        let runningApplications = NSRunningApplication.runningApplications(
            withBundleIdentifier: PresetApplication.codex.bundleIdentifier
        )
        guard runningApplications.allSatisfy({ $0.terminate() }) else {
            latestActionFeedback = RemoteActionFeedback(
                source: "重启验证",
                actionName: settings.binding(for: button).displayName,
                shortcutName: "—",
                focusStatus: "Codex 仍在运行",
                result: "Codex 拒绝退出，请手动重启",
                succeeded: false
            )
            return
        }
        codexCommandDiagnostic = CodexCommandDiagnostic(
            state: .checking,
            command: nil,
            shortcut: nil,
            detail: "正在重启 Codex"
        )
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
            let configuration = NSWorkspace.OpenConfiguration()
            configuration.activates = true
            NSWorkspace.shared.openApplication(
                at: installation.applicationURL,
                configuration: configuration
            ) { _, error in
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
                    guard let self else { return }
                    self.latestActionFeedback = RemoteActionFeedback(
                        source: "重启验证",
                        actionName: self.settings.binding(for: button).displayName,
                        shortcutName: "—",
                        focusStatus: error == nil ? "已聚焦 Codex" : "未聚焦",
                        result: error?.localizedDescription ?? "Codex 已重启，正在重新检查",
                        succeeded: error == nil
                    )
                    self.refreshCodexDiagnostic(for: button)
                }
            }
        }
    }

    func exportConfigurationData() throws -> Data {
        try BridgeConfigurationStore.exportData(settings: settings)
    }

    @discardableResult
    func exportConfiguration(to url: URL) -> Bool {
        do {
            try exportConfigurationData().write(to: url, options: .atomic)
            configurationStatus = "配置已导出：\(url.lastPathComponent)"
            AppLogger.shared.write("CONFIG exported file=\(url.lastPathComponent)")
            return true
        } catch {
            configurationStatus = "导出失败：\(error.localizedDescription)"
            AppLogger.shared.write("CONFIG export_failed error=\(error.localizedDescription)")
            return false
        }
    }

    @discardableResult
    func importConfiguration(from url: URL) -> Bool {
        do {
            return importConfigurationData(try Data(contentsOf: url))
        } catch {
            configurationStatus = "导入失败：\(error.localizedDescription)"
            AppLogger.shared.write("CONFIG import_read_failed error=\(error.localizedDescription)")
            return false
        }
    }

    @discardableResult
    func importConfigurationData(_ data: Data) -> Bool {
        do {
            let document = try BridgeConfigurationStore.decode(data)
            let importedVoiceBinding = document.buttonBindings[RemoteButton.microphone.rawValue]
                ?? AppSettings.defaultBindings[.microphone]
                ?? .hardwareFn
            guard VoiceBindingChangeGate.canChange(
                isStreaming: isStreaming,
                physicalKeyDown: remoteVoiceKeyIsDown
            ) else {
                configurationStatus = "语音进行中或语音键仍按住，无法导入"
                return false
            }
            try CodexKeybindingStore.replaceKnownEntries(document.codexKeybindings)
            hidMonitor.stop()
            settings.applyImportedConfiguration(
                buttonBindings: document.buttonBindings,
                favorites: document.favoriteCodexCommands.compactMap(CodexCommand.init(rawValue:)),
                recents: document.recentCodexCommands.compactMap(CodexCommand.init(rawValue:))
            )
            if settings.binding(for: .microphone) != importedVoiceBinding {
                settings.setBinding(importedVoiceBinding, for: .microphone)
            }
            _ = reconcileVoiceFunctionMapping(reason: "configuration_imported")
            applyHIDSettings()
            configurationStatus = "配置已导入；新增 Codex 快捷键需重启 Codex"
            AppLogger.shared.write("CONFIG imported schema=\(document.schemaVersion)")
            return true
        } catch {
            configurationStatus = "导入失败：\((error as? LocalizedError)?.errorDescription ?? error.localizedDescription)"
            AppLogger.shared.write("CONFIG import_failed error=\(error.localizedDescription)")
            return false
        }
    }

    private func refreshCodexDiagnostic(
        command: CodexCommand,
        installIfNeeded: Bool
    ) {
        codexDiagnosticGeneration &+= 1
        let generation = codexDiagnosticGeneration
        let installation = CodexInstallation.current()
        let readiness = CodexKeybindingStore.assess(
            command,
            installIfNeeded: installIfNeeded,
            codexLaunchDate: installation?.launchDate
        )
        codexCommandDiagnostic = .checking(command)
        guard let installation else {
            codexCommandDiagnostic = .resolved(
                command: command,
                readiness: readiness,
                installation: nil,
                commandExists: nil
            )
            return
        }
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let exists = CodexCommandCatalog.contains(command, in: installation.commandCatalogURL)
            DispatchQueue.main.async {
                guard let self, self.codexDiagnosticGeneration == generation else { return }
                self.codexCommandDiagnostic = .resolved(
                    command: command,
                    readiness: readiness,
                    installation: installation,
                    commandExists: exists
                )
            }
        }
    }

    private func recordActionFeedback(
        source: String,
        binding: ButtonBinding,
        feedback: ActionExecutionFeedback
    ) {
        let publish = { [weak self] in
            guard let self else { return }
            if case let .hostCommand(.codex(command)) = binding {
                self.settings.recordRecent(command)
            }
            self.latestActionFeedback = RemoteActionFeedback(
                source: source,
                actionName: feedback.actionName,
                shortcutName: feedback.shortcutName ?? "—",
                focusStatus: feedback.focusStatus,
                result: feedback.result,
                succeeded: feedback.succeeded
            )
        }
        if Thread.isMainThread { publish() } else { DispatchQueue.main.async(execute: publish) }
    }

    private func updateVoiceFunctionKeyState(streaming: Bool) {
        guard case .hardwareFn = settings.binding(for: .microphone) else {
            voiceShortcutStatus = "语音键使用自定义快捷键：\(settings.binding(for: .microphone).displayName)"
            return
        }
        guard let transition = voiceFunctionKeyLatch.transition(streaming: streaming) else { return }
        let shouldHold = transition == .press
        voiceShortcutStatus = shouldHold
            ? "硬件 Fn 已按下；松开语音键即释放"
            : "硬件 Fn 已释放"
        AppLogger.shared.write(
            "VOICE FN HARDWARE \(shouldHold ? "DOWN" : "UP") " +
                "mapping=\(voiceFunctionMapper.isApplied)"
        )
    }
}

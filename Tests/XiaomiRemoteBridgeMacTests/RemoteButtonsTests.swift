import Foundation
import Testing
@testable import XiaomiRemoteBridgeMac

@Suite("Remote buttons")
struct RemoteButtonsTests {
    @Test func parsesRC003ReportOneUsages() {
        let data = Data([0xF1, 0x00, 0x80, 0x00, 0x00, 0x00])
        #expect(RemoteHIDReportParser.usages(reportID: 1, data: data) == Set([UInt16(0xF1), UInt16(0x80)]))
    }

    @Test func acceptsFirmwareReportWithIncludedID() {
        let data = Data([0x01, 0x35, 0x00, 0x00, 0x00, 0x00, 0x00])
        #expect(RemoteHIDReportParser.usages(reportID: 1, data: data) == Set([UInt16(0x35)]))
    }

    @Test func rejectsOtherReportsAndMalformedPayloads() {
        #expect(RemoteHIDReportParser.usages(reportID: 2, data: Data([0, 0])) == nil)
        #expect(RemoteHIDReportParser.usages(reportID: 1, data: Data()) == nil)
        #expect(RemoteHIDReportParser.usages(reportID: 1, data: Data([1])) == nil)
    }

    @Test func everyKnownUsageHasDefaultBinding() {
        for button in Set(RemoteButton.usageMap.values) {
            #expect(AppSettings.defaultBindings[button] != nil, Comment(rawValue: button.rawValue))
        }
    }

    @Test func usesVerifiedRC003UsageTable() {
        #expect(RemoteButton.usageMap == [
            0x3E: .microphone,
            0x28: .ok,
            0x35: .tv,
            0x4A: .home,
            0x4F: .right,
            0x50: .left,
            0x51: .down,
            0x52: .up,
            0x65: .menu,
            0x66: .power,
            0x80: .volumeUp,
            0x81: .volumeDown,
            0xF1: .back,
        ])
    }

    @Test func HIDPermissionGateFailsClosed() {
        #expect(!HIDPermissionGate.canMonitor(
            mappingEnabled: true,
            inputMonitoringGranted: false,
            accessibilityGranted: true
        ))
        #expect(!HIDPermissionGate.canMonitor(
            mappingEnabled: true,
            inputMonitoringGranted: true,
            accessibilityGranted: false
        ))
        #expect(HIDPermissionGate.canMonitor(
            mappingEnabled: true,
            inputMonitoringGranted: true,
            accessibilityGranted: true
        ))
    }

    @Test func HIDPermissionRequestsAreSequentialAndOptIn() {
        #expect(HIDPermissionGate.nextPermissionRequest(
            mappingEnabled: false,
            inputMonitoringGranted: false,
            accessibilityGranted: false
        ) == .none)
        #expect(HIDPermissionGate.nextPermissionRequest(
            mappingEnabled: true,
            inputMonitoringGranted: false,
            accessibilityGranted: false
        ) == .inputMonitoring)
        #expect(HIDPermissionGate.nextPermissionRequest(
            mappingEnabled: true,
            inputMonitoringGranted: true,
            accessibilityGranted: false
        ) == .accessibility)
        #expect(HIDPermissionGate.nextPermissionRequest(
            mappingEnabled: true,
            inputMonitoringGranted: true,
            accessibilityGranted: true
        ) == .none)
    }

    @Test func savedBindingsMergeWithDefaults() throws {
        let suiteName = "XiaomiRemoteBridgeMacTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let saved = try JSONEncoder().encode([RemoteButton.back.rawValue: ButtonAction.disabled])
        defaults.set(saved, forKey: "buttonBindings")
        let settings = AppSettings(defaults: defaults)

        #expect(settings.action(for: .back) == .disabled)
        #expect(settings.action(for: .up) == .arrowUp)
    }

    @Test func migratesLegacyExclusiveToggleToCustomMappingToggle() throws {
        let suiteName = "XiaomiRemoteBridgeMacTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        defaults.set(true, forKey: "exclusiveHID")
        let settings = AppSettings(defaults: defaults)

        #expect(settings.customMappingEnabled)
    }

    @Test func deviceProfileDefaultsToRC003AndPersistsDJISelection() throws {
        let suiteName = "XiaomiRemoteBridgeMacTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let initial = AppSettings(defaults: defaults)
        #expect(initial.selectedDeviceProfile == .xiaomiRC003)
        initial.selectedDeviceProfile = .djiMic2

        let reloaded = AppSettings(defaults: defaults)
        #expect(reloaded.selectedDeviceProfile == .djiMic2)
        #expect(MacDeviceProfile.allCases == [.xiaomiRC003, .djiMic2])
    }

    @Test func xiaomiRemoteVariantDefaultsToProAndPersistsARN9Selection() throws {
        let suiteName = "XiaomiRemoteBridgeMacTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let initial = AppSettings(defaults: defaults)
        #expect(initial.xiaomiRemoteVariant == .rc003Pro)
        #expect(initial.xiaomiRemoteVariant.mappableButtons.contains(.tv))
        initial.xiaomiRemoteVariant = .arn9

        let reloaded = AppSettings(defaults: defaults)
        #expect(reloaded.xiaomiRemoteVariant == .arn9)
        #expect(!reloaded.xiaomiRemoteVariant.mappableButtons.contains(.tv))
        #expect(reloaded.xiaomiRemoteVariant.mappableButtons.contains(.menu))
    }

    @Test func xiaomiRemoteVariantUsesBluetoothModelNumberInsteadOfSharedName() {
        #expect(XiaomiRemoteVariant.detected(fromModelNumber: "ARN9") == .arn9)
        #expect(XiaomiRemoteVariant.detected(fromModelNumber: " arn9\n") == .arn9)
        #expect(XiaomiRemoteVariant.detected(fromModelNumber: "RC003") == .rc003Pro)
        #expect(XiaomiRemoteVariant.detected(fromModelNumber: "UNKNOWN") == nil)
    }

    @Test func launchAtLoginDefaultsOnAndPersistsOptOut() throws {
        let suiteName = "XiaomiRemoteBridgeMacTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let initial = AppSettings(defaults: defaults)
        #expect(initial.launchAtLoginEnabled)
        initial.launchAtLoginEnabled = false

        let reloaded = AppSettings(defaults: defaults)
        #expect(!reloaded.launchAtLoginEnabled)
    }

    @Test func localFnMicrophoneDefaultsOnAndPersistsOptOut() throws {
        let suiteName = "XiaomiRemoteBridgeMacTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let initial = AppSettings(defaults: defaults)
        #expect(initial.localFnMicEnabled)
        initial.localFnMicEnabled = false

        let reloaded = AppSettings(defaults: defaults)
        #expect(!reloaded.localFnMicEnabled)
    }

    @Test func nativeEventDescriptorsCoverPotentialDuplicateEvents() {
        #expect(RemoteButton.up.nativeEvent == .keyboard(keyCode: 126))
        #expect(RemoteButton.ok.nativeEvent == .keyboard(keyCode: 36))
        #expect(RemoteButton.volumeUp.nativeEvent == .systemKey(type: 0))
        #expect(RemoteButton.back.nativeEvent == nil)
    }

    @Test func mouseRightClickActionHasStableRawValueAndDisplayName() {
        #expect(ButtonAction.mouseRightClick.rawValue == "mouseRightClick")
        #expect(ButtonAction.mouseRightClick.displayName == "鼠标右键（当前位置）")
        #expect(ButtonAction.allCases.contains(.mouseRightClick))
    }

    @Test func clarifiedActionsKeepRawValuesWhileRenamingDisplay() {
        #expect(ButtonAction.contextMenu.rawValue == "contextMenu")
        #expect(ButtonAction.contextMenu.displayName == "上下文菜单（Shift-F10）")
        #expect(ButtonAction.appSwitcher.rawValue == "appSwitcher")
        #expect(ButtonAction.appSwitcher.displayName == "切换应用（Command-Tab）")
    }

    @Test func onlyCodexIsSelectableAsPresetAndApplicationsNeverRepeat() {
        let installed = Set([PresetApplication.codex.bundleIdentifier, PresetApplication.chrome.bundleIdentifier])
        let actions = ButtonAction.pickerActions(
            installedBundleIdentifiers: installed,
            current: .openClaude
        )

        #expect(actions.contains(.openCodex))
        #expect(!actions.contains(.openClaude))
        #expect(!actions.contains(.openChrome))
        #expect(ButtonAction.openChrome.presetApplication == .chrome)
        #expect(!ButtonAction.openChrome.allowsRepeat)
        #expect(!ButtonBinding.preset(.openChrome).allowsRepeat)
        #expect(ButtonBinding.preset(.arrowUp).allowsRepeat)
    }

    @Test func nonApplicationActionsAreGroupedOnce() {
        let grouped = ButtonAction.menuSections.flatMap(\.actions)
        let nonApplicationActions = ButtonAction.allCases.filter { $0.presetApplication == nil }
        #expect(grouped.count == nonApplicationActions.count)
        #expect(Set(grouped.map(\.rawValue)) == Set(nonApplicationActions.map(\.rawValue)))
        #expect(ButtonAction.openCodex.displayName == "打开并聚焦 Codex")
    }

    @Test func customApplicationBindingRoundTrips() throws {
        let url = URL(fileURLWithPath: "/Applications/Example.app")
        let application = CustomApplication(url: url)
        let binding = ButtonBinding.application(application)
        let decoded = try JSONDecoder().decode(
            ButtonBinding.self,
            from: JSONEncoder().encode(binding)
        )

        #expect(decoded == binding)
        #expect(binding.displayName == "打开 Example")
        #expect(!binding.allowsRepeat)
    }

    @Test func codexCommandsKeepStableIdentifiersAndKeyboardFallbacks() throws {
        let expected: [(CodexCommand, String, KeyChord)] = [
            (.approve, "approval.approve", KeyChord(keyCode: 36, keyLabel: "Return", modifiers: [])),
            (.decline, "approval.decline", KeyChord(keyCode: 53, keyLabel: "Escape", modifiers: [])),
            (.submit, "composer.submit", KeyChord(keyCode: 36, keyLabel: "Return", modifiers: [])),
            (.newTask, "newTask", KeyChord(keyCode: 45, keyLabel: "N", modifiers: [.command])),
            (.archiveTask, "archiveThread", KeyChord(keyCode: 0, keyLabel: "A", modifiers: [.command, .shift])),
            (.toggleTaskPin, "toggleThreadPin", KeyChord(keyCode: 35, keyLabel: "P", modifiers: [.command, .option])),
            (.settings, "settings", KeyChord(keyCode: 43, keyLabel: ",", modifiers: [.command])),
            (.toggleTerminal, "toggleTerminal", KeyChord(keyCode: 50, keyLabel: "`", modifiers: [.control])),
            (.openBrowserTab, "openBrowserTab", KeyChord(keyCode: 17, keyLabel: "T", modifiers: [.command])),
            (.toggleSidebar, "toggleSidebar", KeyChord(keyCode: 11, keyLabel: "B", modifiers: [.command])),
            (.openFolder, "openFolder", KeyChord(keyCode: 31, keyLabel: "O", modifiers: [.command])),
            (.openSideChat, "openSideChat", KeyChord(keyCode: 1, keyLabel: "S", modifiers: [.command, .option])),
            (.navigateBack, "navigateBack", KeyChord(keyCode: 33, keyLabel: "[", modifiers: [.command])),
            (.navigateForward, "navigateForward", KeyChord(keyCode: 30, keyLabel: "]", modifiers: [.command])),
            (.environmentAction, "environmentAction1", KeyChord(keyCode: 2, keyLabel: "D", modifiers: [.command, .shift])),
            (.startVoiceMode, "composer.startVoiceMode", KeyChord(keyCode: 9, keyLabel: "V", modifiers: [.control, .shift])),
            (.startDictation, "composer.startDictation", KeyChord(keyCode: 2, keyLabel: "D", modifiers: [.control, .shift])),
        ]

        #expect(expected.count == 17)
        #expect(CodexCommand.allCases.count == 103)
        for (command, identifier, fallback) in expected {
            let hostCommand = HostCommand.codex(command)
            #expect(hostCommand.identifier == identifier)
            #expect(hostCommand.targetApplication == .codex)
            #expect(hostCommand.keyboardFallback == fallback)
            #expect(command.isExternallyCallable)
        }


        let privateCommands: [CodexCommand] = [
            .toggleFastMode, .forkThread, .feedback, .copyConversationMarkdown,
            .toggleReviewTab, .gitCommit, .gitCreateDraftPullRequest, .gitCreateBranch,
            .gitMergePullRequest, .gitCreatePullRequest, .addPhotos, .manageTasks,
            .increaseReasoningEffort, .decreaseReasoningEffort, .addFiles, .openSkills,
        ]
        #expect(privateCommands.count == 16)
        for command in privateCommands {
            #expect(command.keyboardFallback == nil)
            #expect(command.managedKeyboardFallback != nil)
            #expect(command.usesManagedKeyboardFallback)
            #expect(command.isExternallyCallable)
        }

        let codexMicroIdentifiers = Set([
            "composer.toggleFastMode", "approval.approve", "approval.decline", "forkThread",
            "composer.submit", "feedback", "toggleTerminal", "copyConversationMarkdown",
            "archiveThread", "newTask", "openBrowserTab", "toggleThreadPin",
            "toggleReviewTab", "environmentAction1", "git.commit",
            "git.createDraftPullRequest", "git.createBranch", "git.mergePullRequest",
            "git.createPullRequest", "composer.addPhotos", "settings", "openSideChat",
            "manageTasks", "composer.increaseReasoningEffort",
            "composer.decreaseReasoningEffort", "openFolder", "composer.addFiles", "openSkills",
        ])
        #expect(codexMicroIdentifiers.count == 28)
        #expect(codexMicroIdentifiers.isSubset(of: Set(CodexCommand.allCases.map(\.rawValue))))

        let actionCommands = CodexCommand.actionMenuSections.flatMap(\.commands)
        let shortcutCommands = CodexCommand.shortcutMenuSections.flatMap(\.commands)
        let expectedShortcutIdentifiers = Set([
            "newProjectlessTask", "quickChat", "temporaryChat", "openThreadInNewWindow",
            "openControlWindow", "toggleDebugModal", "undoAppAction", "redoAppAction",
            "composer.openModelPicker", "composer.openProjectPicker", "composer.startVoiceMode",
            "realtimeVoice.toggleMicrophoneMute", "realtimeVoice.toggleOutputMute",
            "realtimeVoice.endCall", "composer.startDictation", "composer.captureAppshot",
            "composer.cycleReasoningEffort", "composer.togglePlanMode",
            "composer.toggleWorktreeMode", "composer.toggleWorkRunLocation",
            "git.openPullRequest", "openAvatarOverlay", "searchChats", "togglePriorityFilter",
            "previousTab", "previousThread", "previousRecentThread", "nextTab", "nextThread",
            "nextRecentThread", "switchToMode1", "switchToMode2", "switchToMode3",
            "codexMicroSettings", "mcpSettings", "personalitySettings", "importExternalAgent",
            "keyboardShortcuts", "showKeyboardShortcuts", "clearAllUnreads", "forceReloadSkills",
            "toggleBottomPanel", "togglePinnedSummary", "toggleBrowserPanel", "openReviewTab",
            "toggleSidePanel", "toggleMaximizeSidePanel", "findInThread", "goToLine",
            "focusBrowserAddressBar", "navigateBrowserBack", "navigateBrowserForward", "logOut",
            "environmentAction2", "environmentAction3", "environmentAction4",
            "environmentAction5", "environmentAction6", "environmentAction7",
            "environmentAction8", "environmentAction9", "thread1", "thread2", "thread3",
            "thread4", "thread5", "thread6", "thread7", "thread8", "thread9",
            "hotkeyWindow", "toggleFileTreePanel",
        ])
        #expect(actionCommands.count == 31)
        #expect(shortcutCommands.count == 72)
        #expect(Set(shortcutCommands.map(\.rawValue)) == expectedShortcutIdentifiers)
        #expect(Set(actionCommands).isDisjoint(with: Set(shortcutCommands)))
        #expect(Set(actionCommands + shortcutCommands) == Set(CodexCommand.allCases))

        let unavailableCommands = Set(CodexCommand.allCases.filter { !$0.isExternallyCallable })
        #expect(unavailableCommands == [.captureAppshot, .codexMicroSettings])
        #expect(shortcutCommands.filter(\.isExternallyCallable).count == 70)

        let managedCommands = CodexCommand.allCases.filter(\.usesManagedKeyboardFallback)
        #expect(managedCommands.count == 47)
        #expect(Set(managedCommands.compactMap(\.managedKeyboardFallback)).count == 47)
        for command in managedCommands {
            let chord = try #require(command.managedKeyboardFallback)
            #expect(KeyChord(codexAccelerator: chord.codexAccelerator) == chord)
        }
    }

    @Test func codexHostCommandBindingRoundTripsAndPersists() throws {
        let binding = ButtonBinding.hostCommand(.codex(.toggleSidebar))
        let decoded = try JSONDecoder().decode(
            ButtonBinding.self,
            from: JSONEncoder().encode(binding)
        )
        #expect(decoded == binding)
        #expect(binding.displayName == "Codex：开关侧栏")
        #expect(!binding.allowsRepeat)

        let suiteName = "XiaomiRemoteBridgeMacTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set(
            try JSONEncoder().encode([RemoteButton.menu.rawValue: binding]),
            forKey: "buttonBindingsV2"
        )
        #expect(AppSettings(defaults: defaults).binding(for: .menu) == binding)
    }

    @Test func codexHostCommandOpensCodexAndPostsOnlyToItsProcess() {
        let command = HostCommand.codex(.toggleSidebar)
        let codexURL = URL(fileURLWithPath: "/Applications/ChatGPT.app")
        let codexProcessIdentifier: pid_t = 4_242
        var openedApplication: PresetApplication?
        var posted: (pid_t, KeyChord)?

        #expect(KeyboardInjector.send(
            command,
            applicationURL: { _ in codexURL },
            applicationOpener: { _, application, completion in
                openedApplication = application
                completion(codexProcessIdentifier, nil)
            },
            accessibilityTrusted: { true },
            targetKeyPoster: { processIdentifier, chord in
                posted = (processIdentifier, chord)
                return true
            }
        ))
        #expect(openedApplication == .codex)
        #expect(posted?.0 == codexProcessIdentifier)
        #expect(posted?.1 == command.keyboardFallback)
    }

    @Test func missingCodexShortcutSkipsActionWithoutStoppingHIDMonitor() {
        var requestedApplicationURL = false
        var openedApplication = false
        var postedKey = false

        #expect(KeyboardInjector.send(
            .codex(.forkThread),
            applicationURL: { _ in
                requestedApplicationURL = true
                return URL(fileURLWithPath: "/Applications/ChatGPT.app")
            },
            applicationOpener: { _, _, _ in openedApplication = true },
            accessibilityTrusted: { true },
            targetKeyPoster: { _, _ in
                postedKey = true
                return true
            },
            shortcutResolver: { _ in nil }
        ))
        #expect(!requestedApplicationURL)
        #expect(!openedApplication)
        #expect(!postedKey)
    }

    @Test func managedCodexCommandOpensCodexAndPostsAfterScheduling() {
        let command = HostCommand.codex(.forkThread)
        let codexURL = URL(fileURLWithPath: "/Applications/ChatGPT.app")
        var posted: (pid_t, KeyChord)?
        var scheduled = false

        #expect(KeyboardInjector.send(
            command,
            applicationURL: { _ in codexURL },
            applicationOpener: { _, _, completion in completion(4_242, nil) },
            accessibilityTrusted: { true },
            targetKeyPoster: { processIdentifier, chord in
                posted = (processIdentifier, chord)
                return true
            },
            shortcutResolver: { hostCommand in
                guard case let .codex(codexCommand) = hostCommand else { return nil }
                return codexCommand.managedKeyboardFallback
            },
            managedShortcutScheduler: { action in
                scheduled = true
                action()
            }
        ))
        #expect(scheduled)
        #expect(posted?.0 == 4_242)
        #expect(posted?.1 == CodexCommand.forkThread.managedKeyboardFallback)
    }

    @Test func globalCodexShortcutUsesTheSystemHotkeyPath() throws {
        let command = HostCommand.codex(.hotkeyWindow)
        let shortcut = try #require(CodexCommand.hotkeyWindow.managedKeyboardFallback)
        var targeted = false
        var globallyPosted: KeyChord?

        #expect(KeyboardInjector.send(
            command,
            applicationURL: { _ in URL(fileURLWithPath: "/Applications/ChatGPT.app") },
            applicationOpener: { _, _, completion in completion(4_242, nil) },
            accessibilityTrusted: { true },
            targetKeyPoster: { _, _ in
                targeted = true
                return true
            },
            globalKeyPoster: { chord in
                globallyPosted = chord
                return true
            },
            shortcutResolver: { _ in shortcut },
            managedShortcutScheduler: { $0() }
        ))
        #expect(!targeted)
        #expect(globallyPosted == shortcut)
    }

    @Test func managedCodexKeybindingIsAddedWithoutReplacingOtherEntries() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        let url = directory.appendingPathComponent("keybindings.json")
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let existing = [CodexKeybindingEntry(command: "newTask", key: "Command+N")]
        try JSONEncoder().encode(existing).write(to: url)

        let installed = CodexKeybindingStore.resolveOrInstall(.forkThread, at: url)
        #expect(installed == CodexCommand.forkThread.managedKeyboardFallback)
        let entries = try JSONDecoder().decode(
            [CodexKeybindingEntry].self,
            from: Data(contentsOf: url)
        )
        #expect(entries.contains(existing[0]))
        #expect(entries.contains(CodexKeybindingEntry(
            command: CodexCommand.forkThread.rawValue,
            key: installed?.codexAccelerator
        )))
        #expect(CodexKeybindingStore.resolveOrInstall(.forkThread, at: url) == installed)
        #expect(try JSONDecoder().decode(
            [CodexKeybindingEntry].self,
            from: Data(contentsOf: url)
        ).filter { $0.command == CodexCommand.forkThread.rawValue }.count == 1)
    }

    @Test func managedCodexKeybindingUsesCustomShortcutAndRespectsExplicitDisable() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        let url = directory.appendingPathComponent("keybindings.json")
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        let custom = [CodexKeybindingEntry(command: CodexCommand.forkThread.rawValue, key: "Command+Shift+F12")]
        try JSONEncoder().encode(custom).write(to: url)
        #expect(CodexKeybindingStore.resolveOrInstall(.forkThread, at: url) == KeyChord(
            keyCode: 111,
            keyLabel: "F12",
            modifiers: [.command, .shift]
        ))

        let disabled = [CodexKeybindingEntry(command: CodexCommand.forkThread.rawValue, key: nil)]
        try JSONEncoder().encode(disabled).write(to: url)
        #expect(CodexKeybindingStore.resolveOrInstall(.forkThread, at: url) == nil)
    }

    @Test func codexKeybindingStoreHonorsOverridesForCommandsWithDefaults() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        let url = directory.appendingPathComponent("keybindings.json")
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        let custom = [CodexKeybindingEntry(command: CodexCommand.newTask.rawValue, key: "Control+Option+N")]
        try JSONEncoder().encode(custom).write(to: url)
        #expect(CodexKeybindingStore.resolveOrInstall(.newTask, at: url) == KeyChord(
            keyCode: 45,
            keyLabel: "N",
            modifiers: [.control, .option]
        ))

        let disabled = [CodexKeybindingEntry(command: CodexCommand.newTask.rawValue, key: nil)]
        try JSONEncoder().encode(disabled).write(to: url)
        #expect(CodexKeybindingStore.resolveOrInstall(.newTask, at: url) == nil)
    }

    @Test func codexLaunchRequestsAccessibilityComposerFocus() {
        var focusedApplication: PresetApplication?
        var focusedProcessIdentifier: pid_t?

        #expect(KeyboardInjector.send(
            .openCodex,
            applicationURL: { _ in URL(fileURLWithPath: "/Applications/Codex.app") },
            applicationOpener: { _, _, completion in completion(4_242, nil) },
            applicationFocuser: { _, application, processIdentifier, _ in
                focusedApplication = application
                focusedProcessIdentifier = processIdentifier
            }
        ))
        #expect(PresetApplication.codex.focusStrategy == .accessibilityComposer)
        #expect(focusedApplication == .codex)
        #expect(focusedProcessIdentifier == 4_242)
    }

    @Test func composerCandidateRankingPrefersCodexMessageInput() {
        let windowFrame = CGRect(x: 0, y: 0, width: 1_000, height: 800)
        let candidates = [
            KeyboardInjector.AccessibilityTextCandidate(
                role: "AXTextField",
                identifier: "global-search",
                title: "Search",
                description: "",
                help: "",
                placeholder: "Search conversations",
                context: "",
                frame: CGRect(x: 100, y: 60, width: 500, height: 36),
                enabled: true
            ),
            KeyboardInjector.AccessibilityTextCandidate(
                role: "AXTextArea",
                identifier: "prompt-editor",
                title: "Message ChatGPT",
                description: "",
                help: "",
                placeholder: "Message ChatGPT",
                context: "conversation composer",
                frame: CGRect(x: 100, y: 620, width: 800, height: 120),
                enabled: true
            ),
        ]

        #expect(KeyboardInjector.bestComposerCandidateIndex(
            candidates,
            windowFrame: windowFrame
        ) == 1)
        #expect(KeyboardInjector.composerCandidateScore(candidates[0], windowFrame: windowFrame) == nil)
    }

    @Test func menuDefaultBindingStaysContextMenu() {
        #expect(AppSettings.defaultBindings[.menu] == .preset(.contextMenu))
        #expect(AppSettings.defaultBindings[.tv] == .preset(.appSwitcher))
        #expect(AppSettings.defaultBindings[.microphone] == .hardwareFn)
    }

    @Test func legacyActionJSONStillDecodesToSameActions() throws {
        let json = Data(#"{"menu":"contextMenu","tv":"appSwitcher"}"#.utf8)
        let decoded = try JSONDecoder().decode([String: ButtonAction].self, from: json)
        #expect(decoded["menu"] == .contextMenu)
        #expect(decoded["tv"] == .appSwitcher)
    }

    @Test func mouseRightClickBindingPersistsAndReloads() throws {
        let suiteName = "XiaomiRemoteBridgeMacTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let saved = try JSONEncoder().encode([RemoteButton.menu.rawValue: ButtonAction.mouseRightClick])
        defaults.set(saved, forKey: "buttonBindings")
        let settings = AppSettings(defaults: defaults)

        #expect(settings.action(for: .menu) == .mouseRightClick)
        #expect(settings.action(for: .tv) == .appSwitcher)
    }

    @Test func customShortcutBindingPersistsAndMergesDefaults() throws {
        let suiteName = "XiaomiRemoteBridgeMacTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let chord = KeyChord(keyCode: 35, keyLabel: "P", modifiers: [.command, .shift])
        let saved: [String: ButtonBinding] = [
            RemoteButton.menu.rawValue: .shortcut(chord),
            RemoteButton.microphone.rawValue: .shortcut(chord),
        ]
        defaults.set(try JSONEncoder().encode(saved), forKey: "buttonBindingsV2")

        let settings = AppSettings(defaults: defaults)
        #expect(settings.binding(for: .menu) == .shortcut(chord))
        #expect(settings.binding(for: .microphone) == .shortcut(chord))
        #expect(settings.binding(for: .back) == .preset(.deleteBackward))
        #expect(chord.displayName == "⇧⌘P")
    }

    @Test func heldCustomChordRetainsStateUntilReleaseDeliverySucceeds() {
        let chord = KeyChord(keyCode: 35, keyLabel: "P", modifiers: [.command])
        var latch = HeldKeyChordLatch()
        latch.press(chord)
        #expect(!latch.release { _ in false })
        #expect(latch.chord == chord)
        #expect(latch.release { _ in true })
        #expect(!latch.isHeld)
    }

    @Test func voiceBindingChangesFailClosedWhileHeldOrStreaming() {
        #expect(VoiceBindingChangeGate.canChange(isStreaming: false, physicalKeyDown: false))
        #expect(!VoiceBindingChangeGate.canChange(isStreaming: true, physicalKeyDown: false))
        #expect(!VoiceBindingChangeGate.canChange(isStreaming: false, physicalKeyDown: true))
    }
}

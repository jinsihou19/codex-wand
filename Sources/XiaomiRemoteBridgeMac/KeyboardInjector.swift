import AppKit
import ApplicationServices
import CoreGraphics
import Foundation

struct ActionExecutionFeedback: Equatable {
    let actionName: String
    let shortcutName: String?
    let focusStatus: String
    let result: String
    let succeeded: Bool
}

enum KeyboardInjector {
    typealias ApplicationOpener = (
        URL,
        PresetApplication,
        @escaping (pid_t?, Error?) -> Void
    ) -> Void
    typealias ApplicationFocuser = (URL, PresetApplication, pid_t, UInt64) -> Void
    typealias TargetKeyPoster = (pid_t, KeyChord) -> Bool
    typealias GlobalKeyPoster = (KeyChord) -> Bool
    typealias HostCommandShortcutResolver = (HostCommand) -> KeyChord?
    typealias ActionScheduler = (@escaping () -> Void) -> Void
    typealias ActionReporter = (ActionExecutionFeedback) -> Void

    struct AccessibilityTextCandidate: Equatable {
        let role: String
        let identifier: String
        let title: String
        let description: String
        let help: String
        let placeholder: String
        let context: String
        let frame: CGRect?
        let enabled: Bool
        let focused: Bool
        let selectedContext: Bool

        init(
            role: String,
            identifier: String,
            title: String,
            description: String,
            help: String,
            placeholder: String,
            context: String,
            frame: CGRect?,
            enabled: Bool,
            focused: Bool = false,
            selectedContext: Bool = false
        ) {
            self.role = role
            self.identifier = identifier
            self.title = title
            self.description = description
            self.help = help
            self.placeholder = placeholder
            self.context = context
            self.frame = frame
            self.enabled = enabled
            self.focused = focused
            self.selectedContext = selectedContext
        }
    }

    static let syntheticEventMarker: Int64 = 0x5849_414F
    private static let focusRequests = ApplicationFocusRequestGate()
    private static let focusQueue = DispatchQueue(
        label: "XiaomiRemoteBridge.application-focus",
        qos: .userInitiated
    )
    static let accessibilityChildAttributes = [
        "AXChildrenInNavigationOrder",
        kAXVisibleChildrenAttribute,
        kAXContentsAttribute,
        kAXChildrenAttribute,
    ]
    static let maximumAccessibilityTraversalCount = 5_000

    static var isAccessibilityTrusted: Bool {
        AXIsProcessTrusted()
    }

    @discardableResult
    static func requestAccessibilityAccess() -> Bool {
        let options = [
            kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true
        ] as CFDictionary
        return AXIsProcessTrustedWithOptions(options)
    }

    @discardableResult
    static func send(
        _ action: ButtonAction,
        applicationURL: (String) -> URL? = {
            NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0)
        },
        applicationOpener: ApplicationOpener = openApplication,
        applicationFocuser: @escaping ApplicationFocuser = focusApplication,
        reporter: ActionReporter? = nil
    ) -> Bool {
        guard action != .disabled else {
            reporter?(ActionExecutionFeedback(
                actionName: action.displayName,
                shortcutName: nil,
                focusStatus: "未改变",
                result: "动作已禁用",
                succeeded: true
            ))
            return true
        }
        if let application = action.presetApplication {
            let focusRequestID = focusRequests.begin()
            open(
                application,
                focusRequestID: focusRequestID,
                applicationURL: applicationURL,
                applicationOpener: applicationOpener,
                applicationFocuser: applicationFocuser,
                actionName: action.displayName,
                reporter: reporter
            )
            return true
        }
        guard isAccessibilityTrusted else {
            reporter?(ActionExecutionFeedback(
                actionName: action.displayName,
                shortcutName: shortcutName(for: action),
                focusStatus: "当前应用",
                result: "缺少辅助功能权限",
                succeeded: false
            ))
            return false
        }

        switch action {
        case .disabled:
            return true
        case .escape:
            postKey(code: 53)
        case .returnKey:
            postKey(code: 36)
        case .arrowUp:
            postKey(code: 126)
        case .arrowDown:
            postKey(code: 125)
        case .arrowLeft:
            postKey(code: 123)
        case .arrowRight:
            postKey(code: 124)
        case .deleteBackward:
            postKey(code: 51)
        case .showDesktop:
            postKey(code: 103, flags: .maskSecondaryFn)
        case .contextMenu:
            postKey(code: 109, flags: .maskShift)
        case .appSwitcher:
            postKey(code: 48, flags: .maskCommand)
        case .mouseRightClick:
            let posted = postRightClick()
            reporter?(ActionExecutionFeedback(
                actionName: action.displayName,
                shortcutName: nil,
                focusStatus: "当前应用",
                result: posted ? "已发送" : "事件创建失败",
                succeeded: posted
            ))
            return posted
        case .volumeUp:
            postSystemKey(type: 0)
        case .volumeDown:
            postSystemKey(type: 1)
        case .volumeMute:
            postSystemKey(type: 7)
        case .playPause:
            postSystemKey(type: 16)
        case .openRemoteMic, .openCodex, .openClaude, .openCmux, .openWeChat, .openCursor, .openXcode,
             .openSlack, .openWeCom, .openNeteaseMusic, .openChrome, .openSafari, .openZed:
            break
        }
        reporter?(ActionExecutionFeedback(
            actionName: action.displayName,
            shortcutName: shortcutName(for: action),
            focusStatus: "当前应用",
            result: "已发送",
            succeeded: true
        ))
        return true
    }

    private static func open(
        _ application: PresetApplication,
        focusRequestID: UInt64,
        applicationURL: (String) -> URL?,
        applicationOpener: ApplicationOpener,
        applicationFocuser: @escaping ApplicationFocuser,
        actionName: String,
        reporter: ActionReporter?
    ) {
        guard let url = applicationURL(application.bundleIdentifier) else {
            AppLogger.shared.write("APP ACTION unavailable bundle=\(application.bundleIdentifier)")
            reporter?(ActionExecutionFeedback(
                actionName: actionName,
                shortcutName: nil,
                focusStatus: "未聚焦",
                result: "应用未安装",
                succeeded: false
            ))
            return
        }

        applicationOpener(url, application) { processIdentifier, error in
            if let error {
                AppLogger.shared.write(
                    "APP ACTION failed bundle=\(application.bundleIdentifier) error=\(error.localizedDescription)"
                )
                reporter?(ActionExecutionFeedback(
                    actionName: actionName,
                    shortcutName: nil,
                    focusStatus: "未聚焦",
                    result: error.localizedDescription,
                    succeeded: false
                ))
            } else {
                AppLogger.shared.write("APP ACTION opened bundle=\(application.bundleIdentifier)")
                if application.focusStrategy != nil, let processIdentifier {
                    applicationFocuser(url, application, processIdentifier, focusRequestID)
                }
                reporter?(ActionExecutionFeedback(
                    actionName: actionName,
                    shortcutName: nil,
                    focusStatus: processIdentifier == nil ? "已打开" : "已聚焦",
                    result: "应用已打开",
                    succeeded: true
                ))
            }
        }
    }

    private static func openApplication(
        at url: URL,
        application: PresetApplication,
        completion: @escaping (pid_t?, Error?) -> Void
    ) {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        configuration.createsNewApplicationInstance = false
        NSWorkspace.shared.openApplication(at: url, configuration: configuration) { runningApplication, error in
            completion(runningApplication?.processIdentifier, error)
        }
    }

    @discardableResult
    static func send(_ binding: ButtonBinding, reporter: ActionReporter? = nil) -> Bool {
        switch binding {
        case let .preset(action): return send(action, reporter: reporter)
        case let .application(application):
            open(application, reporter: reporter)
            return true
        case let .shortcut(chord):
            let posted = send(chord, edge: nil)
            reporter?(ActionExecutionFeedback(
                actionName: chord.displayName,
                shortcutName: chord.displayName,
                focusStatus: "当前应用",
                result: posted ? "已发送" : "缺少辅助功能权限",
                succeeded: posted
            ))
            return posted
        case let .hostCommand(command): return send(command, reporter: reporter)
        case .hardwareFn:
            reporter?(ActionExecutionFeedback(
                actionName: binding.displayName,
                shortcutName: nil,
                focusStatus: "未改变",
                result: "硬件 Fn 需要使用实体语音键验证",
                succeeded: false
            ))
            return true
        }
    }

    @discardableResult
    static func send(
        _ command: HostCommand,
        applicationURL: (String) -> URL? = {
            NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0)
        },
        applicationOpener: ApplicationOpener = openApplication,
        accessibilityTrusted: () -> Bool = { isAccessibilityTrusted },
        targetKeyPoster: @escaping TargetKeyPoster = postKey,
        globalKeyPoster: @escaping GlobalKeyPoster = { send($0, edge: nil) },
        shortcutResolver: HostCommandShortcutResolver = resolveShortcut,
        managedShortcutScheduler: @escaping ActionScheduler = scheduleManagedShortcut,
        reporter: ActionReporter? = nil
    ) -> Bool {
        guard let fallback = shortcutResolver(command) else {
            AppLogger.shared.write(
                "HOST COMMAND unavailable id=\(command.identifier) reason=missing_shortcut"
            )
            reporter?(ActionExecutionFeedback(
                actionName: command.displayName,
                shortcutName: nil,
                focusStatus: "未聚焦",
                result: "快捷键未配置或存在冲突",
                succeeded: false
            ))
            return true
        }
        guard accessibilityTrusted() else {
            reporter?(ActionExecutionFeedback(
                actionName: command.displayName,
                shortcutName: fallback.displayName,
                focusStatus: "未聚焦",
                result: "缺少辅助功能权限",
                succeeded: false
            ))
            return false
        }
        let application = command.targetApplication
        guard let url = applicationURL(application.bundleIdentifier) else {
            AppLogger.shared.write(
                "HOST COMMAND unavailable id=\(command.identifier) bundle=\(application.bundleIdentifier)"
            )
            reporter?(ActionExecutionFeedback(
                actionName: command.displayName,
                shortcutName: fallback.displayName,
                focusStatus: "未聚焦",
                result: "Codex 未安装",
                succeeded: false
            ))
            return true
        }
        applicationOpener(url, application) { processIdentifier, error in
            if let error {
                AppLogger.shared.write(
                    "HOST COMMAND failed id=\(command.identifier) error=\(error.localizedDescription)"
                )
                reporter?(ActionExecutionFeedback(
                    actionName: command.displayName,
                    shortcutName: fallback.displayName,
                    focusStatus: "未聚焦",
                    result: error.localizedDescription,
                    succeeded: false
                ))
                return
            }
            guard let processIdentifier else {
                AppLogger.shared.write(
                    "HOST COMMAND failed id=\(command.identifier) reason=missing_process"
                )
                reporter?(ActionExecutionFeedback(
                    actionName: command.displayName,
                    shortcutName: fallback.displayName,
                    focusStatus: "已打开，未取得进程",
                    result: "无法投递快捷键",
                    succeeded: false
                ))
                return
            }
            let postShortcut = {
                let posted = command.isSystemGlobalShortcut
                    ? globalKeyPoster(fallback)
                    : targetKeyPoster(processIdentifier, fallback)
                guard posted else {
                    AppLogger.shared.write(
                        "HOST COMMAND failed id=\(command.identifier) reason=event_creation"
                    )
                    reporter?(ActionExecutionFeedback(
                        actionName: command.displayName,
                        shortcutName: fallback.displayName,
                        focusStatus: "已聚焦 Codex",
                        result: "事件创建失败",
                        succeeded: false
                    ))
                    return
                }
                AppLogger.shared.write(
                    "HOST COMMAND id=\(command.identifier) fallback=\(fallback.displayName)"
                )
                reporter?(ActionExecutionFeedback(
                    actionName: command.displayName,
                    shortcutName: fallback.displayName,
                    focusStatus: "已聚焦 Codex",
                    result: "快捷键已发送",
                    succeeded: true
                ))
            }
            if command.usesManagedKeyboardFallback {
                managedShortcutScheduler(postShortcut)
            } else {
                postShortcut()
            }
        }
        return true
    }

    private static func resolveShortcut(_ command: HostCommand) -> KeyChord? {
        switch command {
        case let .codex(codexCommand):
            return CodexKeybindingStore.resolveOrInstall(codexCommand)
        }
    }

    private static func scheduleManagedShortcut(_ action: @escaping () -> Void) {
        focusQueue.asyncAfter(deadline: .now() + .milliseconds(500), execute: action)
    }

    private static func open(_ application: CustomApplication, reporter: ActionReporter? = nil) {
        guard let url = application.resolvedURL else {
            AppLogger.shared.write("APP ACTION unavailable path=\(application.path)")
            reporter?(ActionExecutionFeedback(
                actionName: application.displayName,
                shortcutName: nil,
                focusStatus: "未聚焦",
                result: "应用不存在",
                succeeded: false
            ))
            return
        }

        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        configuration.createsNewApplicationInstance = false
        NSWorkspace.shared.openApplication(at: url, configuration: configuration) { _, error in
            if let error {
                AppLogger.shared.write(
                    "APP ACTION failed path=\(application.path) error=\(error.localizedDescription)"
                )
                reporter?(ActionExecutionFeedback(
                    actionName: application.displayName,
                    shortcutName: nil,
                    focusStatus: "未聚焦",
                    result: error.localizedDescription,
                    succeeded: false
                ))
            } else {
                AppLogger.shared.write("APP ACTION opened path=\(application.path)")
                reporter?(ActionExecutionFeedback(
                    actionName: application.displayName,
                    shortcutName: nil,
                    focusStatus: "已聚焦",
                    result: "应用已打开",
                    succeeded: true
                ))
            }
        }
    }

    private static func shortcutName(for action: ButtonAction) -> String? {
        switch action {
        case .escape: return "Escape"
        case .returnKey: return "Return"
        case .arrowUp: return "↑"
        case .arrowDown: return "↓"
        case .arrowLeft: return "←"
        case .arrowRight: return "→"
        case .deleteBackward: return "Delete"
        case .showDesktop: return "Fn-F11"
        case .contextMenu: return "Shift-F10"
        case .appSwitcher: return "Command-Tab"
        case .disabled, .mouseRightClick, .volumeUp, .volumeDown, .volumeMute,
             .playPause, .openRemoteMic, .openCodex, .openClaude, .openCmux,
             .openWeChat, .openCursor, .openXcode, .openSlack, .openWeCom,
             .openNeteaseMusic, .openChrome, .openSafari, .openZed:
            return nil
        }
    }

    /// Sends either one edge (for a hold-style binding such as the microphone
    /// key) or an atomic tap. Every event is constructed before anything is
    /// posted, so construction failure cannot leave a half-delivered chord.
    @discardableResult
    static func send(_ chord: KeyChord, edge: RemoteEventEdge?) -> Bool {
        guard chord.isValid,
              isAccessibilityTrusted,
              let source = CGEventSource(stateID: .hidSystemState)
        else { return false }
        let flags = cgFlags(for: chord.modifiers)

        func makeEvent(isDown: Bool) -> CGEvent? {
            guard let event = CGEvent(
                keyboardEventSource: source,
                virtualKey: CGKeyCode(chord.keyCode),
                keyDown: isDown
            ) else { return nil }
            event.flags = flags
            event.setIntegerValueField(.eventSourceUserData, value: syntheticEventMarker)
            return event
        }

        switch edge {
        case .down:
            guard let event = makeEvent(isDown: true) else { return false }
            event.post(tap: .cghidEventTap)
        case .up:
            guard let event = makeEvent(isDown: false) else { return false }
            event.post(tap: .cghidEventTap)
        case nil:
            guard let down = makeEvent(isDown: true),
                  let up = makeEvent(isDown: false)
            else { return false }
            down.post(tap: .cghidEventTap)
            up.post(tap: .cghidEventTap)
        }
        return true
    }

    private static func focusApplication(
        at applicationURL: URL,
        application: PresetApplication,
        processIdentifier: pid_t,
        requestID: UInt64
    ) {
        guard focusRequests.isCurrent(requestID),
              application.focusStrategy == .accessibilityComposer
        else { return }
        scheduleAccessibilityComposerFocus(
            application: application,
            processIdentifier: processIdentifier,
            requestID: requestID,
            attempt: 0
        )
    }

    private static func scheduleAccessibilityComposerFocus(
        application: PresetApplication,
        processIdentifier: pid_t,
        requestID: UInt64,
        attempt: Int
    ) {
        let maximumAttempts = 8
        let delay: DispatchTimeInterval = attempt == 0 ? .milliseconds(100) : .milliseconds(200)
        focusQueue.asyncAfter(deadline: .now() + delay) {
            guard focusRequests.isCurrent(requestID) else { return }

            if applicationIsFrontmost(processIdentifier) {
                guard isAccessibilityTrusted else {
                    AppLogger.shared.write(
                        "APP FOCUS skipped bundle=\(application.bundleIdentifier) method=accessibility reason=not_trusted"
                    )
                    return
                }
                if focusComposer(processIdentifier: processIdentifier) {
                    AppLogger.shared.write(
                        "APP FOCUS succeeded bundle=\(application.bundleIdentifier) method=accessibility"
                    )
                    return
                }
            }

            let nextAttempt = attempt + 1
            if nextAttempt < maximumAttempts {
                scheduleAccessibilityComposerFocus(
                    application: application,
                    processIdentifier: processIdentifier,
                    requestID: requestID,
                    attempt: nextAttempt
                )
            } else if focusRequests.isCurrent(requestID) {
                AppLogger.shared.write(
                    "APP FOCUS failed bundle=\(application.bundleIdentifier) method=accessibility reason=composer_not_found"
                )
            }
        }
    }

    private static func applicationIsFrontmost(_ processIdentifier: pid_t) -> Bool {
        NSWorkspace.shared.frontmostApplication?.processIdentifier == processIdentifier
    }

    private static func focusComposer(processIdentifier: pid_t) -> Bool {
        let applicationElement = AXUIElementCreateApplication(processIdentifier)
        for window in applicationWindows(applicationElement) {
            let windowTitle = axString(window, attribute: kAXTitleAttribute).lowercased()
            let excludedWindowTerms = ["settings", "preferences", "设置", "偏好设置"]
            guard !excludedWindowTerms.contains(where: windowTitle.contains) else { continue }
            let candidates = accessibilityTextCandidates(in: window)
            guard let candidateIndex = bestComposerCandidateIndex(
                candidates.map(\.snapshot),
                windowFrame: axFrame(window)
            ) else { continue }
            if focusAccessibilityElement(
                candidates[candidateIndex].element,
                applicationElement: applicationElement
            ) {
                return true
            }
        }
        return false
    }

    private static func applicationWindows(_ applicationElement: AXUIElement) -> [AXUIElement] {
        var windows: [AXUIElement] = []
        for window in [
            axElement(applicationElement, attribute: kAXFocusedWindowAttribute),
            axElement(applicationElement, attribute: kAXMainWindowAttribute),
        ].compactMap({ $0 }) + axElements(applicationElement, attribute: kAXWindowsAttribute) {
            if !windows.contains(where: { CFEqual($0, window) }) {
                windows.append(window)
            }
        }
        return windows
    }

    private static func accessibilityTextCandidates(
        in window: AXUIElement
    ) -> [(element: AXUIElement, snapshot: AccessibilityTextCandidate)] {
        struct PendingElement {
            let element: AXUIElement
            let context: String
            let selectedContext: Bool
        }

        let windowFrame = axFrame(window)
        var stack = [PendingElement(
            element: window,
            context: axSemanticText(window),
            selectedContext: axBool(window, attribute: kAXSelectedAttribute) ?? false
        )]
        var visitedElements: [CFHashCode: [AXUIElement]] = [CFHash(window): [window]]
        var visitedCount = 0
        var candidates: [(element: AXUIElement, snapshot: AccessibilityTextCandidate)] = []

        while let current = stack.popLast(), visitedCount < maximumAccessibilityTraversalCount {
            visitedCount += 1
            let ownContext = axSemanticText(current.element)
            let combinedContext = [current.context, ownContext]
                .filter { !$0.isEmpty }
                .joined(separator: " ")
            let role = axString(current.element, attribute: kAXRoleAttribute)
            let frame = axFrame(current.element)
            let selectedContext = current.selectedContext ||
                (axBool(current.element, attribute: kAXSelectedAttribute) ?? false)

            if role == "AXTextArea" || role == "AXTextField" {
                candidates.append((
                    current.element,
                    AccessibilityTextCandidate(
                        role: role,
                        identifier: axString(current.element, attribute: kAXIdentifierAttribute),
                        title: axString(current.element, attribute: kAXTitleAttribute),
                        description: axString(current.element, attribute: kAXDescriptionAttribute),
                        help: axString(current.element, attribute: kAXHelpAttribute),
                        placeholder: axString(current.element, attribute: kAXPlaceholderValueAttribute),
                        context: combinedContext,
                        frame: frame,
                        enabled: axBool(current.element, attribute: kAXEnabledAttribute) ?? true,
                        focused: axBool(current.element, attribute: kAXFocusedAttribute) ?? false,
                        selectedContext: selectedContext
                    )
                ))
            }

            let childContext = String(combinedContext.suffix(512))
            var children: [AXUIElement] = []
            for attribute in accessibilityChildAttributes {
                for child in axElements(current.element, attribute: attribute) {
                    let hash = CFHash(child)
                    if visitedElements[hash]?.contains(where: { CFEqual($0, child) }) == true {
                        continue
                    }
                    visitedElements[hash, default: []].append(child)
                    children.append(child)
                }
            }
            children.sort {
                accessibilityTraversalPriority(
                    role: axString($0, attribute: kAXRoleAttribute),
                    frame: axFrame($0),
                    windowFrame: windowFrame
                ) < accessibilityTraversalPriority(
                    role: axString($1, attribute: kAXRoleAttribute),
                    frame: axFrame($1),
                    windowFrame: windowFrame
                )
            }
            stack.append(contentsOf: children.map {
                PendingElement(element: $0, context: childContext, selectedContext: selectedContext)
            })
        }
        return candidates
    }

    static func accessibilityTraversalPriority(
        role: String,
        frame: CGRect?,
        windowFrame: CGRect?
    ) -> Int {
        var priority = role == "AXTextArea" || role == "AXTextField" ? 1_000_000 : 0
        guard let frame, let windowFrame, windowFrame.width > 0, windowFrame.height > 0 else {
            return priority
        }
        if frame.intersects(windowFrame) {
            priority += 100_000
        }
        let verticalPosition = (frame.midY - windowFrame.minY) / windowFrame.height
        priority += Int(max(0, min(1, verticalPosition)) * 10_000)
        return priority
    }

    private static func focusAccessibilityElement(
        _ element: AXUIElement,
        applicationElement: AXUIElement
    ) -> Bool {
        if accessibilityElementIsFocused(element, applicationElement: applicationElement) {
            return true
        }
        _ = AXUIElementSetAttributeValue(element, kAXFocusedAttribute as CFString, kCFBooleanTrue)
        _ = AXUIElementSetAttributeValue(
            applicationElement,
            kAXFocusedUIElementAttribute as CFString,
            element
        )
        if accessibilityElementIsFocused(element, applicationElement: applicationElement) {
            return true
        }
        _ = AXUIElementPerformAction(element, kAXPressAction as CFString)
        return accessibilityElementIsFocused(element, applicationElement: applicationElement)
    }

    private static func accessibilityElementIsFocused(
        _ element: AXUIElement,
        applicationElement: AXUIElement
    ) -> Bool {
        let applicationFocusedElementMatches = axElement(
            applicationElement,
            attribute: kAXFocusedUIElementAttribute
        ).map { CFEqual($0, element) }
        return accessibilityFocusIsConfirmed(
            elementFocused: axBool(element, attribute: kAXFocusedAttribute) == true,
            applicationFocusedElementMatches: applicationFocusedElementMatches
        )
    }

    static func accessibilityFocusIsConfirmed(
        elementFocused: Bool,
        applicationFocusedElementMatches: Bool?
    ) -> Bool {
        elementFocused || applicationFocusedElementMatches == true
    }

    static func bestComposerCandidateIndex(
        _ candidates: [AccessibilityTextCandidate],
        windowFrame: CGRect?
    ) -> Int? {
        var best: (index: Int, score: Int)?
        for index in candidates.indices {
            guard let score = composerCandidateScore(candidates[index], windowFrame: windowFrame) else {
                continue
            }
            if best == nil || score > best!.score {
                best = (index, score)
            }
        }
        return best?.index
    }

    static func composerCandidateScore(
        _ candidate: AccessibilityTextCandidate,
        windowFrame: CGRect?
    ) -> Int? {
        guard candidate.enabled, candidate.role == "AXTextArea" || candidate.role == "AXTextField" else {
            return nil
        }

        let semanticText = [
            candidate.identifier,
            candidate.title,
            candidate.description,
            candidate.help,
            candidate.placeholder,
            candidate.context,
        ]
        .joined(separator: " ")
        .lowercased()

        let excludedTerms = [
            "search", "find", "filter", "title", "rename", "api key", "apikey", "token",
            "password", "secret", "settings", "preferences", "command palette", "address bar",
            "terminal", "console", "shell", "xterm", "approval", "permission", "code editor", "monaco",
            "搜索", "查找", "筛选", "标题", "重命名", "密钥", "令牌", "密码", "设置", "偏好",
            "终端", "控制台", "审批", "权限", "代码编辑器",
        ]
        guard !excludedTerms.contains(where: semanticText.contains) else { return nil }

        let strongTerms = [
            "composer", "prompt-editor", "prompt_editor", "chat-input", "chat_input",
            "message-input", "message_input", "prompt input", "message input",
            "消息输入", "输入消息", "发送消息",
        ]
        let supportingTerms = [
            "message", "prompt", "reply", "ask claude", "ask anything", "chat", "提问", "回复",
        ]
        let hasStrongSemanticMatch = strongTerms.contains(where: semanticText.contains)
        let hasSupportingSemanticMatch = supportingTerms.contains(where: semanticText.contains)
        guard candidate.role == "AXTextArea" || hasStrongSemanticMatch || hasSupportingSemanticMatch else {
            return nil
        }

        var score = candidate.role == "AXTextArea" ? 50 : 0
        if hasStrongSemanticMatch {
            score += 120
        } else if hasSupportingSemanticMatch {
            score += 70
        }

        if let frame = candidate.frame {
            if frame.width >= 280 { score += 25 }
            if (24...500).contains(frame.height) { score += 10 }
            if let windowFrame, windowFrame.width > 0, windowFrame.height > 0 {
                if frame.width / windowFrame.width >= 0.45 { score += 30 }
                let verticalPosition = (frame.midY - windowFrame.minY) / windowFrame.height
                if verticalPosition >= 0.55 {
                    score += 20
                } else if verticalPosition <= 0.25 {
                    score -= 15
                }
            }
        }

        return score >= 80 ? score : nil
    }

    private static func axAttribute(_ element: AXUIElement, attribute: String) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else {
            return nil
        }
        return value
    }

    private static func axString(_ element: AXUIElement, attribute: String) -> String {
        axAttribute(element, attribute: attribute) as? String ?? ""
    }

    private static func axBool(_ element: AXUIElement, attribute: String) -> Bool? {
        axAttribute(element, attribute: attribute) as? Bool
    }

    private static func axElement(_ element: AXUIElement, attribute: String) -> AXUIElement? {
        guard let value = axAttribute(element, attribute: attribute),
              CFGetTypeID(value) == AXUIElementGetTypeID()
        else { return nil }
        return (value as! AXUIElement)
    }

    private static func axElements(_ element: AXUIElement, attribute: String) -> [AXUIElement] {
        guard let values = axAttribute(element, attribute: attribute) as? [CFTypeRef] else { return [] }
        return values.compactMap { value in
            guard CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
            return (value as! AXUIElement)
        }
    }

    private static func axFrame(_ element: AXUIElement) -> CGRect? {
        guard let positionValue = axAttribute(element, attribute: kAXPositionAttribute),
              let sizeValue = axAttribute(element, attribute: kAXSizeAttribute),
              CFGetTypeID(positionValue) == AXValueGetTypeID(),
              CFGetTypeID(sizeValue) == AXValueGetTypeID()
        else { return nil }

        var position = CGPoint.zero
        var size = CGSize.zero
        guard AXValueGetValue(positionValue as! AXValue, .cgPoint, &position),
              AXValueGetValue(sizeValue as! AXValue, .cgSize, &size)
        else { return nil }
        return CGRect(origin: position, size: size)
    }

    private static func axSemanticText(_ element: AXUIElement) -> String {
        [
            axString(element, attribute: kAXIdentifierAttribute),
            axString(element, attribute: kAXTitleAttribute),
            axString(element, attribute: kAXDescriptionAttribute),
            axString(element, attribute: kAXHelpAttribute),
            axString(element, attribute: kAXPlaceholderValueAttribute),
        ]
        .filter { !$0.isEmpty }
        .joined(separator: " ")
    }

    private static func cgFlags(for modifiers: KeyChord.Modifiers) -> CGEventFlags {
        var flags: CGEventFlags = []
        if modifiers.contains(.command) { flags.insert(.maskCommand) }
        if modifiers.contains(.control) { flags.insert(.maskControl) }
        if modifiers.contains(.option) { flags.insert(.maskAlternate) }
        if modifiers.contains(.shift) { flags.insert(.maskShift) }
        return flags
    }

    private static func postKey(code: CGKeyCode, flags: CGEventFlags = []) {
        guard let source = CGEventSource(stateID: .hidSystemState),
              let down = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: false)
        else { return }
        down.flags = flags
        up.flags = flags
        down.setIntegerValueField(.eventSourceUserData, value: syntheticEventMarker)
        up.setIntegerValueField(.eventSourceUserData, value: syntheticEventMarker)
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
    }

    private static func postKey(to processIdentifier: pid_t, chord: KeyChord) -> Bool {
        guard chord.isValid,
              let source = CGEventSource(stateID: .hidSystemState),
              let down = CGEvent(
                  keyboardEventSource: source,
                  virtualKey: CGKeyCode(chord.keyCode),
                  keyDown: true
              ),
              let up = CGEvent(
                  keyboardEventSource: source,
                  virtualKey: CGKeyCode(chord.keyCode),
                  keyDown: false
              )
        else { return false }
        let flags = cgFlags(for: chord.modifiers)
        down.flags = flags
        up.flags = flags
        down.setIntegerValueField(.eventSourceUserData, value: syntheticEventMarker)
        up.setIntegerValueField(.eventSourceUserData, value: syntheticEventMarker)
        down.postToPid(processIdentifier)
        up.postToPid(processIdentifier)
        return true
    }

    /// Posts a single real right-click (down + up) at the current mouse cursor
    /// position. The cursor location is read from a null `CGEvent(source:)` — the
    /// CoreGraphics event coordinate space — instead of `NSEvent.mouseLocation`,
    /// whose bottom-left AppKit coordinates would land the click in the wrong place.
    /// Any failure to build the event source, the location probe, or either mouse
    /// event returns `false` so the HID path fails closed rather than faking success.
    private static func postRightClick() -> Bool {
        guard let source = CGEventSource(stateID: .hidSystemState),
              let locationProbe = CGEvent(source: source)
        else { return false }
        let location = locationProbe.location
        guard let down = CGEvent(
                  mouseEventSource: source,
                  mouseType: .rightMouseDown,
                  mouseCursorPosition: location,
                  mouseButton: .right
              ),
              let up = CGEvent(
                  mouseEventSource: source,
                  mouseType: .rightMouseUp,
                  mouseCursorPosition: location,
                  mouseButton: .right
              )
        else { return false }
        down.setIntegerValueField(.eventSourceUserData, value: syntheticEventMarker)
        up.setIntegerValueField(.eventSourceUserData, value: syntheticEventMarker)
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
        return true
    }

    private static func postSystemKey(type: Int32) {
        postSystemKey(type: type, isDown: true)
        postSystemKey(type: type, isDown: false)
    }

    private static func postSystemKey(type: Int32, isDown: Bool) {
        let keyState = isDown ? 0xA : 0xB
        let data1 = Int((type << 16) | Int32(keyState << 8))
        guard let event = NSEvent.otherEvent(
            with: .systemDefined,
            location: .zero,
            modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: 0,
            context: nil,
            subtype: 8,
            data1: data1,
            data2: -1
        ) else { return }
        guard let cgEvent = event.cgEvent else { return }
        cgEvent.setIntegerValueField(.eventSourceUserData, value: syntheticEventMarker)
        cgEvent.post(tap: CGEventTapLocation.cghidEventTap)
    }
}

final class ApplicationFocusRequestGate {
    private let lock = NSLock()
    private var latestRequestID: UInt64 = 0

    func begin() -> UInt64 {
        lock.lock()
        defer { lock.unlock() }
        latestRequestID &+= 1
        return latestRequestID
    }

    func isCurrent(_ requestID: UInt64) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return requestID == latestRequestID
    }
}

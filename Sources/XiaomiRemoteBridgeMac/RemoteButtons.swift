import AppKit
import Foundation

enum RemoteButton: String, CaseIterable, Codable, Identifiable {
    case microphone
    case power
    case up
    case left
    case ok
    case right
    case down
    case back
    case volumeUp = "volume_up"
    case home
    case volumeDown = "volume_down"
    case menu
    case tv

    var id: String { rawValue }

    var hidUsage: UInt16 {
        switch self {
        case .microphone: return 0x3E
        case .power: return 0x66
        case .up: return 0x52
        case .left: return 0x50
        case .ok: return 0x28
        case .right: return 0x4F
        case .down: return 0x51
        case .back: return 0xF1
        case .volumeUp: return 0x80
        case .home: return 0x4A
        case .volumeDown: return 0x81
        case .menu: return 0x65
        case .tv: return 0x35
        }
    }

    var shortLabel: String {
        switch self {
        case .microphone: return "语音"
        case .power: return "电源"
        case .up: return "上"
        case .left: return "左"
        case .ok: return "OK"
        case .right: return "右"
        case .down: return "下"
        case .back: return "返回"
        case .volumeUp: return "+"
        case .home: return "主页"
        case .volumeDown: return "−"
        case .menu: return "菜单"
        case .tv: return "TV"
        }
    }

    var displayName: String {
        switch self {
        case .microphone: return "语音键"
        case .power: return "电源键"
        case .up: return "上键"
        case .left: return "左键"
        case .ok: return "确定键"
        case .right: return "右键"
        case .down: return "下键"
        case .back: return "返回键"
        case .volumeUp: return "音量 +"
        case .home: return "主页键"
        case .volumeDown: return "音量 -"
        case .menu: return "菜单键"
        case .tv: return "TV 键"
        }
    }

    static let usageMap = Dictionary(
        uniqueKeysWithValues: allCases.map { ($0.hidUsage, $0) }
    )

    var nativeEvent: RemoteNativeEvent? {
        switch self {
        case .microphone: return .keyboard(keyCode: 96)
        case .ok: return .keyboard(keyCode: 36)
        case .tv: return .keyboard(keyCode: 50)
        case .home: return .keyboard(keyCode: 115)
        case .right: return .keyboard(keyCode: 124)
        case .left: return .keyboard(keyCode: 123)
        case .down: return .keyboard(keyCode: 125)
        case .up: return .keyboard(keyCode: 126)
        case .menu: return .keyboard(keyCode: 110)
        case .power: return .systemKey(type: 6)
        case .volumeUp: return .systemKey(type: 0)
        case .volumeDown: return .systemKey(type: 1)
        case .back: return nil
        }
    }
}

enum RemoteNativeEvent: Equatable {
    case keyboard(keyCode: UInt16)
    case systemKey(type: Int32)
}

enum RemoteEventEdge: Equatable {
    case down
    case up
}

enum ApplicationFocusStrategy: Equatable {
    case accessibilityComposer
}

enum PresetApplication: String, CaseIterable, Identifiable {
    case remoteMic
    case codex
    case claude
    case cmux
    case weChat
    case cursor
    case xcode
    case slack
    case weCom
    case neteaseMusic
    case chrome
    case safari
    case zed

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .remoteMic: return "Remote Mic"
        case .codex: return "Codex"
        case .claude: return "Claude"
        case .cmux: return "cmux"
        case .weChat: return "微信"
        case .cursor: return "Cursor"
        case .xcode: return "Xcode"
        case .slack: return "Slack"
        case .weCom: return "企业微信"
        case .neteaseMusic: return "网易云音乐"
        case .chrome: return "Chrome"
        case .safari: return "Safari"
        case .zed: return "Zed"
        }
    }

    var bundleIdentifier: String {
        switch self {
        case .remoteMic: return "com.hd838a.RemoteMic"
        case .codex: return "com.openai.codex"
        case .claude: return "com.anthropic.claudefordesktop"
        case .cmux: return "com.cmuxterm.app"
        case .weChat: return "com.tencent.xinWeChat"
        case .cursor: return "com.todesktop.230313mzl4w4u92"
        case .xcode: return "com.apple.dt.Xcode"
        case .slack: return "com.tinyspeck.slackmacgap"
        case .weCom: return "com.tencent.WeWorkMac"
        case .neteaseMusic: return "com.netease.163music"
        case .chrome: return "com.google.Chrome"
        case .safari: return "com.apple.Safari"
        case .zed: return "dev.zed.Zed"
        }
    }

    var focusStrategy: ApplicationFocusStrategy? {
        switch self {
        case .codex, .claude: return .accessibilityComposer
        default: return nil
        }
    }

    static var installedBundleIdentifiers: Set<String> {
        Set(allCases.compactMap { application in
            NSWorkspace.shared.urlForApplication(withBundleIdentifier: application.bundleIdentifier)
                .map { _ in application.bundleIdentifier }
        })
    }
}

struct CustomApplication: Codable, Equatable {
    let path: String
    let bundleIdentifier: String?
    let name: String

    init(url: URL) {
        let bundle = Bundle(url: url)
        path = url.path
        bundleIdentifier = bundle?.bundleIdentifier
        name = (bundle?.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
            ?? (bundle?.object(forInfoDictionaryKey: "CFBundleName") as? String)
            ?? url.deletingPathExtension().lastPathComponent
    }

    var displayName: String { "打开 \(name)" }

    var resolvedURL: URL? {
        let url = URL(fileURLWithPath: path)
        if FileManager.default.fileExists(atPath: url.path) {
            return url
        }
        guard let bundleIdentifier else { return nil }
        return NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier)
    }
}

enum CodexCommand: String, CaseIterable, Codable, Equatable, Hashable, Identifiable {
    // Primary Codex actions shown first in the action picker.
    case toggleFastMode = "composer.toggleFastMode"
    case approve = "approval.approve"
    case decline = "approval.decline"
    case forkThread
    case submit = "composer.submit"
    case feedback
    case copyConversationMarkdown
    case newTask
    case archiveTask = "archiveThread"
    case toggleTaskPin = "toggleThreadPin"
    case toggleReviewTab
    case gitCommit = "git.commit"
    case gitCreateDraftPullRequest = "git.createDraftPullRequest"
    case gitCreateBranch = "git.createBranch"
    case gitMergePullRequest = "git.mergePullRequest"
    case gitCreatePullRequest = "git.createPullRequest"
    case addPhotos = "composer.addPhotos"
    case manageTasks
    case increaseReasoningEffort = "composer.increaseReasoningEffort"
    case decreaseReasoningEffort = "composer.decreaseReasoningEffort"
    case addFiles = "composer.addFiles"
    case openSkills
    case settings
    case toggleTerminal
    case openBrowserTab
    case toggleSidebar
    case openFolder
    case openSideChat
    case navigateBack
    case navigateForward
    case environmentAction = "environmentAction1"

    // Additional commands exposed by Codex's configurable shortcut catalog.
    case newProjectlessTask
    case quickChat
    case temporaryChat
    case openThreadInNewWindow
    case openControlWindow
    case toggleDebugModal
    case undoAppAction
    case redoAppAction
    case openModelPicker = "composer.openModelPicker"
    case openProjectPicker = "composer.openProjectPicker"
    case startVoiceMode = "composer.startVoiceMode"
    case toggleVoiceMicrophoneMute = "realtimeVoice.toggleMicrophoneMute"
    case toggleVoiceOutputMute = "realtimeVoice.toggleOutputMute"
    case endVoiceCall = "realtimeVoice.endCall"
    case startDictation = "composer.startDictation"
    case captureAppshot = "composer.captureAppshot"
    case cycleReasoningEffort = "composer.cycleReasoningEffort"
    case togglePlanMode = "composer.togglePlanMode"
    case toggleWorktreeMode = "composer.toggleWorktreeMode"
    case toggleWorkRunLocation = "composer.toggleWorkRunLocation"
    case gitOpenPullRequest = "git.openPullRequest"
    case openAvatarOverlay
    case searchChats
    case togglePriorityFilter
    case previousTab
    case previousThread
    case previousRecentThread
    case nextTab
    case nextThread
    case nextRecentThread
    case switchToMode1
    case switchToMode2
    case switchToMode3
    case codexMicroSettings
    case mcpSettings
    case personalitySettings
    case importExternalAgent
    case keyboardShortcuts
    case showKeyboardShortcuts
    case clearAllUnreads
    case forceReloadSkills
    case toggleBottomPanel
    case togglePinnedSummary
    case toggleBrowserPanel
    case openReviewTab
    case toggleSidePanel
    case toggleMaximizeSidePanel
    case findInThread
    case goToLine
    case focusBrowserAddressBar
    case navigateBrowserBack
    case navigateBrowserForward
    case logOut
    case environmentAction2
    case environmentAction3
    case environmentAction4
    case environmentAction5
    case environmentAction6
    case environmentAction7
    case environmentAction8
    case environmentAction9
    case thread1
    case thread2
    case thread3
    case thread4
    case thread5
    case thread6
    case thread7
    case thread8
    case thread9
    case hotkeyWindow
    case toggleFileTreePanel

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .toggleFastMode: return "Codex：切换快速模式"
        case .approve: return "Codex：批准"
        case .decline: return "Codex：拒绝"
        case .forkThread: return "Codex：在新任务中继续"
        case .submit: return "Codex：提交"
        case .feedback: return "Codex：反馈"
        case .copyConversationMarkdown: return "Codex：复制对话为 Markdown"
        case .newTask: return "Codex：新建任务"
        case .archiveTask: return "Codex：归档任务"
        case .toggleTaskPin: return "Codex：固定 / 取消固定任务"
        case .toggleReviewTab: return "Codex：开关审阅"
        case .gitCommit: return "Codex：提交或推送"
        case .gitCreateDraftPullRequest: return "Codex：创建草稿 PR"
        case .gitCreateBranch: return "Codex：创建分支"
        case .gitMergePullRequest: return "Codex：合并 PR"
        case .gitCreatePullRequest: return "Codex：创建 PR"
        case .addPhotos: return "Codex：添加照片"
        case .manageTasks: return "Codex：管理定时任务"
        case .increaseReasoningEffort: return "Codex：提高推理强度"
        case .decreaseReasoningEffort: return "Codex：降低推理强度"
        case .addFiles: return "Codex：附加文件和文件夹"
        case .openSkills: return "Codex：打开技能"
        case .settings: return "Codex：打开设置"
        case .toggleTerminal: return "Codex：开关终端"
        case .openBrowserTab: return "Codex：新建浏览器标签"
        case .toggleSidebar: return "Codex：开关侧栏"
        case .openFolder: return "Codex：打开文件夹"
        case .openSideChat: return "Codex：打开侧边对话"
        case .navigateBack: return "Codex：后退"
        case .navigateForward: return "Codex：前进"
        case .environmentAction: return "Codex：执行环境动作"
        case .newProjectlessTask: return "Codex：新建独立聊天"
        case .quickChat: return "Codex：快速聊天"
        case .temporaryChat: return "Codex：临时聊天"
        case .openThreadInNewWindow: return "Codex：在新窗口中打开"
        case .openControlWindow: return "Codex：打开控制窗口"
        case .toggleDebugModal: return "Codex：切换调试菜单"
        case .undoAppAction: return "Codex：撤销上一步操作"
        case .redoAppAction: return "Codex：重做上一步操作"
        case .openModelPicker: return "Codex：打开模型选择器"
        case .openProjectPicker: return "Codex：打开项目选择器"
        case .startVoiceMode: return "Codex：切换语音聊天"
        case .toggleVoiceMicrophoneMute: return "Codex：切换语音聊天麦克风"
        case .toggleVoiceOutputMute: return "Codex：切换语音聊天音频"
        case .endVoiceCall: return "Codex：结束语音聊天"
        case .startDictation: return "Codex：开始听写"
        case .captureAppshot: return "Codex：捕获应用快照"
        case .cycleReasoningEffort: return "Codex：循环切换推理强度"
        case .togglePlanMode: return "Codex：切换规划模式"
        case .toggleWorktreeMode: return "Codex：切换本地 / 工作树"
        case .toggleWorkRunLocation: return "Codex：切换云端 / 本地"
        case .gitOpenPullRequest: return "Codex：在 GitHub 上打开 PR"
        case .openAvatarOverlay: return "Codex：显示宠物"
        case .searchChats: return "Codex：搜索聊天"
        case .togglePriorityFilter: return "Codex：切换活动视图"
        case .previousTab: return "Codex：上一个标签页"
        case .previousThread: return "Codex：上一个聊天"
        case .previousRecentThread: return "Codex：上一个最近聊天"
        case .nextTab: return "Codex：下一个标签页"
        case .nextThread: return "Codex：下一个聊天"
        case .nextRecentThread: return "Codex：下一个最近聊天"
        case .switchToMode1: return "Codex：切换到聊天"
        case .switchToMode2: return "Codex：切换到工作"
        case .switchToMode3: return "Codex：切换到 Codex"
        case .codexMicroSettings: return "Codex：打开 Codex Micro 设置"
        case .mcpSettings: return "Codex：打开 MCP 设置"
        case .personalitySettings: return "Codex：打开个性设置"
        case .importExternalAgent: return "Codex：从其他 AI 应用导入"
        case .keyboardShortcuts: return "Codex：打开键盘快捷键设置"
        case .showKeyboardShortcuts: return "Codex：显示键盘快捷键"
        case .clearAllUnreads: return "Codex：全部标为已读"
        case .forceReloadSkills: return "Codex：强制重新加载技能"
        case .toggleBottomPanel: return "Codex：开关底部面板"
        case .togglePinnedSummary: return "Codex：开关置顶摘要"
        case .toggleBrowserPanel: return "Codex：开关浏览器面板"
        case .openReviewTab: return "Codex：打开审阅标签"
        case .toggleSidePanel: return "Codex：开关审阅面板"
        case .toggleMaximizeSidePanel: return "Codex：最大化 / 还原侧栏"
        case .findInThread: return "Codex：在聊天中查找"
        case .goToLine: return "Codex：转到行"
        case .focusBrowserAddressBar: return "Codex：聚焦浏览器地址栏"
        case .navigateBrowserBack: return "Codex：浏览器后退"
        case .navigateBrowserForward: return "Codex：浏览器前进"
        case .logOut: return "Codex：退出登录"
        case .environmentAction2: return "Codex：环境操作 2"
        case .environmentAction3: return "Codex：环境操作 3"
        case .environmentAction4: return "Codex：环境操作 4"
        case .environmentAction5: return "Codex：环境操作 5"
        case .environmentAction6: return "Codex：环境操作 6"
        case .environmentAction7: return "Codex：环境操作 7"
        case .environmentAction8: return "Codex：环境操作 8"
        case .environmentAction9: return "Codex：环境操作 9"
        case .thread1: return "Codex：转到聊天 1"
        case .thread2: return "Codex：转到聊天 2"
        case .thread3: return "Codex：转到聊天 3"
        case .thread4: return "Codex：转到聊天 4"
        case .thread5: return "Codex：转到聊天 5"
        case .thread6: return "Codex：转到聊天 6"
        case .thread7: return "Codex：转到聊天 7"
        case .thread8: return "Codex：转到聊天 8"
        case .thread9: return "Codex：转到聊天 9"
        case .hotkeyWindow: return "Codex：弹出窗口快捷键"
        case .toggleFileTreePanel: return "Codex：开关文件树"
        }
    }

    var keyboardFallback: KeyChord? {
        switch self {
        case .approve, .submit:
            return KeyChord(keyCode: 36, keyLabel: "Return", modifiers: [])
        case .decline:
            return KeyChord(keyCode: 53, keyLabel: "Escape", modifiers: [])
        case .newTask:
            return KeyChord(keyCode: 45, keyLabel: "N", modifiers: [.command])
        case .archiveTask:
            return KeyChord(keyCode: 0, keyLabel: "A", modifiers: [.command, .shift])
        case .toggleTaskPin:
            return KeyChord(keyCode: 35, keyLabel: "P", modifiers: [.command, .option])
        case .settings:
            return KeyChord(keyCode: 43, keyLabel: ",", modifiers: [.command])
        case .toggleTerminal:
            return KeyChord(keyCode: 50, keyLabel: "`", modifiers: [.control])
        case .openBrowserTab:
            return KeyChord(keyCode: 17, keyLabel: "T", modifiers: [.command])
        case .toggleSidebar:
            return KeyChord(keyCode: 11, keyLabel: "B", modifiers: [.command])
        case .openFolder:
            return KeyChord(keyCode: 31, keyLabel: "O", modifiers: [.command])
        case .openSideChat:
            return KeyChord(keyCode: 1, keyLabel: "S", modifiers: [.command, .option])
        case .navigateBack:
            return KeyChord(keyCode: 33, keyLabel: "[", modifiers: [.command])
        case .navigateForward:
            return KeyChord(keyCode: 30, keyLabel: "]", modifiers: [.command])
        case .environmentAction:
            return KeyChord(keyCode: 2, keyLabel: "D", modifiers: [.command, .shift])
        case .newProjectlessTask:
            return KeyChord(keyCode: 31, keyLabel: "O", modifiers: [.command, .option])
        case .quickChat:
            return KeyChord(keyCode: 45, keyLabel: "N", modifiers: [.command, .option])
        case .temporaryChat:
            return KeyChord(keyCode: 45, keyLabel: "N", modifiers: [.command, .shift])
        case .toggleDebugModal:
            return KeyChord(keyCode: 2, keyLabel: "D", modifiers: [.option])
        case .undoAppAction:
            return KeyChord(keyCode: 6, keyLabel: "Z", modifiers: [.command])
        case .redoAppAction:
            return KeyChord(keyCode: 6, keyLabel: "Z", modifiers: [.command, .shift])
        case .openModelPicker:
            return KeyChord(keyCode: 46, keyLabel: "M", modifiers: [.control, .shift])
        case .openProjectPicker:
            return KeyChord(keyCode: 31, keyLabel: "O", modifiers: [.command, .option, .shift])
        case .startVoiceMode:
            return KeyChord(keyCode: 9, keyLabel: "V", modifiers: [.control, .shift])
        case .startDictation:
            return KeyChord(keyCode: 2, keyLabel: "D", modifiers: [.control, .shift])
        case .togglePriorityFilter:
            return KeyChord(keyCode: 32, keyLabel: "U", modifiers: [.command, .option])
        case .previousTab, .previousThread:
            return KeyChord(keyCode: 33, keyLabel: "[", modifiers: [.command, .shift])
        case .previousRecentThread:
            return KeyChord(keyCode: 48, keyLabel: "Tab", modifiers: [.control, .shift])
        case .nextTab, .nextThread:
            return KeyChord(keyCode: 30, keyLabel: "]", modifiers: [.command, .shift])
        case .nextRecentThread:
            return KeyChord(keyCode: 48, keyLabel: "Tab", modifiers: [.control])
        case .switchToMode1:
            return KeyChord(keyCode: 18, keyLabel: "1", modifiers: [.control])
        case .switchToMode2:
            return KeyChord(keyCode: 19, keyLabel: "2", modifiers: [.control])
        case .switchToMode3:
            return KeyChord(keyCode: 20, keyLabel: "3", modifiers: [.control])
        case .showKeyboardShortcuts:
            return KeyChord(keyCode: 44, keyLabel: "/", modifiers: [.command])
        case .clearAllUnreads:
            return KeyChord(keyCode: 53, keyLabel: "Escape", modifiers: [.shift])
        case .toggleBottomPanel:
            return KeyChord(keyCode: 38, keyLabel: "J", modifiers: [.command])
        case .toggleBrowserPanel:
            return KeyChord(keyCode: 11, keyLabel: "B", modifiers: [.command, .shift])
        case .openReviewTab:
            return KeyChord(keyCode: 5, keyLabel: "G", modifiers: [.control, .shift])
        case .toggleSidePanel:
            return KeyChord(keyCode: 11, keyLabel: "B", modifiers: [.command, .option])
        case .findInThread:
            return KeyChord(keyCode: 3, keyLabel: "F", modifiers: [.command])
        case .goToLine, .focusBrowserAddressBar:
            return KeyChord(keyCode: 37, keyLabel: "L", modifiers: [.command])
        case .thread1:
            return KeyChord(keyCode: 18, keyLabel: "1", modifiers: [.command])
        case .thread2:
            return KeyChord(keyCode: 19, keyLabel: "2", modifiers: [.command])
        case .thread3:
            return KeyChord(keyCode: 20, keyLabel: "3", modifiers: [.command])
        case .thread4:
            return KeyChord(keyCode: 21, keyLabel: "4", modifiers: [.command])
        case .thread5:
            return KeyChord(keyCode: 23, keyLabel: "5", modifiers: [.command])
        case .thread6:
            return KeyChord(keyCode: 22, keyLabel: "6", modifiers: [.command])
        case .thread7:
            return KeyChord(keyCode: 26, keyLabel: "7", modifiers: [.command])
        case .thread8:
            return KeyChord(keyCode: 28, keyLabel: "8", modifiers: [.command])
        case .thread9:
            return KeyChord(keyCode: 25, keyLabel: "9", modifiers: [.command])
        case .toggleFileTreePanel:
            return KeyChord(keyCode: 14, keyLabel: "E", modifiers: [.command, .shift])
        case .toggleFastMode, .forkThread, .feedback, .copyConversationMarkdown,
             .toggleReviewTab, .gitCommit, .gitCreateDraftPullRequest, .gitCreateBranch,
             .gitMergePullRequest, .gitCreatePullRequest, .addPhotos, .manageTasks,
             .increaseReasoningEffort, .decreaseReasoningEffort, .addFiles, .openSkills,
             .openThreadInNewWindow, .openControlWindow, .toggleVoiceMicrophoneMute,
             .toggleVoiceOutputMute, .endVoiceCall, .cycleReasoningEffort, .togglePlanMode,
             .toggleWorktreeMode, .toggleWorkRunLocation, .gitOpenPullRequest,
             .openAvatarOverlay, .searchChats, .mcpSettings, .personalitySettings,
             .importExternalAgent, .keyboardShortcuts, .forceReloadSkills,
             .togglePinnedSummary, .toggleMaximizeSidePanel, .navigateBrowserBack,
             .navigateBrowserForward, .logOut, .environmentAction2, .environmentAction3,
             .environmentAction4, .environmentAction5, .environmentAction6,
             .environmentAction7, .environmentAction8, .environmentAction9,
             .hotkeyWindow, .captureAppshot, .codexMicroSettings:
            return nil
        }
    }

    var managedKeyboardFallback: KeyChord? {
        guard let index = Self.managedCommands.firstIndex(of: self),
              index < Self.managedKeys.count
        else { return nil }
        let key = Self.managedKeys[index]
        return KeyChord(
            keyCode: key.keyCode,
            keyLabel: key.label,
            modifiers: [.command, .control, .option, .shift]
        )
    }

    var usesManagedKeyboardFallback: Bool { managedKeyboardFallback != nil }

    var isSystemGlobalShortcut: Bool { self == .hotkeyWindow }

    var isExternallyCallable: Bool {
        keyboardFallback != nil || managedKeyboardFallback != nil
    }

    /// Testing these commands can submit work, mutate repository/task state, or
    /// execute a user-defined environment action. Keep the normal remote path
    /// unchanged, but require an explicit confirmation from the Settings tester.
    var requiresExecutionConfirmation: Bool {
        switch self {
        case .approve, .decline, .submit, .archiveTask,
             .gitCommit, .gitCreateDraftPullRequest, .gitCreateBranch,
             .gitMergePullRequest, .gitCreatePullRequest, .gitOpenPullRequest,
             .clearAllUnreads, .forceReloadSkills, .logOut,
             .environmentAction, .environmentAction2, .environmentAction3,
             .environmentAction4, .environmentAction5, .environmentAction6,
             .environmentAction7, .environmentAction8, .environmentAction9:
            return true
        default:
            return false
        }
    }

    static let actionMenuSections: [(title: String, commands: [CodexCommand])] = [
        ("审批与任务", [
            .approve, .decline, .newTask, .archiveTask, .toggleTaskPin,
            .forkThread, .copyConversationMarkdown, .manageTasks,
        ]),
        ("输入与模型", [
            .submit, .toggleFastMode, .addPhotos, .addFiles,
            .increaseReasoningEffort, .decreaseReasoningEffort,
        ]),
        ("工作区与 Git", [
            .toggleTerminal, .openBrowserTab, .toggleReviewTab, .environmentAction,
            .gitCommit, .gitCreateDraftPullRequest, .gitCreateBranch,
            .gitMergePullRequest, .gitCreatePullRequest, .openFolder, .openSkills,
        ]),
        ("界面与导航", [
            .settings, .openSideChat, .toggleSidebar,
            .navigateBack, .navigateForward, .feedback,
        ]),
    ]

    static let shortcutMenuSections: [(title: String, commands: [CodexCommand])] = [
        ("对话与窗口", [
            .newProjectlessTask, .quickChat, .temporaryChat, .openThreadInNewWindow,
            .openControlWindow, .undoAppAction, .redoAppAction, .searchChats,
            .togglePriorityFilter, .previousTab, .previousThread, .previousRecentThread,
            .nextTab, .nextThread, .nextRecentThread, .clearAllUnreads,
            .thread1, .thread2, .thread3, .thread4, .thread5,
            .thread6, .thread7, .thread8, .thread9,
        ]),
        ("输入、模式与语音", [
            .openModelPicker, .openProjectPicker, .startVoiceMode,
            .toggleVoiceMicrophoneMute, .toggleVoiceOutputMute, .endVoiceCall,
            .startDictation, .captureAppshot, .cycleReasoningEffort,
            .togglePlanMode, .toggleWorktreeMode, .toggleWorkRunLocation,
        ]),
        ("工作区与浏览器", [
            .gitOpenPullRequest, .toggleBottomPanel, .togglePinnedSummary,
            .toggleBrowserPanel, .openReviewTab, .toggleSidePanel,
            .toggleMaximizeSidePanel, .toggleFileTreePanel, .findInThread,
            .goToLine, .focusBrowserAddressBar, .navigateBrowserBack,
            .navigateBrowserForward, .environmentAction2, .environmentAction3,
            .environmentAction4, .environmentAction5, .environmentAction6,
            .environmentAction7, .environmentAction8, .environmentAction9,
        ]),
        ("设置与其他", [
            .openAvatarOverlay, .switchToMode1, .switchToMode2, .switchToMode3,
            .codexMicroSettings, .mcpSettings, .personalitySettings,
            .importExternalAgent, .keyboardShortcuts, .showKeyboardShortcuts,
            .forceReloadSkills, .hotkeyWindow, .toggleDebugModal, .logOut,
        ]),
    ]

    private static let managedCommands: [CodexCommand] = [
        .toggleFastMode, .forkThread, .feedback, .copyConversationMarkdown,
        .toggleReviewTab, .gitCommit, .gitCreateDraftPullRequest, .gitCreateBranch,
        .gitMergePullRequest, .gitCreatePullRequest, .addPhotos, .manageTasks,
        .increaseReasoningEffort, .decreaseReasoningEffort, .addFiles, .openSkills,
        .openThreadInNewWindow, .openControlWindow, .toggleVoiceMicrophoneMute,
        .toggleVoiceOutputMute, .endVoiceCall, .cycleReasoningEffort, .togglePlanMode,
        .toggleWorktreeMode, .toggleWorkRunLocation, .gitOpenPullRequest,
        .openAvatarOverlay, .searchChats, .mcpSettings, .personalitySettings,
        .importExternalAgent, .keyboardShortcuts, .forceReloadSkills,
        .togglePinnedSummary, .toggleMaximizeSidePanel, .navigateBrowserBack,
        .navigateBrowserForward, .logOut, .environmentAction2, .environmentAction3,
        .environmentAction4, .environmentAction5, .environmentAction6,
        .environmentAction7, .environmentAction8, .environmentAction9, .hotkeyWindow,
    ]

    private static let managedKeys: [(keyCode: UInt16, label: String)] = [
        (0, "A"), (11, "B"), (8, "C"), (2, "D"), (14, "E"), (3, "F"),
        (5, "G"), (4, "H"), (34, "I"), (38, "J"), (40, "K"), (37, "L"),
        (46, "M"), (45, "N"), (31, "O"), (35, "P"), (12, "Q"), (15, "R"),
        (1, "S"), (17, "T"), (32, "U"), (9, "V"), (13, "W"), (7, "X"),
        (16, "Y"), (6, "Z"), (29, "0"), (18, "1"), (19, "2"), (20, "3"),
        (21, "4"), (23, "5"), (22, "6"), (26, "7"), (28, "8"), (25, "9"),
        (122, "F1"), (120, "F2"), (99, "F3"), (118, "F4"), (96, "F5"),
        (97, "F6"), (98, "F7"), (100, "F8"), (101, "F9"), (109, "F10"),
        (103, "F11"), (111, "F12"),
    ]
}

enum HostCommand: Codable, Equatable {
    case codex(CodexCommand)

    private enum CodingKeys: String, CodingKey { case type, command }
    private enum Kind: String, Codable { case codex }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        switch try container.decode(Kind.self, forKey: .type) {
        case .codex:
            self = .codex(try container.decode(CodexCommand.self, forKey: .command))
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case let .codex(command):
            try container.encode(Kind.codex, forKey: .type)
            try container.encode(command, forKey: .command)
        }
    }

    var displayName: String {
        switch self {
        case let .codex(command): return command.displayName
        }
    }

    var targetApplication: PresetApplication {
        switch self {
        case .codex: return .codex
        }
    }

    var identifier: String {
        switch self {
        case let .codex(command): return command.rawValue
        }
    }
}

enum ButtonAction: String, CaseIterable, Codable, Identifiable {
    case disabled
    case escape
    case returnKey
    case arrowUp
    case arrowDown
    case arrowLeft
    case arrowRight
    case deleteBackward
    case showDesktop
    case contextMenu
    case appSwitcher
    case mouseRightClick
    case volumeUp
    case volumeDown
    case volumeMute
    case playPause
    case openRemoteMic
    case openCodex
    case openClaude
    case openCmux
    case openWeChat
    case openCursor
    case openXcode
    case openSlack
    case openWeCom
    case openNeteaseMusic
    case openChrome
    case openSafari
    case openZed

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .disabled: return "禁用"
        case .escape: return "Escape"
        case .returnKey: return "Return"
        case .arrowUp: return "方向上"
        case .arrowDown: return "方向下"
        case .arrowLeft: return "方向左"
        case .arrowRight: return "方向右"
        case .deleteBackward: return "Delete（退格）"
        case .showDesktop: return "显示桌面"
        case .contextMenu: return "上下文菜单（Shift-F10）"
        case .appSwitcher: return "切换应用（Command-Tab）"
        case .mouseRightClick: return "鼠标右键（当前位置）"
        case .volumeUp: return "系统音量 +"
        case .volumeDown: return "系统音量 -"
        case .volumeMute: return "系统静音"
        case .playPause: return "播放 / 暂停"
        case .openRemoteMic: return "打开 Remote Mic"
        case .openCodex: return "打开并聚焦 Codex"
        case .openClaude: return "打开 Claude"
        case .openCmux: return "打开 cmux"
        case .openWeChat: return "打开微信"
        case .openCursor: return "打开 Cursor"
        case .openXcode: return "打开 Xcode"
        case .openSlack: return "打开 Slack"
        case .openWeCom: return "打开企业微信"
        case .openNeteaseMusic: return "打开网易云音乐"
        case .openChrome: return "打开 Chrome"
        case .openSafari: return "打开 Safari"
        case .openZed: return "打开 Zed"
        }
    }

    var presetApplication: PresetApplication? {
        switch self {
        case .openRemoteMic: return .remoteMic
        case .openCodex: return .codex
        case .openClaude: return .claude
        case .openCmux: return .cmux
        case .openWeChat: return .weChat
        case .openCursor: return .cursor
        case .openXcode: return .xcode
        case .openSlack: return .slack
        case .openWeCom: return .weCom
        case .openNeteaseMusic: return .neteaseMusic
        case .openChrome: return .chrome
        case .openSafari: return .safari
        case .openZed: return .zed
        default: return nil
        }
    }

    var isSelectablePresetApplication: Bool {
        self == .openCodex
    }

    var allowsRepeat: Bool {
        presetApplication == nil
    }

    static func pickerActions(
        installedBundleIdentifiers: Set<String>,
        current: ButtonAction
    ) -> [ButtonAction] {
        allCases.filter { action in
            guard let application = action.presetApplication else { return true }
            guard action.isSelectablePresetApplication else { return false }
            return installedBundleIdentifiers.contains(application.bundleIdentifier) || action == current
        }
    }

    static var menuSections: [(title: String, actions: [ButtonAction])] { [
        ("基础按键", [
            .disabled, .escape, .returnKey, .arrowUp, .arrowDown,
            .arrowLeft, .arrowRight, .deleteBackward,
        ]),
        ("系统与窗口", [.showDesktop, .contextMenu, .appSwitcher, .mouseRightClick]),
        ("媒体控制", [.volumeUp, .volumeDown, .volumeMute, .playPause]),
    ] }
}

struct KeyChord: Codable, Equatable, Hashable {
    struct Modifiers: OptionSet, Codable, Hashable {
        let rawValue: UInt8

        static let command = Self(rawValue: 1 << 0)
        static let control = Self(rawValue: 1 << 1)
        static let option = Self(rawValue: 1 << 2)
        static let shift = Self(rawValue: 1 << 3)
    }

    let keyCode: UInt16
    let keyLabel: String
    let modifiers: Modifiers

    var isValid: Bool {
        keyCode <= 127 && !keyLabel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && keyLabel.count <= 24
    }

    var displayName: String {
        var parts: [String] = []
        if modifiers.contains(.control) { parts.append("⌃") }
        if modifiers.contains(.option) { parts.append("⌥") }
        if modifiers.contains(.shift) { parts.append("⇧") }
        if modifiers.contains(.command) { parts.append("⌘") }
        parts.append(keyLabel)
        return parts.joined()
    }
}

extension HostCommand {
    var keyboardFallback: KeyChord? {
        switch self {
        case let .codex(command): return command.keyboardFallback
        }
    }

    var usesManagedKeyboardFallback: Bool {
        switch self {
        case let .codex(command): return command.usesManagedKeyboardFallback
        }
    }

    var isSystemGlobalShortcut: Bool {
        switch self {
        case let .codex(command): return command.isSystemGlobalShortcut
        }
    }

}

enum ButtonBinding: Codable, Equatable {
    case preset(ButtonAction)
    case application(CustomApplication)
    case shortcut(KeyChord)
    case hostCommand(HostCommand)
    case hardwareFn

    private enum CodingKeys: String, CodingKey { case type, action, application, chord, command }
    private enum Kind: String, Codable { case preset, application, shortcut, hostCommand, hardwareFn }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        switch try container.decode(Kind.self, forKey: .type) {
        case .preset:
            self = .preset(try container.decode(ButtonAction.self, forKey: .action))
        case .application:
            self = .application(try container.decode(CustomApplication.self, forKey: .application))
        case .shortcut:
            self = .shortcut(try container.decode(KeyChord.self, forKey: .chord))
        case .hostCommand:
            self = .hostCommand(try container.decode(HostCommand.self, forKey: .command))
        case .hardwareFn:
            self = .hardwareFn
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case let .preset(action):
            try container.encode(Kind.preset, forKey: .type)
            try container.encode(action, forKey: .action)
        case let .application(application):
            try container.encode(Kind.application, forKey: .type)
            try container.encode(application, forKey: .application)
        case let .shortcut(chord):
            try container.encode(Kind.shortcut, forKey: .type)
            try container.encode(chord, forKey: .chord)
        case let .hostCommand(command):
            try container.encode(Kind.hostCommand, forKey: .type)
            try container.encode(command, forKey: .command)
        case .hardwareFn:
            try container.encode(Kind.hardwareFn, forKey: .type)
        }
    }

    var displayName: String {
        switch self {
        case let .preset(action): return action.displayName
        case let .application(application): return application.displayName
        case let .shortcut(chord): return chord.displayName
        case let .hostCommand(command): return command.displayName
        case .hardwareFn: return "硬件 Fn（默认语音）"
        }
    }

    var isDisabled: Bool {
        if case .preset(.disabled) = self { return true }
        return false
    }

    var allowsRepeat: Bool {
        switch self {
        case let .preset(action): return !isDisabled && action.allowsRepeat
        case .application: return false
        case .shortcut: return true
        case .hostCommand: return false
        case .hardwareFn: return false
        }
    }

    var requiresTestConfirmation: Bool {
        switch self {
        case .shortcut:
            return true
        case let .hostCommand(.codex(command)):
            return command.requiresExecutionConfirmation
        case .preset, .application, .hardwareFn:
            return false
        }
    }
}

struct HeldKeyChordLatch {
    private(set) var chord: KeyChord?

    var isHeld: Bool { chord != nil }

    mutating func press(_ chord: KeyChord) {
        self.chord = chord
    }

    @discardableResult
    mutating func release(using deliver: (KeyChord) -> Bool) -> Bool {
        guard let chord else { return true }
        guard deliver(chord) else { return false }
        self.chord = nil
        return true
    }
}

enum VoiceBindingChangeGate {
    static func canChange(isStreaming: Bool, physicalKeyDown: Bool) -> Bool {
        !isStreaming && !physicalKeyDown
    }
}

enum RemoteHIDReportParser {
    static func usages(reportID: UInt32, data: Data) -> Set<UInt16>? {
        guard reportID == 1 else { return nil }
        var bytes = Array(data)
        if bytes.count == 7, bytes.first == UInt8(reportID) {
            bytes.removeFirst()
        }
        guard !bytes.isEmpty, bytes.count.isMultiple(of: 2) else { return nil }

        var result = Set<UInt16>()
        for index in stride(from: 0, to: bytes.count, by: 2) {
            let usage = UInt16(bytes[index]) | UInt16(bytes[index + 1]) << 8
            if usage != 0 { result.insert(usage) }
        }
        return result
    }
}

enum HIDPermissionGate {
    static func canMonitor(
        mappingEnabled: Bool,
        inputMonitoringGranted: Bool,
        accessibilityGranted: Bool
    ) -> Bool {
        mappingEnabled && inputMonitoringGranted && accessibilityGranted
    }

    static func nextPermissionRequest(
        mappingEnabled: Bool,
        inputMonitoringGranted: Bool,
        accessibilityGranted: Bool
    ) -> HIDPermissionRequest {
        guard mappingEnabled else { return .none }
        if !inputMonitoringGranted { return .inputMonitoring }
        if !accessibilityGranted { return .accessibility }
        return .none
    }
}

enum HIDPermissionRequest: Equatable {
    case none
    case inputMonitoring
    case accessibility
}

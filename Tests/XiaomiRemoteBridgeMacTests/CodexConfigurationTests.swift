import Foundation
import Testing
@testable import XiaomiRemoteBridgeMac

@Suite("Codex configuration")
struct CodexConfigurationTests {
    @Test func selectingManagedCommandInstallsShortcutAndRequiresRestart() throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("keybindings.json")

        let installed = CodexKeybindingStore.assess(
            .forkThread,
            at: url,
            installIfNeeded: true,
            codexLaunchDate: Date(timeIntervalSinceNow: -60)
        )
        #expect(installed == .restartRequired(try #require(
            CodexCommand.forkThread.managedKeyboardFallback
        )))

        let afterRestart = CodexKeybindingStore.assess(
            .forkThread,
            at: url,
            installIfNeeded: false,
            codexLaunchDate: Date(timeIntervalSinceNow: 60)
        )
        #expect(afterRestart == .effective(try #require(
            CodexCommand.forkThread.managedKeyboardFallback
        )))
    }

    @Test func reportsShortcutCollisionAndExplicitDisable() throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("keybindings.json")
        let shortcut = try #require(CodexCommand.forkThread.managedKeyboardFallback)

        try JSONEncoder().encode([
            CodexKeybindingEntry(command: "another.command", key: shortcut.codexAccelerator),
        ]).write(to: url)
        #expect(CodexKeybindingStore.assess(
            .forkThread,
            at: url,
            installIfNeeded: false,
            codexLaunchDate: nil
        ) == .collision(shortcut, command: "another.command"))

        try JSONEncoder().encode([
            CodexKeybindingEntry(command: CodexCommand.forkThread.rawValue, key: nil),
        ]).write(to: url)
        #expect(CodexKeybindingStore.assess(
            .forkThread,
            at: url,
            installIfNeeded: false,
            codexLaunchDate: nil
        ) == .explicitlyDisabled)
    }

    @Test func detectsWhetherInstalledCatalogContainsCommandIdentifier() throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("app.asar")
        try Data("prefix composer.togglePlanMode suffix".utf8).write(to: url)

        #expect(CodexCommandCatalog.contains(.togglePlanMode, in: url) == true)
        #expect(CodexCommandCatalog.contains(.forkThread, in: url) == false)
    }

    @Test func searchMatchesLocalizedNameAndCommandIdentifier() {
        #expect(CodexActionSearch.results(matching: "语音聊天").contains(.startVoiceMode))
        #expect(CodexActionSearch.results(matching: "togglePlanMode") == [.togglePlanMode])
        #expect(CodexActionSearch.results(matching: "不存在的动作").isEmpty)
    }

    @Test func favoritesAndRecentsPersistWithBoundedOrdering() throws {
        let suiteName = "CodexConfigurationTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let settings = AppSettings(defaults: defaults)

        settings.toggleFavorite(.togglePlanMode)
        for command in CodexCommand.allCases.prefix(14) {
            settings.recordRecent(command)
        }
        settings.recordRecent(.toggleFastMode)

        let reloaded = AppSettings(defaults: defaults)
        #expect(reloaded.favoriteCodexCommands == [.togglePlanMode])
        #expect(reloaded.recentCodexCommands.count == 12)
        #expect(reloaded.recentCodexCommands.first == .toggleFastMode)
        #expect(Set(reloaded.recentCodexCommands).count == reloaded.recentCodexCommands.count)
    }

    @Test func exportIncludesMappingsCustomAppsAndKnownCodexShortcuts() throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let keybindingsURL = directory.appendingPathComponent("keybindings.json")
        try JSONEncoder().encode([
            CodexKeybindingEntry(command: CodexCommand.forkThread.rawValue, key: "Command+F12"),
            CodexKeybindingEntry(command: "third.party.command", key: "Command+T"),
        ]).write(to: keybindingsURL)

        let suiteName = "CodexConfigurationTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let settings = AppSettings(defaults: defaults)
        let application = CustomApplication(
            url: URL(fileURLWithPath: "/Applications/Example.app")
        )
        settings.setBinding(.application(application), for: .menu)
        settings.setBinding(.hostCommand(.codex(.togglePlanMode)), for: .ok)
        settings.toggleFavorite(.togglePlanMode)
        settings.recordRecent(.togglePlanMode)

        let data = try BridgeConfigurationStore.exportData(
            settings: settings,
            keybindingsURL: keybindingsURL
        )
        let document = try BridgeConfigurationStore.decode(data)

        #expect(document.schemaVersion == 1)
        #expect(document.buttonBindings[RemoteButton.menu.rawValue] == .application(application))
        #expect(document.buttonBindings[RemoteButton.ok.rawValue] ==
            .hostCommand(.codex(.togglePlanMode)))
        #expect(document.favoriteCodexCommands == [CodexCommand.togglePlanMode.rawValue])
        #expect(document.recentCodexCommands == [CodexCommand.togglePlanMode.rawValue])
        #expect(document.codexKeybindings == [CodexKeybindingEntry(
            command: CodexCommand.forkThread.rawValue,
            key: "Command+F12"
        )])
    }

    @Test func importRejectsUnknownCodexCommands() throws {
        let document = BridgeConfigurationDocument(
            schemaVersion: 1,
            buttonBindings: [:],
            favoriteCodexCommands: ["removed.command"],
            recentCodexCommands: [],
            codexKeybindings: []
        )
        let data = try JSONEncoder().encode(document)
        #expect(throws: BridgeConfigurationError.invalidCodexCommand) {
            try BridgeConfigurationStore.decode(data)
        }
    }

    @Test func actionTesterRequiresConfirmationForMutatingAndUnknownShortcuts() {
        #expect(ButtonBinding.hostCommand(.codex(.approve)).requiresTestConfirmation)
        #expect(ButtonBinding.hostCommand(.codex(.environmentAction7)).requiresTestConfirmation)
        #expect(ButtonBinding.shortcut(KeyChord(
            keyCode: 0,
            keyLabel: "A",
            modifiers: [.command]
        )).requiresTestConfirmation)
        #expect(!ButtonBinding.hostCommand(.codex(.toggleSidebar)).requiresTestConfirmation)
    }

    private func temporaryDirectory() -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try? FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true
        )
        return directory
    }
}

import AppKit
import Foundation

struct CodexKeybindingEntry: Codable, Equatable {
    let command: String
    let key: String?

    private enum CodingKeys: String, CodingKey { case command, key }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(command, forKey: .command)
        if let key {
            try container.encode(key, forKey: .key)
        } else {
            try container.encodeNil(forKey: .key)
        }
    }
}

enum CodexKeybindingReadiness: Equatable {
    case effective(KeyChord)
    case needsInstallation(KeyChord)
    case restartRequired(KeyChord)
    case collision(KeyChord, command: String)
    case explicitlyDisabled
    case unsupported
    case invalidConfiguration
    case writeFailed

    var chord: KeyChord? {
        switch self {
        case let .effective(chord), let .needsInstallation(chord),
             let .restartRequired(chord), let .collision(chord, _):
            return chord
        case .explicitlyDisabled, .unsupported, .invalidConfiguration, .writeFailed:
            return nil
        }
    }
}

enum CodexKeybindingStoreError: Error, Equatable {
    case invalidConfiguration
    case unsupportedCommand(String)
}

enum CodexKeybindingStore {
    static var defaultURL: URL {
        let environment = ProcessInfo.processInfo.environment
        let codexHome = environment["CODEX_HOME"].flatMap { value -> URL? in
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : URL(fileURLWithPath: trimmed, isDirectory: true)
        } ?? FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".codex", isDirectory: true)
        return codexHome.appendingPathComponent("keybindings.json")
    }

    static func resolveOrInstall(
        _ command: CodexCommand,
        at url: URL = defaultURL
    ) -> KeyChord? {
        switch assess(command, at: url, installIfNeeded: true) {
        case let .effective(chord), let .restartRequired(chord): return chord
        case .needsInstallation, .collision, .explicitlyDisabled, .unsupported,
             .invalidConfiguration, .writeFailed:
            return nil
        }
    }

    static func assess(
        _ command: CodexCommand,
        at url: URL = defaultURL,
        installIfNeeded: Bool,
        codexLaunchDate: Date? = currentCodexLaunchDate
    ) -> CodexKeybindingReadiness {
        guard command.isExternallyCallable else { return .unsupported }
        let entries: [CodexKeybindingEntry]
        do {
            entries = try readEntries(at: url)
        } catch {
            return .invalidConfiguration
        }

        let commandEntries = entries.filter { $0.command == command.rawValue }
        guard commandEntries.count <= 1 else { return .invalidConfiguration }
        if let entry = commandEntries.first {
            guard let key = entry.key else { return .explicitlyDisabled }
            guard let chord = KeyChord(codexAccelerator: key) else {
                return .invalidConfiguration
            }
            if let conflict = collidingCommand(for: chord, command: command, entries: entries) {
                return .collision(chord, command: conflict)
            }
            if let codexLaunchDate,
               let modificationDate = modificationDate(of: url),
               modificationDate > codexLaunchDate
            {
                return .restartRequired(chord)
            }
            return .effective(chord)
        }

        if let fallback = command.keyboardFallback {
            if let conflict = collidingCommand(for: fallback, command: command, entries: entries) {
                return .collision(fallback, command: conflict)
            }
            return .effective(fallback)
        }
        guard let managedFallback = command.managedKeyboardFallback else { return .unsupported }
        if let conflict = collidingCommand(
            for: managedFallback,
            command: command,
            entries: entries
        ) {
            return .collision(managedFallback, command: conflict)
        }
        guard installIfNeeded else { return .needsInstallation(managedFallback) }

        var updatedEntries = entries
        updatedEntries.append(CodexKeybindingEntry(
            command: command.rawValue,
            key: managedFallback.codexAccelerator
        ))
        do {
            try writeEntries(updatedEntries, at: url)
            return .restartRequired(managedFallback)
        } catch {
            return .writeFailed
        }
    }

    static func knownEntries(at url: URL = defaultURL) throws -> [CodexKeybindingEntry] {
        let knownCommands = Set(CodexCommand.allCases.map(\.rawValue))
        return try readEntries(at: url).filter { knownCommands.contains($0.command) }
    }

    static func replaceKnownEntries(
        _ importedEntries: [CodexKeybindingEntry],
        at url: URL = defaultURL
    ) throws {
        let knownCommands = Set(CodexCommand.allCases.map(\.rawValue))
        guard importedEntries.allSatisfy({ knownCommands.contains($0.command) }),
              Set(importedEntries.map(\.command)).count == importedEntries.count,
              importedEntries.allSatisfy({ entry in
                  entry.key.map { KeyChord(codexAccelerator: $0) != nil } ?? true
              })
        else { throw CodexKeybindingStoreError.invalidConfiguration }

        let retained = try readEntries(at: url).filter { !knownCommands.contains($0.command) }
        try writeEntries(retained + importedEntries, at: url)
    }

    private static func readEntries(at url: URL) throws -> [CodexKeybindingEntry] {
        guard FileManager.default.fileExists(atPath: url.path) else { return [] }
        let data = try Data(contentsOf: url)
        if String(data: data, encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == true
        {
            return []
        }
        do {
            return try JSONDecoder().decode([CodexKeybindingEntry].self, from: data)
        } catch {
            throw CodexKeybindingStoreError.invalidConfiguration
        }
    }

    private static func writeEntries(_ entries: [CodexKeybindingEntry], at url: URL) throws {
        let data = try JSONEncoder.codexKeybindings.encode(entries)
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try data.write(to: url, options: .atomic)
    }

    private static func collidingCommand(
        for chord: KeyChord,
        command: CodexCommand,
        entries: [CodexKeybindingEntry]
    ) -> String? {
        entries.first { entry in
            entry.command != command.rawValue &&
                entry.key.flatMap(KeyChord.init(codexAccelerator:)) == chord
        }?.command
    }

    private static func modificationDate(of url: URL) -> Date? {
        try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
    }

    private static var currentCodexLaunchDate: Date? {
        NSRunningApplication.runningApplications(
            withBundleIdentifier: PresetApplication.codex.bundleIdentifier
        ).first?.launchDate
    }
}

struct CodexInstallation: Equatable {
    let applicationURL: URL
    let version: String
    let launchDate: Date?

    var commandCatalogURL: URL {
        applicationURL
            .appendingPathComponent("Contents/Resources", isDirectory: true)
            .appendingPathComponent("app.asar")
    }

    static func current() -> Self? {
        guard let url = NSWorkspace.shared.urlForApplication(
            withBundleIdentifier: PresetApplication.codex.bundleIdentifier
        ) else { return nil }
        let version = Bundle(url: url)?.object(
            forInfoDictionaryKey: "CFBundleShortVersionString"
        ) as? String ?? "未知版本"
        let launchDate = NSRunningApplication.runningApplications(
            withBundleIdentifier: PresetApplication.codex.bundleIdentifier
        ).first?.launchDate
        return Self(applicationURL: url, version: version, launchDate: launchDate)
    }
}

enum CodexCommandCatalog {
    static func contains(_ command: CodexCommand, in archiveURL: URL) -> Bool? {
        guard let data = try? Data(contentsOf: archiveURL, options: .mappedIfSafe) else {
            return nil
        }
        return data.range(of: Data(command.rawValue.utf8)) != nil
    }
}

enum CodexCommandDiagnosticState: Equatable {
    case notCodexAction
    case checking
    case effective
    case restartRequired
    case collision
    case unsupported
    case commandMissing
    case unavailable
}

struct CodexCommandDiagnostic: Equatable {
    let state: CodexCommandDiagnosticState
    let command: CodexCommand?
    let shortcut: KeyChord?
    let detail: String

    static let notCodexAction = Self(
        state: .notCodexAction,
        command: nil,
        shortcut: nil,
        detail: "当前按键不是 Codex 动作"
    )

    static func checking(_ command: CodexCommand) -> Self {
        Self(
            state: .checking,
            command: command,
            shortcut: nil,
            detail: "正在检查本机 Codex 命令目录"
        )
    }

    static func resolved(
        command: CodexCommand,
        readiness: CodexKeybindingReadiness,
        installation: CodexInstallation?,
        commandExists: Bool?
    ) -> Self {
        if installation == nil {
            return Self(
                state: .unavailable,
                command: command,
                shortcut: readiness.chord,
                detail: "未安装 Codex"
            )
        }
        if commandExists == false {
            return Self(
                state: .commandMissing,
                command: command,
                shortcut: readiness.chord,
                detail: "Codex \(installation?.version ?? "") 中未检测到这个命令"
            )
        }
        switch readiness {
        case let .effective(chord):
            return Self(
                state: .effective,
                command: command,
                shortcut: chord,
                detail: "已生效 · \(chord.displayName) · Codex \(installation?.version ?? "")"
            )
        case let .needsInstallation(chord):
            return Self(
                state: .restartRequired,
                command: command,
                shortcut: chord,
                detail: "尚未写入快捷键配置"
            )
        case let .restartRequired(chord):
            return Self(
                state: .restartRequired,
                command: command,
                shortcut: chord,
                detail: "已写入 \(chord.displayName)，需重启 Codex"
            )
        case let .collision(chord, conflict):
            return Self(
                state: .collision,
                command: command,
                shortcut: chord,
                detail: "\(chord.displayName) 已被 \(conflict) 使用"
            )
        case .explicitlyDisabled:
            return Self(
                state: .unsupported,
                command: command,
                shortcut: nil,
                detail: "该命令已在 Codex 快捷键配置中禁用"
            )
        case .unsupported:
            return Self(
                state: .unsupported,
                command: command,
                shortcut: nil,
                detail: "Codex 未提供可配置快捷键"
            )
        case .invalidConfiguration:
            return Self(
                state: .unavailable,
                command: command,
                shortcut: nil,
                detail: "keybindings.json 格式无效"
            )
        case .writeFailed:
            return Self(
                state: .unavailable,
                command: command,
                shortcut: nil,
                detail: "无法写入 keybindings.json"
            )
        }
    }
}

private extension JSONEncoder {
    static var codexKeybindings: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return encoder
    }
}

extension KeyChord {
    init?(codexAccelerator: String) {
        guard !codexAccelerator.contains(" ") else { return nil }
        var modifiers: Modifiers = []
        var keyName: String?
        for component in codexAccelerator.split(separator: "+").map(String.init) {
            switch component.lowercased() {
            case "command", "cmd", "cmdorctrl", "commandorcontrol":
                modifiers.insert(.command)
            case "control", "ctrl":
                modifiers.insert(.control)
            case "option", "alt":
                modifiers.insert(.option)
            case "shift":
                modifiers.insert(.shift)
            default:
                guard keyName == nil else { return nil }
                keyName = component
            }
        }
        guard let keyName, let keyCode = Self.macKeyCodes[keyName.lowercased()] else { return nil }
        self.init(keyCode: keyCode, keyLabel: keyName, modifiers: modifiers)
    }

    var codexAccelerator: String {
        var parts: [String] = []
        if modifiers.contains(.command) { parts.append("Command") }
        if modifiers.contains(.control) { parts.append("Control") }
        if modifiers.contains(.option) { parts.append("Option") }
        if modifiers.contains(.shift) { parts.append("Shift") }
        parts.append(keyLabel)
        return parts.joined(separator: "+")
    }

    private static let macKeyCodes: [String: UInt16] = [
        "a": 0, "b": 11, "c": 8, "d": 2, "e": 14, "f": 3, "g": 5,
        "h": 4, "i": 34, "j": 38, "k": 40, "l": 37, "m": 46, "n": 45,
        "o": 31, "p": 35, "q": 12, "r": 15, "s": 1, "t": 17, "u": 32,
        "v": 9, "w": 13, "x": 7, "y": 16, "z": 6,
        "0": 29, "1": 18, "2": 19, "3": 20, "4": 21,
        "5": 23, "6": 22, "7": 26, "8": 28, "9": 25,
        "return": 36, "enter": 36, "tab": 48, "space": 49,
        "backspace": 51, "delete": 51, "escape": 53,
        "left": 123, "right": 124, "down": 125, "up": 126,
        "`": 50, "-": 27, "=": 24, "[": 33, "]": 30, "\\": 42,
        ";": 41, "'": 39, ",": 43, ".": 47, "/": 44,
        "f1": 122, "f2": 120, "f3": 99, "f4": 118, "f5": 96, "f6": 97,
        "f7": 98, "f8": 100, "f9": 101, "f10": 109, "f11": 103, "f12": 111,
    ]
}

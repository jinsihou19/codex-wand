import Foundation

struct BridgeConfigurationDocument: Codable, Equatable {
    let schemaVersion: Int
    let buttonBindings: [String: ButtonBinding]
    let favoriteCodexCommands: [String]
    let recentCodexCommands: [String]
    let codexKeybindings: [CodexKeybindingEntry]
}

enum BridgeConfigurationError: LocalizedError, Equatable {
    case fileTooLarge
    case unsupportedSchema
    case invalidButton
    case invalidBinding
    case invalidCodexCommand

    var errorDescription: String? {
        switch self {
        case .fileTooLarge: return "配置文件超过 1 MB"
        case .unsupportedSchema: return "不支持的配置文件版本"
        case .invalidButton: return "配置包含未知遥控器按键"
        case .invalidBinding: return "配置包含无效按键动作"
        case .invalidCodexCommand: return "配置包含未知或重复的 Codex 命令"
        }
    }
}

enum BridgeConfigurationStore {
    static let schemaVersion = 1
    static let maximumImportSize = 1_000_000

    static func exportData(
        settings: AppSettings,
        keybindingsURL: URL = CodexKeybindingStore.defaultURL
    ) throws -> Data {
        let document = BridgeConfigurationDocument(
            schemaVersion: schemaVersion,
            buttonBindings: settings.exportedButtonBindings,
            favoriteCodexCommands: settings.favoriteCodexCommands.map(\.rawValue).sorted(),
            recentCodexCommands: settings.recentCodexCommands.map(\.rawValue),
            codexKeybindings: try CodexKeybindingStore.knownEntries(at: keybindingsURL)
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(document)
    }

    static func decode(_ data: Data) throws -> BridgeConfigurationDocument {
        guard data.count <= maximumImportSize else { throw BridgeConfigurationError.fileTooLarge }
        let document = try JSONDecoder().decode(BridgeConfigurationDocument.self, from: data)
        guard document.schemaVersion == schemaVersion else {
            throw BridgeConfigurationError.unsupportedSchema
        }
        let knownButtons = Set(RemoteButton.allCases.map(\.rawValue))
        guard document.buttonBindings.keys.allSatisfy(knownButtons.contains) else {
            throw BridgeConfigurationError.invalidButton
        }
        guard document.buttonBindings.values.allSatisfy(\.isImportSafe) else {
            throw BridgeConfigurationError.invalidBinding
        }

        let knownCommands = Set(CodexCommand.allCases.map(\.rawValue))
        let commandIDs = document.codexKeybindings.map(\.command)
        guard document.favoriteCodexCommands.allSatisfy(knownCommands.contains),
              document.recentCodexCommands.allSatisfy(knownCommands.contains),
              commandIDs.allSatisfy(knownCommands.contains),
              Set(commandIDs).count == commandIDs.count,
              document.codexKeybindings.allSatisfy({ entry in
                  entry.key.map { KeyChord(codexAccelerator: $0) != nil } ?? true
              })
        else { throw BridgeConfigurationError.invalidCodexCommand }
        return document
    }
}

private extension ButtonBinding {
    var isImportSafe: Bool {
        switch self {
        case .preset, .hostCommand, .hardwareFn:
            return true
        case let .shortcut(chord):
            return chord.isValid
        case let .application(application):
            return application.path.hasPrefix("/") &&
                URL(fileURLWithPath: application.path).pathExtension.lowercased() == "app" &&
                !application.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
                application.name.count <= 256 &&
                (application.bundleIdentifier?.count ?? 0) <= 256
        }
    }
}

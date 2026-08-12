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
        let entries: [CodexKeybindingEntry]
        if FileManager.default.fileExists(atPath: url.path) {
            guard let data = try? Data(contentsOf: url) else { return command.keyboardFallback }
            if String(data: data, encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == true {
                entries = []
            } else {
                guard let decoded = try? JSONDecoder().decode(
                    [CodexKeybindingEntry].self,
                    from: data
                ) else { return command.keyboardFallback }
                entries = decoded
            }
        } else {
            entries = []
        }

        let commandEntries = entries.filter { $0.command == command.rawValue }
        if commandEntries.contains(where: { $0.key == nil }) { return nil }
        for entry in commandEntries {
            if let key = entry.key, let chord = KeyChord(codexAccelerator: key) {
                return chord
            }
        }
        if !commandEntries.isEmpty { return nil }
        if let fallback = command.keyboardFallback { return fallback }
        guard let managedFallback = command.managedKeyboardFallback else { return nil }

        let accelerator = managedFallback.codexAccelerator
        let collision = entries.contains { entry in
            entry.command != command.rawValue &&
                entry.key.flatMap(KeyChord.init(codexAccelerator:)) == managedFallback
        }
        guard !collision else { return nil }

        var updatedEntries = entries
        updatedEntries.append(CodexKeybindingEntry(command: command.rawValue, key: accelerator))
        do {
            let data = try JSONEncoder.codexKeybindings.encode(updatedEntries)
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try data.write(to: url, options: .atomic)
            return managedFallback
        } catch {
            return nil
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

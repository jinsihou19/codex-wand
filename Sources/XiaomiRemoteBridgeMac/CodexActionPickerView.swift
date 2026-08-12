import SwiftUI

enum CodexActionSearch {
    static func results(
        matching query: String,
        in commands: [CodexCommand] = CodexCommand.allCases
    ) -> [CodexCommand] {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return commands }
        return commands.filter { command in
            command.displayName.localizedCaseInsensitiveContains(query) ||
                command.rawValue.localizedCaseInsensitiveContains(query)
        }
    }
}

struct CodexActionPickerView: View {
    let button: RemoteButton
    @ObservedObject var settings: AppSettings
    let onSelect: (CodexCommand) -> Void
    let onCancel: () -> Void

    @State private var searchText = ""

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("为" + button.displayName + "选择 Codex 功能")
                        .font(.headline)
                    Text("可搜索中文名称或 Codex 命令 ID；星标会保留在收藏中。")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                Spacer()
                Button("完成") { onCancel() }
            }
            .padding()

            TextField("搜索 Codex 动作或快捷键", text: $searchText)
                .textFieldStyle(.roundedBorder)
                .padding(.horizontal)
                .padding(.bottom, 10)

            Divider()

            List {
                if searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    if !settings.favoriteCodexCommands.isEmpty {
                        commandSection(
                            title: "收藏",
                            commands: CodexCommand.allCases.filter(
                                settings.favoriteCodexCommands.contains
                            )
                        )
                    }
                    if !settings.recentCodexCommands.isEmpty {
                        commandSection(title: "最近使用", commands: settings.recentCodexCommands)
                    }
                }

                ForEach(filteredActionSections, id: \.title) { section in
                    commandSection(
                        title: "Codex 动作 · \(section.title)",
                        commands: section.commands
                    )
                }
                ForEach(filteredShortcutSections, id: \.title) { section in
                    commandSection(
                        title: "Codex 快捷键 · \(section.title)",
                        commands: section.commands
                    )
                }
            }
        }
        .frame(minWidth: 620, idealWidth: 680, minHeight: 560, idealHeight: 640)
    }

    private var filteredActionSections: [(title: String, commands: [CodexCommand])] {
        filtered(CodexCommand.actionMenuSections)
    }

    private var filteredShortcutSections: [(title: String, commands: [CodexCommand])] {
        filtered(CodexCommand.shortcutMenuSections)
    }

    private func filtered(
        _ sections: [(title: String, commands: [CodexCommand])]
    ) -> [(title: String, commands: [CodexCommand])] {
        sections.compactMap { section in
            let commands = CodexActionSearch.results(matching: searchText, in: section.commands)
            return commands.isEmpty ? nil : (section.title, commands)
        }
    }

    private func commandSection(
        title: String,
        commands: [CodexCommand]
    ) -> some View {
        Section(header: Text(title)) {
            ForEach(commands) { command in
                commandRow(command)
            }
        }
    }

    private func commandRow(_ command: CodexCommand) -> some View {
        HStack(spacing: 10) {
            Button {
                onSelect(command)
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(command.displayName)
                        .foregroundColor(command.isExternallyCallable ? .primary : .secondary)
                    HStack(spacing: 6) {
                        Text(command.rawValue)
                            .font(.system(size: 10, design: .monospaced))
                        Text(commandAvailability(command))
                            .font(.caption2.weight(.medium))
                    }
                    .foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!command.isExternallyCallable)

            Button {
                settings.toggleFavorite(command)
            } label: {
                Image(systemName: settings.favoriteCodexCommands.contains(command)
                    ? "star.fill"
                    : "star")
                    .foregroundColor(settings.favoriteCodexCommands.contains(command)
                        ? .yellow
                        : .secondary)
            }
            .buttonStyle(.plain)
            .help(settings.favoriteCodexCommands.contains(command) ? "取消收藏" : "收藏")
        }
        .padding(.vertical, 3)
    }

    private func commandAvailability(_ command: CodexCommand) -> String {
        if !command.isExternallyCallable { return "Codex 不支持配置快捷键" }
        if command.usesManagedKeyboardFallback { return "选择后写入 · 需重启 Codex" }
        return "Codex 内置快捷键"
    }
}

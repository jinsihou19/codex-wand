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
        ZStack {
            ControlRoomBackground()

            VStack(spacing: 0) {
                HStack(alignment: .top, spacing: 18) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("选择 Codex 功能")
                            .font(.system(size: 24, weight: .bold, design: .rounded))
                        Text("\(button.displayName) · 搜索动作名称或命令 ID")
                            .font(.system(size: 12, design: .rounded))
                            .foregroundColor(ControlRoomTheme.secondary)
                    }
                    Spacer()
                    Button("完成") { onCancel() }
                        .buttonStyle(ControlRoomActionButtonStyle(tone: .primary))
                        .keyboardShortcut(.cancelAction)
                }
                .padding(.horizontal, 24)
                .padding(.top, 22)
                .padding(.bottom, 18)

                HStack(spacing: 10) {
                    Image(systemName: "magnifyingglass")
                        .foregroundColor(ControlRoomTheme.secondary)
                    TextField("搜索 Codex 动作或快捷键", text: $searchText)
                        .textFieldStyle(.plain)
                        .font(.system(size: 13, design: .rounded))
                }
                .padding(.horizontal, 13)
                .frame(height: 38)
                .background(ControlRoomTheme.panelStrong)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(ControlRoomTheme.line, lineWidth: 1)
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 16)

                Rectangle()
                    .fill(ControlRoomTheme.line)
                    .frame(height: 1)

                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 22) {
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

                        if filteredActionSections.isEmpty && filteredShortcutSections.isEmpty {
                            VStack(spacing: 10) {
                                Image(systemName: "magnifyingglass")
                                    .font(.system(size: 24, weight: .light))
                                    .foregroundColor(ControlRoomTheme.secondary)
                                Text("没有匹配的 Codex 功能")
                                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                                Text("试试命令 ID，或减少搜索关键词。")
                                    .font(.system(size: 12, design: .rounded))
                                    .foregroundColor(ControlRoomTheme.secondary)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 48)
                        }
                    }
                    .padding(24)
                }
            }
        }
        .foregroundColor(ControlRoomTheme.text)
        .tint(ControlRoomTheme.mint)
        .preferredColorScheme(.dark)
        .frame(minWidth: 660, idealWidth: 700, minHeight: 580, idealHeight: 660)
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
        VStack(alignment: .leading, spacing: 0) {
            Text(title.uppercased())
                .font(.system(size: 10, weight: .bold, design: .monospaced))
                .tracking(0.8)
                .foregroundColor(ControlRoomTheme.mint)
                .padding(.bottom, 8)

            VStack(spacing: 0) {
                ForEach(Array(commands.enumerated()), id: \.element.id) { index, command in
                    commandRow(command)
                    if index < commands.count - 1 {
                        Rectangle()
                            .fill(ControlRoomTheme.line)
                            .frame(height: 1)
                            .padding(.leading, 14)
                    }
                }
            }
            .background(ControlRoomTheme.panel)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(ControlRoomTheme.line, lineWidth: 1)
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
                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                        .foregroundColor(command.isExternallyCallable
                            ? ControlRoomTheme.text
                            : ControlRoomTheme.secondary)
                    HStack(spacing: 6) {
                        Text(command.rawValue)
                            .font(.system(size: 10, design: .monospaced))
                        Text(commandAvailability(command))
                            .font(.caption2.weight(.medium))
                    }
                    .foregroundColor(.secondary)
                }
                .padding(.vertical, 11)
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
                        ? ControlRoomTheme.amber
                        : ControlRoomTheme.secondary)
                    .frame(width: 30, height: 30)
            }
            .buttonStyle(.plain)
            .help(settings.favoriteCodexCommands.contains(command) ? "取消收藏" : "收藏")
        }
        .padding(.horizontal, 14)
    }

    private func commandAvailability(_ command: CodexCommand) -> String {
        if !command.isExternallyCallable { return "Codex 不支持配置快捷键" }
        if command.usesManagedKeyboardFallback { return "选择后写入 · 需重启 Codex" }
        return "Codex 内置快捷键"
    }
}

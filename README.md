# Codex 魔杖

Codex 魔杖是一款 macOS 菜单栏应用：把小米蓝牙语音遥控器变成 Codex 的实体控制器，也能把遥控器语音送入 Mac 上的输入法或语音应用。

你可以把遥控器按键映射为 Codex 动作、Codex 快捷键、其他应用、系统操作或自定义组合键；按住语音键时，应用会同时处理语音流与 Mac Fn/🌐︎ 键。首个公开版本是 `0.1.0`，最低支持 macOS 12 Monterey。

## 主要能力

- 为遥控器实体键选择 103 个 Codex 动作与快捷键，支持搜索、收藏和最近使用；
- 打开并聚焦 Codex，再把动作只发送给 Codex 进程；
- 为无默认快捷键的 Codex 命令安全写入用户快捷键配置，并提示重启 Codex 后验证；
- 把方向、确定、返回、主页、菜单、TV、音量等按键改为系统动作、应用启动或自定义快捷键；
- 解码遥控器的 ATVV 语音并输出到 BlackHole 等用户选择的 CoreAudio 设备；
- 快速双击语音键暂停或恢复整个遥控器桥接；
- 可选把 Mac 物理 Fn 期间的本机麦克风送入同一语音输出；
- 提供菜单栏与 Dock 入口、登录时启动、配置导入导出和 Sparkle 应用内更新。

## 支持范围

| 设备 | 状态 | 功能与限制 |
| --- | --- | --- |
| Xiaomi Bluetooth Remote 2 Pro / RC003 | 已实现并完成真机验收 | BLE ATVV 语音、HID 按键、13 个实体功能区 |
| 小米蓝牙语音遥控器普通款 / ARN9 | 已实现并完成单设备真机验收 | 与 RC003 共用语音链路，没有 TV 键 |
| DJI Mic 2 | 研究中 | 只研究 macOS 已暴露的系统音频输入；不宣称支持实体键映射 |

目前只维护 macOS 版本。RC003 与 ARN9 会向 macOS 暴露相同的名称、VID/PID 和固件号，因此 `0.1.0` 不支持同时连接两只同名小米遥控器。设备目录中的 `research` 或 `planned` 也不等于已支持。

## 安装

准备：

- macOS 12 Monterey 或以上；
- Apple Silicon 或 Intel Mac；
- RC003 或 ARN9 遥控器；
- 若要使用遥控器语音，可安装 [BlackHole 2ch](https://existential.audio/blackhole/) 或使用 DMG 内附的豆包兼容设备 `CodexWand BlackHole 2ch`。

安装步骤：

1. 从 [GitHub Releases](https://github.com/jinsihou19/codex-wand/releases) 下载最新 DMG；
2. 普通使用可把“Codex 魔杖.app”拖到 `Applications`；需要豆包语音时，改为双击 DMG 内的“安装 Codex 魔杖与兼容麦克风.pkg”；
3. 从“应用程序”打开 Codex 魔杖；
4. 按应用“权限”页提示授予蓝牙、输入监控和辅助功能权限；需要 Mac Fn 本机麦克风兼容时，再授予麦克风权限；
5. 完全退出并重新打开应用，让 macOS 重新载入按键相关权限。

正式发行包使用 Developer ID 筿名并经过 Apple 公证。macOS 12 的部署目标已通过双架构构建验证，但仍需要在真实 macOS 12 设备上完成运行验收。完整首次配置见 [安装说明](Resources/首次安装说明.txt)。

## 遥控器配对

1. 打开 Mac 的蓝牙设置；
2. 同时长按遥控器的“主页 + 菜单”键，使其进入配对状态；
3. 连接“小米蓝牙语音遥控器”、“MI RC”或“Xiaomi Bluetooth Remote 2 Pro”；
4. 打开 Codex 魔杖；未自动连接时，在菜单栏选择“立即重新连接”。

## 把按键交给 Codex

打开“设置 → 按键”，点击左侧遥控器实物图上的按键，然后在右侧选择动作：

- “Codex 动作”收录审批、任务、输入、模型、工作区和 Git 等常用能力；
- “Codex 快捷键”收录 Codex 可配置快捷键目录中的更多命令；
- “打开应用”可聚焦 Codex 或其他已安装应用；
- 也可以选择系统动作、禁用按键或录制自定义组合键。

部分 Codex 命令没有内置快捷键。首次选择时，Codex 魔杖会为该命令添加托管快捷键，不覆盖其他配置；界面会明确提示是否需要重启 Codex、是否存在冲突或当前 Codex 版本不支持该命令。会提交工作、修改仓库或执行环境动作的项目，在设置页测试时还会要求二次确认。

配置修改会自动保存。需要迁移时，可使用“导入 / 导出”生成 `codex-wand-config.json`。

## 默认按键

| 遥控器按键 | 默认 macOS 动作 |
| --- | --- |
| 语音 | 遥控器语音 + Mac Fn/🌐︎（按住开始，松开结束） |
| 电源 | Escape |
| 上 / 下 / 左 / 右 | 对应方向键 |
| 确定 | Return |
| 返回 | Delete（退格） |
| 音量 + / − | 系统音量 + / − |
| 主页 | 显示桌面（Fn-F11） |
| 菜单 | 上下文菜单（Shift-F10） |
| TV（仅 RC003） | 切换应用（Command-Tab） |

每个实体键都可以重新映射。需要鼠标右键时，选择“鼠标右键（当前位置）”，它会在当前指针位置发送真实的右键按下与松开事件。

## 使用遥控器语音

1. 普通应用可安装 BlackHole 2ch；豆包输入法请运行 DMG 内的“安装 Codex 魔杖与兼容麦克风.pkg”；
2. 在“设置 → 连接 → 语音输出”选择对应回环设备；豆包请选择 `CodexWand BlackHole 2ch`；
3. 在目标输入法或语音应用中，也把麦克风设为同一个回环设备；
4. 先聚焦可编辑输入框，再按住遥控器语音键说话，松开结束。

若主要使用 Codex，可在“设置 → 按键 → 语音键”选择“Codex 语音对话”或“Codex 听写”。前者会打开并聚焦 Codex 后启动语音聊天，适合从空任务开始交代和协调工作；后者把语音转为当前任务的提示词。两种模式都继续使用上面选择的语音输出设备。

“语音链路诊断”会显示遥控器 PCM、电平与播放器回执。播放器完成只表示 Codex 魔杖已把音频交给所选输出设备；macOS 不会告知应用某个输入法是否读取音频或成功提交文字。

若开启“兼容 Mac 键盘 Fn”，按住 Mac 物理 Fn 时，本机麦克风也会转发到所选语音输出。只有“已开启、权限已授予、Fn 正在按住、遥控器没有说话”四个条件同时成立才会采集；遥控器语音始终优先。输入与输出选择成同一设备时会失败关闭，避免回声环。

## 暂停桥接

快速完整按两次遥控器语音键，可暂停或恢复遥控器桥接。暂停后，Codex 魔杖会停止注入按键、Fn、语音和音频，但不会关闭遥控器、断开蓝牙或取消配对。

暂停状态不持久化，重新打开应用后默认恢复启用。若系统不允许应用独占 HID，macOS 自己处理的普通按键可能仍然生效；界面会如实显示这一降级状态。也可以从菜单栏或“设置 → 连接”显式切换。

## 权限与隐私

- 蓝牙：发现并连接遥控器；
- 输入监控：读取遥控器原始按键和 Mac 物理 Fn；
- 辅助功能：注入用户选择的按键与系统动作；
- 麦克风：只供可选的 Mac Fn 本机麦克风兼容使用。

Codex 魔杖不上传语音、不保存 PCM、不修改系统默认输入或输出。日志只记录连接状态与失败类别，不记录语音内容、蓝牙地址、外设 UUID、输入内容或用户路径。更新检查不发送系统画像和使用数据。

## 常见问题

- **豆包不显示 BlackHole 2ch**：豆包会过滤普通 Virtual 类型设备。安装 DMG 内附的兼容驱动，并在 Codex 魔杖与豆包中同时选择 `CodexWand BlackHole 2ch`。
- **按键有效但语音没有文字**：确认 Codex 魔杖的语音输出和目标应用的麦克风都选择同一个回环设备。
- **权限开关已打开但应用仍显示未授权**：完全退出后重新打开。若测试包与正式签名包发生 TCC 身份缓存，可仅重置本应用：`tccutil reset ListenEvent com.jinsihou.CodexWand`、`tccutil reset Accessibility com.jinsihou.CodexWand`、`tccutil reset Microphone com.jinsihou.CodexWand`。
- **菜单栏图标暂时看不到**：点击 Dock 中的 Codex 魔杖图标即可重新显示设置窗口，不会启动第二个实例。
- **遥控器突然不响应**：可能触发了双击暂停。再次双击，或在菜单栏选择“启用桥接”。
- **Codex 动作提示需重启**：使用界面中的“重启并验证”，或手动完全退出再打开 Codex。

## 开发与发布

```bash
./scripts/test.sh
./scripts/swift-test.sh
./scripts/build-app.sh --universal
./scripts/verify-app.sh --universal
./scripts/build-dmg.sh
./scripts/verify-dmg.sh
```

架构、设备接入和发布流程分别见：

- [架构说明](docs/ARCHITECTURE.md)
- [添加设备](docs/ADDING_A_DEVICE.md)
- [发布流程](docs/RELEASING.md)
- [设备 profile schema](specs/device-profile.schema.json)

GitHub Actions 会在提交和 Pull Request 上运行测试；与 `Resources/Info.plist` 版本一致的 `v<version>` 标签会触发签名、公证和 GitHub Release。

## 来源与许可

`codex-wand` 基于 [Open Voice Bridge](https://github.com/nijez/open-voice-bridge) `v0.4.0`（commit `1796b14`）继续开发，并保留上游 Git 历史。RC003 协议实现参考 GPL-3.0-only 项目 [remote-bridge-hub](https://github.com/xxb26553663-star/remote-bridge-hub) revision `8a93f321ac71a602300c6cd77f7256fa4b63068e`。

本项目代码按 `GPL-3.0-only` 发布。上游归属和第三方资源说明见 [UPSTREAM.md](UPSTREAM.md)、[COPYRIGHT](COPYRIGHT) 与 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)。设备图片和商标不因代码许可证获得额外授权。

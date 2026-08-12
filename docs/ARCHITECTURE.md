# Codex 魔杖架构

本文描述 `codex-wand` 0.1.x 的真实实现边界。当前产品是 macOS 菜单栏应用，不承诺跨平台运行时或第三方插件系统。

## 运行结构

```text
AppKit 菜单栏与窗口
        │
        ▼
BridgeAppModel ───────── AppSettings / 配置导入导出
   │       │
   │       ├── Codex 动作解析、聚焦与快捷键管理
   │       ├── HID 按键读取、抑制与动作注入
   │       ├── Mac Fn 监听与本机麦克风仲裁
   │       └── 更新、登录项、权限与诊断
   │
   └── XiaomiBluetoothBridge
            ├── CoreBluetooth 连接与 ATVV 会话
            ├── IMA/DVI ADPCM 解码
            └── CoreAudio 输出
```

应用入口在 `XiaomiRemoteBridgeMacApp.swift`。`BridgeAppModel` 是界面与底层资源之间的协调器；设置视图不直接拥有蓝牙、HID 或音频会话。

Swift target `XiaomiRemoteBridgeMac` 是从首个设备适配器延续下来的内部构建标识，不是产品名。对外应用名为“Codex 魔杖”，仓库和技术项目名为 `codex-wand`。

## 遥控器按键链路

1. `HIDRemoteMonitor` 精确匹配小米遥控器 HID 身份并读取原始 report；
2. `RemoteButton` 把 HID usage 转为稳定的逻辑按键；
3. `AppSettings` 返回该按键当前绑定；
4. `KeyboardInjector` 执行系统动作、自定义组合键、应用聚焦或 Codex 命令；
5. 按键松开、设备断开、桥接停用和应用退出都会释放仍按住的状态。

应用优先独占目标遥控器，避免 macOS 原生事件和自定义动作双发。无法独占时进入兼容监听，并在界面中明确提示系统原生按键可能仍存在。

## Codex 动作链路

`CodexCommand` 保存稳定命令 ID、显示名称和可用的快捷键策略。动作执行分为三类：

- Codex 已有固定快捷键：直接聚焦 Codex 并向其进程发送组合键；
- Codex 支持配置但没有固定快捷键：`CodexKeybindingStore` 在用户配置中添加托管快捷键，等待 Codex 重启后生效；
- 当前 Codex 版本未公开或不允许外部调用：界面禁用该命令，不猜测私有调用方式。

执行前会重新解析 Codex 安装位置和进程。普通目标动作只发送给目标进程；系统级 Codex 热键走独立的全局快捷键路径。具有提交、审批、Git 或环境副作用的动作，在设置页测试时必须再次确认。

## 遥控器语音链路

```text
BLE GATT / ATVV
      → 能力协商与会话门
      → IMA/DVI ADPCM 解码
      → 16 kHz 单声道 PCM
      → 增益
      → 用户选择的 CoreAudio 输出
      → BlackHole 等回环设备
      → 目标输入法或语音应用
```

每次连接和语音会话都有代次门，迟到通知不能进入新会话。测试音不能抢占真实语音。应用只知道音频是否进入解码器、输出队列和播放器完成回执，不会把第三方输入法是否读取或提交文字伪装成已知状态。

## Fn 与本机麦克风

遥控器语音键的真实 F5 边沿只对已验证的小米 HID 身份转换为 Mac Fn/🌐︎。映射写入后必须读回验证，应用退出或设备失效时恢复。

可选的本机麦克风桥接由物理 Fn 驱动，并遵守以下仲裁：

- 只在用户开启、权限有效且 Fn 按住时采集；
- 遥控器语音开始后立即停止本机麦克风；
- 输入与输出相同、权限撤销、设备消失或会话结束时失败关闭；
- 不落盘、不上传、不修改系统默认音频设备。

## 状态与持久化

`AppSettings` 使用 UserDefaults 保存按键绑定、输出设备、Fn 选项、双击选项、Codex 收藏与最近使用。桥接当前的启用/停用状态不持久化，重启应用后恢复启用。

配置导出只包含可验证的按键与 Codex 配置。导入限制为 1 MB，校验 schema、按键、动作、命令 ID 和快捷键格式，不接受任意可执行内容。

## 设备目录

`device-profiles/*.json` 是能力、身份、传输和研究状态目录，由 `specs/device-profile.schema.json` 约束。Profile 不是驱动；只有代码、自动测试和目标平台真机验收全部完成，平台状态才能标为 `implemented`。

RC003 与 ARN9 当前复用小米 BLE/HID 实现。DJI Mic 2 只通过 CoreAudio 枚举研究系统音频输入，不复用 ATVV 或遥控器按键路径。

## 权限与失败关闭

| 能力 | macOS 权限或边界 |
| --- | --- |
| BLE 连接 | 蓝牙权限 |
| 原始 HID 与物理 Fn | 输入监控 |
| 按键与鼠标事件注入 | 辅助功能 |
| Mac Fn 本机音频 | 麦克风 |
| 应用更新 | HTTPS appcast、EdDSA 更新签名、同团队代码签名 |

身份不匹配、协议不满足、权限不足、映射读回失败或音频图不安全时，对应能力关闭；不能用“看起来可用”的状态代替验证结果。

## 构建与发布边界

- Swift Package 最低平台：macOS 12；
- 发布产物：Universal `Codex 魔杖.app`、DMG、Sparkle ZIP、appcast 和校验和；
- Bundle ID：`com.jinsihou.CodexWand`；
- 版本从 `0.1.0 (1)` 开始；
- GitHub Actions 负责测试，版本标签负责签名、公证和发布；
- 正式包必须使用 Developer ID Application、hardened runtime、安全时间戳和 Apple 公证。

## 测试边界

`scripts/test.sh` 运行无框架自测与仓库契约检查；`scripts/swift-test.sh` 运行 Swift Testing 测试。构建脚本还验证双架构、Info.plist、权限、嵌套签名、资源白名单、DMG 内容和版本一致性。

自动测试不能替代蓝牙、HID、真实语音、TCC 权限和目标 macOS 版本的真机验收。

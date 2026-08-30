# Codex 魔杖发布流程

`main` 的提交和 Pull Request 会运行仓库检查与 Swift 测试，并上传 ad-hoc 签名的测试版 DMG。推送 `v<version>` 标签后，Release workflow 会构建 Universal 应用、签名、公证并创建 GitHub Release。

## 一次性配置

在 GitHub 仓库中创建名为 `release` 的 Environment，并配置：

| Secret | 内容 |
| --- | --- |
| `APPLE_CERTIFICATE_P12_BASE64` | Developer ID Application 证书与私钥导出的 `.p12`，Base64 单行文本 |
| `APPLE_CERTIFICATE_PASSWORD` | `.p12` 密码 |
| `APPLE_INSTALLER_CERTIFICATE_P12_BASE64` | Developer ID Installer 证书与私钥导出的 `.p12`，Base64 单行文本 |
| `APPLE_INSTALLER_CERTIFICATE_PASSWORD` | Installer `.p12` 密码 |
| `APPLE_TEAM_ID` | Apple Developer Team ID |
| `APPLE_NOTARY_KEY_P8_BASE64` | App Store Connect Team API key `.p8`，Base64 单行文本 |
| `APPLE_NOTARY_KEY_ID` | API key ID |
| `APPLE_NOTARY_ISSUER_ID` | API issuer ID |
| `SPARKLE_PRIVATE_KEY` | `generate_keys --account codex-wand-ed25519 -x <file>` 导出的完整私钥文本 |

二进制凭据编码时不要换行：

```bash
base64 < developer-id.p12 | tr -d '\n'
base64 < developer-id-installer.p12 | tr -d '\n'
base64 < AuthKey_KEYID.p8 | tr -d '\n'
```

私钥、证书密码和公证凭据不得提交到 Git。

## 发布前检查

1. 更新 `Resources/Info.plist` 中的 `CFBundleShortVersionString`；
2. 递增 `CFBundleVersion`；
3. 添加 `release-notes/v<version>.md`；
4. 确认 appcast、Bundle ID、显示名和最低系统版本没有意外变化；
5. 运行：

```bash
./scripts/test.sh
./scripts/swift-test.sh
./scripts/build-app.sh --universal
./scripts/verify-app.sh --universal
./scripts/build-codexwand-blackhole-driver.sh
./scripts/verify-codexwand-blackhole-driver.sh --universal
./scripts/build-dmg.sh
./scripts/verify-dmg.sh
```

自动测试通过后，还要用同一候选产物完成权限、空闲 CPU、真实遥控器按键、Codex 动作和语音验收。

## 创建版本

版本 `0.1.0` 必须使用标签 `v0.1.0`。标签只在目标提交已经通过 Test workflow 后创建：

```bash
git tag -a v0.1.0 -m "Codex 魔杖 0.1.0"
git push origin main v0.1.0
```

Release workflow 会先验证标签与 Info.plist 版本一致，之后才读取 release 环境凭据。它会分别用 Developer ID Application 签名应用和音频驱动、用 Developer ID Installer 签名安装包，先公证并装订应用与安装包，再生成和公证 DMG。成功后上传：

- `CodexWand-macOS-<version>.zip` 与 SHA-256；
- 已签名的 `appcast.xml`；
- `Codex 魔杖-<version>.dmg` 与 SHA-256；
- `release-notes/v<version>.md` 作为 GitHub Release 说明。

不要在本仓库复用上游产品标签。不要手工修改已签名的 ZIP 或 appcast；内容变化后必须重新生成签名。

## 失败处理

失败的 workflow 不应创建可下载版本。修复后提交新 commit，并在确认旧标签尚未形成正式 Release 时按 Git 维护流程处理标签；不要把不同内容静默覆盖到已经公开的版本号。已经发布的版本必须用新的语义化版本替代。

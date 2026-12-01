# Mclash macOS 站外分发签名、公证与 DMG 发布手册

## 目标

生成可放到网站供用户下载的 macOS 安装包：

- `Mclash-<version>-macos.dmg`
- 使用 `Developer ID Application` 证书签名。
- 通过 Apple Notary Service 公证。
- 完成 staple，用户下载后不应被 Gatekeeper 当作未知开发者阻止。

不做：

- 不上架 Mac App Store。
- 不使用 App Store provisioning。
- 不改 Clash core 协议。

## 当前前置检查结果

本机当前状态：

- Xcode 可用：`Xcode 26.5`。
- `xcrun notarytool` 可用。
- Release app 可构建。
- 当前 shell 未发现有效 codesigning identity：`security find-identity -p codesigning -v` 返回 `0 valid identities found`。
- 当前未发现可用的 notarytool keychain profile：`xcrun notarytool history --keychain-profile mclash-notary` 返回 `No Keychain password item found for profile: mclash-notary`。

结论：

仅完成 Apple 开发者账号验证还不够。站外分发必须在本机钥匙串里安装 `Developer ID Application` 证书，并保存 notarytool 凭据。

## 一次性准备

### 1. 安装 Developer ID Application 证书

推荐通过 Xcode：

1. 打开 Xcode。
2. 进入 `Xcode > Settings > Accounts`。
3. 选择你的 Apple ID 和 Team。
4. 点击 `Manage Certificates...`。
5. 点击 `+`。
6. 选择 `Developer ID Application`。

完成后验证：

```bash
security find-identity -p codesigning -v
```

应看到类似：

```text
Developer ID Application: Your Name (TEAMID)
```

### 2. 保存 notarytool 凭据

需要 Apple ID、Team ID 和 App-specific password。

```bash
xcrun notarytool store-credentials mclash-notary \
  --apple-id YOUR_APPLE_ID \
  --team-id YOUR_TEAM_ID \
  --password YOUR_APP_SPECIFIC_PASSWORD
```

验证：

```bash
xcrun notarytool history --keychain-profile mclash-notary
```

## 发布命令

```bash
tools/mclash_macos_release.sh
```

如需指定证书或 notary profile：

```bash
MCLASH_DEVELOPER_ID='Developer ID Application: Your Name (TEAMID)' \
MCLASH_NOTARY_PROFILE='mclash-notary' \
tools/mclash_macos_release.sh
```

脚本会执行：

1. 检查 `Developer ID Application` 证书。
2. 检查 notarytool profile。
3. `RUBYOPT=-rlogger flutter build macos --release`。
4. 对 nested frameworks、bundles、`FlClashCore` 和 app bundle 重新签名。
5. 使用 hardened runtime。
6. 用 `Release.entitlements` 签名主 app。
7. 生成 app zip 并提交公证。
8. staple app。
9. 生成带 `/Applications` 快捷方式的 DMG。
10. 签名 DMG、提交 DMG 公证并 staple。

输出目录：

```text
dist/macos-release/
```

主要产物：

```text
dist/macos-release/Mclash-<version>-macos.zip
dist/macos-release/Mclash-<version>-macos.dmg
```

网站上传建议使用 DMG。

## 验收命令

App：

```bash
codesign --verify --deep --strict --verbose=2 \
  build/macos/Build/Products/Release/mclash.app

spctl -a -vv --type execute \
  build/macos/Build/Products/Release/mclash.app

xcrun stapler validate \
  build/macos/Build/Products/Release/mclash.app
```

DMG：

```bash
spctl -a -vv --type open \
  dist/macos-release/Mclash-<version>-macos.dmg

xcrun stapler validate \
  dist/macos-release/Mclash-<version>-macos.dmg
```

## 当前阻塞项

如果脚本提示：

```text
No Developer ID Application identity was found
```

说明本机钥匙串还没有站外分发证书。需要先在 Xcode 里创建或安装。

如果脚本提示：

```text
notarytool profile "mclash-notary" is not available or not valid
```

说明还没有保存公证凭据，或凭据已失效。需要重新运行 `xcrun notarytool store-credentials`。

## 注意

- `Apple Development` 证书不能用于网站分发。
- ad-hoc 签名不能提交公证。
- 没有 hardened runtime 的 Developer ID app 通常无法通过公证。
- 当前发布目标是站外下载，所以应使用 Developer ID，不需要 App Store profile。

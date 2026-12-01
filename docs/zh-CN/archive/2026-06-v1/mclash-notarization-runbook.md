# Mclash macOS 公证与发布自动收口 Runbook

更新时间：2026-06-15

## 当前结论

当前阻塞点是 Apple Developer ID Notary 服务端处理队列，表现为提交后长期停留在 `In Progress`，且 `notarytool log` 返回 `Submission log is not yet available`。

本地已排除的因素：

- Developer ID Application 证书可用：`Developer ID Application: feng yang (42M7GZT4B7)`。
- `skyapp` notarytool profile 可用。
- Mclash clean zip 已成功上传。
- 主 App、嵌套 framework、bundle、`FlClashCore` 签名验证通过。
- `LaunchAtLoginHelper*.zip` 内部 helper app 已重新签名，移除调试签名风险。
- 发布 zip 与 helper zip 均不含 `._` / `__MACOSX` AppleDouble 文件。
- 8KB 的最小测试 App `MclashNotaryProbe.zip` 也同样停留在 `In Progress`，说明不是 Mclash 包复杂度或 VPN 类型导致。

## 当前关键 ID

正式 clean submission：

```bash
2d3e7401-9b7b-4509-9b68-a024667ced67
```

查询命令：

```bash
xcrun notarytool info 2d3e7401-9b7b-4509-9b68-a024667ced67 --keychain-profile skyapp
```

最小对照测试 submission：

```bash
aa5b3f3e-df60-443e-8283-c4e770ee24b4
```

## 等待时间判断

正常情况下 Developer ID notarization 常见耗时为几分钟到十几分钟。但公开案例中，新账号、首次 Developer ID notarization 或 Apple 服务端队列异常时，可能停留在 `In Progress` 数小时到 24-72 小时。

如果 24 小时后正式 submission 与 8KB probe 仍均为 `In Progress`，应升级联系 Apple Developer Support，并附上两个 submission ID 作为证据。

## 可能原因矩阵

| 方向 | 当前判断 | 证据 |
| --- | --- | --- |
| 本机 VPN / 梯子 | 低概率 | 上传已成功，`history/info` 可查；VPN 通常影响连接和上传，不影响 Apple 服务端处理。 |
| Mclash 是 VPN 软件 | 不是当前主因 | 8KB 最小 probe app 也卡 `In Progress`。 |
| App 包签名错误 | 已修复且当前低概率 | 第一轮 `Invalid` 明确暴露 helper zip 签名问题；clean zip 已修复，且本地 strict verify 通过。 |
| AppleDouble / `._` 元数据 | 已修复 | clean zip 与 helper zip 的 `._` / `__MACOSX` 计数均为 0。 |
| App-specific password / 认证 | 低概率 | `store-credentials --validate` 成功，submission 上传成功。 |
| 新 Developer ID 账号 / Team 后端队列 | 高概率 | 正式包和 8KB probe 均长期 `In Progress`，且 log 不可用。 |
| Apple Notary 服务端队列 | 高概率 | 行为符合公开案例；Apple system status 未必展示这种局部队列问题。 |

## 不继续空等的推进策略

### A. 继续自动监控

保留当前 clean submission：

```bash
2d3e7401-9b7b-4509-9b68-a024667ced67
```

不要重复提交同一个 app zip。LaunchAgent 与 Codex heartbeat 会继续检查。

当前自动化升级阈值：

```text
2026-06-15 20:44 CST
```

阈值前：如果 direct DMG 与 app zip 都仍是 `In Progress`，自动化保持静默监控。

阈值后：如果 direct DMG、app zip、8KB probe 三条 submission 仍全部是 `In Progress`，自动化会主动通知用户升级 Apple Developer Support，并写入：

```text
dist/macos-release/apple-notary-escalation-needed.marker
```

对应检查脚本：

```bash
MCLASH_NOTARY_PROFILE=skyapp tools/mclash_notary_escalation_check.sh
```

### B. 24 小时仍未完成时升级 Apple

如果 2026-06-15 20:44 CST 左右仍未 `Accepted / Invalid`，应联系 Apple Developer Support 或发 Apple Developer Forums，并附上证据包：

```text
dist/macos-release/apple-notary-escalation-2026-06-15.md
```

### C. 可选旁路：改用 App Store Connect API Key

如果 Apple ID + app-specific password profile 持续异常，可创建 App Store Connect API Key，再用：

```bash
xcrun notarytool submit <zip-or-dmg> \
  --key /path/to/AuthKey_XXXX.p8 \
  --key-id KEY_ID \
  --issuer ISSUER_ID \
  --wait
```

注意：这只能排除 Apple ID profile 认证链路问题；如果 Apple Notary 后端队列卡住，API Key 也可能同样 `In Progress`。

### D. 临时下载版

如必须今天上线，可提供 Developer ID signed 但未 notarized 的临时 DMG，并在网页明确标注 Gatekeeper 右键打开路径。此方案不推荐作为正式公开发布，因为用户首次打开可能看到安全拦截。

## VPN 与软件类型判断

VPN/代理通常影响的是本机连接、登录、上传阶段。如果 `notarytool submit` 已成功上传并拿到 submission ID，后续处理发生在 Apple 服务端，本机是否挂 VPN 通常不会影响审核处理速度。

Mclash 是 VPN/代理类软件可能会触发更严格的安全扫描，但 8KB 最小测试 App 也卡在 `In Progress`，因此当前主因不应判断为软件类型。

## 自动化机制

Codex heartbeat 自动化：

- 名称：`Mclash 公证自动收口`
- 频率：每 30 分钟
- 行为：查询正式 submission；若 Accepted，执行 `tools/mclash_notary_resume.sh` 完成后续 DMG 收口。

macOS LaunchAgent 状态监控：

- plist：`/Users/dalan/Library/LaunchAgents/com.morewater.mclash.notary-watch.plist`
- 日志：`/Users/dalan/mclash-notary-watch/notary-launchagent.log`
- 频率：每 10 分钟
- 行为：记录 Apple Notary 当前状态。

## Accepted 后收口命令

```bash
cd /Users/dalan/Documents/mclash-vpn/FlClash
MCLASH_NOTARY_PROFILE=skyapp tools/mclash_notary_resume.sh 2d3e7401-9b7b-4509-9b68-a024667ced67
```

成功后会生成：

- DMG：`dist/macos-release/Mclash-0.8.93-2026052901-macos.dmg`
- 报告：`dist/macos-release/notary-final-report.md`
- 完成标记：`dist/macos-release/notary-complete.marker`

## 不要做的事

- 不要反复提交新的 app zip，除非当前 submission 变为 `Invalid` 且已经根据 `notarytool log` 修复明确错误。
- 不要在 `In Progress` 阶段继续修改签名或 DMG；这只会制造多个并行状态。
- 不要把未 staple、未完成 DMG 公证的产物作为正式网站发布件。

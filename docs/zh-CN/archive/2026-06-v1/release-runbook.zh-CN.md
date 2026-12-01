# Mclash 发布运行手册（2026 年 6 月历史记录）

当前版本为 `0.9.1+2026100202`。接手续读[当前状态](LATEST-STATUS-HANDOFF.zh-CN.md)、[工程交接](PROJECT-HANDOFF.zh-CN.md)及[本版发布与验收](global-mode-20261002/README.md)。下文保留六月工具链、路径与版本号，供追溯旧版本。

---

## 0. 一句话流程

```
brew unlink rust（避雷）
  → MCLASH_NOTARY_PROFILE=skyapp bash tools/mclash_macos_release.sh
      （= build release → Developer ID 签名 → Apple 公证 Accepted → stapler staple → 打包 dmg）
  → 产物在 dist/macos-release/
  → 分发到三台桌面（本机 / skymini 118 / Rich-Nega 232）
  → brew link rust（恢复）
```

---

## 1. 前置条件（缺一不可）

### 1.1 Developer ID 证书
- 钥匙串里必须有 **`Developer ID Application: feng yang (42M7GZT4B7)`**。
- 自检：`security find-identity -v -p codesigning | grep "Developer ID Application"` 应看到上面那条。

### 1.2 notary profile = `skyapp`（**最易错的一步**）
- notarytool keychain profile 必须用 **`skyapp`**。
- ⚠️ **脚本默认值是 `mclash-notary`**（`tools/mclash_macos_release.sh:8`，`NOTARY_PROFILE="${MCLASH_NOTARY_PROFILE:-mclash-notary}"`），而 **`mclash-notary` 这个 profile 实际不存在**。所以**必须显式覆盖**为 `skyapp`，否则脚本在 `require_notary_profile()` 处直接报 profile 不可用并退出。
- 自检：`xcrun notarytool history --keychain-profile skyapp` 能列出历史 = OK。
- 若 `skyapp` 也丢了，重建：
  ```bash
  xcrun notarytool store-credentials skyapp \
    --apple-id <apple-id> --team-id 42M7GZT4B7 --password <app-specific-password>
  ```

### 1.3 `brew unlink rust`（**不做必失败**，见 §5.1）
- 发布前务必：
  ```bash
  brew unlink rust
  ```
- 原因：release 要编 `x86_64-apple-darwin`，而 homebrew 的 rust 无 x86_64 std；不 unlink 会 `error[E0463] can't find crate for core/std`。
- 发布后恢复：`brew link rust`。

### 1.4 工具链
- flutter 3.44.2（`~/.local/flutter`）、go1.25.6、Clash.Meta 子模块在位。代码：`~/Documents/mclash-vpn/FlClash`。

---

## 2. 一条龙发布命令

```bash
cd /Users/dalan/Documents/mclash-vpn/FlClash

# 1) 避雷：让 x86_64 能编（用 rustup 那套）
brew unlink rust

# 2) 一条龙：build → 签名 → 公证(Accepted) → staple → 打包 dmg
MCLASH_NOTARY_PROFILE=skyapp bash tools/mclash_macos_release.sh

# 3) 恢复 rust 链接
brew link rust
```

脚本内部依次做：
1. `flutter build macos --release`。
2. **Developer ID 签名**：对 app + 嵌套 `FlClashCore` + frameworks 逐层签名，启用 **hardened runtime**。
3. 打 zip 提交 **Apple 公证**，`notarytool submit --wait`，等到 **Accepted**。
4. `xcrun stapler staple` 把公证票钉进产物。
5. 打包 **dmg**（并对 dmg 也走公证 + staple）。

> 正常公证几分钟到十几分钟。若长期 `In Progress`，背景与升级策略见旧文档 `docs/zh-CN/mclash-notarization-runbook.md`（含 submission ID、可能原因矩阵、Apple 升级路径）。

---

## 3. 产物位置与校验

产物在 `dist/macos-release/`：
- `Mclash-0.8.93-2026062501-macos.dmg` —— **当前最新，公证 + stapled，可对外分发**。
- `Mclash-0.8.93-2026062501-macos.zip` —— 同版本 zip。
- app 版本号 `0.8.93`（pubspec，build `2026062501`），UI 版本 morewater v1.0.2。
- 旧件 `Mclash-0.8.93-2026052901-macos.dmg` 是 v1.0.1，可用但不是当前最新。

**可外发性校验**（必做，确认是「公证版」而非「adhoc 版」）：
```bash
# 应输出：The validate action worked!
xcrun stapler validate dist/macos-release/Mclash-0.8.93-2026062501-macos.dmg

# Gatekeeper 评估（应为 accepted, source=Notarized Developer ID）
spctl -a -vvv --type open --context context:primary-signature dist/macos-release/Mclash-0.8.93-2026062501-macos.dmg
```

### adhoc vs 公证（别混淆）
| | adhoc 签名版 | 公证版（本手册产出） |
|---|---|---|
| 签名 | adhoc（`-`），无 Developer ID | Developer ID feng yang + hardened runtime |
| 公证 | 无 | Apple Accepted + stapled |
| 用途 | 只能本机 / skymini 内部用 | **可发给任何外人**，双击不被 Gatekeeper 拦 |
| 校验 | `stapler validate` 失败 | `stapler validate` = worked |

> skymini Applications 里目前装的可能是早期 adhoc / debug 版；要不要用本公证版替换它，见 ROADMAP 可选待办。

---

## 4. 六月内部分发

当时通过局域网拷贝至测试设备。现行公开安装包由 AppOps 管理，入口见[产品官网维护说明](../../website/README.md)。

## 5. 常见失败与解法

### 5.1 release build 报 `error[E0463] can't find crate for core/std`（x86_64）
- **根因**：本机两套 rust —— homebrew（`/opt/homebrew/bin`，1.94，**无 x86_64 std**）与 rustup（`~/.cargo`，1.95，有 x86_64）；homebrew 在 PATH 更靠前。release 编 `x86_64-apple-darwin` 时用到 homebrew 那套就缺标准库。
- **解法**：发布前 `brew unlink rust`，发布后 `brew link rust` 恢复。debug build 不受影响（只编本机 arm64）。
- 详见 `dev-notes-lessons.zh-CN.md` §12。

### 5.2 公证报 profile 不可用 / 直接退出
- **根因**：用了脚本默认 profile `mclash-notary`（不存在）。
- **解法**：命令前加 `MCLASH_NOTARY_PROFILE=skyapp`。见 §1.2。

### 5.3 读 `~/Documents` 全报 `Operation not permitted`（TCC）
- **根因**：Claude Code CLI 是独立原生二进制 `/opt/homebrew/bin/claude`（→ `@anthropic-ai/claude-code/bin/claude.exe`，Mach-O），**有自己的 TCC 身份**——授权「终端」无效。
- **解法**：系统设置 → 隐私与安全性 → **完全磁盘访问** 里加 `claude` 这个二进制，**改后完全退出 claude 重启**才生效。
- 详见 `dev-notes-lessons.zh-CN.md` §13。

### 5.4 公证长期 `In Progress`
- 见旧文档 `docs/zh-CN/mclash-notarization-runbook.md`（submission ID、原因矩阵、Apple 升级路径、API Key 旁路、临时下载版策略）。

---

## 6. 发布检查清单（逐项打勾）

- [ ] `security find-identity` 看到 `Developer ID Application: feng yang (42M7GZT4B7)`
- [ ] `xcrun notarytool history --keychain-profile skyapp` 正常（profile = **skyapp**）
- [ ] `brew unlink rust` 已执行
- [ ] `MCLASH_NOTARY_PROFILE=skyapp bash tools/mclash_macos_release.sh` 跑到 Accepted + staple 成功
- [ ] `stapler validate <dmg>` = "The validate action worked!"
- [ ] dmg **不含订阅 url / token**（只 4 个推荐书签，见 PROJECT-HANDOFF §10.4）
- [ ] build 号是 `2026062501`，包含 macOS `authorizeCore` 回读校验修复
- [ ] 分发到三台桌面（本机 / skymini 118 / Rich-Nega 232）
- [ ] `brew link rust` 已恢复

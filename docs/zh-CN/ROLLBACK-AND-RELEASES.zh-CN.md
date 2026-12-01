# Mclash 阶段版本台账与完整可回滚手册

**更新日期**：2026-11-30 · **当前生效版本**：`0.9.2+2026113001`

本文档是 Mclash 全生命周期各阶段版本的**可重放锚点与无损回滚总入口**。任何后续大版本迭代前，均须在此登记新的 Git Tag、内核树哈希与制品摘要。

---

## 1. 阶段性可回滚版本矩阵（Git Tags & Releases）

| 阶段标签 (Git Tag) | 客户端版本 | 提交 SHA | 内核版本 / 提交 / 树哈希 | 验证基线与定位 | 对应本机制品 / 存档 |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **`release/v0.9.2-2026113001`** *(最新完整基线)* | `0.9.2+2026113001` | 当前分支 HEAD | `v1.19.34-mclash.1`<br/>commit `4c3a99e0`<br/>tree `d79d0da4` | **`493/493` 测试全绿** + 完整 L0–L3 渐进式文档体系（PRD / HLD / 架构 / 路线图清理收口） | 同下 `stage/0.9.2-code-2026113001`（纯文档与架构整理提交，二进制代码零变动） |
| **`stage/0.9.2-code-2026113001`** *(0.9.2 封签代码锚点)* | `0.9.2+2026113001` | `955361d` | `v1.19.34-mclash.1`<br/>commit `4c3a99e0`<br/>tree `d79d0da4` | **`493/493` 测试全绿**；根治深度代理 TUN 五重根因（原生 `SCDynamicStore` DNS、APFS ACL、原子切换、防抖门闩）、修复 `172.2*` 绕过与 SQLite WAL | 已安装 `/Applications/Mclash.app`；<br/>`dist/macos-release/Mclash-0.9.2-2026113001-macos.dmg` (`558e3282...`)；<br/>`Mclash-0.9.2-2026113001-macos.zip` (`1d00d30e...`) |
| **`stage/0.9.1-hardened`** *(升核前加固基线)* | `0.9.1+2026100202` | `504e48a` | `v1.19.32-mclash.1`<br/>commit `ee6853e4`<br/>tree `373bbfd9` | **`482/482` 测试全绿**；完成跨配置探测归属权恢复、`Config.realFromJson` 子树容错、macOS `.plist` CLI 运行态锁与 Go provider 更新错误透传 | 可由源码一键重建 |
| **`handoff/0.9.1-2026100202`** *(官网线上已发版基线)* | `0.9.1+2026100202` | `95d4db0` | `v1.19.32-mclash.1`<br/>commit `ee6853e4`<br/>tree `373bbfd9` | 2026-10-02 官网 `mclash.morewater.top` 正式公证发布版本（修复 `GLOBAL` 路由闭环） | `dist/macos-release/Mclash-0.9.1-2026100202-macos-arm64.dmg` (`f900956d...`) |

---

## 2. 四层独立无损回滚预案（按需选用）

> [!IMPORTANT]
> **回滚核心原则**：在 macOS 上，应用本体（`/Applications/Mclash.app`）与用户订阅数据（`~/Library/Application Support/com.follow.mclash`）完全物理分离。回滚应用二进制或代码**不会删除任何用户订阅**。

### 2.1 场景 A：源码与内核子模块回滚（开发态回退）

若下一阶段开发需要临时回到 `0.9.2` 干净起点或 `0.9.1` 旧内核基线，建议使用独立分支检出（不破坏当前分支历史）：

```bash
# 回到 0.9.2 最新完整基线（含 mihomo v1.19.34-mclash.1 与全套文档）
git checkout -B rollback-check release/v0.9.2-2026113001
git submodule update --init --recursive

# 若需回退到升级 v1.19.34 之前的 0.9.1 加固基线（mihomo v1.19.32-mclash.1）
git checkout -B rollback-091 stage/0.9.1-hardened
git submodule update --init --recursive
```

> **子模块离线兜底**：若新环境无本地子模块提交缓存，可随时按照 [core/ENGINE.md](../../core/ENGINE.md) 从官方 `MetaCubeX/mihomo` 标签 `v1.19.34` 依次 `git am tools/engine-patches/0001..0003*.patch`，即可精确还原树哈希 `d79d0da43cafe5e80cad59340714d30a2a196e46`。

### 2.2 场景 B：本机 `/Applications/Mclash.app` 应用二进制回滚

本机 `dist/macos-release/` 同时保留了 `0.9.2` 与 `0.9.1` 正式公证 DMG，30 秒内可原位降级回 `0.9.1`（全程不动 `Clash Verge` 与本地订阅）：

```bash
# 1. 仅停止 Mclash 进程
pkill -9 -x mclash 2>/dev/null || true
pkill -9 -x Mclash 2>/dev/null || true
pkill -9 -x FlClashCore 2>/dev/null || true

# 2. 挂载 0.9.1 公证 DMG 并原位恢复 /Applications/Mclash.app
hdiutil attach dist/macos-release/Mclash-0.9.1-2026100202-macos-arm64.dmg -mountpoint /tmp/mclash-091-mnt -nobrowse -readonly
rm -rf /Applications/Mclash.app
ditto /tmp/mclash-091-mnt/Mclash.app /Applications/Mclash.app
hdiutil detach /tmp/mclash-091-mnt

# 3. 校验签名与版本
codesign --verify --deep --strict /Applications/Mclash.app
defaults read /Applications/Mclash.app/Contents/Info.plist CFBundleShortVersionString
```

### 2.3 场景 C：macOS 特权 Helper 回滚与清理

由于 `MacosCoreHelper.isReady()` 内置 `/usr/bin/cmp -s` 字节比对，应用回退至 `0.9.1` 后首次开启深度代理会自动提示管理员密码并将 `/Library/PrivilegedHelperTools/com.follow.mclash.core` 覆盖回对应版本核心。如需手动彻底清理特权 Helper：

```bash
sudo rm -f /Library/PrivilegedHelperTools/com.follow.mclash.core
```

### 2.4 场景 D：本机用户订阅与偏好快照恢复

升级前已在用户本机建立完整冷备份快照 `~/Library/Application Support/com.follow.mclash.backup-20261129-220008`。仅在极端数据损坏时执行恢复（先退出 Mclash）：

```bash
osascript -e 'quit app "Mclash"' 2>/dev/null || true
rsync -a ~/Library/Application\ Support/com.follow.mclash.backup-20261129-220008/ \
  ~/Library/Application\ Support/com.follow.mclash/
```

---

## 3. 对外公证与官网发布门禁清单（供下次正式外发使用）

当前 `0.9.2+2026113001` 已完成本机 Developer ID 签名与安装验证；当网络环境稳定、准备正式推送到官网 `https://mclash.morewater.top/` 时：
1. 执行完整 Apple 公证与装订：`MCLASH_NOTARY_PROFILE=skyapp bash tools/mclash_macos_release.sh`（确保 `$HOME/.cargo/bin` 在 `PATH` 中位于 `/opt/homebrew/bin` 之前）。
2. 同步 `website/VERSION`（改为 `0.9.2-2026113001`）、`website/release-notes.txt`，并将 `website/*.template.html` 中的内核展示文案更新为 `mihomo 1.19.34`。
3. 执行 `appops release mclash --dry-run` 预演通过后，再运行 `appops submit mclash` 发布并校验远端 DMG SHA-256。

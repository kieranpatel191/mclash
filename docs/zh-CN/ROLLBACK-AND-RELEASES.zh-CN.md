# Mclash 阶段版本台账与完整可回滚手册

**更新日期**：2026-12-08 · **当前生效版本**：`0.9.26+2026120803`（线上发行号 `v0.9.26-2026120803`）

本文档是 Mclash 全生命周期各阶段版本的**可重放锚点与无损回滚总入口**。任何后续大版本迭代前，均须在此登记新的 Git Tag、内核树哈希与制品摘要。

---

## 1. 阶段性可回滚版本矩阵（Git Tags & Releases）

| 阶段标签 (Git Tag / Release) | 客户端版本 | 内核版本 / 提交 / 树哈希 | 验证基线与定位 | 对应制品与 SHA-256 摘要 |
| :--- | :--- | :--- | :--- | :--- |
| **`v0.9.26-2026120803`** *(当前线上正式版)* | `0.9.26+2026120803` | `v1.19.34-mclash.1`<br/>commit `4c3a99e0`<br/>tree `d79d0da4` | **`620/620` 测试全绿**；根治 Wi-Fi 闪断四重假熔断与原家宽 0 秒自动重连（单节点严格锁定 `select` 免 `REJECT` 自锁 + `NetworkConnectivityGuard` TUN 物理在线识别与重绑防抖 + 测速中态 `delay==0` 防红闪 + `[TUN] Auto detect interface` 内核/黑匣子聚合限流）、AnyTLS 防 NAT 假死自愈、GitHub 全系与 DeepSeek Harness 插件源并入美区 AI 专线、订阅 `RULE-SET,ads` 自动纠偏 `REJECT` 与闲置旧订阅静默 | `macos-arm64.dmg` (`785386a8...`)<br/>`macos-x64.dmg` (`2c30f7ca...`)<br/>`macos-arm64.zip` (`fbe3a953...`)<br/>`macos-x64.zip` (`08115cd5...`)<br/>`windows-x64-setup.exe` (`c4993e0d...`)<br/>`windows-x64-portable.zip` (`0b5ee358...`) |
| **`v0.9.25-2026120606`** *(上一稳定锚点)* | `0.9.25+2026120606` | `v1.19.34-mclash.1`<br/>commit `4c3a99e0`<br/>tree `d79d0da4` | **`618/618` 测试全绿**；上线全局右上角零打扰三态微胶囊更新中心（`MorewaterAmbientUpdatePill` + 单版静音跳过 + 悬停一句话亮点）、官网/GitHub 双源 `ETag` 与 `urgency`/`rollout` 灰度协议、macOS 三重 Apple 签名核验 `.app.zip` 免拖 DMG 免密原位一键重启热升级 | `macos-arm64.dmg` (`9b12664a...`)<br/>`macos-x64.dmg` (`1a8f5e31...`)<br/>`macos-arm64.zip` (`044dd4eb...`)<br/>`macos-x64.zip` (`4d63dac4...`)<br/>`windows-x64-setup.exe` (`fbc5e66c...`)<br/>`windows-x64-portable.zip` (`39138fb5...`) |
| **`v0.9.24-2026120605`** *(上一稳定锚点)* | `0.9.24+2026120605` | `v1.19.34-mclash.1`<br/>commit `4c3a99e0`<br/>tree `d79d0da4` | **`614/614` 测试全绿**；焕新 AI 护航 v7 深空流光实时总控台（贝塞尔光子双轨导管 + 环形表盘 + 明文 IP 自动掩码 + 胶囊操控坞）、零泄露零死锁黄金分流 DNS（纯 IP `DoH + DoT :853` 入口双保险 + 国内 UDP/DoH 秒解 + HTTPS 探活）、探测超时与受限区解耦零误杀熔断、macOS `CDHash` `434ms` 免密热升级直连与二次确认自愈看门狗 | `macos-arm64.dmg` (`a418b9e1...`)<br/>`macos-x64.dmg` (`24de98f3...`)<br/>`windows-x64-setup.exe` (`9f2f7b0d...`)<br/>`windows-x64-portable.zip` (`b0ac2856...`) |
| **`v0.9.23-2026120602`** *(上一稳定锚点)* | `0.9.23+2026120602` | `v1.19.34-mclash.1`<br/>commit `4c3a99e0`<br/>tree `d79d0da4` | **`612/612` 测试全绿**；根治长时睡眠唤醒四连环断连（Go IPC 控制面与异步遥测隔离 + `512KB` 缓冲 + `~/Library/Caches/mclash` 防清扫套接字 + 特权二次握手 + `runPreservingIntent` 意图锁 + `ensureRuntimeHealthy` 四维自愈看门狗）、托盘后台 CPU 从 `~60%` 降至 `<1.5%`、新增 `mclash-runtime.jsonl` 脱敏黑匣子 | `macos-arm64.dmg` (`5b3218e5...`)<br/>`macos-x64.dmg` (`7831fcde...`)<br/>`windows-x64-setup.exe` (`700c712d...`)<br/>`windows-x64-portable.zip` (`a6a7ddf0...`) |
| **`v0.9.22-2026120601`** *(上一稳定锚点)* | `0.9.22+2026120601` | `v1.19.34-mclash.1`<br/>commit `4c3a99e0`<br/>tree `d79d0da4` | **`594/594` 测试全绿**；Windows `MclashHelperService` 零单点故障自愈（`sc failure` + `failureflag 1` + 免 UAC 静默重连）、内核态 WFP 防直连守卫（`Mclash AI Fail-Closed Guard`）及 GitHub Issues `#2` / `#3` / `#4` 安全修复 | `macos-arm64.dmg` (`4f12c338...`)<br/>`macos-x64.dmg` (`fbb4a9d2...`)<br/>`windows-x64-setup.exe` (`cdd0fade...`)<br/>`windows-x64-portable.zip` (`c78a89f3...`) |
| **`v0.9.21-2026120406`** *(上一稳定锚点)* | `0.9.21+2026120406` | `v1.19.34-mclash.1`<br/>commit `4c3a99e0`<br/>tree `d79d0da4` | **`588/588` 测试全绿**；Windows TUN 默认升级 `gvisor` + 三层入出站防火墙放行、Antigravity / Codex / Claude / Cursor 全域名收口、单家宽默认防漂移锁死、一键熔断防抖重构、跨版本覆盖升级无损自愈引擎（`UpgradeSelfHeal`）与通俗代理诊断术语更新 | `macos-arm64.dmg` (`3117e62a...`)<br/>`macos-x64.dmg` (`a38eb14e...`)<br/>`windows-x64-setup.exe` (`23cb63e8...`)<br/>`windows-x64-portable.zip` (`eea6869a...`) |
| **`v0.9.20-2026120404`** *(上一稳定锚点)* | `0.9.20+2026120404` | `v1.19.34-mclash.1`<br/>commit `4c3a99e0`<br/>tree `d79d0da4` | **`579/579` 测试全绿**；根治国内分流海外 DoH 死锁与双栈 IPv6 直连（淘宝/小红书/B 站/微信/Stype 满速直连）、合入 PR `#1` 修复 `:7890` 漂移、修复 Codex 机场跨国误熔断与 `.openai.org`/嵌套沙盒、新增免二次密码自动时区锁与多国秒切及 Claude 隐私闭环 | `macos-arm64.dmg` (`2966e432...`)<br/>`macos-x64.dmg` (`71783d1c...`)<br/>`windows-x64-setup.exe` (`2761644d...`)<br/>`windows-x64-portable.zip` (`452b3a7b...`) |
| **`v0.9.19-2026120403`** *(上一稳定锚点)* | `0.9.19+2026120403` | `v1.19.34-mclash.1`<br/>commit `4c3a99e0`<br/>tree `d79d0da4` | **`575/575` 测试全绿**；根治 Seatbelt `/private/var/run/mDNSResponder` 熔断死循环、修复 `strictFailClosed=false` 下 Mihomo `empty-fallback` 策略组拒绝及冷启动首次 TUN 提权回滚 | `macos-arm64.dmg` (`72c05e84...`)<br/>`macos-x64.dmg` (`f98a8c48...`)<br/>`windows-x64-setup.exe` (`de5d9d98...`)<br/>`windows-x64-portable.zip` (`404494dc...`) |
| **`v0.9.18-2026120402`** *(上一稳定锚点)* | `0.9.18+2026120402` | `v1.19.34-mclash.1`<br/>commit `4c3a99e0`<br/>tree `d79d0da4` | **`573/573` 测试全绿**；应用内双阶段 SHA-256 更新中心、零依赖 `mclash-agent` CLI 与官网 57 秒有声首屏升级 | `macos-arm64.dmg` (`5cfebd3e...`)<br/>`macos-x64.dmg` (`1b2b71ed...`)<br/>`windows-x64-setup.exe` (`d4c1847e...`)<br/>`windows-x64-portable.zip` (`3a6c654a...`) |
| **`v0.9.17-2026120401`** | `0.9.17+2026120401` | `v1.19.34-mclash.1`<br/>commit `4c3a99e0`<br/>tree `d79d0da4` | **`570/570` 测试全绿**；全栈 TLS/SSRF/NTFS 重解析点与特权入站安全加固、全入口原子 TUN 切换回滚、AI 护航重入锁与 SQLite 批量索引提速 | `macos-arm64.dmg` (`dbd2abfc...`)<br/>`macos-x64.dmg` (`8f24a413...`)<br/>`windows-x64-setup.exe` (`472976a6...`)<br/>`windows-x64-portable.zip` (`86304899...`) |
| **`v0.9.16-2026120302`** *(上一稳定锚点)* | `0.9.16+2026120302` | `v1.19.34-mclash.1`<br/>commit `4c3a99e0`<br/>tree `d79d0da4` | **`566/566` 测试全绿**；开启 AI 护航自动联动深度代理（TUN）双向同步、跨电脑首次导入订阅零越界修复（根除 `escapes data root`）与 `ULMO` 高密 DMG 封装 | `macos-arm64.dmg` (`1bf5827d...`)<br/>`macos-x64.dmg` (`e16c6c6d...`)<br/>`windows-x64-setup.exe` (`9acecf88...`)<br/>`windows-x64-portable.zip` (`6f0ded43...`) |
| **`v0.9.15-2026120301`** | `0.9.15+2026120301` | `v1.19.34-mclash.1`<br/>commit `4c3a99e0`<br/>tree `d79d0da4` | **`563/563` 测试全绿**；AI 护航四大正交板块、独享家宽两跳中转、三师协同双栈防漏加固与 AI Agent 接入文档体系 | `macos-arm64.dmg` (`6a2afb0b...`)<br/>`macos-x64.dmg` (`cefabffb...`)<br/>`windows-x64-setup.exe` (`30c7fa07...`)<br/>`windows-x64-portable.zip` (`f6adb073...`) |
| **`v0.9.7-2026120102`** | `0.9.7+2026120102` | `v1.19.34-mclash.1`<br/>commit `4c3a99e0`<br/>tree `d79d0da4` | **`538/538` 测试全绿**；四维独立 Swarm 零包袱安全/并发/AI 护航/跨端精修收口，双平台四包公证上线 `mclash.morewater.top` | `macos-arm64.dmg` (`050e6942...`)<br/>`macos-x64.dmg` (`7c161551...`)<br/>`windows-x64-setup.exe` (`8f78f4e3...`)<br/>`windows-x64-portable.zip` (`9e12e5e9...`) |
| **`v0.9.6-2026120101`** *(双平台首版基线)* | `0.9.6+2026120101` | `v1.19.34-mclash.1`<br/>commit `4c3a99e0`<br/>tree `d79d0da4` | 跨机 Intel TUN 双向握手加固、服务状态日志中心上线、Windows `x64` 首次双包同发 | `macos-arm64.dmg` (`39fa1a0e...`)<br/>`macos-x64.dmg` (`3f38b99e...`) |
| **`stage/ai-shield-full-workbench-v094`** | `0.9.4+2026113003` | `v1.19.34-mclash.1`<br/>commit `4c3a99e0`<br/>tree `d79d0da4` | AI 护航 6 页签工作台、3D 路由拓扑、双通道示波器与 `:7890` 并存模式闭环 | 可由对应 Tag 重建 |
| **`release/v0.9.2-2026113001`** | `0.9.2+2026113001` | `v1.19.34-mclash.1`<br/>commit `4c3a99e0`<br/>tree `d79d0da4` | **`493/493` 测试全绿**；深度代理 TUN 五重根因根治与 L0–L3 文档体系建立 | `Mclash-0.9.2-2026113001-macos.dmg` (`558e3282...`) |
| **`handoff/0.9.1-2026100202`** | `0.9.1+2026100202` | `v1.19.32-mclash.1`<br/>commit `ee6853e4`<br/>tree `373bbfd9` | 2026-10-02 官网首次公证发布（`GLOBAL` 全局路由闭环） | `Mclash-0.9.1-2026100202-macos-arm64.dmg` (`f900956d...`) |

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

## 3. 双平台公证与官网标准发布门禁（SOP）

每次迭代升级版本并推送至 `https://mclash.morewater.top/` 时按以下标准流水线执行：
1. 同步更新 `pubspec.yaml`、`website/VERSION` 与 `website/release-notes.txt`，提交至 Git 并确保 `git status --porcelain` 为空。
2. 并行执行 Windows `x64` 云端封装（`mdev build windows-x64` -> `python3 tools/mclash_windows_release.py stage`）与 macOS 双架构公证装订（`bash tools/mclash_macos_release.sh --arch dual` -> `appops release mclash --local-only --skip-build`）。
3. 执行 `appops website mclash` 原子切换官网，并流式拉取线上全部 4 个安装包逐字节核对 SHA-256 与公证状态。

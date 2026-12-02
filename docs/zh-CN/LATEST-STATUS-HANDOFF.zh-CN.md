# Mclash 当前状态与交接卡 · 2026-12-02

当前工作区、GitHub 仓库 `main` 分支与线上官网 `https://mclash.morewater.top/` 已统一发布至 **`0.9.7+2026120102`**（线上发行号与 Release 标签 `v0.9.7-2026120102`）。全仓文档导航见 [文档中心](README.md)，产品规范见 [PRD](PRD.zh-CN.md)，系统设计见 [HLD](HLD.zh-CN.md)，回滚操作见 [阶段台账与回滚手册](ROLLBACK-AND-RELEASES.zh-CN.md)。

## 1. 版本与内核权威核对表

| 项目 | 当前权威值（`0.9.7+2026120102` 双平台公证上线版） |
| :--- | :--- |
| **客户端版本** | `pubspec.yaml`：`0.9.7+2026120102` · `website/VERSION`：`0.9.7-2026120102` |
| **代理内核基线** | `mihomo v1.19.34-mclash.1`（提交 `4c3a99e03c0fb4eaa76998290aab8a07a826c349`，树哈希 `d79d0da43cafe5e80cad59340714d30a2a196e46`，`sing-tun v0.4.29`） |
| **发布渠道与官网** | `https://mclash.morewater.top/`（AppOps 操作单 `20261202-011259-76763ca3`） + GitHub Release `v0.9.7-2026120102` |
| **自动化验证矩阵** | Flutter 根工程 `528` 项 + `plugins/proxy` `10` 项（合计 **`538 / 538`**）全绿；Go `darwin/arm64`、`darwin/amd64` 与 Windows 11 NTFS 真核单测全绿；Rust `helper` 与 `rust_api` 单测全绿 |

## 2. 四端正式制品与 SHA-256 摘要

| 平台规格 | 文件名 | 精确字节数 | SHA-256 | 签名 / 公证 / 门禁状态 |
| :--- | :--- | :--- | :--- | :--- |
| **macOS 13+ · Apple Silicon (`arm64`)** | `Mclash-0.9.7-2026120102-macos-arm64.dmg` | `66,286,482` | `050e694258e07cdaa8021ccaacf1828a1a16b66905d66d37a8df994de9742868` | Developer ID (`42M7GZT4B7`) + Apple Notary 钉票 + `spctl` 通过 |
| **macOS 13+ · Intel (`x86_64`)** | `Mclash-0.9.7-2026120102-macos-x64.dmg` | `70,221,835` | `7c1615512c9b947cbce8c16aeda8bcc5fb3b000753070c0abdd38f577c43b435` | Developer ID (`42M7GZT4B7`) + Apple Notary 钉票 + `spctl` 通过 |
| **Windows 10/11 · 安装版 (`x64`)** | `Mclash-0.9.7-2026120102-windows-x64-setup.exe` | `42,248,607` | `8f78f4e3b1763d71a2ddaf79ab5289ca1881e6f6972d30b2536cea99a0e9dc07` | CI Run `46834275228` PE 子系统门禁 + Core SHA-256 哈希锁通过 |
| **Windows 10/11 · 便携版 (`x64 ZIP`)** | `Mclash-0.9.7-2026120102-windows-x64-portable.zip` | `66,988,945` | `9e12e5e96ff19c9830b9c50b54b7dc9fec89f4d59777a60449484d1b83df6276` | CI Run `46834275228` 全组件与 Wintun 完整性校验通过 |

## 3. `0.9.2 → 0.9.7` 已闭环关键能力里程碑

1. **AI 护航六维工作台与 `:27890` Fail-Closed 专口（`0.9.3`–`0.9.7`）**：落地独立禁 UDP `:27890` 专口、6 大 AI 域同出口核验、3D 空间拓扑与双通道示波器、主端口 `:7890` 冲突零打扰并存模式、全局/直连预编译硬锁防死锁、叶子节点白名单与 `#Mclash-AI-Ingress&h3=false` 加密 DoH 解析隔离。
2. **跨机深度代理（TUN）鉴权与服务诊断中心（`0.9.5`–`0.9.7`）**：根治 Intel Mac / OpenCore 环境特权鉴权兼容与握手竞态，落地 XNU `LOCAL_PEERTOKEN` (`audit_token_t`) + `p_idversion` 前后双检，新增「服务运行状态与问题日志」一键对抗级脱敏 `.log` 导出，单架构 `ditto --arch` 瘦身减重约 `15 MB`。
3. **Windows `x64` 架构级独立封装与多端零冲突共存（`0.9.6`–`0.9.7`）**：落地专属 `%APPDATA%\com.follow\mclash`、`MclashHelperService`（`:47895` 256 位 SDDL 密钥 + 同目录验真 + `KillOnCloseJob`）、`SECURITY_ANONYMOUS` 命名管道、NTFS Junction 拦截及卸载清理 WinInet `DefaultConnectionSettings`。

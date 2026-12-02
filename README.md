<div align="center">
  <img src="website/assets/mclash-icon.png" alt="Mclash Logo" width="88" height="88" />
  <h1>Mclash</h1>
  <p><strong>深渊静谧 · 极简双平台智能连接与 AI 护航工作台</strong></p>
  <p>
    <a href="https://mclash.morewater.top/">官方网站 (mclash.morewater.top)</a> ·
    <a href="https://github.com/kieranpatel191/mclash/releases/tag/v0.9.7-2026120102">最新发行版 v0.9.7</a> ·
    <a href="docs/zh-CN/README.md">L0–L3 工程文档中心</a> ·
    <a href="docs/zh-CN/ARCHITECTURE.zh-CN.md">系统架构速查</a> ·
    <a href="AGENTS.md">开发者与 Agent 规范</a>
  </p>
</div>

---

## 项目概览

**Mclash** 是面向 macOS（Apple Silicon / Intel）与 Windows 10/11（x64）打造的专业级桌面网络代理与 **AI 纯净专线护航客户端**。项目基于定制加固版 **`mihomo v1.19.34-mclash.1`** 内核（`sing-tun v0.4.29`）与 Flutter / Rust FFI 跨平台架构构建，围绕「开箱即用的极简驾驶舱、零泄漏的 AI 专口隔离、跨机可验证的系统级 TUN 接管、以及零冲突多端共存」四大核心目标深度演进。

- **当前正式版本**：`v0.9.7+2026120102`（线上发行号 `0.9.7-2026120102`）
- **内核基线**：`mihomo v1.19.34-mclash.1`（树哈希 `d79d0da43cafe5e80cad59340714d30a2a196e46`）
- **自动化验证基线**：Flutter 根工程 + 插件测试 **`538 / 538` 全绿** · Go 内核双架构 & Windows 11 NTFS 真核单测全绿 · Rust 守护服务与 IPC 单测全绿

<p align="center">
  <img src="website/assets/media/showcase-cockpit.jpg" alt="Mclash 极简连接驾驶舱" width="92%" />
</p>

<p align="center">
  <img src="website/assets/media/showcase-ai-shield.jpg" alt="Mclash AI 护航六维工作台" width="45.5%" />
  <img src="website/assets/media/showcase-blueprint.jpg" alt="Mclash 三层安全防线与架构拆解" width="45.5%" />
</p>

---

## 核心架构与产品特性

### 1. 三态同构连接驾驶舱（零真实 IP 暴露）
- **日常代理**：免管理员授权一键接管浏览器与常规办公应用，开箱即连。
- **深度代理（TUN 虚拟网卡）**：全机接管终端 CLI、桌面 IDE 与原生套接字流量。从「日常代理」切向「深度代理」采用**原子无断流切换**：保持系统代理有效直至特权内核与 `utun` / `Wintun` 网卡真正就绪（`realTunEnable == true`）后再平滑移交；若用户取消授权或环境异常，**0 秒无损回退日常代理**，绝不断网。
- **自定义专业模式**：一键无缝进入完整策略组、规则覆写、连接追踪与内核调优视图。
- **隐私红线**：新手首屏与 AI 护航界面全程**零明文真实公网 IP 展示与留存**。

### 2. AI 护航独立安全专口（`:27890` Fail-Closed 熔断体系）
专为 ChatGPT、Claude、Cursor、Antigravity 等高频 AI 工具设计的独立防封与纯净出口体系：
- **独立禁 UDP 监听专口（`127.0.0.1:27890`）**：强制阻断 UDP/QUIC `443` 旁路穿透，锁定单一纯净海外叶子节点（严格剔除嵌套 `proxy-groups` 子组防绕过）。
- **零直连回落熔断（Fail-Closed）**：当锁定节点缺失、离线或未达纯净度门槛时，策略组末端与空回退硬编码为 `REJECT`，绝不向 `DIRECT` 或日常节点漏出任何一包请求；即使切至「全局/直连」模式，也会在切换前预编译硬锁 `proxy: Mclash-AI-Ingress`。
- **加密 DoH 域名隔离与四层遥测静默**：AI 核心域名强制走 `#Mclash-AI-Ingress&h3=false` 加密 DoH 解析并自动移出 `fake-ip-filter`；按进程精准拦截客户端遥测上报。
- **12 项全链路纯净度体检与零打扰并存**：并发核验 6 大 AI 域出口一致性与住宅/机房/风险属性；当本机 `:7890` 已被 Clash Verge 等软件占用时，可一键启用瞬态端口避让并存模式，独立守护 `:27890`。

### 3. 双平台系统级特权隔离与密码学验真
- **macOS（Apple Silicon `arm64` & Intel `x86_64`）**：
  - 绝不修改已签名的 `/Applications/Mclash.app` 包体，首次开启深度代理时安装版本匹配的独立特权内核 `/Library/PrivilegedHelperTools/com.follow.mclash.core`。
  - 基于 XNU 内核 `LOCAL_PEERTOKEN`（32 字节 `audit_token_t`）+ `PROC_PIDUNIQIDENTIFIERINFO`（`p_idversion` 前后双检防 `execve` PID 复用竞态）+ `PROC_FLAG_TRACED` 调试拦截 + `--deep --strict` 整包签名校验 + `os.OpenRoot` 目录沙箱 + APFS 继承 ACL；DNS 采用 `sing-tun` 原生 `SCDynamicStore`（进程退出由 `configd` 自动回收，绝不污染 `networksetup`）。
- **Windows 10/11（64 位 `x64`）**：
  - 独立命名空间与沙盒目录（`Mclash.exe`、`%APPDATA%\com.follow\mclash`、独立 Inno Setup `AppId`、专属命名管道 `\\.\pipe\MclashCore_<CSPRNG>`），不抢占已安装的 `clash://` 协议，卸载/升级自动清理 WinInet `DefaultConnectionSettings`，与 Clash Verge / 原版 FlClash **100% 零冲突同机共存**。
  - 独立特权服务 `MclashHelperService`（`127.0.0.1:47895`）：内置编译期 Core SHA-256 哈希锁、启动期 `BCryptGenRandom` 256 位 SDDL 受控密钥（`X-Mclash-Helper-Auth`）、`GetNamedPipeServerProcessId` 同目录进程验真、NTFS Junction 逐级拦截与 `KillOnCloseJob` 防孤儿进程。

### 4. 服务运行状态与对抗级脱敏日志导出
内置「服务运行状态与问题日志」面板（首屏右上角胶囊 / 工具页直达），实时采集内核、特权守护服务、虚拟网卡与动态 DNS 快照；一键导出 `.log` 时自动脱敏订阅域名、本地 subconverter 参数、全协议节点 URI、密钥 Token、RFC 5952 压缩 IPv6 与多盘符系统用户名。

---

## 官方发行包与校验值（`v0.9.7-2026120102`）

最新公证与签名发行包同步托管于 **[mclash.morewater.top](https://mclash.morewater.top/)** 与本仓库 **[GitHub Releases](https://github.com/kieranpatel191/mclash/releases/tag/v0.9.7-2026120102)**：

| 平台规格 | 安装包文件名 | 体积 | SHA-256 校验值 |
| :--- | :--- | :--- | :--- |
| **macOS 13+ · Apple Silicon (M1–M4)** | `Mclash-0.9.7-2026120102-macos-arm64.dmg` | `63.2 MB` | `050e694258e07cdaa8021ccaacf1828a1a16b66905d66d37a8df994de9742868` |
| **macOS 13+ · Intel (x86_64)** | `Mclash-0.9.7-2026120102-macos-x64.dmg` | `67.0 MB` | `7c1615512c9b947cbce8c16aeda8bcc5fb3b000753070c0abdd38f577c43b435` |
| **Windows 10/11 · 64 位安装版 (x64)** | `Mclash-0.9.7-2026120102-windows-x64-setup.exe` | `40.3 MB` | `8f78f4e3b1763d71a2ddaf79ab5289ca1881e6f6972d30b2536cea99a0e9dc07` |
| **Windows 10/11 · 免安装便携版 (x64 ZIP)** | `Mclash-0.9.7-2026120102-windows-x64-portable.zip` | `63.9 MB` | `9e12e5e96ff19c9830b9c50b54b7dc9fec89f4d59777a60449484d1b83df6276` |

---

## 仓库核心目录结构

```text
├── lib/
│   ├── custom/
│   │   ├── beginner_home.dart            # Mclash 极简连接台、选线器与模式切换控制
│   │   ├── beginner_home_cockpit.dart    # Morewater 深渊静谧驾驶舱视觉组件
│   │   ├── service_diagnostics.dart      # 服务运行状态巡检与一键脱敏 .log 导出
│   │   ├── smart_proxy/                  # 同国家智能评分、测速规划与跨订阅容灾
│   │   └── ai_shield/                    # AI 护航 6 页签工作台、:27890 编译器与体检引擎
│   ├── core/                             # 跨平台内核生命周期与双向握手控制器
│   └── providers/                        # Riverpod 状态机、TUN 原子切换与回滚编排
├── core/                                 # Go 桌面核心桥接、XNU/Win32 对端鉴权与沙箱边界
│   └── ENGINE.md                         # mihomo v1.19.34-mclash.1 三补丁重建规范
├── services/helper/                      # Windows MclashHelperService (Rust 特权守护服务)
├── plugins/                              # 本地插件集 (proxy / rust_api / window_ext / tray_manager)
├── tools/                                # macOS 双架构公证脚本、Windows 验真归档与配置 CLI
├── website/                              # mclash.morewater.top 官网模板与 AppOps 发布脚本
└── docs/zh-CN/                           # L0–L3 四层渐进式架构、PRD、HLD 与回滚台账
```

---

## 本地构建与验证速查

> **工具链基线**：Flutter `3.44.2` · Dart `3.12.2` · Go `1.25+` · Rust `1.85+`。首次拉取代码后请按 [core/ENGINE.md](core/ENGINE.md) 还原 `core/Clash.Meta` 子模块与三枚 Mclash 内核补丁（预期树哈希 `d79d0da43cafe5e80cad59340714d30a2a196e46`）。

```bash
# 1. 获取依赖并执行静态分析与全量自动化测试（538 项）
flutter pub get
flutter analyze --no-fatal-infos
flutter test
flutter test plugins/proxy/test/proxy_test.dart

# 2. Go 内核安全与并发单测（macOS Desktop 模式需关闭 CGO）
(cd core && CGO_ENABLED=0 go test -v .)

# 3. Rust IPC 与 Windows 特权守护服务单测
(cd plugins/rust_api/rust && cargo test)
(cd services/helper && TOKEN=dev cargo test)

# 4. macOS 双架构签名、Apple 公证与 DMG 封装
bash tools/mclash_macos_release.sh --arch dual

# 5. Windows x64 云端封装（GitHub Actions -> dist/windows-x64）与验真归档
mdev build windows-x64
python3 tools/mclash_windows_release.py stage
```

---

## 工程文档导航（L0 → L3）

- **[L0 文档中心总览](docs/zh-CN/README.md)** — 30 秒按角色定位全部规范文档
- **[当前状态与交接卡](docs/zh-CN/LATEST-STATUS-HANDOFF.zh-CN.md)** — `v0.9.7+2026120102` 权威哈希、制品与验收矩阵
- **[阶段台账与无损回滚手册](docs/zh-CN/ROLLBACK-AND-RELEASES.zh-CN.md)** — 历次发布锚点与源码/应用/Helper 四层回滚指令
- **[产品需求规范 (PRD)](docs/zh-CN/PRD.zh-CN.md)** & **[系统高层设计 (HLD)](docs/zh-CN/HLD.zh-CN.md)** — 核心业务规则与并发安全设计

---

## 致谢与许可

Mclash 底层代理引擎基于 [MetaCubeX/mihomo](https://github.com/MetaCubeX/mihomo) 深度定制加固，客户端工程底座源自 [FlClash](https://github.com/chen08209/FlClash)，遵循 [GPL-3.0 License](LICENSE) 协议。

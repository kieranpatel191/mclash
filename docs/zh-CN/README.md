# Mclash 项目文档中心（渐进式披露导航）

**当前权威基线**：客户端 **`0.9.26+2026120803`**（`com.follow.mclash`，线上发行号 `0.9.26-2026120803`） · 内核 **`mihomo v1.19.34-mclash.1`**（`sing-tun v0.4.29`，树哈希 `d79d0da4`） · 数据库 **`schemaVersion = 3`（SQLite WAL + `idx_probe_created_at`）** · 全量测试 **`620 / 620` 通过** · 官网 **https://mclash.morewater.top/**（macOS `arm64`/`x64` DMG 与热升级 ZIP + Windows `x64` 安装版/便携版六包同发）

本目录采用 **L0 → L3 四层渐进式披露（Progressive Disclosure）** 组织：无论是人类工程师还是 AI Coding Agent，请先在 **30 秒内按任务定位对应层级文档**，避免在历史迭代记录中迷失或读到过期假设。

```mermaid
flowchart TD
  L0["L0 快速入口 (30s 定位)<br/>AGENTS.md · LATEST-STATUS-HANDOFF · ROLLBACK"] --> L1["L1 核心权威规范 (单一事实源 SSOT)<br/>PRD · HLD · ARCHITECTURE · ROADMAP"]
  L1 --> L2["L2 专项领域与实操手册 (按需深挖)<br/>ENGINE · UPSTREAM · UI 设计系统 · Agent CLI · 避雷库"]
  L2 --> L3["L3 里程碑证据与历史归档 (只读溯源)<br/>0.9.2 / 0.9.1 / 0.9.0 验收档案 · archive/"]
```

---

## L0 · 30 秒快速接手入口（从这里开始）

| 你的目标 | 直接阅读 | 核心内容 |
| :--- | :--- | :--- |
| **AI Agent / 开发者首次进仓** | [AGENTS.md](../../AGENTS.md) · [AGENT-INTEGRATION-GUIDE.zh-CN.md](AGENT-INTEGRATION-GUIDE.zh-CN.md) | 构建测试命令、二开红线、AI Agent 接入 `:27890` 数据面与控制面 CLI 全指南 |
| **核对当前最新状态与交付物** | [LATEST-STATUS-HANDOFF.zh-CN.md](LATEST-STATUS-HANDOFF.zh-CN.md) | 当前版本、Git/内核哈希、签名产物摘要、本机验证范围 |
| **需要回滚代码 / 应用 / 订阅** | [ROLLBACK-AND-RELEASES.zh-CN.md](ROLLBACK-AND-RELEASES.zh-CN.md) | 全部阶段性 Git Tag、DMG 制品台账与一键无损回滚指令 |
| **在新机器拉起编译与发布** | [PROJECT-HANDOFF.zh-CN.md](PROJECT-HANDOFF.zh-CN.md) | 工具链配置、子模块还原、真实内核回归与 AppOps 发版步骤 |

---

## L1 · 核心权威规范（Single Source of Truth）

> **冲突裁决原则**：任何早期历史文档若与本层文档不一致，**一律以 L1 权威规范与当前代码测试为准**。每次大版本迭代必须同步更新 L1。

| 文档 | 角色定位 | 覆盖边界 |
| :--- | :--- | :--- |
| **[PRD.zh-CN.md](PRD.zh-CN.md)** | **产品需求规范（PRD）** | 产品定位、三大模式（日常/深度/自定义）、单节点锁死 vs 同国护航、跨订阅同国故障转移、三类场景专线（AI/流媒体/国内直连）、全局路由与隐私安全铁律 |
| **[HLD.zh-CN.md](HLD.zh-CN.md)** · **[LAYERED-ARCHITECTURE-DESIGN.zh-CN.md](LAYERED-ARCHITECTURE-DESIGN.zh-CN.md)** | **系统高层与分层架构设计（HLD）** | 跨平台进程与 Rust IPC 架构、macOS 特权 Helper + Windows `MclashHelperService` 安全边界、AI 护航四支柱编译器、`sing-tun` 原生 DNS、并发状态机与原子回滚时序 |
| **[ARCHITECTURE.zh-CN.md](ARCHITECTURE.zh-CN.md)** | **源码地图与数据流速查** | 从点击到网络请求的端到端源码文件索引、存储落点与修改区域对应测试 |
| **[PROJECT_PROGRESS_ROADMAP.zh-CN.md](../../PROJECT_PROGRESS_ROADMAP.zh-CN.md)** | **全周期进度与演进路线图** | `v1.0 → 0.9.0 → 0.9.1 → 0.9.2` 已闭环能力矩阵、模块完成度与下一阶段大版本待办（P1–P3） |

---

## L2 · 专项领域设计、工具与避雷手册（按需查阅）

| 领域 | 文档 | 何时查阅 |
| :--- | :--- | :--- |
| **内核补丁与特权边界** | [core/ENGINE.md](../../core/ENGINE.md) | 升级或重建 `core/Clash.Meta` 子模块、核对 3 个可重放补丁或排查 macOS Helper 鉴权 |
| **上游无损吸收规范** | [UPSTREAM-UPGRADE-STRATEGY.zh-CN.md](UPSTREAM-UPGRADE-STRATEGY.zh-CN.md) | 从上游 `chen08209/FlClash` 或 `MetaCubeX/mihomo` 同步新特性/安全修复、规避 `prism_ui` 与 `schema 26` 硬断层 |
| **视觉与交互设计系统** | [morewater-ui-design-system.zh-CN.md](morewater-ui-design-system.zh-CN.md) | 修改新手首页 UI、深海三层色板、Hero 水线动效、水位线场景卡片与性能约束 |
| **Agent 接入与本地配置 CLI** | [AGENT-INTEGRATION-GUIDE.zh-CN.md](AGENT-INTEGRATION-GUIDE.zh-CN.md) · [mclash-agent-control-guide.md](mclash-agent-control-guide.md) · [tools/README.zh-CN.md](../../tools/README.zh-CN.md) | 把 Claude Code / Codex / Cursor / SDK 接入 `:27890` 专口、配置独享静态家宽两跳中转，或通过 `mclash_agent_config.dart` / `mclash-ctl` 安全编排配置 |
| **官网模板与发布系统** | [website/README.md](../../website/README.md) · [website/DESIGN.md](../../website/DESIGN.md) | 维护 `mclash.morewater.top` 静态下载页、校验清单与 AppOps 发布流水线 |
| **实战踩坑与避雷库** | [dev-notes-lessons.zh-CN.md](dev-notes-lessons.zh-CN.md) | 排查 Bundle 隔离、无限高布局崩溃、Rust 双工具链冲突、原生 TUN DNS 与单机隔离测试红线 |

---

## L3 · 里程碑验收档案与历史归档（只读溯源）

- **当前代际里程碑档案（`0.9.x` 系列）**：
  - [upgrade-20261130-v092/README.md](upgrade-20261130-v092/README.md) — **`0.9.2+2026113001`**：深度代理（TUN）五重根因根治、内核升至 `mihomo v1.19.34-mclash.1`、APFS ACL、`172.2*` 绕过修复、SQLite WAL 与 493 项测试验收。
  - [global-mode-20261002/README.md](global-mode-20261002/README.md) — **`0.9.1+2026100202`**：内置 `GLOBAL` 全局出口闭环、真实内核回环测试与 AppOps 官网首次正式发版。
  - [upgrade-20261001/README.md](upgrade-20261001/README.md) — **`0.9.0`**：脱离包内 `setuid`、建立 `/Library/PrivilegedHelperTools/com.follow.mclash.core` XNU 父进程签名校验与工程化基线。
- **早期历史草稿归档**：
  - [archive/README.md](archive/README.md) — 收纳 2026 年 6–7 月 `0.8.93`（morewater `v1.0.x`）早期路线图、旧版公证手记、AI 专线初稿与 10 月初审查底稿，仅供设计溯源，不再作为现行实现依据。

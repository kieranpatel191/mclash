# Mclash 历史归档区说明（L3 · 只读溯源）

> [!WARNING]
> **效力声明**：本目录下的所有文档均为历史阶段过程稿、早期设计推导或审查底稿，**不再代表当前版本的代码行为或操作规程**。当归档内容与现行实现冲突时（例如早期草稿曾提及“跨国兜底”、包内 `setuid`、`gaming` 场景或旧路径 `/Users/dalan`），**一律以 [L1 产品需求 PRD](../PRD.zh-CN.md)、[L1 系统高层设计 HLD](../HLD.zh-CN.md) 及 [AGENTS.md](../../../AGENTS.md) 为准。**

## 目录结构

### 1. `2026-06-v1/` —— 早期 `0.8.93`（Morewater `v1.0.x`）阶段档案
记录 2026 年 6–7 月首次在 FlClash `v0.8.93` 基础上构建新手首页、深海 UI、AI 专线初版与首轮公证的过程：
- `PRD_STABILITY_SMART_SELECTION.zh-CN.md`：智能择优机制初版补充方案（已被 `../PRD.zh-CN.md` 取代）。
- `ai-lane-design.zh-CN.md`：场景分流初版推导记录（含已废弃的 `gaming` 与泛娱乐规则集推导）。
- `ROADMAP.zh-CN.md`、`beginner-home-upgrade-plan.md`、`design-copy-archive.zh-CN.md`：6 月界面迭代与文案草稿。
- `release-runbook.zh-CN.md`、`release-final-check-2026-06-14.md`、`mclash-notarization-runbook.md`、`macos-website-distribution-guide.md`：6 月旧路径与包内 `setuid` 时期的发布公证手记（已被独立特权 Helper 与 AppOps 流水线取代）。
- `agent-control-guide.zh-CN.md`：针对历史远程测试机 `skymini` 的早期运维规程。

### 2. `2026-10-reviews/` —— `0.9.0` 升级前夕代码与上游审查底稿
- `MATT-CODE-REVIEW-20261001.zh-CN.md`：2026-10-01 全量代码审查报告（促成了 `0.9.0` 独立特权 Helper 与异步控制重构）。
- `UPSTREAM-AUDIT-20261001.zh-CN.md`：2026-10-01 对上游 `v1.19.32` 阶段的差异评估（最新 `v0.9.5 / v1.19.34` 评估见 `../UPSTREAM-UPGRADE-STRATEGY.zh-CN.md`）。

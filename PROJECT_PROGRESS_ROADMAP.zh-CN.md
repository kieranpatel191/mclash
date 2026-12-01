# Mclash 项目全周期进度与下一阶段演进路线图

**更新日期**：2026-11-30  
**当前基线版本**：`0.9.2+2026113001`（标签 `release/v0.9.2-2026113001`）  
**内核引擎基线**：`mihomo v1.19.34-mclash.1`（树 `d79d0da43cafe5e80cad59340714d30a2a196e46`）  
**自动化测试水位**：**`493 / 493` 全部通过**（根包 483 项含真实内核验收 + `plugins/proxy` 10 项 + Go 核心单测）

> **文档导航**：需求定义见 [PRD](docs/zh-CN/PRD.zh-CN.md)，架构设计见 [HLD](docs/zh-CN/HLD.zh-CN.md)，版本回滚见 [阶段台账与回滚手册](docs/zh-CN/ROLLBACK-AND-RELEASES.zh-CN.md)，完整索引见 [文档中心](docs/zh-CN/README.md)。

---

## 1. 核心模块成熟度总览

| 核心域 | 当前完成度 | 状态定性 | 关键工程基线 |
| :--- | :---: | :---: | :--- |
| **新手首页与三模式体系** | **99%** | 生产就绪 | Morewater 深海视觉、日常/深度/自定义平级切换、深度代理延迟关系统代理与失败原子回滚 |
| **macOS 深度代理（TUN）与特权安全** | **96%** | 架构闭环（待多网实机长测） | 独立签名 `/Library/PrivilegedHelperTools/com.follow.mclash.core` + XNU 父进程鉴权 + `sing-tun` 原生 `SCDynamicStore` DNS + APFS 继承 ACL |
| **同国智能护航与跨订阅容灾** | **95%** | 生产就绪 | 滚动窗口多维评分、严格同国自动兜底、显式同国 `failoverTargets`、主线恢复只通知、跨订阅探测归属权恢复 |
| **场景分流专线（AI / 流媒体 / 直连）** | **94%** | 生产就绪 | `.mrs` 规则集前置注入、组名冲突自动避让、失效节点安全降级 `DIRECT`、AI 专线同国自动保线 |
| **全局路由模式（`Mode.global`）** | **98%** | 生产就绪 | 复用原生 `GLOBAL` Selector、写后回读确认、`selectedMap` 持久化与真实内核 HTTP 验收测试 |
| **数据持久化与防丢订阅底座** | **98%** | 生产就绪 | Drift SQLite v3（`WAL` 并发模式）、`Config.realFromJson` 子树异常隔离、`172.2*` 历史绕过规则平滑迁移 |
| **构建、签名与渐进式文档体系** | **98%** | 生产就绪 | `mclash-build.json` 源码/内核指纹封签、AppOps 发布接入、L0–L3 文档与多阶段回滚 Tag 齐全 |

---

## 2. 历史演进里程碑脉络

```mermaid
flowchart LR
  M0["2026-06 · v0.8.93 (Morewater v1.0)<br/>新手首页 · 深海 UI · 场景专线 · 首版公证"] --> M1["2026-10-01 · v0.9.0<br/>脱离包内 setuid · 独立签名 Helper · 异步代际锁"]
  M1 --> M2["2026-10-02 · v0.9.1<br/>GLOBAL 全局路由闭环 · AppOps 官网首发"]
  M2 --> M3["2026-11-30 · v0.9.2 (当前基线)<br/>mihomo v1.19.34 · 原生 TUN DNS · APFS ACL · 原子切换 · 文档重构"]
```

1. **阶段一（`2026-06` · Morewater `v1.0.x`）**：完成 FlClash `v0.8.93` 二开隔离（`lib/custom/`）、深海三层视觉设计、三栏节点选择器、Drift `smart_proxy_probe_records`（`schemaVersion = 3`）及 AI/流媒体/直连三专线。
2. **阶段二（`2026-10-01` · `0.9.0`）**：重构 macOS 特权边界为 `/Library/PrivilegedHelperTools/com.follow.mclash.core`（XNU 父进程代码签名校验 + `os.Root` 删除目录限制），内核升至 `v1.19.32-mclash.1`。
3. **阶段三（`2026-10-02` · `0.9.1+2026100202`）**：打通内置 `GLOBAL` Selector 真实流量闭环与回滚恢复，上线官网 `mclash.morewater.top`。
4. **阶段四（`2026-11-30` · `0.9.2+2026113001`）**：根治深度代理 TUN 五重根因（原生 `SCDynamicStore` DNS、APFS 继承 ACL、无缝原子模式切换、可重入启动防抖门闩），无损升级 `mihomo v1.19.34-mclash.1`（含 macOS `libproc` 进程识别、Go 1.27 `tfo-go`、`CVE-2026-97031`），修复 `172.2*` 公网绕过并开启 SQLite WAL，完成全仓清理与 L0–L3 文档体系化。

---

## 3. 下一阶段大版本迭代路线图（Backlog）

按投入产出比（ROI）与架构演进顺序排列，供下一大版本规划：

### P0 · 实机长稳验收与正式公证外发
1. **macOS `0.9.2` 深度代理真机全场景验收**：在方便断网测试的网络环境下（先关闭第三方代理客户端避免双 `utun` 抢路由），实测首次授权升级 Helper、DNS 零泄漏、休眠唤醒与 Wi-Fi/扩展坞切换恢复，以及切回日常代理更新订阅。
2. **`0.9.2` Apple 公证与官网发布**：运行完整 `tools/mclash_macos_release.sh`（notary profile `skyapp`）钉入公证票据，通过 `appops submit mclash` 同步更新 `mclash.morewater.top`。

### P1 · 核心架构精炼与性能省电（高价值）
1. **`beginner_home.dart` 模块化拆分（当前 ~6,250 行）**：在保持现有 493 项测试全绿的前提下，将 `lib/custom/beginner_home.dart` 拆分为 `controller/`（状态与模式切换）、`lanes/`（场景专线控制与卡片）、`picker/`（三栏节点选择器）与 `widgets/`（Hero 水线、模式卡、诊断弹层），大幅提升后续大版本并行开发效率。
2. **桌面锁屏/最小化低功耗降频**（对齐上游 `0981835`）：当窗口最小化隐藏或系统锁屏休眠时，暂停 1s 周期的 `updateTraffic` 跨进程轮询与折线重绘，唤醒瞬间无感恢复。
3. **场景专线切节点零重载优化**：在同订阅内切换场景专线出口时，优先走轻量 `changeProxy` 而非全量 `applyProfile` 重载，进一步消除毫秒级瞬断。

### P2 · 产品体验与差异化能力升级
1. **AI 风控原因精准诊断与出口纯净度提示**：结合 `cdn-cgi/trace` 落地地区校验与 ASN 类型提示（住宅 vs 机房），在首页明确区分「节点网络不通」与「节点可用但地区受限」。
2. **场景专线自定义域名可视化管理 UI**：暴露底层已支持的 `ProxyLane.extraDomains`，允许用户在图形界面一键增删专属走 AI / 流媒体 / 直连的自定义域名。
3. **系统代理防误清外部代理 & PAC 可选支持**：记录系统代理是否由 Mclash 接管，退出时避免清空用户手动配置的其他开发抓包代理（如 Proxyman / Charles）。
4. **多平台构建与实机闭环（Windows / Android / Linux）**：复用现成源码底座逐步补齐 Windows `services/helper` 签名构建与 Android 真机 VPN 回归。

---

## 4. 架构演进守护红线（开启新大版本前必审）

- **绝不跨国自动切换**：自动护航与跨订阅 `failoverTargets` 永远严格限制在同国家范围。
- **绝不破坏用户现有数据**：数据库 `schemaVersion` 仅在当前 `3` 之上幂等递增，严禁直接合入上游 `schemaVersion = 26` 或 `prism_ui`。
- **机械验证门禁**：任何合入主干的大特性必须保持 `go test`、`mclash_core_smoke.py`、真实内核回归与全量 `flutter test` 100% 绿灯，零新增 `@Suppress` / `// ignore:` 强压警告。

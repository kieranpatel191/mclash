# Mclash 技术实现路线图（2026 年 6–7 月记录）

本表记录当时的已完工作与待办。当前版本 `0.9.1+2026100202` 的进度与验收见[最新状态](LATEST-STATUS-HANDOFF.zh-CN.md)，开发与复现见[工程交接](PROJECT-HANDOFF.zh-CN.md)。

---

## ✅ 已完成（v1.0 冻结）

### 稳定性 / 健壮性
- **TUN/虚拟网卡修复**：提权失败提示 + 回滚开关、显式 auto-detect-interface、App Translocation 拦截、网络检测自动重试、深度代理开启反馈。
- **反序列化健壮性**：
  - `BeginnerProxyTarget.countryCode` 由必填改为可空 `String?`（`config.dart:109`）——防跨版本枚举改名 / 缺字段崩溃。
  - `BeginnerHomeProps.safeFromJson` 的 catch 由 rethrow 改为 `return defaultBeginnerHomeProps`（`config.dart:260-269`）——子树降级防火墙真正生效。同模式覆盖 `AppSettingProps` / `ThemeProps`（`config.dart:314/441`）。
- **H1 失效节点降级直连**：场景 select 组持久化旧节点名，换订阅 / 节点下线会让 mihomo 拒绝整份配置导致掉线。修复：注入前收集合法代理名集合（proxies ∪ proxy-groups ∪ DIRECT/REJECT），`target.proxyName` 不在集合则该 lane 降级 `['DIRECT']`（`task.dart` `_makeRealProfileTask`）。3 个单测覆盖。
- **首页空白事故修复**：真因是布局——`Row(stretch)` 在 `SingleChildScrollView` 无限高约束下崩溃；用 `IntrinsicHeight` 修复。详见 `dev-notes-lessons.zh-CN.md`。

### 功能
- **智能护航**：按节点类型——manual=只提醒、autoCountry/failover=同国家自动保线（节点挂→同国其他节点→同国其他厂商→同国全挂只提醒，**绝不跨国**），15min 冷却，尊重手动宽限期。
- **场景分流（Lane）系统**：AI / 流媒体 / 国内直连三场景，叠加在当前代理之上、可同时开。规则集见 `config.dart` 的 `LaneSceneInfo`：
  - AI：`category-ai-!cn.mrs` → 美国节点，`chatgpt.com/cdn-cgi/trace` 探测，**仅 AI 有后台自动保线**（`config.dart:189-198`）。
  - 流媒体：精确 7 平台集 netflix/youtube/disney/primevideo/hbo/spotify/tiktok（弃 category-entertainment 因过宽含游戏类目），无默认国家、开关弹选择器（`config.dart:200-218`）。
  - 国内直连：`cn.mrs` → DIRECT（`config.dart:220-227`）。
  - 注入 `task.dart` `_makeRealProfileTask`，测试 `test/custom/lane_injection_test.dart`（7 项）。
- **onboarding 新手引导**：三步引导卡（订阅 → 节点 → 模式），空状态可点（`beginner_home.dart:940+`）。
- **morewater「深渊静谧」UI 设计系统**：见 `morewater-ui-design-system.zh-CN.md`。涵盖深海三层色板、沉浸 Hero（白光 gate / 海底浮标 / 注入光柱）、水位线场景方块、网速实时折线、紧凑布局（累计约 -20% + 网速/套餐底对齐）、单 controller + RepaintBoundary 性能策略。
- **公证打通**：Apple Accepted + staple + Gatekeeper，签名身份 `Developer ID Application: feng yang (42M7GZT4B7)`，notary profile `skyapp`，流水线 `tools/mclash_macos_release.sh` + `mclash_notary_*.sh`。setuid 在 hardened-runtime 版上实测可提权。
- **测试**：`flutter test test/custom/` 共 **23 项**全过（`lane_injection_test` 7 + `smart_proxy_test` 11 + `beginner_home_test` 5）。

### v1.0.1 增量（agent 控制入口 + Hero 水线）
- **mclash-ctl agent 控制入口**（commit `5b34378`，`tools/mclash-ctl`）：给 AI agent 用的 mclash 统一控制入口（封装 `ssh skymini`，支持 `--json`），内建"退出 app → 备份 → 改 → 重启 → 验证"安全流程。只读命令 `status/health/subs list/recommends list/config show/config raw/logs/diagnose/data dump/backup` + 安全可逆写入 `recommends add/remove`（`subs add/remove` 为框架 + TODO，故意拒绝半成品写入以保护订阅）。配套**安全规程 + 故障排查手册** `docs/zh-CN/agent-control-guide.zh-CN.md`。
- **Hero 水线优化**（commit `e2c4c25`，**已合入主分支 HEAD `de6650f`**）：水线 gate 从 `isDeep` 改为 `isStart`——已连接态（daily + deep）都显示横贯 Hero 的青色流动水线（daily 平缓、deep 更亮），未连接淡出为纯净深海；删除注入光柱，恢复单颗横向漂移亮点（随水线淡入淡出），更简洁更省 CPU。仍单 AnimationController + RepaintBoundary，不动业务逻辑。

### v1.0.1 公证版发布（可外发 dmg）
- **重新公证出可交付正式版（已完成）**：基于冻结 HEAD `de6650f` 跑 `tools/mclash_macos_release.sh`（notary profile **`skyapp`**，签名 `Developer ID Application: feng yang (42M7GZT4B7)`），产出 **`dist/macos-release/Mclash-0.8.93-2026052901-macos.dmg`（70.6 MB，公证 + stapled，可对外分发）**。已分发到三台桌面（本机 / skymini 118 / Rich-Nega 232）。dmg 不含订阅 url / token（只 4 个推荐书签）。完整复刻步骤见 `release-runbook.zh-CN.md`。

### v1.0.2 修复版发布（当前最新）
- **macOS 深度代理授权回读校验（已完成）**：commit `e30ea4f`。`authorizeCore()` 授权后回读 `FlClashCore` 是否真实为 `root:admin + setuid`，不再只信 `osascript` 退出码；失败时记录 `exit/stdout/stderr`。
- **build 号升级（已完成）**：commit `ed11a1b`。版本号为 `0.8.93+2026062501`，tag `freeze/morewater-v1.0.2-20260625`。最新可外发件为 **`dist/macos-release/Mclash-0.8.93-2026062501-macos.dmg`**，`stapler validate` 与 `spctl` 均已验证通过。
- **推荐书签口径（已确认）**：最终版应带 4 个官网书签：三文鱼 / TAG稳定 / WgetCloud 全球加速 / E-IX 机场。源码默认值只影响新装或重置；迁移旧用户时必须审 plist 的持久化推荐项。

---

## ⏭️ 待办（按优先级）

> P0「重新公证出可交付正式版」**已完成**，当前最新件见上方 ✅「v1.0.2 修复版发布」；v1.0.1 作为历史可用件保留。

### P1 — 架构治理
- **统一写入门面（task #13）**：根治"多入口写同一状态 / 不一致"。当前 daily/deep/lanes/智能护航多处分别 `applyProfile`，并发快速切换有竞态（见 PROJECT-HANDOFF §5 的 M4）。收敛为单一写入门面 + 防抖。
- **拆巨石 `beginner_home.dart`（约 4600 行 / 实测 5997 行）**：纯维护、headless 难验证、风险高。按 Hero / 场景分流 / 模式卡 / 网速诊断 / 自绘主题 拆分。**谨慎 / 缓做**，拆前先补足回归测试。

### P2 — 功能增强
- **让 agent 能程序化起停代理（最想要的一项）**：当前 release 版在 SSH / 无头上下文下无法程序化起代理（无 VM Service、external-controller 是 **unix socket 非 TCP**、osascript 被 TCC 拒），**任何写入重启 app 后代理（7890）断开、需用户在 GUI 手动连**。待办：**暴露 clash external-controller（改为 TCP 监听 / 给 `mclash-ctl` 封装 unix socket）**，让写入后能程序化触发连接恢复，实现 agent 全自动起停代理。详见 `agent-control-guide.zh-CN.md` §4.2/§8、`dev-notes-lessons.zh-CN.md` §10。
- **`mclash-ctl subs add/remove` 完整实现**：当前两者为"框架 + TODO"、**故意拒绝执行半成品写入**以保护现有 8 个自有订阅。`subs add` 难点在第 3 步——INSERT profiles 行 + 拉取写 `profiles/<id>.yaml` + 解析生成 proxy_groups（否则节点为空 / app 启动反序列化异常），建议改为触发 app 内导入更稳；`subs remove` 需处理 `selected_map` / `currentProfileId` 指向被删 profile 的边界。实现后须经 `diagnose` 一致性校验（DB↔yaml）。
- **流媒体 QUIC sniffer**：加 `force-domain` / `override-destination` 提升 TUN 下流媒体命中。
- **自定义域名 UI**：模型 `ProxyLane.extraDomains` 已支持注入，"管理 AI 站点" UI 待补（聚合集已覆盖主流，非阻塞）。
- **跨订阅 / 独立 URL 专给某场景**：当前限当前订阅内节点（降复杂度）；用户问过，待做。
- **AI 被风控精准归因**：当前降级为通 / 不通。需改 Go 核心 `URLTest` 回传 httpStatus / 响应体 + `cdn-cgi/trace` 拿落地国，区分"地区不符" vs "纯不通"。

### P3 — 体检遗留中低危（非阻塞，记录供后续）
- **顶层反序列化风险（中）**：`beginnerHomeProps` **之外**的字段不在 safeFromJson 防火墙内——`HotKeyAction` 枚举无 `unknownEnumValue`、`DAVProps` / `patchClashConfig` 多个非空字段；旧数据 / 跨版本会让整个 `Config.realFromJson` 失败 → 强制重置全部配置。建议给枚举加 `@JsonKey(unknownEnumValue:)` 或在 `state.dart` 调用点按子树降级。
- **probeAiLane 文件级全局状态（M2）**：失败计数 / 冷却是文件级，多 profile 会串味。
- **自动保线瞬断误判（M3）**：探测可能落在 `_saveLane` 重载瞬断窗口，建议加"刚 apply N 秒内跳过"宽限。
- **流媒体被 autoCountry 误换（L6）**：可能切到未解锁该平台的节点，建议流媒体用 manual 不自动换。
- **直连 `cn.mrs` 误伤（已知上游）**：含裸 `*.cn` → 误伤 googleapis.cn（meta-rules-dat issue#154），可加白名单或换发行版。
- **lane apply 失败弹英文核心原始报错（L5）**：小白看不懂，待翻人话。
- **测试覆盖缺口**：`lane_injection_test` 可补 多lane同开全注入 / 流媒体 7 ruleSet 全展开 / extraDomains 顺序 / TUN 补 sniffer 路径。

### P4 — 可选 / 发布收尾（非必须）
- **零书签版（清空 `defaultRecommendationItems`）**：当前可外发 dmg 随包带 4 个推荐机场官网书签（`dla.swywl.com` / `tagss.pro` / `wgetcloud.org` / `ap.cdn.e-ix.com`，无 token / 非订阅）。若要发更"干净"的版本，清空 `defaultRecommendationItems` 后按 `release-runbook.zh-CN.md` 重新打包公证即可。
- **把 v1.0.2 公证版装进 skymini Applications 并清旧代理**：2026-07-01 审查时，skymini（118）的 plist 已是 4 家推荐，但 app binary 仍是 `2026052901`，且 `/Applications` 里还可见旧 `FlClash.app` / `Clash Verge.app`。如继续把 skymini 当测试机，应升级为 `2026062501` 并清理旧代理残留，避免把它误当干净基线。

### 文档 / 规范
- PRD / AGENTS.md 同步"永不跨国"等约定。

---

## 分支链速查（v1.0 由此演进，见 `git log --oneline 9e82055..84f5efb`）

设计层从基线 `9e82055` 经 `ui/abyss-still`（A1）→ v2…v10 共 10 个提交，**仅改视觉层**（业务逻辑 / 反序列化 / lane 注入 / onboarding 一律不动），逐版细节见 `morewater-ui-design-system.zh-CN.md` 与各 commit message。
</content>

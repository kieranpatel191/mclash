# PRD 补充：稳定性监测与智能择优机制

## 1. 背景与目标

本补充建立在独立“首页 / 智能代理中控台”方案之上。现有首页已经支持“日常代理”“深度代理”“自定义模式”的入口，并通过 `BeginnerHomeProps.profiles` 按当前 Profile 保存目标代理组和节点。本阶段不替换原 Dashboard，不托管自定义模式。

目标是让日常代理和深度代理在多个供应商合入同一个 Profile 后，可以按国家候选池进行稳定性监测、评分、推荐和受控自动切换。

成功标准：

1. 首页可以显示当前国家、推荐节点、稳定等级和推荐理由，且不显示真实 IP。
2. 同一国家下跨供应商节点可以统一排序，当前节点故障时能切到同国家可用候选。
3. 评分不只看当前最低延迟，而是综合滚动窗口稳定性指标。
4. 自动切换区分“故障快速切换”和“优化切换”，优化切换必须有阈值、连续窗口确认和 cooldown。
5. 所有监测数据只保存在本地，不记录访问内容，不上传。

## 2. 现有架构审计

已读文件：

- `lib/custom/beginner_home.dart`
- `lib/providers/action.dart`
- `lib/providers/state.dart`
- `lib/models/config.dart`
- `lib/database/database.dart`
- `lib/database/profiles.dart`
- `lib/database/groups.dart`
- `lib/views/proxies/common.dart`
- `core/hub.go`

当前可复用能力：

- 首页状态与预设：`BeginnerHomeController` 已保存 `daily/deep` 的 `BeginnerProxyTarget`，可作为推荐结果落点。
- 模式套用：`configureMode` 已经把日常代理设为 `Mode.rule + systemProxy`，深度代理设为 `Mode.rule + tun.enable`。
- 手动测速：`proxyDelayTest` 和 `BeginnerHomeController.testTarget` 已调用 `coreController.getDelay()`。
- 延迟缓存：`DelayDataSource` 以 `{testUrl: {proxyName: delay}}` 保存当前延迟，适合 UI 即时显示，但不适合历史趋势。
- 代理切换：`ProxiesAction.changeProxy()` 最终调用 `coreController.changeProxy()`，并触发连接重置和 IP 检测。
- Core 能力：`core/hub.go` 的 `handleAsyncTestDelay` 对节点执行 URLTest，失败或 timeout 返回 `-1`。
- 网络变化：`ConnectivityManager` 已在网络变化时触发本地 IP 更新和 `checkIpNum`，可作为监测事件入口。
- 数据库：PRD 审计时 Drift 仍是旧 schema；当前实现已升级到 `schemaVersion = 3`，并新增 `smart_proxy_probe_records` 监测表。

架构判断：

- `BeginnerHomeProps` 适合保存用户偏好和当前推荐目标，不适合保存大量测速历史。
- `DelayDataSource` 是内存态 UI 缓存，不能承担滚动窗口统计。
- 正式稳定性机制应新增 Drift 表；JSONL 可以作为 MVP 观察日志，但不应作为最终评分查询来源。
- 评分和切换逻辑建议放入 `lib/custom/` 下的独立服务/模型，Riverpod provider 只做调度和状态暴露，避免继续扩大 `lib/providers/action.dart`。

## 3. 关键假设与待确认

假设：

1. 国家识别 MVP 先基于节点名规则，例如 `HK`、`香港`、`Japan`；后续可增加用户手动修正和 provider metadata。
2. 一个 Profile 内可能包含多个供应商节点，但最终 core 侧看到的是统一的 group/proxy 列表。
3. 深度代理的“安全兜底”优先保证可连通和 TUN 接管成功，不追求最低延迟。
4. 后台轻量测速只测候选池少量节点，不全量高频扫所有节点。

权衡：

- JSONL 日志实现快、风险低，但滚动窗口查询和清理会变复杂；正式方案应使用 Drift 表。
- 自动切换提升稳定性，但错误切换会干扰用户当前会话，所以优化切换必须保守。
- 国家识别靠名称推断会误判；如果没有 provider metadata，应允许用户在高级页手动调整候选池。

## 4. 国家候选池

候选池定义：

- 维度：`profileId + countryCode + groupName + proxyName`。
- 来源：当前 `groupsProvider/currentGroupsStateProvider` 的可选代理节点。
- 国家识别优先级：
  1. 用户手动绑定的国家。
  2. 节点名/分组名规则推断。
  3. provider 或订阅 metadata。
  4. 未识别归入 `unknown`，不参与自动跨国切换。

合并规则：

- 多供应商合入同一 Profile 后，同国家节点进入同一个候选池。
- 保留 `providerName/source` 字段，便于高级页展示“跨供应商兜底”。
- 同名节点需要用 `profileId + groupName + proxyName + providerName/source` 做稳定 key，避免不同供应商重名冲突。

## 5. 监测数据

需要记录的事件：

- `manual_test`：用户点击测速。
- `background_probe`：后台定时轻量测速。
- `connectivity_changed`：网络变化后触发检测。
- `startup_probe`：应用启动或 core 初始化后检测。
- `apply_mode_probe`：日常/深度模式套用后检测。
- `timeout` / `failure`：测速 timeout、URLTest 失败、Core 返回 `-1`。
- `switch`：智能切换发生，记录原因和前后节点。

单条监测样本建议字段：

- `id`
- `profileId`
- `groupName`
- `proxyName`
- `countryCode`
- `providerName`
- `eventType`
- `testUrl`
- `delayMs`
- `success`
- `failureReason`
- `createdAt`

滚动窗口：

- 默认窗口：最近 30 分钟、最近 6 小时、最近 24 小时。
- 首页用短窗口摘要，高级页展示长窗口趋势。
- 只记录节点连通性指标，不记录访问域名、URL 请求历史、用户访问内容。

## 6. 本地存储方案

正式方案优先 Drift/SQLite：

新增表建议：

- `ProxyProbeRecords`：原始测速/失败/事件样本。
- `ProxyScoreSnapshots`：周期性评分快照，便于 UI 快速查询趋势。
- `ProxyCandidateOverrides`：用户对国家识别、候选禁用、固定节点的手动修正。

索引建议：

- `idx_probe_profile_country_time(profile_id, country_code, created_at)`
- `idx_probe_profile_proxy_time(profile_id, group_name, proxy_name, created_at)`
- `idx_score_profile_country_time(profile_id, country_code, created_at)`

保留策略：

- 原始样本保留 7 到 14 天。
- 评分快照保留 30 天。
- 启动时或每日低频清理过期记录。

MVP 备选：

- 可以先写 JSONL：`appPath` 下独立 `smart_proxy_events.jsonl`。
- JSONL 只用于验证事件采集、隐私字段和调度频率。
- 一旦进入自动切换和高级页趋势，必须迁移到 Drift 表，否则查询窗口、排序和清理都会不稳定。

## 7. 评分模型

评分输入不使用单次最低延迟作为唯一依据。建议以 0 到 100 分表示稳定性：

- `medianDelay`：中位延迟，衡量常态体验。
- `p95Delay`：P95 延迟，衡量长尾波动。
- `jitter`：延迟波动，使用 MAD 或标准差。
- `timeoutRate`：窗口内 timeout 比率。
- `consecutiveFailures`：连续失败次数。
- `recentSuccess`：最近一次成功时间和最近 N 次成功率。
- `switchPenalty`：刚切换过、刚失败过、用户刚手动选择过时加惩罚。

推荐等级：

- `优秀`：成功率高、P95 低、jitter 小。
- `稳定`：成功率可靠，延迟可接受。
- `一般`：可用但波动明显。
- `风险`：近期失败或 timeout 明显。
- `不可用`：连续失败达到阈值。

推荐理由示例：

- `近 30 分钟成功率 100%，P95 低于当前节点`
- `当前节点连续 2 次 timeout，已推荐同国家备用节点`
- `该节点延迟略低，但波动较大，暂不自动切换`

## 8. 策略

日常代理：稳定优先。

- 优先选择同国家下成功率高、P95 和 jitter 更稳的节点。
- 只有明显优于当前节点时才做优化切换。
- 用户手动选择后进入 cooldown，短时间内不覆盖用户选择。

深度代理：安全兜底。

- 优先保证 TUN 可用、当前国家可达、连续失败时快速兜底。
- 首次 TUN 权限失败继续沿用现有权限引导。
- 如果同国家无可用节点，可提示用户选择其他国家，不默认跨国切换。

自定义模式：不托管。

- 不启动后台候选推荐。
- 不自动改 `selectedMap`、`Mode`、`systemProxy` 或 `tun`。
- 可展示已有延迟信息，但不显示“智能接管中”状态。

## 9. 自动切换状态机

状态：

- `idle`：未托管或无候选。
- `monitoring`：正常监测。
- `degraded`：当前节点质量下降，但未达到切换条件。
- `fastFailover`：故障快速切换。
- `cooldown`：切换后冷却。
- `manualOverride`：用户手动选择后暂停自动优化。

故障快速切换：

- 触发条件：连续 timeout/失败达到阈值，例如 2 次；或启动后检测失败。
- 行为：在同国家候选池内选择最高分可用节点，并调用现有代理切换路径。
- 验证：切换后立即做轻量探测，失败则尝试下一个候选，但限制最大尝试次数。

优化切换：

- 触发条件：候选节点连续多个窗口显著优于当前节点。
- 必须满足：
  - 分差超过阈值，例如 15 分。
  - 至少连续 2 到 3 个窗口成立。
  - 当前不在 cooldown。
  - 用户近期未手动固定当前节点。
- cooldown：建议 10 到 30 分钟，按模式区分；深度代理更保守。

防横跳规则：

- 不因单次低延迟切换。
- 不在两个节点分数接近时切换。
- 同一国家候选池连续切换失败后进入降级提示，不继续循环。

## 10. UI 方案

首页摘要：

- 显示：连接状态、当前模式、国家、延迟、推荐节点、稳定等级、推荐理由。
- 不显示：真实 IP、访问域名、访问内容。
- 操作：`启用推荐`、`测速`、`更换国家/节点`、`查看详情`。

首页模式卡：

- 日常代理显示“稳定优先”策略标签。
- 深度代理显示“安全兜底”策略标签。
- 推荐节点与用户固定节点不同的时候，明确展示“推荐但未切换”或“已自动切换”。

高级页：

- 国家候选池列表。
- 候选排序：分数、median、P95、jitter、失败率、连续失败、最近成功时间。
- 趋势图：近 30 分钟 / 6 小时 / 24 小时。
- 事件列表：测速、网络变化、启动检测、切换原因。
- 手动控制：固定节点、禁用候选、修正国家。

## 11. 2026-06-14 实现同步

本 PRD 的主体仍作为稳定性机制设计依据；当前代码已经从方案阶段推进到上线前候选基线。

已落地：

- `BeginnerProxyTarget` 已扩展为 `manual`、`autoCountry`、`failover` 三类目标。
- `BeginnerProxyTarget` 已支持 `countryCode`、`profileId` 和 `failoverTargets`。
- 首页节点选择器已经形成三栏：手动选择、国家选择、故障转移。
- 同国家候选池已接入 ABC 评分和彩色延迟。
- Timeout 或明显不可用节点在小白普通列表中隐藏。
- 故障转移支持跨 Profile / 跨厂商候选。
- 故障转移顺序是同国家备用厂商优先，再跨国家/跨厂商。
- 主线路恢复只提醒，不自动切回。
- Drift `schemaVersion` 已从 2 升级到 3。
- 已新增 `smart_proxy_probe_records` 表，用于本地延迟探测样本。
- 已新增 agent CLI：`tools/mclash_agent_config.dart`。
- 已新增 agent 接手文档：`docs/zh-CN/mclash-agent-control-guide.md`。

当前保持的产品边界：

- 不改 Clash core 协议。
- 不替换原 Dashboard / Proxies / Profiles 高级路径。
- 不显示真实 IP。
- 不记录访问内容或访问域名。
- 不静默跨国家切换。
- 不自动切回主线路。

待继续验证：

- 真实 macOS TUN 权限失败和恢复路径。
- 多上游订阅下的套餐余量展示准确性。
- 更多厂商节点命名下的国家识别准确性。
- release 签名、公证、DMG 安装和首次启动 smoke。

## 12. 实现分期

Phase 0：只读审计与 PRD 对齐。

- 验证：本文件覆盖候选池、监测、存储、评分、策略、切换、UI、隐私、测试。

Phase 1：本地模型与纯 Dart 评分。

- 新增 `lib/custom/` 下的候选池、评分、状态机纯逻辑。
- 不接入自动切换，先用单元测试证明排序和 cooldown。
- 验证：评分、P95、jitter、timeout rate、switch penalty 单元测试通过。

Phase 2：事件采集与存储。

- Drift 正式表优先；如需快速验证，可先用 JSONL MVP。
- 接入手动测速、启动检测、网络变化、模式套用后检测。
- 验证：事件只含本地指标，不含真实 IP 和访问内容。

Phase 3：首页推荐展示。

- 首页显示推荐节点、稳定等级和推荐理由。
- 不自动切换，只提示推荐。
- 验证：首页摘要不显示真实 IP。

Phase 4：受控自动切换。

- 先实现故障快速切换。
- 再实现优化切换，带阈值、连续窗口和 cooldown。
- 验证：跨供应商同国家兜底、连续失败、cooldown、防横跳测试通过。

Phase 5：高级页与调参。

- 展示趋势、失败率、候选排序和手动修正。
- 验证：长窗口查询性能可接受，过期数据可清理。

## 12. 测试与验收

单元测试：

- 国家候选池构建：同一国家、多供应商、重名节点。
- 评分模型：median、P95、jitter、timeout rate、连续失败、recent success、switch penalty。
- 状态机：故障快速切换、优化切换、cooldown、manual override。
- 深度代理策略：同国家安全兜底，不默认跨国跳转。

Provider/集成测试：

- 手动测速事件能写入监测记录。
- 网络变化事件能触发轻量检测但不全量扫。
- 启动后检测不会阻塞首页渲染。
- 自定义模式不托管、不自动修改配置。

UI 测试：

- 首页摘要不显示真实 IP。
- 首页显示国家、推荐节点、稳定等级、推荐理由。
- 高级页展示趋势、失败率和候选排序。

隐私验收：

- 本地记录只包含 profile、group、proxy、country、delay、success、reason、timestamp。
- 不记录真实 IP。
- 不记录访问 URL、域名、请求内容。
- 不上传任何监测数据。

## 13. 当前不做的事

- 不改 Go core 的测速算法，先复用 `coreController.getDelay()`。
- 不在自定义模式自动切换节点。
- 不在未识别国家的节点之间自动切换。
- 不用单次最低延迟直接覆盖用户选择。
- 不把大量历史指标放进 `BeginnerHomeProps`。

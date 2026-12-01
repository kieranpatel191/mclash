# AI 专线 / 场景分流 —— 工程方案与落地记录

> ⚠️ 本文是**原始设计记录**(含已废弃的 gaming 场景、category-entertainment 等)。
> **当前权威状态以 `docs/zh-CN/PROJECT-HANDOFF.zh-CN.md` §3 为准**：场景已收敛为 AI/流媒体/国内直连 3 个，
> 流媒体改精确平台集，UI 改横向小标签。本文保留作设计推导参考。

更新时间：2026-06-21 · 状态：P1+P2 已落地并部署 skyMini

## 1. 目标与定位

把指定 AI 平台(ChatGPT/Claude/Gemini/Grok/Perplexity/Copilot…)的域名**单独分流**到一条专用线路(默认美国)，其余流量照常走当前代理。解决"全走日本→AI 不友好(Grok 仅美/付费要卡国一致/Claude 逐请求校验)，全走美国→日常慢"的两难。

**核心定位(重要)：AI 专线是"叠加层"，不是第四种全局模式。** 用户照常开日常/深度代理上网，AI 专线只把 AI 域名甩到独立组。放在首页独立"场景专线"区，不与日常/深度并列成模式卡。

## 2. 调研依据(2026-06，附来源见提交记录)

- **规则集**：mihomo 用远程 `.mrs` rule-provider，聚合集 `category-ai-!cn`(一条覆盖 130+ AI 域名)；按厂商为 `openai/anthropic/google-gemini/xai/github-copilot`(注意 Gemini=`google-gemini`、Grok=`xai`)。`behavior: domain`、`format: mrs`、`interval` 后台自动更新。来源 MetaCubeX/meta-rules-dat、mihomo wiki。
- **重载**：常驻 select 组 + rule-provider；切节点用 `changeProxy` 零重载；刷规则用 `updateExternalProvider` 零重载；只有"加/删专线/换节点"改结构才整份热重载。
- **选节点**：美国住宅为主(Grok 仅美、ChatGPT 付费卡国一致、Claude 逐请求校验需稳)，新加坡/日本低延迟备线，**绝不用机房 IP**。
- **fake-ip/TUN**：域名分流可靠；TUN 下需 sniffer(TLS/QUIC)+dns-hijack 还原 SNI；AI 域名不要进 fake-ip-filter；专线规则放通用规则(GEOIP/MATCH)之前。
- **UX**：市场无一家做"一键 AI 专线场景卡"，是差异化点；要避免裸 YAML、术语堆砌、prepend 静默失效、暴露 geosite/fake-ip 黑话。

## 3. 数据模型(`lib/models/config.dart`)

```
enum LaneScene { ai }                       // 可扩展 streaming/gaming/direct
class ProxyLane { scene, enable, target(BeginnerProxyTarget), extraDomains[] }
class BeginnerProfilePreset { daily, deep, lanes:[ProxyLane] }   // 新增 lanes，per-profile
class LaneSceneInfo { ... }  laneSceneInfoOf(scene)              // 规则集URL/默认国家/可用性探测URL 静态字典
```

- 节点目标复用 `BeginnerProxyTarget`，默认 `autoCountry + countryCode='US'` → 天然复用"智能护航·锁国家"。
- 规则集/分组名/默认国家从 `LaneSceneInfo` 派生，放 base 层避免 task.dart 反向依赖魔改区。

## 4. 配置注入(`lib/common/task.dart`，`_makeRealProfileTask` 内 `rawConfig['rules']=rules` 之前)

对每个 `enable && target!=null` 的专线：
1. **rule-providers 追加**：`{type:http, behavior:domain, format:mrs, interval:86400, url:<.mrs>, path:<本地缓存>}`(path 走已有 `getProvidersFilePathInner`)。
2. **proxy-groups 追加**(切忌覆盖，standard 模式订阅组不在 data.proxyGroups)：`{name:Mclash-AI, type:select, proxies:[节点, DIRECT]}`。
3. **rules 前插**：自定义域名 `DOMAIN-SUFFIX,<d>,Mclash-AI` 在前，再 `RULE-SET,mclash-AI,Mclash-AI`；整体置于通用规则之前。
4. **TUN 缺则补 sniffer**：tun.enable 且无 sniffer 时注入 TLS/QUIC/HTTP sniff + parse-pure-ip。

注入正确性由 `test/custom/lane_injection_test.dart` 守护(组/规则集/规则顺序/不覆盖订阅组/禁用不注入)。

## 5. 控制与下发(`BeginnerHomeController` in `lib/custom/beginner_home.dart`)

- `enableAiLane()`：自动挑美国候选(`smartProxyCandidatesProvider('US')` 取第一个)→ 存 lane → `applyProfile(force)` 整份重载使组+规则生效；无美国节点则提示。
- `disableAiLane()` / `setAiLaneNode(candidate)` / `probeLaneReachability(scene)`(用 `LaneSceneInfo.availabilityTestUrl` 即 AI 域名探测，而非通用 URL)。
- `getProfile`(`action.dart`) 读 `beginnerHomeProps.profiles[id].lanes` → 注入。

## 6. UI(`_AiLaneCard` + `_showAiNodeSheet`)

首页"场景专线"固定卡片(复用 `_MclashPanel`)：🤖 标题 + 开关 + 人话副文案(ChatGPT/Claude/Grok 等走单独的线路) + 出口节点 + 换节点 + "测一下" + 通/不通/延迟三态状态。美国节点选择 sheet 带"别用机房共用 IP"提示。文案零术语，不暴露 geosite/DOMAIN-SUFFIX。

## 7. 已落地 vs 待续

**已落地(纯 Dart，无核心改动)**：模型、配置注入(路由真生效)、控制器、首页卡片、美国节点选择、通/不通可用性探测、规则集 interval 自动更新。
**+ AI 专线后台自动保线**：`BeginnerHomeController.probeAiLane()`（模块级失败计数/冷却状态）——探测 AI 可用性(用 AI 域名)，连续 2 次失败 + 过冷却则在**同国家**其他候选里自动换、**绝不跨国**，同国家无候选只提醒；由 application.dart 在启动/后台(30min)/网络变化事件触发，复用 smartProxyCooldown。

**待续**：
- **P2 切节点零重载**：当前换节点(含自动保线)走整份重载(brief 瞬断)；`changeProxy` 可零重载，但需 select 组候选含多节点——而把"同国家候选名"喂进 base 层 task.dart 涉及 base→custom 桥接(候选/国家推断在 custom)，需 provider 覆盖桥接，留作 P2.5。
- **P3 被风控精准归因(🟡 疑似受限)**：需 Go 核心 `URLTest` 回传 httpStatus/响应体 + `cdn-cgi/trace` 拿落地国 + Drift 加列。当前降级为通/不通。
- **P3 出口 IP 纯净度提示**：复用 `checkIp` 的 org/asn 区分住宅/机房(默认层)；IPQS/Scamalytics 为可选 opt-in。
- **P4 多场景卡**：流媒体/游戏/直连——模型已支持，加 LaneScene 枚举 + 场景字典 + UI 数据驱动即可。
- **自定义域名 UI**：模型 `extraDomains` 已支持注入，UI"管理 AI 站点"待补(聚合集已覆盖主流，非阻塞)。

## 8. 风险与注意

- `.mrs` 需 mihomo ≥1.18；首次拉取失败(GitHub 被墙)靠 path 本地缓存兜底，规则不命中即走主出口不致命；建议后续加镜像源/走代理拉。
- WebRTC/DNS/IPv6 泄漏可能暴露真实地区导致 AI 封号——本功能只管 HTTP 出口，泄漏防护需 DNS/IPv6 配置层另解，UI 不可让用户误以为"绿灯=绝对安全"。
- 跨订阅专线节点第一版限制为当前订阅内节点(降复杂度)。

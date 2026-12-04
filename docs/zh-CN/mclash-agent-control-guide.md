# Mclash Agent 接手与 CLI 控制手册

> **完整接入与数据面/控制面指南**：请优先参阅最新旗舰手册 **[AGENT-INTEGRATION-GUIDE.zh-CN.md](AGENT-INTEGRATION-GUIDE.zh-CN.md)**（涵盖 Claude Code / Codex / Cursor / Antigravity / Python & Node SDK 接入 `:27890` 专口、独享静态家宽两跳 `dialer-proxy` 配置、四大核心板块策略与即插即用 `AGENTS.md` 模板）。

## 目的

这份文档给 Codex 或其它本地 agent 使用，用来快速理解当前 Mclash 魔改版的配置结构、可控边界和验证方式。

原则：

- 优先读配置和状态，再做写入。
- 默认 dry-run，不直接改真实用户配置。
- 不绕过 UI、系统权限和原 FlClash 代理链路。
- 不删除用户 Profile、订阅、`selectedMap` 或历史测速数据。

## 当前架构边界

原 FlClash 仍然负责：

- ClashMeta/mihomo core。
- Profile 导入、更新和应用。
- Dashboard / Proxies / Profiles / Tools 高级路径。
- `selectedMap` 写入和 `changeProxy` 代理切换。
- 系统代理、TUN、托盘和窗口生命周期。

Mclash 魔改区负责：

- 新首页 `首页`。
- `日常代理`、`深度代理`、`自定义模式` 三模式入口。
- 三栏节点体系：手动选择、国家选择、故障转移。
- 同国家候选池、ABC 评分、彩色延迟、Timeout 隐藏。
- 跨 Profile / 跨厂商故障转移候选配置。
- 推荐网站配置。

## 核心文件

| 文件 | 作用 |
| --- | --- |
| `lib/custom/beginner_home.dart` | 首页 UI、模式卡、节点选择器、网络速度、套餐余量、推荐页入口 |
| `lib/custom/smart_proxy/` | 候选池、评分、探测计划、同国和跨配置故障转移逻辑 |
| `lib/models/config.dart` | `BeginnerHomeProps`、`BeginnerProxyTarget`、推荐网站配置 |
| `lib/database/smart_proxy_probe_records.dart` | 本地测速样本表和 DAO |
| `tools/mclash-agent` | 零依赖 Python 3 标准库跨平台全自动编排 CLI（`schema` / `status` / `install` / `bootstrap` / `config` / `doctor` / `fix-env`） |
| `tools/mclash_agent_config.dart` | 面向 Dart 源码环境的配置 JSON/plist CLI |
| `tools/README.zh-CN.md` | CLI 使用说明 |

## 首页目标配置

`Config.beginnerHomeProps.profiles` 按 Profile 保存两套预设：

- `daily`：日常代理。
- `deep`：深度代理。

目标结构：

```json
{
  "groupName": "三文鱼",
  "proxyName": "日本-1",
  "type": "manual",
  "countryCode": "JP",
  "profileId": null,
  "failoverTargets": []
}
```

字段说明：

- `groupName`：Clash 代理组名。
- `proxyName`：节点名。
- `type`：`manual`、`autoCountry`、`failover`。
- `countryCode`：国家代码，例如 `JP`、`SG`、`HK`。
- `profileId`：为空表示当前 Profile；有值表示跨 Profile 目标。
- `failoverTargets`：故障转移候选，支持跨配置和跨厂商。

三栏语义：

- 手动选择：用户当前锁定的具体节点，正常情况下不自动跳走。
- 国家选择：同国家候选池，仅在当前节点故障时在**同一国家内**接管。
- 故障转移：当前订阅同国家节点全部不可用时，按 `failoverTargets` 顺序切换至备用 Profile 中的**同国家**线路（选择器虽允许展示其他国家供手动点选，但后台自动容灾**严格排除跨国家条目**）。

当前策略：

- 主线路恢复时只提醒，不自动切回主线路。
- 自动兜底与跨配置故障转移均严守**同国家边界**，绝不静默跨国。
- Timeout 或超过阈值的节点不在小白普通列表展示。

## CLI 使用

`tools/mclash_agent_config.dart` 在 macOS 上支持自动发现并直接读写正式版二进制/XML 偏好文件 `~/Library/Preferences/com.follow.mclash.plist`（以及 JSON / `shared_preferences.json`）。执行 `--write` 时会自动检测 Mclash 是否正在运行——若进程存活默认拒绝写入以防内存防抖覆盖，请先退出应用再写入。

查看 schema：

```bash
dart run tools/mclash_agent_config.dart schema
```

导出完整配置：

```bash
dart run tools/mclash_agent_config.dart export --file /path/to/shared_preferences.json
```

只查看首页配置：

```bash
dart run tools/mclash_agent_config.dart export \
  --file /path/to/shared_preferences.json \
  --path beginnerHomeProps
```

dry-run 修改推荐网站：

```bash
dart run tools/mclash_agent_config.dart patch \
  --file /path/to/shared_preferences.json \
  --json '{"beginnerHomeProps":{"recommendations":[{"name":"ssrdog","url":"https://dog.ssrdog.com/","remark":"速度极快的多节点机场"},{"name":"影子","url":"https://www.yingzi03.com/","remark":"有部分优化ip，相对纯净"},{"name":"pp","url":"https://www.peakpassvpn.com/","remark":"三网优化服务器材，定制1 v 1家宽 ip，比较稳定（较贵）"}]}}'
```

确认输出无误后，追加 `--write` 保存。保存时默认生成 `.bak` 备份。

## 验证命令

常规代码验证：

```bash
dart format lib/custom tools test/custom test/database
flutter analyze lib/custom tools test/custom test/database
flutter test test/custom test/database test/common
RUBYOPT=-rlogger flutter build macos --debug
```

如果改了 freezed/json/drift 模型：

```bash
dart run build_runner build --delete-conflicting-outputs
```

skyMini 同步路径：

```bash
rsync -a --delete build/macos/Build/Products/Debug/mclash.app/ \
  skymini:/Users/skymini/Applications/mclash.app/
```

启动：

```bash
ssh skymini 'open -a /Users/skymini/Applications/mclash.app'
```

## 操作风险

高风险操作：

- 直接改 SQLite。
- 删除或覆盖用户 Profile。
- 静默跨国家切换。
- 自动切回主线路。
- 修改 core 协议。
- 绕过深度代理权限引导。

需要暂停确认：

- 生产发布、签名、公证。
- 用户真实上游账号变更。
- 破坏性数据库迁移。
- 需要关闭当前通讯 VPN 的测试。
- 需要系统权限弹窗确认。

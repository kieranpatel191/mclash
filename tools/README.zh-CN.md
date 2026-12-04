# Mclash Agent 配置与运维工具集

> - **裸机一键安装 + 订阅入库 + 自动部署 AI 护航（零依赖推荐入口）**：请直接使用 `python3 tools/mclash-agent`（无需安装 Dart / Flutter / SSH，macOS 正式包内置于 `/Applications/Mclash.app/Contents/Resources/tools/mclash-agent`），操作手册见 **[../docs/zh-CN/AGENT-BOOTSTRAP-PLAYBOOK.zh-CN.md](../docs/zh-CN/AGENT-BOOTSTRAP-PLAYBOOK.zh-CN.md)**。
> - **完整的 AI Agent 数据面接入（`:27890` 专口 / 沙盒 / SDK）与策略指南**：请参阅 **[../docs/zh-CN/AGENT-INTEGRATION-GUIDE.zh-CN.md](../docs/zh-CN/AGENT-INTEGRATION-GUIDE.zh-CN.md)**。

`mclash_agent_config.dart` 是给 Codex、Claude Code、Antigravity 或其它 Agent 使用的本地持久化配置接口。
它只处理应用配置 JSON，不直接改数据库、不直接启动或停止代理。

适用场景：

- 查看当前 Mclash 配置。
- 修改首页推荐网站。
- 修改 `日常代理` / `深度代理` 的预设目标。
- 给外部 agent 提供稳定、可审计、默认 dry-run 的配置入口。

不适用场景：

- 不负责启动、停止代理。
- 不直接调用 Clash core。
- 不直接修改 Drift/SQLite 数据库。
- 不绕过 Mclash UI 的系统权限流程。

## 基本命令

```bash
dart run tools/mclash_agent_config.dart schema
dart run tools/mclash_agent_config.dart export --file /path/to/config.json
dart run tools/mclash_agent_config.dart export --file /path/to/config.json --path beginnerHomeProps.recommendations
```

如果不传 `--file`，工具在 macOS 上优先自动定位正式版偏好文件，再回退检查 `shared_preferences.json`：

- `~/Library/Preferences/com.follow.mclash.plist`（macOS 正式版默认落点，工具通过 `plutil` 无损读写二进制/XML plist 中的 `flutter.config`）
- `~/Library/Application Support/com.follow.mclash/shared_preferences.json`
- `~/Library/Containers/com.follow.mclash/Data/Library/Application Support/com.follow.mclash/shared_preferences.json`
- `~/Library/Application Support/com.follow.clash/shared_preferences.json`

> **运行态写入保护**：传入 `--write` 时，若检测到本机 `Mclash` / `mclash` 进程正在运行，CLI 默认拒绝写入并返回非零退出码（避免被运行中 App 的防抖存盘覆盖）；请先正常退出 Mclash 后再写入。

## 修改配置

默认是 dry-run，只打印结果，不写入文件。确认后加 `--write` 才会保存。

```bash
dart run tools/mclash_agent_config.dart set \
  --file /path/to/config.json \
  --path appSettingProps.showTrayTitle \
  --value true

dart run tools/mclash_agent_config.dart patch \
  --file /path/to/config.json \
  --json '{"beginnerHomeProps":{"recommendations":[{"name":"三文鱼","url":"https://dla.swywl.com/","remark":"便宜实惠"}]}}' \
  --write
```

写入时默认会生成同目录 `.bak` 备份；只有显式传 `--no-backup` 才会关闭备份。

## 首页三栏目标结构

Mclash 首页按当前 Profile 保存 `daily` 和 `deep` 两套目标：

```json
{
  "beginnerHomeProps": {
    "profiles": {
      "1": {
        "daily": {
          "groupName": "三文鱼",
          "proxyName": "日本-1",
          "type": "manual",
          "countryCode": "JP",
          "profileId": null,
          "failoverTargets": []
        },
        "deep": {
          "groupName": "三文鱼",
          "proxyName": "日本-1",
          "type": "autoCountry",
          "countryCode": "JP",
          "profileId": null,
          "failoverTargets": [
            {
              "groupName": "TAGMeta",
              "proxyName": "日本备用",
              "type": "manual",
              "countryCode": "JP",
              "profileId": 3,
              "failoverTargets": []
            }
          ]
        }
      }
    }
  }
}
```

字段含义：

- `type = manual`：用户手动锁定的单节点。
- `type = autoCountry`：国家选择，同国家候选池只在当前节点故障时接管，不主动替换用户选择。
- `failoverTargets`：跨 Profile / 跨厂商故障转移列表。**自动恢复严格限定同国家条目**（其他国家仅作选择器手动切换备选，绝不自动跨国跳转）。
- `profileId`：为空表示当前 Profile；有值表示目标节点属于其它 Profile。

示例：把当前 Profile `1` 的日常代理改为同国家策略。

```bash
dart run tools/mclash_agent_config.dart patch \
  --file /path/to/shared_preferences.json \
  --json '{"beginnerHomeProps":{"profiles":{"1":{"daily":{"groupName":"三文鱼","proxyName":"日本-1","type":"autoCountry","countryCode":"JP","profileId":null,"failoverTargets":[]}}}}}'
```

确认无误后再加 `--write` 保存。

## 支持的文件

- 原始 `Config` JSON。
- 包含 `config` 或 `flutter.config` 字符串字段的 `shared_preferences.json`。

常用配置路径可通过：

```bash
dart run tools/mclash_agent_config.dart schema
```

查看。

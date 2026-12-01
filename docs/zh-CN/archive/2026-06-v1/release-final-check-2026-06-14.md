# Mclash 上线前最终检测与落盘收口

日期：2026-06-14

## 结论

当前版本达到内部候选交付状态，可以作为 skyMini 和本机继续实机验证的基线版本。

本轮收口重点：

- 新首页主体验已稳定：三模式、节点选择、国家选择、故障转移、测速、网络速度、套餐余量、关闭代理。
- 代理核心链路仍沿用原 FlClash：Profile、selectedMap、setupConfig、changeProxy、Dashboard 和 Proxies 未被替换。
- 品牌已统一为 `Mclash`，图标使用 morewater 圆环 + 蓝色水线 mark。
- 外部 agent/CLI 入口已落盘：`tools/mclash_agent_config.dart` 和 `docs/zh-CN/mclash-agent-control-guide.md`。

## 当前版本功能状态

| 板块 | 状态 | 说明 |
| --- | --- | --- |
| 首页三模式 | 已完成 | `日常代理`、`深度代理`、`自定义模式` 平级展示 |
| 一键启动 | 已完成 | 通过原 setup/action 链路设置 rule、systemProxy、TUN 和 selectedMap |
| 自定义模式 | 已完成 | 跳转原 Dashboard，不接管高级配置 |
| 节点选择 | 已完成 | 支持多 Profile 厂商入口，节点按现有分组展示 |
| 国家选择 | 已完成 | 同国家候选池，用于当前节点故障后的同国兜底 |
| 故障转移 | 已完成 | 支持跨 Profile / 跨厂商候选，检测备用线路 |
| ABC 评分 | 已完成 | A 优秀、B 稳定、C 可用；Timeout/异常节点在普通列表隐藏 |
| 彩色延迟 | 已完成 | 快速/一般/较慢按 ms 彩色显示 |
| 网络速度 | 已完成 | 首页恢复实时速度水位模块 |
| 套餐余量 | 已接入 | 基于订阅/上游信息可得性展示；上游不提供时无法保证准确 |
| 推荐网站 | 已完成 | 左侧推荐入口，支持名称、网址、备注保存 |
| Agent CLI | 已完成 | 支持 schema/export/set/patch，默认 dry-run，写入前备份 |
| skyMini 部署 | 已完成 | 当前 Debug app 同步到 `/Users/skymini/Applications/mclash.app` |

## 架构确认

没有改动：

- ClashMeta/mihomo core 协议。
- 原 Dashboard。
- 原 Proxies 高级路径。
- 原 Profile 导入与更新路径。
- 原系统代理和 TUN 底层调用路径。

新增或扩展：

- `lib/custom/beginner_home.dart`
- `lib/custom/smart_proxy/`
- `Config.beginnerHomeProps`
- `BeginnerProxyTarget.type/countryCode/profileId/failoverTargets`
- Drift 表 `smart_proxy_probe_records`
- `tools/mclash_agent_config.dart`

数据库：

- 当前 Drift `schemaVersion = 3`。
- 新增表：`smart_proxy_probe_records`。
- 本地探测数据只保存连通性、延迟、国家、Profile、分组和节点，不记录真实 IP、访问内容或用户访问域名。

## 当前策略

手动节点：

- 用户手动选中的单节点是主线路。
- 正常情况下不自动跳走。

国家选择：

- 作为同国家备用池。
- 当前节点故障时，才在同国家候选内做兜底。

故障转移：

- 当前厂商或同国家候选不可用时使用。
- 优先同国家其它 Profile/厂商。
- 再跨国家或跨厂商。

主线路恢复：

- 只提醒，不自动切回。

## 文档同步

已同步文档：

- `AGENTS.md`
- `tools/README.zh-CN.md`
- `docs/zh-CN/mclash-agent-control-guide.md`
- `docs/zh-CN/release-final-check-2026-06-14.md`
- `PROJECT_PROGRESS_ROADMAP.zh-CN.md`

需要未来继续维护：

- 每次变更首页配置 schema 后，同步 `tools/mclash_agent_config.dart schema` 和 `tools/README.zh-CN.md`。
- 每次变更自动选择/故障转移策略后，同步 `docs/zh-CN/mclash-agent-control-guide.md`。
- 每次发布前更新本文件或新增新的 release final check。

## 验证清单

必须通过：

```bash
dart format lib/custom tools test/custom test/database
flutter analyze lib/custom tools test/custom test/database
flutter test test/custom test/database test/common
RUBYOPT=-rlogger flutter build macos --debug
```

本次实际检测结果：

| 检测项 | 结果 | 备注 |
| --- | --- | --- |
| `dart format tools/mclash_agent_config.dart` | 通过 | 0 changed |
| `dart run tools/mclash_agent_config.dart schema` | 通过 | schema 已输出三栏目标、`profileId` 和 `failoverTargets` |
| 文档关键词检查 | 通过 | 已清理过期数据库版本表述 |
| `flutter analyze lib/custom tools test/custom test/database test/common` | 通过 | `No issues found` |
| `flutter test test/custom test/database test/common` | 通过 | 244 个测试通过 |
| `RUBYOPT=-rlogger flutter build macos --debug` | 通过 | 生成 `build/macos/Build/Products/Debug/mclash.app` |
| `macos/Podfile.lock` 检查 | 通过 | 构建产生的 plugin checksum 噪声已恢复 |
| `tools/mclash_macos_release.sh` | 已准备，当前阻塞 | 脚本正确停止在缺少 `Developer ID Application` 证书；`mclash-notary` profile 当前也不存在 |

构建提示：

- Flutter 提示部分插件尚未支持 macOS Swift Package Manager：`flutter_js`、`hotkey_manager_macos`、`rust_api`、`screen_retriever_macos`、`setup`、`tray_manager`、`wifi_ssid`、`window_ext`。
- 这是上游插件未来兼容性提醒，本次 Debug 构建已通过。

如果修改模型或数据库：

```bash
dart run build_runner build --delete-conflicting-outputs
```

手动验证：

- 打开首页，确认三模式平级展示。
- 选择节点弹层内，切换厂商后直接显示节点列表。
- 选择节点后弹层不立即关闭，点击 `完成` 才关闭。
- 已选节点有明显水蓝色选中态。
- 国家选择只表示同国备用，不替代手动节点。
- 故障转移可以检测备用线路并保留结果。
- 日常代理启用后：rule + systemProxy on + tun off。
- 深度代理启用后：rule + systemProxy off + tun on。
- 自定义模式进入原 Dashboard。
- 首页不显示真实 IP。
- 网络速度模块显示流畅且不遮挡其它模块。
- macOS Dock / 顶栏 / 程序内 logo 使用同一个 morewater mark。

## skyMini 部署

当前部署位置：

```text
/Users/skymini/Applications/mclash.app
```

本次同步结果：

- 覆盖前备份：`/Users/skymini/Applications/mclash.app.backup-20260614-185620`
- 当前进程：`mclash` 和 `FlClashCore` 已启动。

同步命令：

```bash
rsync -a --delete build/macos/Build/Products/Debug/mclash.app/ \
  skymini:/Users/skymini/Applications/mclash.app/
```

启动命令：

```bash
ssh skymini 'open -a /Users/skymini/Applications/mclash.app'
```

注意：

- 每次覆盖前建议备份旧版 app。
- 远程截图可能受 macOS 屏幕录制权限限制，不能把截图失败当作 app 启动失败。
- Dock 图标可能受系统图标缓存影响；必要时重新打开 app 或刷新图标缓存。

## 已知风险

1. 真实 VPN 上游套餐余量取决于订阅响应是否提供流量信息；如果上游不提供，客户端无法凭空计算准确余额。
2. 国家识别主要基于节点名和分组名规则，命名异常时可能识别失败。
3. 跨 Profile 故障转移会切换当前 Profile，实机验证时应避免影响正在使用的通信 VPN。
4. 深度代理 TUN 权限仍依赖 macOS 系统权限弹窗，无法完全自动化绕过。
5. 当前 app 是 Debug 构建，不等于签名、公证后的正式发布包。
6. 站外网站分发必须使用 `Developer ID Application` 证书和 notarytool 凭据；当前 shell 未发现有效证书，因此不能完成最终公证 DMG。

## 后续路线

P0：

- 在本机钥匙串安装 `Developer ID Application` 证书。
- 保存 notarytool profile：`mclash-notary`。
- 运行 `tools/mclash_macos_release.sh` 生成已签名、公证、staple 的 DMG。
- 用真实订阅做一轮手动 smoke，记录国家识别和故障转移表现。
- 验证深度代理首次权限失败的引导路径。
- 验证套餐余量在不同上游订阅格式下的展示。

P1：

- 补首页 Widget 测试。
- 补多视口 UI 截图验收。
- 扩展国家识别修正入口。

P2：

- 做 release 签名、公证和 DMG 包。
- 增加候选禁用、固定节点、国家手动修正等高级治理能力。

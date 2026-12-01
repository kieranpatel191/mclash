# 本地验收与发布接续

本文保留 2026-10-01 早期未公证候选的历史记录。该候选已被 `0.9.0+2026100201` 正式版替代；当前交付已完成，见 [正式验收记录](RELEASE-20261002.md)。下文的阻塞与“未完成”均为当时状态。

日期：2026-10-01。结论：本地非提权候选验收通过，正式交付未完成。

## 候选身份

- Mclash `0.9.0+2026100101`，客户端构建 commit `15f8b22b5d699b0f9588d5d805336a494e82790b`。
- mihomo `v1.19.32-mclash.1`，引擎 commit `ee6853e416784c0e63e7551ab9896b6463cad51d`。保留旧 Dart IPC 与 Mclash 界面，并非完整迁移 FlClash 0.8.98 客户端。
- DMG SHA-256：`9a3ac2e17a9faa9692bd6e16ce9fd14a946af2682121804042577bef8b561b3a`。
- 内嵌已签名 Core SHA-256：`693e2ca426ec4ec8e1cedb961b2a1dd07acb3a1a92f0b357ffbfc6dc43775c34`。
- 构建清单在 App 的 `Contents/Resources/mclash-build.json`。dirty 标记为 true，原因是保留原工作区的 3 份交接文档修改；此次应用实现已提交。
- 桌面副本：`/Users/dalan/Desktop/Mclash-0.9.0-候选待公证-20261001/Mclash-0.9.0-2026100101-macos-arm64-UNNOTARIZED.dmg`。不是正式安装推荐包。

## 已执行

1. 完整 Dart 434 项、复审专项 31 项、Go 权限/路径测试通过；11 个修改文件分析无问题。真实 Core IPC 验证 provider 精确匹配、节点选择、错误响应、错误配置保留旧运行态、受限删除与关闭。
2. DMG 只读挂载成功；其中 App `codesign --verify --deep --strict` 通过；构建 commit 和签名后 Core 哈希相符。
3. 隔离 UI 使用相同客户端与 Core 二进制的验收副本，仅修改 Bundle ID 为 `com.follow.mclash.acceptance` 并重新签名。`CFFIXED_USER_HOME` 单独不能隔离 CFPreferences，因此不能直接据此启动正式标识副本。
4. 副本使用数据快照、独立偏好、端口 17890；sandbox 拒绝 `networksetup`、`osascript`、`launchctl` 执行及正式应用数据写入。没有触碰系统代理或请求管理员授权。
5. 首页启用日常代理后显示已连接与已生效；实际 HTTPS 请求 `gstatic=204`、无认证 OpenAI `401`。首页展示国家与延迟，不展示真实 IP；高级仪表盘仍可进入。
6. 主动终止候选 Core 后，首页恢复未连接，17890 监听消失；对应日志包含 IPC 断开与运行态清理。
7. UI 导出真实备份 ZIP，再使用兼容策略恢复全部数据，显示恢复成功；SQLite `integrity_check=ok`，2 个订阅保留，原有书签一致，restore 目录清理完成。
8. 发布脚本补充 `APP_ENV=stable` 后重新构建、签名；再次启动副本确认不再显示 PRE 标记。
9. 正式应用偏好与快照完全一致；系统代理前后完全一致，仍指向 127.0.0.1:7890。正式应用与原 Core 保持运行。
10. 官网仅本地更新版本说明与链接，1440/390 宽度 Playwright 检查无溢出、图片正常、校验面板可展开。预览显示“尚未正式发布”，未切换线上。

主要日志：`work/upgrade-20261001/final-tests.log`、`review-fixes-tests.log`、`review-fixes-analyze.log`、`stable-candidate-build.log`、`isolated-app.log`、`stable-isolated-app.log`、`website-qa.log`。测试 App、临时 Core、隔离数据副本和临时偏好在验收后清理，正式回滚快照保留。

## 阻塞及继续步骤

`notarytool history --keychain-profile skyapp` 返回 Apple HTTP 403：必要协议缺失或过期。需要账户持有人在 Apple Developer 账户中处理协议，不能通过重签名或换包名修复。

AppOps `release mclash --dry-run --skip-build` 在 `stapler validate` 处按预期失败；未提交线上发布任务。当前候选不含有效公证票据，不得标注“公证通过”。

协议处理后执行：

```bash
cd /Users/dalan/Documents/mclash-vpn/FlClash
xcrun notarytool history --keychain-profile skyapp
~/.codex/skills/appops/scripts/appops release mclash --dry-run
```

随后完成已公证同 Bundle ID 的实际安装、管理员授权/TUN、停止/重启及配置保留验收；通过后再 `appops submit mclash`，等待任务 success，检查网站、latest.json 和公网整包 SHA-256，交付正式桌面包。新一轮构建/公证会改变包哈希，不能沿用本文候选哈希。

未验证范围仍包括实际 setuid 宿主链路、TUN、休眠/切网、其他操作系统和其他 Mac；不由单元测试或隔离副本替代。原始回滚材料位于 `/Users/dalan/Documents/mclash-vpn/upgrade-backups/20261001/live-baseline`。

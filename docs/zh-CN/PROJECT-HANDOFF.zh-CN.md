# Mclash 新机恢复、构建与发布实操指南

更新于 2026-11-30（基线 `0.9.2+2026113001` / 内核 `mihomo v1.19.34-mclash.1`）。完整文档索引见 [文档中心](README.md)，版本校验值见 [交接状态](LATEST-STATUS-HANDOFF.zh-CN.md)，回滚方法见 [阶段版本与回滚手册](ROLLBACK-AND-RELEASES.zh-CN.md)。

## 在新 Mac 恢复或核对工程

1. 本机已验证工具链组合为 **Flutter `3.44.2`、Dart `3.12.2`、Go `1.27.4`、Rust `1.95.0`、CocoaPods `1.17.0`、Xcode `26.2`**（注意确保 `$HOME/.cargo/bin` 在 `PATH` 中位于 `/opt/homebrew/bin` 之前，以支持通用架构 `x86_64` 编译；执行 `flutter pub get --enforce-lockfile` 时勿设置非官方 `PUB_HOSTED_URL`）。
2. 若从干净 Git 仓库检出（若从历史离线交接包恢复则先运行 `python3 handoff/restore-git.py`），核对三个子模块状态与内核树哈希：[内核锁定说明](../../core/ENGINE.md)

   ```sh
   git status --short
   git submodule status
   git -C core/Clash.Meta rev-parse 'HEAD^{tree}'
   ```

   | 子模块 | 当前锁定提交 |
   | --- | --- |
   | `core/Clash.Meta` | `4c3a99e03c0fb4eaa76998290aab8a07a826c349`（`v1.19.34-mclash.1`） |
   | `plugins/flutter_distributor` | `cdeeef2d8f8325bb6ae0bc86b39f56e4325d1a58` |
   | `plugins/tray_manager` | `6163dc8f62f6f177a85072b0e1e2eee76fed54f0` |

   内核树哈希须为 `d79d0da43cafe5e80cad59340714d30a2a196e46`。若从官方 `MetaCubeX/mihomo` 重建，检出标签 `v1.19.34` 后依次 `git am tools/engine-patches/0001..0003*.patch` 即可精确复现同一树哈希。
3. 安装锁定依赖并编译 Core，随后构建桌面调试版。首次在新机器执行时，CocoaPods、Cargo 和 Go 会填充本机缓存。

   ```sh
   flutter doctor -v
   flutter pub get --enforce-lockfile
   bash plugins/setup/buildkit/run_build_tool.sh macos
   RUBYOPT=-rlogger flutter build macos --debug --no-pub
   ```

   Core 输出为 `libclash/macos/FlClashCore`。新环境可先验证隔离内核和 Dart 入口，再在测试机验证实际接管网络。[项目构建说明](../../AGENTS.md)

## 验证修复

在完成上述依赖安装与 Core 构建后，从工程根运行下列命令。`MCLASH_TEST_CORE` 让根测试使用刚编译的普通权限 Core；缺少该变量时，真实 Core 测试会被跳过。proxy 插件有独立测试入口。

```sh
(cd core && CGO_ENABLED=0 go test -tags with_gvisor ./...)
python3 tools/mclash_core_smoke.py libclash/macos/FlClashCore
MCLASH_TEST_CORE="$PWD/libclash/macos/FlClashCore" flutter test --no-pub
flutter test --no-pub plugins/proxy/test/proxy_test.dart
```

全局模式需要确认内置 `GLOBAL` 的实际出口、当前 Profile 的 `selectedMap`、重载后的选择和旧连接的处理。在隔离测试通过后，目标机应通过应用界面分别检查日常代理、深度代理和规则/全局切换。macOS 深度代理授权由正式签名应用安装与内嵌 Core 匹配的 `/Library/PrivilegedHelperTools/com.follow.mclash.core`。旧版要求更改应用包内 Core 属主与 setuid 的步骤已停用。[全局模式验收步骤](global-mode-20261002/README.md) · [macOS helper 约定](../../core/ENGINE.md)

旧运维工具 `tools/mclash-ctl health` 按历史测试机和旧的包内 Core 路径检查提权状态。在当前版本，请通过应用调起深度代理，核对独立 helper 与内嵌 Core 的签名及字节匹配，并验证实际 TUN 路由。[权限与生命周期的实测记录](upgrade-20261001/RELEASE-20261002.md)

## 接手开发时从哪里改

| 任务 | 入口 |
| --- | --- |
| 首页、节点/订阅选择、探测与护航 | `lib/custom/beginner_home.dart`、`lib/custom/smart_proxy/`、`lib/models/config.dart` |
| 路由、选择保存、配置应用 | `lib/providers/action.dart`、`lib/providers/global_route.dart`、`lib/providers/database.dart`、`lib/common/task.dart` |
| 桌面 IPC、引擎加载、权限 | `lib/core/`、`core/`、`core/ENGINE.md` |
| 备份或用户迁移 | `lib/common/backup_archive.dart`、`lib/database/` 和 [数据恢复验收](upgrade-20261001/RELEASE-20261002.md) |
| 官网文案、版本清单、发布 | `website/`、`tools/mclash_appops_build.sh`、`tools/mclash_macos_release.sh` 和 [网站维护说明](../../website/README.md) |

编辑 Riverpod、freezed/json_serializable 模型或 Drift 定义后，从根目录执行 `dart run build_runner build --delete-conflicting-outputs`，核对生成差异并跑相应测试。保留个人运行数据的迁移应使用应用备份流程。新装环境单独导入接手人自己的有效订阅或配置。

## 复核制品与准备下次发布

随交接包的正式 DMG 可直接校验。工程压缩包、应用压缩包以及 DMG 各自有独立的 SHA-256；下列值只用于正式 arm64 DMG。

```sh
artifact=dist/macos-release/Mclash-0.9.1-2026100202-macos-arm64.dmg
shasum -a 256 "$artifact"
xcrun stapler validate "$artifact"
spctl -a -vv --type open --context context:primary-signature "$artifact"
```

期望 DMG 摘要为 `f900956d75e5907ed0b432ae6c1117514efc88828330ac08eeb2e7775381bc75`。检查新生成的安装包时，使用该批次独立的构建清单与签名记录。

下次发版先同步 `pubspec.yaml`、`website/VERSION`、`website/release-notes.txt`。将随包 `handoff/appops-mclash.json` 内的 `projectDir` 与 `websiteDir` 指向新机器的目录，使用已配置的 AppOps 执行机、Developer ID 和 Keychain 公证凭据注册工程。签名构建脚本以 `--offline --enforce-lockfile` 使用已准备好的 Flutter 缓存。预演从 `appops release mclash --dry-run` 进入，正式发布走 `appops submit mclash`，以任务成功、对应 release.json 和完整下载的摘要为验收依据。[正式发布样例](global-mode-20261002/README.md) · [官网维护流程](../../website/README.md)

截至该版本记录，fengbook 的原位升级与真实订阅验证仍待完成。接手新设备时，先核对应用 build、已有配置备份及 rule 模式基线，再验证 global、重启与重载。历史机器清理、SSH 别名及旧包内提权方式均不属于新设备恢复步骤。[交接状态](LATEST-STATUS-HANDOFF.zh-CN.md)

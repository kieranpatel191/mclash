# Mclash 源码模块与运行链路速查（Architecture Map）

2026-12-04 按 `0.9.17+2026120401` 基线同步。应用标识为 `com.follow.mclash`，内核版本为 **`mihomo v1.19.34-mclash.1`**（`sing-tun v0.4.29`）。深层状态机、特权安全与并发门闩设计见 [系统高层设计 HLD](HLD.zh-CN.md) 与 [分层架构详解](LAYERED-ARCHITECTURE-DESIGN.zh-CN.md)，产品交互与分流规则见 [产品需求 PRD](PRD.zh-CN.md)，版本状态见 [交接入口](LATEST-STATUS-HANDOFF.zh-CN.md)。

## 从一次点击到一次网络请求

用户在首页选中订阅和日常代理后，Flutter 把意图交给 Riverpod 的 SetupAction。它准备订阅配置和选择映射，通过 CoreController 提交给本机 Go 内核，等待配置应用和监听启动。桌面 ProxyManager 根据运行状态设置系统代理。应用程序的网络请求随后从系统代理端口进入 mihomo，按规则或全局出口转发。改用深度代理时，请求经 TUN 进入内核。IPC 携带控制命令和运行事件，业务流量经代理端口或虚拟网络接口传送。

| 层次 | 职责与主要入口 |
| --- | --- |
| 界面与生命周期 | [main.dart](../../lib/main.dart) 初始化桌面 Rust 组件和 ProviderContainer。[application.dart](../../lib/application.dart) 挂载管理器，调度订阅更新和线路探测。[beginner_home.dart](../../lib/custom/beginner_home.dart) 管理日常、深度及原 Dashboard 的入口。 |
| 状态与操作 | [config.dart](../../lib/providers/config.dart) 管理可持久化设置，[app.dart](../../lib/providers/app.dart) 保存运行状态，[state.dart](../../lib/providers/state.dart) 派生界面与平台状态。[action.dart](../../lib/providers/action.dart) 实现订阅操作、配置应用、启停、选点及备份恢复。 |
| 配置编译 | [task.dart](../../lib/common/task.dart) 将订阅、用户覆盖、规则和启用的场景合成为运行 YAML，返回内容摘要和实际场景路由名。SetupAction 在确认订阅、设置和运行意图仍有效后提交。 |
| 平台控制 | [CoreController](../../lib/core/controller.dart) 经 [CoreHandlerInterface](../../lib/core/interface.dart) 调用桌面进程或 Android 服务。[CoreManager](../../lib/manager/core_manager.dart) 接收事件，[ProxyManager](../../lib/manager/proxy_manager.dart) 同步桌面系统代理。 |
| 网络执行 | [action.go](../../core/action.go) 按方法分派请求，[hub.go](../../core/hub.go) 和 [common.go](../../core/common.go) 应用配置、代理选择与连接操作。[go.mod](../../core/go.mod) 指向项目随附的 [mihomo 源码](../../core/Clash.Meta)，负责协议、规则、DNS、代理连接与 TUN。 |

## 进程与权限

| 平台 | 应用如何调用内核 |
| --- | --- |
| macOS、Linux | [CoreService](../../lib/core/service.dart) 通过 [Rust IPC](../../plugins/rust_api/rust/src/api/ipc.rs) 建立 Unix 域套接字。独立进程 FlClashCore 回连，双方交换带长度前缀的 JSON 消息，Dart 将回执按请求 ID 配对，并转发异步事件。[Go 端收发](../../core/server.go) |
| Windows | 复用桌面 CoreService 和 Rust IPC，通过 Windows 命名管道连接独立内核。提升权限由 [Rust helper 服务](../../services/helper) 承担。[命名管道实现](../../core/dial_pipe.go) |
| Android | [CoreLib](../../lib/core/lib.dart) 经 [MethodChannel](../../lib/plugins/service.dart) 调用原生服务，再通过 [JNI](../../android/core/src/main/cpp) 调用 Go 共享库 libclash.so。Android 服务控制 VPN 生命周期。 |

macOS 日常代理使用 App 包内普通权限的 FlClashCore。深度代理所需的特权内核经管理员授权安装到 `/Library/PrivilegedHelperTools/com.follow.mclash.core`。应用每次核对签名、文件权限和随包内核字节（`cmp -s`）；内核更新后自动提示升级匹配的 helper。`CoreController.init` 在初始化内核前对用户数据目录注入幂等 APFS 继承 ACL（`System.grantHomeDirAccess`），保证 `root` 写出的缓存和 `.mrs` 规则集对当前用户始终可读写；macOS TUN DNS 通过 `tun.dns-mode: "native"` 交由 `SCDynamicStore` 动态托管并在进程退出时由 `configd` 自动回收。[安装与选择实现](../../lib/common/macos_core_helper.dart) · [内核权限契约](../../core/ENGINE.md)

## 配置、持久化与恢复

| 数据 | 保存位置与读取方 |
| --- | --- |
| 应用偏好 | [Preferences](../../lib/common/preferences.dart) 通过 SharedPreferences 写入 Config，包含当前订阅 ID、网络与 VPN 设置、首页书签、每个订阅的模式和场景偏好。macOS 正式版所在偏好域为 com.follow.mclash。 |
| 订阅元数据、选择和规则 | 应用支持目录内的 database.sqlite，由 [Drift](../../lib/database/database.dart) 管理，schema 版本为 3（已启用 `WAL` 并发日志与 `busy_timeout = 5000`）。七张表分别保存订阅、脚本、规则、订阅规则关联、代理组、图标和探测样本。[Profiles](../../lib/database/profiles.dart) 的 selectedMap 保存该订阅的代理组选择。 |
| 订阅正文、脚本、运行配置 | macOS 正式版位于用户目录下的 Library/Application Support/com.follow.mclash。profiles 保存订阅 YAML，scripts 保存脚本，config.yaml 是应用生成的当次内核运行配置。Geo 文件首次初始化时从 assets/data 复制。各平台路径依照 [AppPath](../../lib/common/path.dart) 解析。 |
| 当前出口与健康记录 | 内核 groups.now 反映实际选择，首页结合活动场景映射解析最终出口。稳定性样本在本机保留 14 天，按订阅、国家和节点读取。[场景运行状态](../../lib/providers/lane_routes.dart) · [探测仓库](../../lib/custom/smart_proxy/smart_proxy_provider.dart) |
| 用户数据备份 | BackupAction 汇集结构化数据和关联文件，支持本地 ZIP 及用户配置的 WebDAV。恢复先校验归档成员，再按兼容合并或覆盖策略写入。[归档校验](../../lib/common/backup_archive.dart) · [恢复回归](../../test/database/restore_test.dart) |

## 路由与智能护航

**流量接管。** 日常代理通过系统代理接入，深度代理通过 TUN 接入；自定义模式进入原 Dashboard。进入内核后的转发策略由 rule、global 或 direct 决定。设备具备 TUN 权限、内核监听成功、请求走到预期出口是三个独立的检查点。

**全局模式。** 对手动 Selector，应用先在 mihomo 自带的 GLOBAL 中恢复当前订阅保存的选择。如果是第一次切换，则根据已明确选择的组寻找有效出口。应用检查嵌套组、实际选中成员和循环，保留显式选定的 DIRECT；自定义自动策略继续由引擎管理。SetupAction 串行处理配置写入、出口应用与回读、模式更改及 selectedMap 持久化，根据 closeConnections 处理旧连接，随后更新界面。重载全局配置时先以 rule 装载，确认出口再启用 global；桥接层在发布新代理对象前恢复选择。切订阅、取消、回执超时或保存失败均有专门处理。[出口选择](../../lib/providers/global_route.dart) · [设计与真实内核验收](global-mode-20261002/README.md)

**主线路。** manual 锁定用户选择，探测异常时提示。autoCountry 在当前国家范围内核实可用候选；跨订阅自动接替只尝试用户配置在 failoverTargets 中的同国线路。选择器可列出其他国家的候选，后台自动接替会再过滤。候选应用、实测及内核选中状态确认后才记录成功。恢复主线时只提示，用户手动操作、退出首页控制或切订阅会使旧探测失效。[探测及候选执行](../../lib/custom/smart_proxy/smart_proxy_provider.dart) · [评分](../../lib/custom/smart_proxy/smart_proxy_scoring.dart) · [并发回归](../../test/custom/async_control_test.dart)

**场景分流与 AI 护航。** [ai_shield](../../lib/custom/ai_shield) 与流媒体可绑定专属出口，国内直连规则指向 DIRECT。生成器将场景规则排在通用规则之前，并对新增组名及规则提供方名称避让重名。流媒体专线在静态节点消失且无可加载提供方时降级 DIRECT；AI 护航（`LaneScene.ai`）默认联动启用深度代理（TUN）+ `127.0.0.1:27890` 禁 UDP 专口 + `Mclash-AI-Relay` 两跳家宽中转，并在节点失效或熔断时严格锁定 `REJECT`（绝不降级 `DIRECT`）。界面在配置生效后使用实际组名和内核运行选择显示出口。[编译实现](../../lib/common/task.dart) · [分流回归](../../test/custom/lane_injection_test.dart) · [AI 护航回归](../../test/custom/ai_shield_test.dart)

## 构建、发布与回归入口

客户端、Go 桥接、mihomo 子模块是三个可独立演进的源码层。当前客户端基线版本为 `0.9.17+2026120401`（见 [阶段版本与回滚台账](ROLLBACK-AND-RELEASES.zh-CN.md)）。`core/Clash.Meta` 子模块锁定在官方 `v1.19.34` 之上的兼容提交 `4c3a99e03c0fb4eaa76998290aab8a07a826c349`，源码树哈希为 `d79d0da43cafe5e80cad59340714d30a2a196e46`（由 `tools/engine-patches/` 下 `0001..0003` 三个补丁可重放生成）。另有 `flutter_distributor` 和 `tray_manager` 两个子模块。[引擎锁定与重建](../../core/ENGINE.md) · [上游无损升级规范](UPSTREAM-UPGRADE-STRATEGY.zh-CN.md) · [子模块声明](../../.gitmodules)

跨平台构建由 [setup.dart](../../setup.dart) 和 [buildkit](../../plugins/setup/buildkit) 协作。macOS 正式入口是 [AppOps 项目清单](../../website/appops-project.json)，它调用 [Apple Silicon 构建脚本](../../tools/mclash_appops_build.sh)。发布脚本按锁文件解析依赖，构建 Go 与 Flutter，执行包内内核 smoke 与全局模式测试，签名并在 App 内记录源码身份与内核哈希，随后公证 App 和 DMG。构建身份记录需要客户端与引擎各自的 Git 信息。发布机的签名和公证身份来自其钥匙串。[发布脚本](../../tools/mclash_macos_release.sh) · [构建清单实现](../../tools/mclash_build_manifest.py)

官网位于 [website](../../website)，静态模板、版本文件和 AppOps 制品元数据经 [publish.py](../../website/publish.py) 生成下载页、指南和面向用户的架构页。客户端仅接受 Mclash stable 且含本域 Mac 下载项的最新版本清单，比较版本与 build 后提示用户去官网下载。[更新模型](../../lib/models/mclash_release.dart)

| 修改区域 | 建议先运行或查阅 |
| --- | --- |
| Flutter 状态、模型及 UI | 根目录运行 `flutter test`；本地 proxy 插件另跑 `flutter test plugins/proxy/test/proxy_test.dart`。 |
| 全局出口、重载、旧连接处理 | [模式用例](../../test/providers/global_mode_test.dart)、[真实内核用例](../../test/core/global_mode_real_core_test.dart)。后者用 MCLASH_TEST_CORE 指定实际构建的内核路径。 |
| Go 桥接与核心 | core 目录运行 `CGO_ENABLED=0 go test -tags with_gvisor ./...`。按 [ENGINE.md](../../core/ENGINE.md) 构建内核后运行本地回环 smoke。 |
| 安装和系统接管 | 对照 [macOS 安装验收](upgrade-20261001/RELEASE-20261002.md) 的签名、helper、启停和真实路由检查。0.9.1 已记录的验证范围与仍待实机验收事项见 [全局模式记录](global-mode-20261002/README.md)。 |

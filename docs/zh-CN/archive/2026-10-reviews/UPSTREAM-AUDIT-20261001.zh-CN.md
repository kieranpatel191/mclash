# Mclash 上游更新、架构与内核审查

审查日期：2026-10-01，Asia/Shanghai。

后续复核：见 [Matt Code Review](MATT-CODE-REVIEW-20261001.zh-CN.md)。该复核补充了当前版本的数据、权限及控制状态问题，并调整了执行顺序：先修复并验证基线，再比较“保留旧 IPC 的内核适配”与“成套迁移新适配层”两条路线。下文的版本差异仍有效，迁移顺序需结合复核结论执行。

结论：可以吸收上游能力并保留 Mclash 定制功能，但不能直接安装原版 FlClash、直接替换 FlClashCore 或只更新 mihomo 子模块。推荐先修更新渠道和回归基线，再在隔离分支迁移 FlClash v0.8.98 配套的适配层与内核，最后单独评估 mihomo v1.19.32。此次完成审查与现有版本测试，未合入业务改动、编译升级候选、替换已安装软件或更新网站安装包。

## 1. 实际版本关系

| 层次 | 本地/目标 | 本次证据 |
| --- | --- | --- |
| Mclash 当前源码 | 0.8.93+2026062501，ed11a1b，定制冻结 v1.0.2 | pubspec.yaml、HEAD、现有冻结标签 |
| 原版客户端基线 | FlClash v0.8.93 | 本地 Git 历史与改版 diff |
| 当前 mihomo 分支 | chen08209/Clash.Meta 的 FlClash 适配分支 | .gitmodules、core/go.mod 的 replace |
| 当前核心固定提交 | 7bdcd60da9db10b681d7507af96d4fad797f3774 | 子模块 HEAD；提交日期 2026-05-17 |
| 截图提示的客户端 | FlClash v0.8.98，7c61c90ac20493b474d19c75ec96262b478b4b88 | 2026-09-14 官方发布、Git 标签 |
| v0.8.98 固定内核 | 70f0570405c3c2c47bb113b88db95006d239b346 | 上游标签的 core/Clash.Meta gitlink；提交日期 2026-08-23 |
| mihomo 官方最新稳定版 | v1.19.32，88dcbf7f1614a67c3b36b848ee3592dfa92ada36 | 官方 latest 发布页及 Git 标签 |

FlClash v0.8.98 和 mihomo v1.19.32 是不同项目的版本。v0.8.98 并未固定到 9 月底的 mihomo 最新版本。不能从客户端弹窗推断它已包含全部最新内核能力。

本次只更新了用于审查的远程引用：`origin/audit-v0.8.98`、内核仓库的 `audit/mihomo-v1.19.32`。当前分支、核心子模块检出提交和用户配置均未切换。Git 获取过程中子模块的 origin/FlClash 远程引用发生上游强制更新，进一步说明必须固定提交，不能以浮动分支作为发布依据。

## 2. 优先发现

### P1：更新入口仍属于原版 FlClash

- `lib/common/constant.dart:59` 的 repository 为 chen08209/FlClash。
- `lib/common/request.dart:73` 查询该仓库 latest，并只比较语义版本。
- `lib/providers/action.dart:99` 的“前往下载”打开原版 GitHub 下载页。
- `lib/common/utils.dart:218` 用宽泛的连字符正则提取发布说明，把上游 HTML 注释和结构化 changelog 标记也显示出来，解释了截图中的异常文本。

影响：提示的是原版更新，不是已验证的 Mclash 更新；用户下载会获得不同 Bundle ID 的原版程序，存在绕开我们定制功能与部署约定的风险。相同语义版本、不同 build 的 Mclash 修复版也不能靠当前比较逻辑可靠提示。

建议：Mclash 更新查询改读自有域名的版本清单，比较 version 和 build，检查 project/platform/architecture，下载入口限于正式发布渠道。上游版本只用于开发审查，不直接作为用户升级源。GitHub 仓库链接仍可保留在开源致谢中，不应全局替换 repository 常量影响其他用途。

### P1：数据库 schema 3 已发生分叉

我们的 `lib/database/database.dart:45` 使用 schemaVersion=3，from<3 创建 smart_proxy_probe_records。上游 v0.8.98 同样使用 schemaVersion=3，但 from<3 增加 profiles.match_target。

如果移植上游模型却维持版本 3，已有 Mclash 数据库不会运行新增列迁移，查询新字段会失败。合入时应使用新的统一版本，例如 schema 4，按表/列存在性执行幂等迁移，兼容旧版 schema 2、Mclash schema 3、上游 schema 3，并保留智能探测记录。不能用删除用户数据库解决升级问题。

### P1：Core 二进制与适配层不是可互换组件

- 旧 Go `core/action.go:10` 使用 Action/ActionResult，消息字段为 data/code。
- 新 Go `core/method.go` 使用 MethodCall/MethodResponse，消息字段为 arguments/result/error。
- 旧 Dart `lib/core/service.dart:160` 发送 Action 并期待 ActionResult；新客户端增加 desktop/rpc_client、lifecycle、launcher、process_probe 等模块。
- 旧 `core/hub.go:350` 调用 UpdateMMDBWithPath、UpdateASNWithPath、UpdateGeoIpWithPath、UpdateGeoSiteWithPath；新固定内核已删除这些函数，改为带事件和取消支持的 Geo 更新机制。
- 我们依赖 FlClash 分支中的 GetProxyNameList、StopListener、AllProxies、统计补丁等接口；纯 MetaCubeX/mihomo 发布二进制不提供这套宿主 IPC。

因此，只换官方 mihomo 二进制没有宿主协议，只替换新 FlClashCore 也有协议不匹配；仅提升子模块会遇到已删除接口。必须成套迁移，或维护明确的旧协议兼容适配层。

### P1（迁移风险）：保留自己的 macOS 授权修复

我们的 `lib/common/system.dart:88` 会拦截 App Translocation，并在授权后回读真实 root/setuid 权限。上游 v0.8.98 的相应 macOS 分支仍以 osascript 退出码判断成功。整体覆盖该文件会丢失已经修复的行为。该文件也是模拟合并中的冲突点。

### P2：配置模型尚不具备最新 TUN 能力的完整入口

本地 `lib/enum/enum.dart:123` 仅有 gvisor/system/mixed；`lib/common/task.dart:140` 会显式覆盖生成配置中的 tun.stack。最新 mihomo 增加 mips 和 congestion-controller，并改变默认协议栈。只更新内核并不会让我们自动使用新默认值，因为本地仍写入 mixed；也不能在未适配枚举、序列化和配置生成前承诺新栈可用。

### P2：升级前的测试基线需要修复

执行：

```bash
flutter test --no-pub test/custom \
  test/database/smart_proxy_probe_records_test.dart \
  test/models/config_test.dart test/models/profile_test.dart
```

结果为 54 项通过、2 项失败，共 56 项：

1. `test/models/config_test.dart:191` 仍断言默认只有两家推荐，实际产品默认已是四家。这是测试预期落后于已确认的产品配置。
2. `test/database/smart_proxy_probe_records_test.dart:111` 使用 2026-06-13 固定样本；`SmartProxyProbeRepository.put` 在 `lib/custom/smart_proxy/smart_proxy_provider.dart:54` 按实际 DateTime.now 清理 14 天前记录。当前运行时样本会被清理，使持久历史故障转移测试得到 keepCurrent。应注入一致的可控时钟或修正夹具时间，不应改变真实保留期来让测试变绿。

这两项失败发生在当前未升级源码，不能归因于上游。已通过范围包括定制模式控制、场景规则注入、智能评分及部分配置/数据库测试；不是完整测试套件，也不是升级后实机验收。

## 3. 上游主要更新

### FlClash 客户端

| 版本 | 主要内容 | 对 Mclash 的判断 |
| --- | --- | --- |
| 0.8.94 | macOS 性能、全局 UA 配置入口、内核更新、Linux 静默启动等 | Mac 性能与配置能力有价值；我们的模型/生成配置本来已有 global-ua，不能把整个能力说成从无到有 |
| 0.8.95–0.8.96 | Core service、窗口与焦点、连接轮询、图标加载、Windows 整组测速等 | 可分项评估；部分已与后续生命周期重构耦合 |
| 0.8.97 | IPC/进程生命周期、应用层、Provider/模型/数据库、桌面插件和构建、Android VPN 生命周期、代理认证与 UI 重构 | 最大迁移量；应吸收可靠性和数据层变化，保留我们的品牌和定制交互 |
| 0.8.98 | Geo 更新完成后刷新文件大小/时间；Windows Modern Standby 下半写 IPC 帧恢复 | 截图这两项属修复。Geo 修复依赖新的完成事件；Windows 修复不是 Mac 新加速能力 |

v0.8.93 → v0.8.98：966 个文件变化，108,830 行增加、40,180 行删除，含生成代码、测试和文档，不能把行数直接理解为业务重写量。`git merge-tree --write-tree --name-only HEAD origin/audit-v0.8.98` 返回 38 个冲突文件；未将合并结果应用到工作区。即使自动合并的文件也可能有语义冲突，例如 makeRealProfileTask 从 VM2 返回值改为命名 record，以及新配置认证字段与我们的 lanes 注入接线。

### mihomo 引擎

从本地固定内核到 FlClash v0.8.98 固定内核，Git 可见 274 个新增可达提交；其中主线父提交区间为 273 个，另有 FlClash 适配补丁。重点新增/改进包括：

- 协议与组网：Snell 4/5、ShadowQUIC、ZeroTier、AmneziaWG 更新，以及 OpenVPN 的密码套件、重协商等兼容改进。
- 网络处理：H2C/QUICv2 嗅探、TLS/QUIC 分片处理、DNS 响应和网络恢复修复。
- 规则与策略：选择组默认选项、空组回退、provider override 表达式等。
- 资源与稳定性：AllProxies 缓存和并发保护，减少大型订阅反复构建代理映射的分配；Geo 更新事件和取消机制。

最新官方 mihomo v1.19.32 又在这之后包含新一轮变化，例如 MIPS TUN 栈/拥塞控制选项、按入站用户保持负载均衡会话，以及 AnyTLS/OpenVPN/UDP/连接关闭相关修复。更晚主线还涉及 EasyTier、域名规则匹配和内存优化等。是否可用取决于选定提交、适配层、配置入口与服务端支持，不能承诺升级后所有现有节点都会更快。

## 4. 我们的架构与保留边界

```mermaid
flowchart TD
  A[Morewater 首页 / 日常与深度模式] --> B[Riverpod 动作与状态]
  S[同国智能护航 / 手动锁定] --> B
  D[Drift 配置与探测历史] --> S
  B --> C[配置生成 / AI与流媒体等场景规则注入]
  C --> E[CoreController]
  E --> F[Dart IPC / Rust传输层]
  F --> G[FlClash Go 宿主适配层]
  G --> H[FlClash 适配版 mihomo]
  H --> I[代理监听 / DNS / TUN]
```

本地相对 v0.8.93 的 `core/`、`lib/core/`、`plugins/setup/` 没有定制 diff，这是分层升级的有利条件。主要定制集中在：

- `lib/custom/beginner_home.dart`：5,967 行，首页、模式切换与定制交互。文件较大，迁移不宜顺便整体重写。
- `lib/custom/smart_proxy/`：评分、探测、同国故障转移，依赖 CoreController 和持久历史。
- `lib/common/task.dart`、`lib/models/state.dart`、`lib/providers/action.dart`：场景规则从状态到真实 YAML 的完整通路。
- `lib/models/config.dart`、Drift 数据库：定制模式、四家推荐、预设、探测历史。
- `lib/common/system.dart`、macOS Bundle ID 和品牌资产：授权验证、应用身份、数据隔离与图标。

必须保留的合同：com.follow.mclash；日常/深度/自定义三模式；自定义进入原高级页面；手动锁定不被自动覆盖；同国故障转移不擅自跨国；场景分流不覆盖原订阅组；四家推荐及用户编辑结果；既有订阅和偏好；macOS 提权回读与 App Translocation 处理。

## 5. 推荐吸收顺序

1. 建立可信基线：修自有更新通道、两项失效测试，增加构建清单记录 Mclash 版本、FlClash 基线、mihomo 提交、工具链和包哈希。
2. 以 FlClash v0.8.98 固定的 70f05704 为第一轮迁移目标，成套吸收 Go 宿主、Dart IPC、生命周期、Rust 桥接、配套插件和构建变化。保留我们的 UI 和上述合同，不照搬原版安装包。
3. 完成数据库统一新版本迁移，重新生成 Drift/Freezed/Riverpod 代码，迁移自定义状态和 makeRealProfileTask 调用点；验证订阅配置、规则优先级和已有数据保留。
4. 第一轮 Mac 候选稳定后，再单独更新到 mihomo v1.19.32，并保留 FlClash 专用补丁。新增 MIPS/拥塞控制先作为可选能力实测，保持既有配置可回退。
5. 测试通过后才由 AppOps 提升 build、签名、公证并发布到 mclash.morewater.top；本次没有执行该步骤。

工具链也需独立准备：本机此次 Flutter 3.44.2 / Dart 3.12.2 / Go 1.25.6；上游 v0.8.98 的 lock 要求 Dart >=3.13.0，其构建工作流固定 Flutter 3.47.1 / Go 1.26.4。不能仅凭 pubspec 的较宽 SDK 下限判断本机已满足整套构建要求。本次没有全局升级工具链。

候选验收至少包括：三类旧库迁移、配置与订阅保留、IPC 超时/断连/重启、日常代理、管理员授权后 TUN、休眠唤醒与网络切换、同国故障转移及手动锁定、场景规则注入、Geo 完成事件、登录启动、arm64 构建和签名公证。Windows 专属修复需 Windows 实机，不能用 Mac 单测代替。

## 6. 来源与复现

- [FlClash v0.8.98 发布](https://github.com/chen08209/FlClash/releases/tag/v0.8.98)
- [FlClash v0.8.98 Changelog](https://github.com/chen08209/FlClash/blob/v0.8.98/CHANGELOG.md)
- [v0.8.97 架构更新](https://github.com/chen08209/FlClash/releases/tag/v0.8.97)
- [mihomo v1.19.32 发布](https://github.com/MetaCubeX/mihomo/releases/tag/v1.19.32)
- [新宿主协议](https://github.com/chen08209/FlClash/blob/v0.8.98/core/method.go)
- [上游数据库迁移](https://github.com/chen08209/FlClash/blob/v0.8.98/lib/database/database.dart)
- [上游固定内核适配提交](https://github.com/chen08209/Clash.Meta/commit/70f0570405c3c2c47bb113b88db95006d239b346)

GitHub CLI 未登录，公共 API 请求返回 403；已改用官方发布页面和成功获取的 Git 标签/提交完成核查。无凭据变更。审查结论来源于实际源码差异和测试结果，不是只翻译更新弹窗。

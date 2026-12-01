# TDD 证据

本次先复现，再逐条加入行为回归并修复。以下 Red/Green 来自实际运行，不是静态推测。

## 第一条真实复现

使用当时正式版 `/Applications/Mclash.app/Contents/MacOS/FlClashCore`，隔离 home、随机回环 mixed-port、本地 HTTP 目标和代理，不启用系统代理或 TUN。

```text
rule_route: PROXY
global_before: DIRECT
global_after: DIRECT
global_route: DIRECT
AssertionError: Global mode silently routed the request DIRECT
```

相同夹具只增加 changeProxy(GLOBAL, Main)：

```text
global_after: Main
global_route: PROXY
```

工具 `tools/mclash_global_mode_smoke.py` 默认保留旧的“只写 mode”序列作为反例，预期断言失败；`--select-global` 是内核能力对照。它不代表修复后的应用操作。正式回归通过 Flutter 应用入口驱动真实内核：

```sh
MCLASH_TEST_CORE=/absolute/path/to/FlClashCore \
flutter test --no-pub test/core/global_mode_real_core_test.dart

MCLASH_TEST_CORE=/absolute/path/to/FlClashCore MCLASH_TEST_PROVIDER_ONLY=1 \
flutter test --no-pub test/core/global_mode_real_core_test.dart
```

## Red → Green

| 行为 | Red 关键结果 | 修复后 |
| --- | --- | --- |
| 应用切 global，选中既有 Main | 期望 Main，实际 DIRECT | 通过，运行选择与保存映射均为 Main |
| 内核拒绝 mode | 期望 rule，实际 UI global | 通过，不保存成功状态并恢复旧出口 |
| 查询期间切 Profile | 期望 false，实际 true | 通过，旧操作失效 |
| global 回执晚于新 rule 请求 | 期望实际 rule，实际 global | 通过，最后一次请求生效 |
| 首页选点、未打开代理组标签 | 期望成功，实际失败 | 通过，沿用唯一明确选择或首页预设 |
| 延迟设置写入 | 期望实际 global，实际 rule | 通过，写入串行并读取最新参数 |
| 保存失败 | 期望 false，实际 true | 通过，等待持久化回执 |
| GLOBAL→Main 内层节点失效 | 期望拒绝隐式直连，实际成功 | 通过，检查嵌套实际链 |
| 选点执行后确认/回执失败 | 期望旧 Other Node，实际 Main | 通过，写前记录补偿状态 |
| 重复 global 中途取消 | 期望旧 Other Node，实际 Main | 通过，恢复同运行实例的旧出口 |
| 保存期间切 Profile/停止 | 期望原映射不变，实际新增 GLOBAL=Main | 通过，持久化恢复不依赖 Profile 仍激活 |
| 反向保存失败 | 期望旧出口，实际 Main | 通过，补偿步骤独立执行并汇总错误 |
| IPC 无回执 | 期望错误，实际成功空字符串 | 通过，不再把 null 当成功 |
| 旧版 global 状态完整加载 | 期望 PROXY，真实请求 DIRECT | 通过，先加载 rule，再确认全局出口 |
| YAML 相同但运行选择丢失 | 期望 PROXY，真实请求 DIRECT | 通过，全局恢复不被 MD5 缓存跳过 |
| 默认关闭旧连接 | 期望持久隧道 CLOSED，实际 OPEN | 通过，按现有设置处理连接 |

自定义 GLOBAL 自动策略、用户明确 DIRECT、有效节点保持，以及移除旧组后的明确重新选组另有兼容回归。

## 内核重载顺序

命令：

```sh
cd core
CGO_ENABLED=0 GOPROXY=off GOSUMDB=off \
go test -mod=readonly -tags with_gvisor \
-run '^TestSetupConfigSelectionBeforeRunning$' -count=1 -v .
```

初始 Red：

```text
Running before setup returned: GLOBAL chain = [GLOBAL DIRECT], want [GLOBAL Main Fixture B]
FAIL core 0.932s
```

仅提前选择、尚未处理二次缓存回放时再次 Red：

```text
GLOBAL chain = [GLOBAL Main Fixture A], want [GLOBAL Main Fixture B]
GLOBAL chain = [GLOBAL Main Fixture A], want [GLOBAL DIRECT]
```

最终 6 个子场景全部通过：DIRECT 基线、provider-only 嵌套恢复、明确 DIRECT、应用映射优先于缓存、缺省映射恢复缓存、明确 DIRECT 优先于缓存。测试同步观察 Running 之后、setup 返回之前的真实 Unwrap 链。

两轮独立复审提出的 P1/P2 均已转成回归并修复；最后一轮只读复核关闭了持久化与补偿两个 P2，没有据此宣称所有平台或所有真实订阅均已验收。

# Mclash 专业审查：Matt 双轴 Code Review

日期：2026-10-01，Asia/Shanghai。对象：当前 Mclash 改版、未提交的发布代码及 `UPSTREAM-AUDIT-20261001.zh-CN.md` 升级计划。

结论：原计划对上游版本、IPC 不兼容和数据库分叉的判断基本成立，但不能据此直接开始全面迁移。当前版本存在数据恢复、场景路由、异步控制和高权限边界问题。应先建立能暴露这些问题的回归基线、修复数据/状态控制，再用小范围技术验证选择迁移路线。

本次仅新增报告与隔离复现材料，没有修复生产代码、升级内核、触碰真实订阅/数据库、变更系统代理或重新发布安装包。

## 范围与方法

- 使用 `/Users/dalan/.agents/skills/code-review/SKILL.md`（Matt Pocock）的 Standards/Spec 双轴方法，两个独立子审查并行执行，主审复核证据。
- 固定点沿用本任务已确定的改版起点 `v0.8.93`（45015f8）；HEAD 为 ed11a1b。比较命令：`git diff v0.8.93...HEAD`，134 文件变更。
- 标准来源：项目 AGENTS.md、现行交接合同；规格来源：PRD_STABILITY_SMART_SELECTION.zh-CN.md、现行交接文档和上一份升级计划。旧 PRD 的跨国兜底描述与后续“严格同国”决策冲突时，采用后者。
- 此次有本地 PRD 和明确计划，不需要查询或创建远程 Issue；没有运行与审查无关的 tracker 初始化或修改 AGENTS/CLAUDE 配置。
- 独立审查维度保持分开，下面不把两条轴混成一个排名。主审额外检查上游继承的备份、IPC、生命周期和发布路径。
- P1：优先修复，会影响数据、路由或控制正确性；P2：特定条件下的行为缺陷或发布风险。没有把文件长、重复代码等主观 code smell 当成独立 bug。

## Standards

独立审查发现 4 项行为缺陷，主审复核后保留原顺序。

### STD-1 / P1：provider 节点被误判失效并转为直连

位置：`lib/common/task.dart:289`、`:314`、`:323`。

节点合法性集合只收集顶层 proxies、组名和内置名称。对 proxy-providers/use 订阅，运行时能选择的 provider 节点不在集合中，启用 AI/流媒体专线后生成仅包含 DIRECT 的组。

违反保留原订阅语义和场景选定出口的合同。主审调用真实 makeRealProfileTask，确认 provider 节点被转换为 DIRECT-only。修复需要携带 provider 来源，使用 use/精确过滤或已解析节点映射；不能仅删除名称检查，导致另一种无效配置。

### STD-2 / P2：路径包含空格时，授权回读误判失败

位置：`lib/common/system.dart:45` 至 `:50`，调用点 `:107`。

代码对路径插入 shell 反斜杠，然后把结果作为 Process.run 的单独 argv 传给 stat。argv 不经过 shell，反斜杠成为文件名一部分。含空格目录中的 App 即使授权成功，也会被回读判失败并回滚 TUN。

独立审查以只读 stat 验证原路径成功、转义路径不存在。违反真实权限回读合同。修复为 argv 传原始路径，仅构造 shell 字符串时转义。

### STD-3 / P2：场景组名称与订阅冲突

位置：`lib/common/task.dart:325` 至 `:329`。

无条件追加 Mclash-AI 等固定组名，遇到原订阅同名组时生成重复名称。主审真实配置生成测试得到 `[Mclash-AI, Mclash-AI]`；核心 `core/Clash.Meta/config/config.go:935` 拒绝重复组名。

违反“保留原订阅组”合同。应分配不会冲突的场景名称，并同步所有规则目标、选择状态及 UI 映射，而不是覆盖用户原组。

### STD-4 / P2：历史 gaming 场景使全部首页偏好回默认

位置：`lib/models/generated/config.g.dart:45`、`lib/models/config.dart:264` 至 `:267`。

旧提交 f43c042 保存过 scene=gaming；当前枚举不接受该值，safeFromJson 捕获异常后重置整个 BeginnerHomeProps。主审以真实反序列化验证：原 profile 预设消失，自定义书签被默认四家替换。

违反既有偏好保留合同。应逐项迁移或忽略废弃场景，保留其余预设、推荐和引导状态，不能在局部字段失败时整块清空。

Standards：4 项；该轴最严重问题为 STD-1 的错误直连。

## Spec

独立审查发现 5 项当前行为缺陷和 1 项计划验收缺口，主审复核后保留原顺序。

### SPEC-1 / P1：自动切换后继续监测旧预设节点

位置：`lib/custom/smart_proxy/smart_proxy_provider.dart:172` 至 `:180`、`:327` 至 `:345`。

探测计划把预设 target 当作当前节点；自动切换只更新 selectedMap，不更新运行目标。A 切到 B 后，下轮仍评估 A。若 A 恢复、B 故障，系统会认为“当前节点”正常，不再对 B 救援。

违反 PRD §9“当前节点连续失败”时兜底的要求。代码路径确认，尚未进行多节点真实联网复现。应区分用户主线路偏好与实际运行节点，用核心当前选择构建探测计划；不能简单覆盖用户主线路意图。

### SPEC-2 / P1：旧异步探测覆盖用户最新操作

位置：`lib/custom/smart_proxy/smart_proxy_provider.dart:247` 至 `:289`；`lib/custom/beginner_home.dart:293` 至 `:320`。

await 之后不复核 profile、目标、开关、手动选择或操作代次。主审通过 Rust IPC mock 驱动真实 Dart 控制器：先有一次失败，第二次探测挂起，用户关闭 AI，再返回旧失败结果，AI 被重新开启并切到备用节点。测试没有加载 native 库或操作真实网络。

违反“手动锁定不被自动覆盖”的现行合同。应使用每个 profile/lane 的操作代次或取消标记，在所有 await 后复核状态，并在配置变更时失效旧任务。

### SPEC-3 / P1：高级/自定义操作仍被旧智能预设接管

位置：`lib/custom/smart_proxy/smart_proxy_provider.dart:202` 至 `:210`。

是否托管仅从 rule/TUN/systemProxy 推断，没有明确的托管所有权。存在 autoCountry 预设时，在高级页手选节点仍可能被旧预设的后台故障处理覆盖。高级页手选链路也没有与首页相同的 markManualSelect 保护。

违反 PRD §8“自定义模式：不托管，不自动改 selectedMap/Mode/systemProxy/tun”。代码路径确认，尚未做 GUI 交互复现。应显式记录托管状态并让高级页手动操作结束/暂停对应托管，不能把“打开高级页面”本身一概等同于关闭代理。

### SPEC-4 / P1：备用厂商未验通就宣布切换成功

位置：`lib/custom/smart_proxy/smart_proxy_provider.dart:375` 至 `:405`；相关 `lib/providers/action.dart:790`。

第一个同国备用被写入后，直接记录成功、进入 15 分钟冷却并返回 true，没有切换后连通验证，也不会继续尝试第二个候选。代理切换返回的错误字符串未检查，又扩大了假成功范围。

违反 PRD §9“切换后立即轻量探测，失败尝试下一个候选，限制尝试次数”。代码路径确认；应检查配置/切换响应，并在有界探测成功后提交状态、进入成功冷却。

### SPEC-5 / P2：场景已降级直连，首页仍显示原出口

位置：`lib/common/task.dart:314` 至 `:323`；`lib/custom/beginner_home.dart:1351` 至 `:1358`。

失效节点会生成 DIRECT-only，但卡片继续从持久化 target 显示节点/国家。配置生成的降级已由现有测试覆盖；主审核对 UI 取值路径，未进行 GUI 截图复现。

降级直连本身是现行交接合同允许的策略，问题是展示未同步。应显示真实生效出口和“直连降级/待配置”，不能让用户误以为流量仍从原代理出口发出。是否改为阻断而非直连属于独立产品决策。

### PLAN-1 / P1：原验收没有覆盖控制链关键交错

位置：原升级计划 §5。

评分单测、配置生成测试通过，不代表控制器正确。必须增加连续两次故障转移、await 期间关闭/换订阅/手选、高级模式不接管、坏的第一备用与好的第二备用、失效出口展示等验收。

Spec：5 项当前缺陷、1 项验收缺口；该轴最严重问题为用户控制状态与后台切换不一致（SPEC-2 已隔离复现）。

## 额外全 App 审查

以下独立于双轴 diff，覆盖原版继承代码，不能算作本次升级引入的问题。

### APP-1 / P1：高权限 Core 的文件删除没有目录边界

位置：`core/main.go:16`、`core/dial_socket.go:12`、`core/action.go:194`、`core/hub.go:498`。

Core 接受启动参数指定的 IPC 地址，deleteFile 直接对消息中的路径执行 Remove/RemoveAll，没有与应用数据目录做边界核对。TUN 授权又把整个 Core 设为 root/setuid，扩大了该接口权限。

受控验证：只复制现有 Core 到临时目录并明确移除 setuid，以普通用户运行；设置临时 core-home 后，成功通过删除接口删除了同一沙盒内、但位于 core-home 外的标记文件。没有验证或执行 root 文件操作。实验证明目录约束缺失；root 影响由授权路径和代码权限关系推导，条件是该机器已为 Core 授权。

修复：文件操作默认不以 root 执行，取消或严格限制高权限删除 RPC；校验规范化/符号链接后的路径与允许的数据目录；建立可信宿主/权限分离协议。不能只在 UI 层检查路径。

### APP-2 / P1：备份解压可以越出恢复目录

位置：`lib/common/task.dart:656` 至 `:660`。

只调用 normalize 后 join，没有绝对路径、父目录越界、符号链接等约束，而且在确认备份内容有效前已经写盘。主审以项目相同 archive 版本和生产解压循环，在临时沙盒复现 `../outside-marker.txt` 被写到 restore 目录外。

这项验证针对相同解压循环与依赖，不是完整 GUI 导入。修复应先预检全部成员，禁止目录越界/不允许的链接，校验类型与大小，完成内容验证后再迁移文件，失败时回滚。

### APP-3 / P1：“兼容恢复”仍清空已有脚本、规则和代理组

位置：`lib/database/database.dart:142` 至 `:150`；删除实现 `scripts.dart:50`、`rules.dart:123`、`groups.dart:126`。

isOverride=false 只保护了 profiles，其他表仍调用覆盖/删除逻辑。真实 Database.restore + 内存 SQLite 复现：

```text
恢复前：profiles=1, scripts=1, rules=1, groups=1
导入仅包含新 profile 的备份，isOverride=false
恢复后：profiles=2, scripts=0, rules=0, groups=0
```

原有订阅仍在，但依赖的规则和脚本被移除。修复应为全部相关表实现真正的合并语义，明确 ID 冲突策略，并将文件迁移和数据库更新作为一致操作。上游 v0.8.98 已把兼容/覆盖分支拆开，可优先评估回移，不能只在升级时顺带处理。

### APP-4 / P1：Core 断开后系统代理仍保持“开启”状态

位置：`lib/manager/core_manager.dart:101` 至 `:110`；`lib/providers/state.dart:103` 至 `:118`。

onCrash 修改 coreStatus 并关闭 Core，但没有清理 runTime；系统代理状态仅由 runTime、systemProxy 和 suspend 派生，不依赖核心连通状态。Provider 级复现：coreStatus=disconnected 后仍为 systemProxy=true、isStart=true、port=7890。

未主动终止用户正在使用的 Core；系统代理实际操作后果由 ProxyManager 的状态监听路径确认。修复需统一“用户想开启”和“实际已可用”状态：核心不可用时撤销死端口代理或进入明确、可控的恢复状态，重新就绪后再启用。

### 发布风险 / P2：Gatekeeper 检查早于公证

位置：`tools/mclash_macos_release.sh:166`、`:223` 至 `:229`。

新构建先执行包含 spctl 的 verify_app，随后才提交公证。在 set -e 下，首次出现的新代码哈希如果被 Gatekeeper 以未公证拒绝，会在提交公证前终止。应先做 codesign 完整性验证，再公证/staple，最后做 Gatekeeper 验收。

此项为顺序风险，未为本次审查重新构建/签名/上传候选。现有已公证 DMG 实测仍 accepted；DMG 的有/无 context 两种检查本机均通过，因此没有将缺 context 报为缺陷。

## 测试与证据

| 检查 | 结果与边界 |
| --- | --- |
| 原有 test/ + plugins/proxy/test/proxy_test.dart | 392 通过，2 失败，共 394；不是 native Windows/Android 或真实 TUN 测试 |
| flutter analyze --no-pub | 0 error、0 warning，11 条既有 API deprecated info；CLI 因 info 返回非零，不能写成“全绿” |
| 新增显式审查回归用例 | 7 项均以“应有正确行为”断言失败，暴露 7 个问题；不放入默认 test/ 目录，避免混淆原有基线 |
| Core 文件范围 probe | 普通用户、临时非 setuid 副本，确认可删除 core-home 外的沙盒文件 |
| 现有 DMG Gatekeeper | accepted；未重新发布 |

原有两项失败：推荐列表测试仍只期望两家；历史探测测试固定为 2026-06-13，被真实当前时间的 14 天保留清理。不是此次审查引入。

复现材料：`work/reviews/20261001/`。

```bash
flutter --no-version-check test --no-pub --reporter expanded \
  test plugins/proxy/test/proxy_test.dart
flutter --no-version-check test --no-pub --reporter expanded \
  work/reviews/20261001
python3 work/reviews/20261001/core_scope_probe.py
```

复现测试使用内存数据库、临时目录和 Rust IPC mock。首次异步测试夹具未正确注入全局 CoreController，已修正为 RustLib.initMock；最终证据采用修正后单独和合并运行的结果，没有把原夹具的 native 初始化错误算作产品 bug。

## 对优化计划的裁决

原计划需要补充和调整，不建议当前状态直接做整包升级：

1. **先修当前数据/权限与控制问题。** 把本报告的可复现用例变成真实修复后的发布门禁；收口自有更新渠道。已发布包保持可回滚。
2. **增加迁移路线验证。** “整套采用 0.8.98 适配层”不是唯一已证明的最佳方案。先在隔离分支比较 A：保留旧客户端/IPC、适配新内核与必要 Go 桥接；B：采用上游新 IPC/生命周期，再接回定制层。用编译、RPC 往返、启动/退出/崩溃恢复结果决定，不按版本号或冲突数量直接拍板。
3. **数据库迁移按选定路线确定。** 若引入上游 match_target 等模型，则必须统一新 schema 并测试三种旧库；若仅升级引擎、不改数据库，不应无谓加入数据迁移。回滚必须包含数据快照，不能只切回旧 DMG。
4. **补齐确定的验收场景。** provider-only 订阅、同名组、历史 gaming、兼容恢复、ZIP 边界、核心文件权限范围、崩溃清代理、探测途中用户改操作、连续故障转移、备用失败后继续尝试。
5. **分开客户端、引擎与分发验收。** mihomo 1.19.32 新协议/TUN 栈单独验证；macOS 真机测试、原配置保留、签名公证及安装回滚通过后再走 AppOps 发布。

本次不宣称 App 的所有路径已穷尽审查。未做真实 TUN 切换、休眠/换网、Windows/Android 真机、所有协议端到端、长期负载测试。静态确认的 SPEC-1/3/4/5 必须补真实控制链测试后才能关闭问题。

双轴计数：Standards 4 项（最严重 STD-1）；Spec 5 项行为问题 + 1 项计划缺口（最严重 SPEC-2）。额外全 App 检查为 4 项行为问题及 1 项发布顺序风险。

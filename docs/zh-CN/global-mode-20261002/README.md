# 全局模式修复与验收

日期：2026-10-02（Asia/Shanghai）。正式版本：`0.9.1+2026100202`。

当前状态：源码修复、独立复审、本地测试和公证均已完成。用户已授权正式发布，官网现为 `0.9.1+2026100202`。fengbook 的 SSH 认证尚未恢复，未在该机器安装或联网验收。

## 发布包

- 文件：`Mclash-0.9.1-2026100202-macos-arm64.dmg`，76,735,451 字节。
- SHA-256：`f900956d75e5907ed0b432ae6c1117514efc88828330ac08eeb2e7775381bc75`。
- AppOps 构建预演：`20261002-193753-a953c512`，`ok: true`、`mode: dry-run`。正式发布复用相同字节，没有重新构建。
- AppOps 正式发布：`20261002-201557-21b8998f`，`state: success`、`mode: published`，于北京时间 2026-10-02 20:24:00 完成。地址：https://mclash.morewater.top/。
- App 公证：`b35b2e36-a07f-43ae-b35f-0f539911d459`，Accepted。
- DMG 公证：`ed1ef4f4-b042-492b-b4c5-6c27130470c8`，Accepted。
- App/DMG 票据、签名和 Gatekeeper 均通过；应用身份仍为 `com.follow.mclash`，Developer ID Team 为 `42M7GZT4B7`。
- 已签名包内 Core SHA-256：`4cd362dad2b35449cf31820049fe40dea8391f0ad2fbd3ab93e5ef967ff0bf26`。
- 构建清单记录基线 `da0af712a4eaee0666bba6dcf20cafaf441e2711` 与未提交客户端改动；不能把该基线提交单独当成完整修复源码。引擎子模块保持原锁定树且 clean。

交付目录：`/Users/dalan/Desktop/mshare/Mclash-全局模式修复-0.9.1-2026100202/`。本次没有替换本机正在运行的安装，也没有改远端系统代理或订阅数据。

## 公网验证

正式地址：https://mclash.morewater.top/。下载地址：https://mclash.morewater.top/downloads/stable/0.9.1-2026100202/Mclash-0.9.1-2026100202-macos-arm64.dmg。

官网三页、版本清单、脚本、样式和图标与发布产物逐字节一致。1440px 桌面与 390px 手机的三页及交互检查通过，版本和全部下载入口均为 0.9.1+2026100202。报告与截图位于 `work/global-mode-20261002/website-public/`。

从公网实际完整下载 76,735,451 字节，SHA-256 为 `f900956d75e5907ed0b432ae6c1117514efc88828330ac08eeb2e7775381bc75`，与正式发布清单及本地已公证原包一致；下载副本的 `stapler validate` 通过。临时下载副本已清理，正式制品和校验文件保留在 AppOps 发布归档及本地交付目录。

## 结论

反馈中的 global 是 mihomo 的全局路由模式，不是 TUN 接管方式。系统代理与 TUN 决定哪些请求进入内核，rule/global/direct 决定进入内核的请求如何路由。

正式版内核已复现：同一配置在 rule 下经代理，单独切换 mode=global 后沿用内置 GLOBAL 的默认 DIRECT。明确选择 GLOBAL→Main 后，同一请求立即经代理。GLOBAL 组本身并不缺失，不应注入同名组或据此重写订阅。

fengbook 报告开头的勘误已纳入审查。手工插组导致的 YAML 错位、运行时修改 preferences，以及无效节点名实验均不作为根因证据。该机器最后可用的 rule 状态来自报告，不是此次远程重测结果。

## 架构审查

| 问题 | 证据与修复 |
| --- | --- |
| mode 与 GLOBAL 出口脱节 | 原 SetupAction.changeMode 只改模式和展示组。现在先选点、回读运行态、确认 mode，再等待保存并发布 UI 状态。 |
| 重启恢复来源缺失 | 应用生成配置关闭 mihomo store-selected，恢复来源是当前 Profile.selectedMap。GLOBAL 选择现在写入同一来源，不另启第二套缓存。 |
| 内核先接流量、后恢复选择 | 原桥接在 hub.ApplyConfig 返回后补选择。现在在未发布的新代理对象上按“缓存→应用映射”恢复，再发布运行态。 |
| 旧安装与相同 YAML 缓存 | 全局配置先以 rule 加载，确认出口后再启用 global；相同 YAML 不再替代全局运行态核验。 |
| 超时假成功 | updateConfig、setupConfig、changeProxy 未收到 IPC 回执不再返回成功空字符串。 |
| 延迟任务覆盖用户 | 模式、轻量设置和配置重载共用写入队列；取消和失败按 profile、运行代次、字段所有权补偿。 |
| 嵌套直连退化 | 不只检查 GLOBAL.now，还检查内部 Selector 的实际选择、保存成员和循环。明确选择的 DIRECT 保留。 |
| 旧连接沿用原路径 | 按现有 closeConnections 设置关闭旧连接；关闭该设置时仅重置解析连接，不强制断开现有隧道。 |

用户已有且有效的 GLOBAL 选择优先；首次切换使用已有明确代理选择，不随机挑国家或节点。引擎管理的自定义 GLOBAL 自动策略不被转成手动锁定。没有可确认出口时返回失败，不把默认直连包装成全局代理成功。

## 测试结果

- 根目录 Flutter 测试：466 项通过，包含真实内核集成。
- proxy 插件测试：10 项通过。合计 476 项 Dart/Flutter 测试通过。
- 全局操作专项：18 项通过，包含失败回执、嵌套退化、旧任务取消、保存失败、切 Profile/停止期间的持久化补偿，以及补偿单步失败不阻断其他恢复。
- Go 包测试通过；新增 1 个顶层测试、6 个子场景，验证 Running 前恢复、明确 DIRECT 和缓存优先级。
- 真实内核集成分别验证直接节点与文件 provider。规则直连的 localhost 请求在 global 下实际进入代理，切回 rule 后恢复直连；旧配置、序列化选择、完整重载和相同 YAML 下的恢复均通过。
- 真实持久 CONNECT 隧道验证：默认关闭旧 DIRECT 隧道；用户关闭 closeConnections 时保留旧隧道，新请求仍按 global 代理。
- 新增及修改模块静态检查无问题；git diff --check 通过。

证据目录：`work/global-mode-20261002/`。主要日志：`dart-suite.log`、`proxy-plugin-tests.log`、`analyze.log`、`appops-candidate-build.log`。TDD 过程见 [TDD.md](TDD.md)。

测试使用隔离临时目录、本地回环服务器和假节点，不修改本机系统代理或 TUN，不读取用户订阅。真实协议链为应用 SetupAction→CoreController→IPC→桌面内核→HTTP/CONNECT 流量，不把模拟状态作为联网成功。

## fengbook 验收

当前登记的 SSH 用户为 `fengyang-macbook-m2max`。现有 IP 入口公钥认证失败，主机名入口主机密钥核验失败；自动身份核对未找到可认证匹配机器。未关闭密钥校验、未改凭据、未覆盖远端数据。已请用户恢复可用的公钥登录。

恢复登录后按以下顺序完成：

1. 核对主机、用户名、完整 App build、当前进程与应用位置；在线一致备份数据库并配套偏好与订阅文件，不公开上传原始配置。
2. 保留原位回滚包，退出旧版后替换同一应用身份，核对签名、公证、实际启动 build 和数据保留。
3. 先记录 rule 可用基线，再通过应用入口切 global。读取实际 GLOBAL 选择及内层出口，验证监听、代理请求和至少两个不同站点；不只读配置文件。
4. 切回 rule、重新进入 global、重启 App 和重载当前订阅，复查实际路径与选择保留。失败则保留可用模式与明确错误，不把尝试记为通过。
5. TUN 属于独立接管路径；此次主报告场景是系统代理开启、TUN 关闭。若验收 TUN，另核对授权、辅助工具版本和真实路由，不用 global 成功替代 TUN 验收。

正式发布已经完成；fengbook 实机验收仍待恢复远程登录后，继续原位安装与真实订阅、外部站点验证。

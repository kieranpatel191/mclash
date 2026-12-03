# Mclash 跨平台智能分流与 AI 护航客户端 — 分层架构设计文档

- **文档版本**：`v1.0`（对应客户端基线 `Mclash 0.9.14+2026120207` / 内核基线 `mihomo v1.19.34-mclash.1`）
- **审查与设计基准范围**：Git 基线提交 `8062f7f` 及当前工作树 `v0.9.8 → v0.9.14` 演进范围（`57` 个已跟踪变更文件 + `6` 个新增工作台组件）
- **协同设计视角**：**程序架构大师**（确定性契约与并发一致性）× **电脑网络环境链路大师**（双平面零泄漏与内核协议栈）× **小白用户人性化交互大师**（零术语渐进式披露与防恐慌自愈）
- **支持平台**：macOS（`arm64` / `x86_64`）、Windows（`x64` / `arm64`）、Linux、Android

---

## 1. 业务背景与三师协同架构公理

### 1.1 业务核心痛点与产品定位
通用代理客户端（如原生 Clash / FlClash）面向网络工程师设计，直接将 `TUN`、`Fake-IP`、`Mixed Port`、`Rule-Set`、`UDP Fallback` 等底层概念暴露给终端用户。而在高频使用 ChatGPT、Claude、Cursor、Codex CLI、Antigravity 等海外 AI 生产力工具的真实场景中，普通创作者与开发者面临三重严峻挑战：
1. **风控封号高敏性**：AI 平台同时校验出口 IP 纯净度（机房 ASN / 共享万人骑 vs 独享原生家宽）、多子域出口一致性（如 `auth.openai.com` 与主站不同出口）、HTTP/3 `UDP 443` QUIC 旁路泄漏、DNS 明文抢答及本地客户端遥测上报。
2. **多软件复杂网络环境并存**：用户电脑常同时运行外部代理工具（如监听 `:7890` 的 Clash Verge）、企业内网 VPN、容器网桥（OrbStack / Docker / Tailscale）及休眠唤醒后的 Wi-Fi 漫游切换，传统粗暴改写系统 DNS 或争抢固定端口极易导致全机断网。
3. **小白用户认知过载与断网恐慌**：非技术用户无法排查 YAML 规则优先级或路由表故障；一旦开启严格防泄漏熔断导致网页无法打开，若缺乏清晰直白的状态归因与一键恢复路径，用户会误判为电脑网络损坏并卸载软件。

### 1.2 双轨正交业务能力矩阵
Mclash 将复杂代理能力收敛为**两条正交且互不干扰的产品主轴**：
- **横向底座（全机上网三档模式）**：
  - `日常代理`：基于操作系统 HTTP/SOCKS 系统代理接管主流浏览器与常规桌面应用，轻量零提权，支持同国家节点平滑测速推荐。
  - `深度代理`：基于特权级 `sing-tun` 虚拟网卡接管终端 CLI、Electron 子进程及不遵循系统代理的原生地层流量，遵循保守兜底防抖策略。
  - `自定义模式`：无损进入原生专业仪表盘（保留完整策略组、脚本覆写、连接追踪与规则编排能力）。
- **纵向护盾（AI 护航四大正交业务板块）**：
  1. **① AI 专线护航**：挂载本地 `127.0.0.1:27890` 禁 UDP 专口与全局 AI 规则集顶置路由，支持订阅高净节点锁定与「前置日常梯子 → 独享静态家宽」两跳链式代理（`dialer-proxy`）。
  2. **② AI 环境与 IP 检测**：100 权重多维环境评分（出口住宅/机房属性、6 大 AI 核心域同出口一致性、WebRTC/IPv6/QUIC 旁路核验）。
  3. **③ 自动断网保护（支持双向独立开关）**：开启时执行 `Fail-Closed` 硬件级断流（锁定节点离线、出口漂移至高危地区或触发手动/自动拉闸时，数据面瞬切 `REJECT` + 连接池强制清退 + 控制面 DNS 锁死 `rcode://refused`）；关闭时平滑降级至主代理组保连通。
  4. **④ AI 隐私遥测静默**：四层协同阻断主流 AI 桌面与 CLI 工具的后台诊断/遥测上报（内核规则级进程拦截 + 本地配置文件 SHA-256 备份改写 + 启动环境变量注入 + macOS Seatbelt 沙盒围栏）。

### 1.3 三师协同设计公理（Design Axioms）

| 审查维度 | 核心设计公理 | 工程落地硬约束 |
| :--- | :--- | :--- |
| **小白用户人性化交互大师** | **「3 秒看懂总状态、1 步完成主操作、断网零恐慌」** | 首屏隐藏真实 IP 与底层协议栈参数；采用「顶部实时动态总汇状态机 + 四大板块卡片渐进披露」；任何阻断态必须同屏给出人话原因与一键恢复入口。 |
| **程序架构大师** | **「纯函数编译、单尾链串行写核、代际令牌防竞态」** | YAML 配置合成必须在后台 Isolate 纯函数完成并通过不变量断言门禁（`assertAiShieldInvariants`）；所有跨进程内核变更统一经 `_setupWriteTail` 串行化并校验 `_runGeneration` / `_modeGeneration`。 |
| **电脑网络环境链路大师** | **「数据面与 DNS 控制面双锁死、先建新路再拆旧桥」** | 严禁修改持久系统网卡 DNS（macOS 强制 `tun.dns-mode: "native"` 动态注册 `SCDynamicStore`）；`日常 → 深度` 切换必须在 `realTunEnable == true` 确认后才卸载系统代理；外部 `:7890` 冲突自动避让至洁净端口。 |

---

## 2. 五层总体架构设计与模块职责划分

### 2.1 分层系统架构图

```mermaid
flowchart TB
    subgraph L1["Layer 1: 人性化交互与流体呈现层 (Humane HCI & Morewater UI)"]
        AppShell["Application Manager Stack (窗口/托盘/热键/连接监听)"]
        NoviceHome["新手驾驶舱 (beginner_home_cockpit.dart: 日常/深度/自定义三档)"]
        AiWorkbench["AI 护航工作台 (ai_topology_3d_stage.dart: 总汇状态机 + 四大核心板块)"]
        ProViews["专业仪表盘视图簇 (lib/views/*: Proxies/Profiles/Rules/Logs)"]
        DesignTokens["Morewater 流体设计系统 (morewater_theme.dart: 深海色板与微动效)"]
    end

    subgraph L2["Layer 2: 响应式状态编排与并发治理层 (State & Concurrency Governance)"]
        SetupAct["SetupAction 串行生命周期网关 (_setupWriteTail / 代际令牌互斥)"]
        SmartProxy["SmartProxyController 同国自愈引擎 (6h 滑窗评分 / 15m 冷却防抖)"]
        AiController["AiShieldController 四支柱事务编排 (体检门禁 / 自动拉闸 / 节点锁)"]
        RiverpodStore["Riverpod 3 状态图谱 (app / config / state / lane_routes)"]
    end

    subgraph L3["Layer 3: 纯函数配置编译与安全不变量门禁层 (Compiler & Invariant Gate)"]
        ProfileIso["makeRealProfileTask (Isolate 异步配置合成与 MD5 指纹计算)"]
        AiCompiler["injectAiShieldConfig (专口 :27890 / 两跳 Relay / 禁 QUIC / rcode://refused)"]
        InvariantGate["assertAiShieldInvariants (编译期防直连/防 UDP/防外网监听强断言)"]
    end

    subgraph L4["Layer 4: 跨平台 IPC、持久化与主机防线桥接层 (IPC, Storage & Host Bridge)"]
        CoreFacade["CoreController 平台抽象门面 (CoreHandlerInterface)"]
        DesktopIPC["CoreService + Rust IPC (4B 小端帧 Unix Socket / Named Pipe)"]
        AndroidJNI["CoreLib + Android VpnService (CGO libclash.so JNI 桥)"]
        DriftDB["Drift SQLite v3 WAL (订阅/规则分片索引/SmartProxy 历史样本)"]
        HostBridge["HostProtectionBridge (macOS ssafe-engine Sidecar / 纯 Dart 跨平台探针)"]
    end

    subgraph L5["Layer 5: 特权网络执行内核与操作系统协议栈层 (Privileged Kernel & OS Stack)"]
        GoBridge["Go Core 控制桥 (core/server.go + hub.go: XNU 父进程签名鉴权)"]
        MihomoEngine["锁定内核 mihomo v1.19.34-mclash.1 (三补丁 + sing-tun gVisor)"]
        OSNet["OS 网络栈 (macOS SCDynamicStore & Seatbelt / Win WFP & Helper / 端口雷达)"]
    end

    AppShell --> NoviceHome
    AppShell --> AiWorkbench
    AppShell --> ProViews
    NoviceHome --> SetupAct
    NoviceHome --> SmartProxy
    AiWorkbench --> AiController
    ProViews --> SetupAct

    SetupAct --> RiverpodStore
    SmartProxy --> RiverpodStore
    AiController --> SetupAct
    AiController --> HostBridge

    SetupAct --> ProfileIso
    ProfileIso --> AiCompiler
    AiCompiler --> InvariantGate

    SetupAct --> CoreFacade
    SmartProxy --> DriftDB
    RiverpodStore --> DriftDB
    CoreFacade --> DesktopIPC
    CoreFacade --> AndroidJNI

    DesktopIPC --> GoBridge
    AndroidJNI --> MihomoEngine
    GoBridge --> MihomoEngine
    HostBridge --> OSNet
    MihomoEngine --> OSNet
```

### 2.2 各层核心模块职责矩阵

#### Layer 1：人性化交互与流体呈现层（Humane HCI & Morewater UI）
- **应用宿主栈**（[application.dart](../../lib/application.dart#L114-L160)）：按平台条件挂载 `WindowManager → TrayManager → HotKeyManager → ProxyManager`（桌面端）或 `AndroidManager → TileManager → VpnManager`（移动端），统一托管系统休眠唤醒、网络切换回调与后台 30 分钟智能探针调度。
- **新手极简驾驶舱**（[beginner_home_cockpit.dart](../../lib/custom/beginner_home_cockpit.dart)、[beginner_home.dart](../../lib/custom/beginner_home.dart)）：承接小白用户首屏操作，围绕单一主连接胶囊展开「日常代理 / 深度代理 / 自定义模式」切换、国家与节点抽屉选择及 AI 护航快捷状态卡，严格遵循首屏不暴露真实公网 IP 的隐私克制原则。
- **AI 护航四支柱工作台**（[ai_shield_view.dart](../../lib/custom/ai_shield/ai_shield_view.dart)、[ai_topology_3d_stage.dart](../../lib/custom/ai_shield/widgets/ai_topology_3d_stage.dart)、[ai_cockpit_tab.dart](../../lib/custom/ai_shield/tabs/ai_cockpit_tab.dart)）：采用渐进式披露架构，一级视觉锚定「实时动态交互总汇状态机」与四大业务板块卡片；点击任一板块平滑切换下方原位详情面板，高阶排障明细按需下沉至二级专页与折叠抽屉。
- **Morewater 设计系统与精选导航**（[morewater_theme.dart](../../lib/custom/morewater_theme.dart)、[recommendations_view.dart](../../lib/custom/recommendations_view.dart)）：封装深海水脉视觉 Token、`tabularFigures` 等宽数字对齐组件、悬停微提示与推荐服务平滑迁移视图。

#### Layer 2：响应式状态编排与并发治理层（State & Concurrency Governance）
- **核心生命周期串行网关 `SetupAction`**（[action.dart](../../lib/providers/action.dart#L129-L996)）：全应用唯一合法的内核配置下发与模式切换协调器。通过 `_setupWriteTail` Future 链实现无锁异步互斥，配合 `_runGeneration`、`_setupGeneration`、`_modeGeneration` 三重代际计数器丢弃过期异步回调，消除快速连点或休眠唤醒引发的状态撕裂。
- **同国智能选线与防抖引擎 `SmartProxyProbeController`**（[smart_proxy_provider.dart](../../lib/custom/smart_proxy/smart_proxy_provider.dart#L130-L160)、[smart_proxy_scoring.dart](../../lib/custom/smart_proxy/smart_proxy_scoring.dart#L8-L123)）：基于 6 小时滑动窗口的中位延迟、P95 抖动、超时率与连续失败次数计算节点健康分；严格执行「15 分钟手动覆盖保护期」、「同国家白名单故障转移」与「主线恢复仅通知不静默回切」铁律。
- **AI 护航事务控制器 `AiShieldController`**（[ai_shield_provider.dart](../../lib/custom/ai_shield/ai_shield_provider.dart)）：编排 AI 专线启停、独享静态家宽 URI/YAML 解析导入、12 项环境纯净度体检、泄漏自动侦测（`detectAutoLeakCutoffReason`）及紧急断网拉闸/恢复事务（`engageEmergencyKillSwitch` / `disengageEmergencyKillSwitch`）。
- **持久化配置模型与损坏自愈**（[config.dart](../../lib/models/config.dart)）：基于 `freezed` 不可变模型管理 `Config`、`BeginnerHomeProps` 与 `AiShieldConfig`，通过字段级 `safeFromJson` 隔离局部反序列化异常，防止历史脏配置触发全量重置。

#### Layer 3：纯函数配置编译与安全不变量门禁层（Compiler & Invariant Gate）
- **Isolate 异步配置合成管线**（[task.dart](../../lib/common/task.dart#L99-L500)）：通过 `compute(_makeRealProfileTask, data)` 在独立 Isolate 中完成订阅清洗、`tun` 字典白名单重建、TUN 模式 `fake-ip` 防污染兜底、规则覆写与最终 YAML 编码，避免大订阅阻塞 UI 帧率。
- **AI 护航确定性编译器**（[ai_shield_compiler.dart](../../lib/custom/ai_shield/ai_shield_compiler.dart#L103-L660)）：纯函数 `injectAiShieldConfig` 负责：
  1. 按需注入受引用的自定义家宽节点，自动构建隐藏的 `Mclash-AI-Relay` 前置梯子 `fallback` 组并挂载 `dialer-proxy`；
  2. 为所有开启 `include-all` 的日常策略组动态追加 `exclude-filter`，严防日常视频/下载吸走按量计费的昂贵家宽流量；
  3. 生成强制 `disable-udp: true` 的 `Mclash-AI-Ingress` 策略组，按 `strictFailClosed` 与 `emergencyKillSwitch` 决定末端为硬断流 `REJECT` 或软降级回退；
  4. 注入加密 DoH `nameserver-policy`（熔断/拉闸态自动切换为内核内存级 `'rcode://refused'`）并剥离 AI 域名的 `fake-ip-filter` 通配豁免；
  5. 挂载 `127.0.0.1:27890` 本地禁 UDP 混合监听器，并在 `Mode.direct` / `Mode.global` 下自动预编译为硬绑定 `proxy: Mclash-AI-Ingress`。
- **编译期形式化不变量闸门**（[ai_shield_compiler.dart](../../lib/custom/ai_shield/ai_shield_compiler.dart#L663-L753)）：`assertAiShieldInvariants` 在配置落盘前逐项校验策略组 UDP 禁令、`empty-fallback`、无 `include-all`、中转组防直连以及专口仅绑定 `127.0.0.1`；任一断言违背立即抛出 `StateError` 阻断下发。

#### Layer 4：跨平台 IPC、持久化与主机防线桥接层（IPC, Storage & Host Bridge）
- **核心通信门面与双通道实现**（[controller.dart](../../lib/core/controller.dart#L14-L170)）：桌面端通过 `plugins/rust_api`（Flutter Rust Bridge）建立 Unix Domain Socket（macOS/Linux）或 Named Pipe（Windows），以 4 字节小端长度前缀帧（单帧上限 32 MB）传输 JSON RPC；Android 端通过 `MethodChannel` 与 JNI 调用进程内 `libclash.so`。
- **结构化关系存储**（[database.dart](../../lib/database/database.dart#L22-L82)）：Drift SQLite（Schema v3，开启 `PRAGMA journal_mode = WAL` 与 `busy_timeout = 5000`），承载订阅元数据、分片索引规则映射（`ProfileRuleLinks`）及 14 天滚动保留的 `SmartProxyProbeRecords` 测速样本。
- **主机防线桥接器 `HostProtectionBridge`**（[ai_shield_sidecar_stub.dart](../../lib/custom/ai_shield/ai_shield_sidecar_stub.dart)、[mclash_stage_ssafe_engine.sh](../../tools/mclash_stage_ssafe_engine.sh)）：macOS 优先调用应用包内置签名的原生 Swift 协处理器 `Contents/Helpers/ssafe-engine` 执行 Seatbelt 沙盒受控拉起、`ps + lsof` 进程连接归因与四层遥测配置备份/回滚；非 macOS 平台由 `Phase1HostProtectionBridge` 提供本地端口探针与环境变量治理基线。

#### Layer 5：特权网络执行内核与操作系统协议栈层（Privileged Kernel & OS Stack）
- **Go IPC 守护与特权对端鉴权**（[server.go](../../core/server.go#L77-L131)、[hub.go](../../core/hub.go#L42-L122)）：启动即执行 `rejectUnsafePrivilegedEnv()` 与 `authorizePeer(conn)`；在 macOS root 提权态下，通过 XNU 内核 `csops` 校验父进程 PID、Bundle ID、开发者团队签名 `42M7GZT4B7` 及 Hardened Runtime 标志，拒绝任何终端伪造调用；退出时配备 5 秒看门狗强退保护防止 `runLock` 死锁残留僵尸核。
- **定制锁定内核 `mihomo v1.19.34-mclash.1`**（[ENGINE.md](../../core/ENGINE.md#L1-L55)）：基于官方 `v1.19.34` 叠加 3 个独立可重放补丁（FlClash IPC 兼容、`msftncsi` 默认 Fake-IP 过滤修正、macOS `libproc` 套接字进程反查），桌面端以 `CGO_ENABLED=0` + `with_gvisor` 编译。
- **主机网络雷达与零残留 DNS 接管**（[host_proxy_radar.dart](../../lib/custom/host_proxy_radar.dart)、[ai_shield_conflict.dart](../../lib/custom/ai_shield/ai_shield_conflict.dart)）：启动前主动探测主混合端口（`:7890`）与 AI 专口（`:27890`）占用进程，遇外部 Clash Verge 等软件占用时自动分配空闲端口（如 `:7892`）无感并存；macOS TUN 通过 `sing-tun` 原生 `SCDynamicStore` 注入动态解析器，内核退出瞬间由系统 `configd` 自动回收，彻底根治历史 `networksetup` 改写导致的退软件断网顽疾。

> [!IMPORTANT]
> **架构边界神圣红线**：Mclash 所有人性化驾驶舱、同国智能自愈与 AI 护航四大板块均内聚于 `lib/custom/` 与编译注入钩子中，100% 保持原项目 `自定义模式`（Dashboard / Proxies / Profiles / Tools）及底层 `mihomo` 标准协议行为零破坏兼容。

---

## 3. 核心交互流程与实时状态机设计

### 3.1 流程一：「日常代理 → 深度代理 (TUN)」零断流原子切换与回滚时序
从电脑网络链路视角看，从系统代理切往虚拟网卡最危险的时刻是「系统代理已关、但用户取消了管理员密码弹窗或 `utun` 创建失败」，传统客户端会在此刻跌入无代理裸奔或死端口断网。Mclash 采用**「先建新隧、确权后再拆旧桥、失败无损回退」**的原子协议：

```mermaid
sequenceDiagram
    autonumber
    actor User as 小白用户
    participant UI as 新手驾驶舱 (BeginnerHome)
    participant Setup as SetupAction (串行网关)
    participant Helper as 特权 Helper / Go Core
    participant SysProxy as OS 系统代理 & SCDynamicStore

    User->>UI: 点击切换「日常代理」->「深度代理」
    UI->>Setup: 保持当前 systemProxy=true 在线不断流，请求启用 TUN
    Setup->>Setup: 递增 _setupGeneration，排队获取 _setupWriteTail 锁
    alt macOS 尚未安装匹配版本的特权 Helper 或需提权重启
        Setup->>Helper: 校验签名并请求管理员授权安装 com.follow.mclash.core
        alt 用户取消密码弹窗或签名校验未通过
            Helper-->>Setup: 返回 allowed=false
            Setup->>Setup: 回滚 patchClashConfig.tun.enable=false
            Setup-->>UI: 维持原「日常代理 (systemProxy=true)」无感继续上网
        end
    end
    Setup->>Helper: Isolate 编译 YAML (tun.enable=true, dns-mode=native, fake-ip) 并下发
    Helper->>SysProxy: 创建 utun 网卡 + 注册 SCDynamicStore 动态 DNS + 校验 verifyTunActiveIfRequested()
    alt utun 路由与监听器自检全部成功
        Helper-->>Setup: 返回启动确认，设置 realTunEnable=true
        Setup->>SysProxy: 安全卸载 HTTP/SOCKS 系统代理 (systemProxy=false)
        Setup->>Setup: 移交 SmartProxyPolicy.deep 保守巡检所有权
        Setup-->>UI: 点亮「深度代理 · 全机虚拟网卡接管」
    else 内核监听器或虚拟网卡自检失败
        Helper-->>Setup: 返回启动失败
        Setup->>Setup: 自动回退 tun.enable=false 并重装日常代理配置
        Setup-->>UI: 温和提示原因，保持原日常代理不断网
    end
```

### 3.2 流程二：AI 护航两跳家宽编译与「自动断网保护」双平面熔断时序
当用户购入独享静态住宅 IP（如 Socks5/HTTP 落地节点）并开启「前置日常代理中转」与「自动断网保护」时，系统在编译期与运行期建立双重防线：

```mermaid
sequenceDiagram
    autonumber
    participant User as 用户 / 巡检探针
    participant Ctrl as AiShieldController
    participant Comp as injectAiShieldConfig (Isolate)
    participant Core as Mihomo 内核 (:27890 & TUN)
    participant AI as 海外 AI 服务 (OpenAI / Claude)

    Note over User,AI: 阶段 A：正常导通态（两跳链式隔离 + 防 QUIC 旁路）
    User->>Ctrl: 绑定独享静态家宽 + 开启「前置梯子中转」与「自动断网保护」
    Ctrl->>Comp: 触发 applyProfileChecked 重新编译运行态配置
    Comp->>Comp: 1. 抽取纯订阅叶子节点生成隐藏组 Mclash-AI-Relay (fallback -> REJECT)
    Comp->>Comp: 2. 注入家宽节点并挂载 dialer-proxy: Mclash-AI-Relay
    Comp->>Comp: 3. 为日常 include-all 组追加 exclude-filter 隔离家宽节点
    Comp->>Comp: 4. 注入 UDP 443 REJECT 规则 + 加密 DoH nameserver-policy (#Mclash-AI-Ingress)
    Comp->>Comp: 5. 执行 assertAiShieldInvariants 形式化安全断言
    Comp-->>Core: 热更新配置并挂载 127.0.0.1:27890 (udp: false)
    Core->>AI: AI 客户端 TCP 流量 -> Mclash-AI-Relay -> 独享家宽固定 IP -> AI 服务端

    Note over User,AI: 阶段 B：异常泄漏侦测或手动触发「紧急断网保护」
    User->>Ctrl: 探针检出高危地区漂移 / 节点全灭 / 用户点击「紧急拉闸」
    Ctrl->>Ctrl: 持久化 emergencyKillSwitch=true 与人话原因 killSwitchReason
    Ctrl->>Comp: 立即重编译熔断态配置
    Comp->>Comp: 1. Mclash-AI-Ingress 锁死为唯一出口 [REJECT]
    Comp->>Comp: 2. 全部 AI 域名与规则集 DNS 策略改写为 rcode://refused，剔除 fake-ip-filter 豁免
    Comp-->>Core: 原子写入熔断配置
    Ctrl->>Core: 调用 closeConnections() 瞬时斩断全部存量活跃 TCP 长连接
    Core-->>AI: 0 字节外发（数据面 TCP RST/REJECT + 控制面 DNS REFUSED 双锁死）
```

### 3.3 流程三：AI 护航总汇实时动态状态机（小白零恐慌闭环）
针对小白用户「一进来先看总状态、出问题知道点哪里」的交互诉求，AI 护航顶层状态机收敛为 5 个互斥清晰的可视状态：

```mermaid
stateDiagram-v2
    [*] --> Standby: 护航开关未启用
    Standby --> ActiveProtected: 点击「一键开启护航」且锁定节点在线
    Standby --> PortConflict: 探测到 :27890 被外部非 Mclash 进程占用

    ActiveProtected --> SoftDegraded: 锁定节点离线 (自动断网保护=关闭)
    ActiveProtected --> CircuitBroken: 锁定节点及同国备线全灭 (自动断网保护=开启)
    ActiveProtected --> EmergencyCutoff: 检出 IP/DNS 漂移自动拉闸 或 手动点击紧急拉闸
    ActiveProtected --> PortConflict: 运行期专口被抢占

    PortConflict --> ActiveProtected: 点击「自动换洁净端口」或释放冲突进程
    SoftDegraded --> ActiveProtected: 原节点恢复 或 更换可用节点
    CircuitBroken --> ActiveProtected: 一键更换可用海外节点 或 关闭自动断网保护降级通行
    EmergencyCutoff --> ActiveProtected: 点击醒目横幅「解除断网并恢复护航」
    ActiveProtected --> Standby: 用户手动关闭 AI 护航
```

---

## 4. 技术栈选型依据与架构权衡

| 架构层次 | 最终选型 | 备选方案对比 | 核心选型依据（架构 / 链路 / 交互综合权衡） |
| :--- | :--- | :--- | :--- |
| **跨平台 UI 与渲染引擎** | **Flutter `3.44.2` / Dart `3.12.2`** | Electron / Tauri WebUI / 各端原生 SwiftUI+WPF | 单代码库同时覆盖 macOS、Windows、Linux、Android 四端像素级一致的深海流体动效（`CustomPainter` 60/120fps 原生光栅化），内存占用仅为 Electron 的 1/4，且无系统 WebView 版本碎片化问题。 |
| **状态管理与依赖注入** | **Riverpod `3.x` + `freezed`** | Bloc / Provider / GetX | 编译期类型安全与细粒度 `.select()` 属性级订阅，天然契合高频实时流量推送与多维配置派生的解耦；便于无 Widget 树的纯容器单元测试（当前已覆盖 550+ 用例）。 |
| **本地持久化存储** | **Drift SQLite (`WAL`) + `SharedPreferences`** | Hive / Isar / 纯 JSON 文件 | 双引擎分层存储：低频全局偏好（`Config`）走轻量 JSON 并附带字段级容错自愈；高频时间序列样本（`SmartProxyProbeRecords`）与多对多规则分片映射走 SQLite `WAL` 并发读写，零锁表风险。 |
| **桌面跨进程通信 (IPC)** | **Rust Bridge (`flutter_rust_bridge`) 本地套接字长度帧** | HTTP REST (`external-controller`) / gRPC | 避免开启本地 TCP 端口暴露未授权 REST 控制面风险；Unix Domain Socket / Named Pipe 具备操作系统内核级对端进程身份（PID/UID/代码签名）核验能力，延迟低于 `0.2ms`。 |
| **代理与虚拟网卡内核** | **Go `mihomo v1.19.34-mclash.1` (`sing-tun` gVisor)** | 原版 Clash / sing-box 裸核 | 完美兼容存量机场 Clash 生态订阅、`dialer-proxy` 两跳链式代理、`sub-rules` 专口子规则与 `rcode://refused` 精细 DNS 策略；`v1.19.34` 原生支持 macOS `SCDynamicStore` 动态 DNS 零残留回收。 |
| **macOS 主机防线协处理器** | **Swift 原生 `ssafe-engine` Sidecar** | 纯 Dart Shell 脚本拼接 | 编译为独立签名的 Universal Binary 内置在 App Bundle 中，具备毫秒级 `NSWorkspace` 进程感知、结构化 JSON 输出、原子文件 SHA-256 校验备份及 Seatbelt 沙盒编排能力。 |

---

## 5. 可扩展性与演进架构设计

1. **多场景分流专线（`LaneScene`）水平扩展能力**：
   - 当前 [task.dart](../../lib/common/task.dart#L395-L500) 已抽象出统一的 `ProxyLane` 与 `LaneScene` 编译管线（已支持 AI 专线、流媒体专线、直连白名单等）。新增业务场景（如「跨境电商固定店铺 IP 专线」、「游戏低抖动 UDP 专线」或「企业内网零信任专线」）只需在枚举注册规则集元数据或挂载专属子编译器，无需改动 `SetupAction` 与底层 IPC。
2. **跨平台主机防线桥接层（`HostProtectionBridge`）多端演进**：
   - [ai_shield_sidecar_stub.dart](../../lib/custom/ai_shield/ai_shield_sidecar_stub.dart) 已定义平台无关的抽象契约（`queryStatus`、`applyTelemetryShield`、`syncCliWrappers`、`launchProtectedApp`）。后续向 Windows 与 Linux 纵深演进时，可在保持上层 `AiShieldController` 零改动的前提下，分别注入 `WindowsWfpHostBridge`（基于 Windows Filtering Platform 进程级阻止非专口出站 + JobObject 环境变量注入）与 `LinuxNetnsHostBridge`（基于 cgroup v2 / Landlock 沙盒）。
3. **上游 `FlClash` 与 `mihomo` 低摩擦解耦升级机制**：
   - **UI/业务层隔离**：定制代码集中收敛于 `lib/custom/`，对上游核心文件仅保留极薄的注入锚点（`application.dart`、`task.dart`、`action.dart`、`config.dart`）。
   - **内核三补丁可重放机制**：不维护魔改大分支，所有对 `core/Clash.Meta` 的定制均沉淀为 `tools/engine-patches/` 下 3 个标准 `git format-patch` 补丁并在 [ENGINE.md](../../core/ENGINE.md#L5-L20) 锁定树哈希，升级新版本 `mihomo` 时仅需 `git am` 重放并跑通 `tools/mclash_core_smoke.py` 冒烟门禁。
4. **模块化垂直切片演进规划**：
   - 针对快速迭代期形成的超长单文件（如 `beginner_home.dart` 与 `ai_shield_provider.dart`），架构预留了清晰的 `part` / 子包拆分边界：将状态模型（`*_runtime.dart`）、纯函数派生选择器（`*_computed.dart`）与副作用动作控制器（`*_controller.dart`）物理分离，并通过 barrel 文件对外保持 API 兼容。

---

## 6. 三师协同架构风险评估与缓解矩阵

> [!WARNING]
> **高敏安全提示**：代理与防封号系统的最大风险往往不在常规正常路径，而在「极端网络切换瞬间」、「精简/畸形机场订阅输入」与「非技术用户在阻断态下的误操作」。以下八大风险均需作为版本发布门禁持续回归。

| 风险编号 | 风险域（审查视角） | 具体风险场景与触发条件 | 风险等级 | 现有防线与持续优化缓解方案 |
| :--- | :--- | :--- | :---: | :--- |
| **R-01** | **网络链路层**<br>（DNS 控制面旁路与保序抢占） | ① Mihomo 将 `dns.nameserver-policy` 解析为保序 `OrderedMap` 首条命中即返回（[resolver.go](../../core/Clash.Meta/dns/resolver.go#L581-L594)），若原订阅前置 `geosite:geolocation-!cn` 将抢先旁路 `#Mclash-AI-Ingress` DoH 与 `rcode://refused`；② 极简订阅缺失 `dns` 或空 `nameserver` 时强开 `dns.enable` 触发内核拒载。 | **高** | 编译层严格按「独立代理 Bootstrap 域 → 显式 AI 域 → AI 规则集 → 原订阅其余策略」重建保序字典，并在 `isCircuitBroken` 强开 DNS 时自动兜底补齐 `nameserver` 与 `default-nameserver`，同步执行 `closeConnections()` 斩断存量套接字。 |
| **R-02** | **网络链路层**<br>（双栈 IPv6 旁路与日常非受控直连） | ① 默认 `ipv6: false` 会触发内核 `parseIPV6` 清空 `Tun.Inet6Address`（[config.go](../../core/Clash.Meta/config/config.go#L1681-L1686)），导致双栈宽带/5G 热点下公网 IPv6 报文绕过 `utun` 与断网闸直连外网；② 日常模式下原生 CLI 可能忽略系统代理直连物理网卡。 | **高** | TUN 护航态开启隧道级 IPv6 路由接管（`dns.ipv6: false` 禁发 `AAAA` + 顶置 `IP-CIDR6,::/0,REJECT,no-resolve` 封死物理网卡旁路）；macOS 同步启用 Seatbelt 沙盒围栏并透传动态避让端口（`:7892`）。 |
| **R-03** | **网络链路层**<br>（Fallback 死节点回退与双跳 MTU 分片） | ① `Fallback` 组将 `REJECT` 纳入健康检查会导致 `REJECT.alive=false`（[fallback.go](../../core/Clash.Meta/adapter/outboundgroup/fallback.go#L105-L124)），全节点离线时回退 `proxies[0]` 死节点超时 5s；② 双跳隧道在默认 `tunMTU=9000` 下遇 PPPoE/热点易触发大包分片卡顿。 | **中** | 内核/编译层对全灭 `Fallback` 组强制短路返回末位 `REJECT` 并对齐 `kAiShieldHealthUrl` 延迟键；桌面 TUN 显式钳制保守 `mtu: 1500`，独立代理域名同步写入 `proxy-server-nameserver-policy` 并追加国际 Anycast DoH 兜底。 |
| **R-04** | **程序架构层**<br>（并发状态撕裂与过期体检覆盖） | 用户正在运行耗时 8~12 秒的 12 项全链路体检时中途手动切换节点或关闭护航，旧体检异步结果返回后误触发新节点的自动拉闸或污染纯净度缓存。 | **高** | 在 `AiShieldController` 引入与 `SetupAction` 对齐的 `_auditGeneration` 代际令牌校验：任何节点变更、配置开关切换立即令在途旧体检结果失效丢弃。 |
| **R-05** | **程序架构层**<br>（高频状态推送引发 UI 帧率劣化） | 内核每秒推送流量与每 5 秒追加遥测采样时，若顶层摘要 Provider 未使用 `.select()` 精确裁剪或缺少值相等比较，将触发跨页面 60fps/1s 级联无效重建。 | **中** | 为 `AiShieldLiveSummary` 实现严格值相等，在 `aiShieldLiveSummaryProvider` 与首页状态条中用 `.select()` 隔离高频遥测数组，常驻水脉动效强制包裹 `RepaintBoundary` 并在待命态停表。 |
| **R-06** | **特权安全层**<br>（本地提权 Helper 滥用与配置注入） | 恶意本地进程尝试连接 root 权限运行的 `com.follow.mclash.core` Unix Socket，或恶意订阅通过特殊字符节点名破坏正则过滤器。 | **高** | 内核层强制执行 XNU 父进程 PID + Team ID `42M7GZT4B7` 签名双向鉴权及目录句柄级删除限制；编译层对所有节点名执行 `RegExp.escape` 与反引号转义，拒绝保留字覆写。 |
| **R-07** | **跨平台兼容层**<br>（非 macOS 平台能力断层） | Windows / Linux / Android 端暂无 `ssafe-engine` Swift 二进制，若硬编码 `/usr/bin/open` 或二元 `isMacOS` 判断会导致外部链接静默失灵或出现不可点击的死按钮。 | **中** | 统一外部链接调用为全平台 `globalState.openUrl`，macOS 缺失 `ssafe-engine` 时平滑回退 `super.queryStatus` 纯 Dart 探针，非支持平台隐藏专属沙盒按钮并按真实 OS 展示诊断术语。 |
| **R-08** | **小白交互层**<br>（自动断网保护触发后的认知恐慌） | 自动断网保护生效后 Claude/ChatGPT 无法加载，小白用户切回「新手首页」查看时若首页未同步醒目展示「防泄漏断网保护生效中」，会误以为代理坏死而反复重装。 | **高** | 打通「新手首页 ↔ AI 护航页」跨页紧急状态投影：拉闸生效期间首页 AI 卡与顶栏同步呈现琥珀/珊瑚红人话提示与「一键解除/换线恢复」直达动作，彻底消除底层异常信息黑盒。 |

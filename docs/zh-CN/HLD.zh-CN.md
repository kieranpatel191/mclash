# Mclash 系统高层架构设计（HLD · 权威规范）

**文档状态**：Living Canonical Architecture（基线版本 `0.9.17+2026120401` / 内核 `mihomo v1.19.34-mclash.1`）  
**关联文档**：[产品需求文档 PRD](PRD.zh-CN.md) · [分层架构详解](LAYERED-ARCHITECTURE-DESIGN.zh-CN.md) · [源码模块地图](ARCHITECTURE.zh-CN.md) · [内核锁定与补丁契约](../../core/ENGINE.md) · [上游无损升级规范](UPSTREAM-UPGRADE-STRATEGY.zh-CN.md)

---

## 1. 系统上下文与分层架构

Mclash 采用「**Flutter 声明式控制面 + Rust 异步帧传输桥 + Go mihomo 高性能数据面**」三层解耦架构。二开定制逻辑严格收敛在 `lib/custom/` 与增量配置编译层，保持原版高级视图与内核 IPC 帧协议稳定。

```mermaid
flowchart TB
  subgraph UI["表现与交互层 (Flutter Material 3 + Morewater Design)"]
    BH["Mclash 新手首页<br/>lib/custom/beginner_home.dart"]
    DASH["原版高级视图<br/>Dashboard / Proxies / Profiles / Config"]
  end

  subgraph STATE["状态与编排层 (Riverpod Notifiers + Managers)"]
    SA["SetupAction & CoreAction<br/>并发代际锁 + 可重入状态门闩"]
    SP["SmartProxyProbeController<br/>同国评分 / 探测节流 / 归属权管理"]
    TASK["makeRealProfileTask<br/>覆写 + 原生 TUN DNS + 场景专线合成"]
    MGR["Platform Managers<br/>ProxyManager / AppStateManager / CoreManager"]
  end

  subgraph STORE["本地持久化层 (macOS Application Support & Preferences)"]
    DB[("Drift SQLite v3 (WAL)<br/>Profiles / Rules / ProbeRecords")]
    PREF[("SharedPreferences (.plist)<br/>Config 子树隔离反序列化")]
    FS[("File System (APFS Inherited ACL)<br/>profiles/*.yaml · config.yaml · .mrs")]
  end

  subgraph BRIDGE["跨进程通信与特权边界"]
    IPC["Rust IPC (Unix Socket / Named Pipe)<br/>长度前缀 JSON Action/ActionResult"]
    HELPER["macOS 特权 Helper<br/>/Library/PrivilegedHelperTools/com.follow.mclash.core"]
  end

  subgraph CORE["网络执行数据面 (Go 1.27 + mihomo v1.19.34-mclash.1)"]
    HUB["Go Bridge<br/>core/server.go · hub.go · common.go"]
    MIHOMO["mihomo Engine + sing-tun v0.4.29<br/>System Proxy · utun · SCDynamicStore Native DNS · libproc"]
  end

  BH --> SA
  BH --> SP
  DASH --> SA
  SA --> TASK
  SA --> DB
  SA --> PREF
  TASK --> FS
  MGR --> SA
  SA --> IPC
  IPC --> HELPER
  HELPER --> HUB
  HUB --> MIHOMO
  MIHOMO --> FS
```

---

## 2. 跨平台内核通信与 macOS 特权安全设计

### 2.1 双模式内核接入
- **桌面端（macOS / Windows / Linux — `CoreService`）**：Go 核心以 `CGO_ENABLED=0` 编译为独立可执行文件 `FlClashCore`。Flutter 通过 `plugins/rust_api` 建立本地 Unix Domain Socket（Windows 为 Named Pipe），以 4 字节小端长度前缀承载 JSON `Action` 请求与异步事件流（日志、流量、延迟、连接、崩溃）；当 IPC 发生 EOF 断开时，`core/server.go` 自动触发 `handleShutdown()` 防止孤儿内核驻留。
- **移动端（Android — `CoreLib`）**：Go 核心以 `-buildmode=c-shared` 编译为 `libclash.so`，经 Android VPN Service 与 JNI 桥接调用。

### 2.2 macOS 独立特权 Helper 与防篡改模型
为彻底解决在已公证 `.app` 包内执行 `chown root + setuid` 破坏代码签名及触发 macOS TCC `SystemPolicyAppBundles` 拦截的问题，Mclash 采用外部受保护 Helper 架构（[macos_core_helper.dart](../../lib/common/macos_core_helper.dart)）：
1. **不可变应用包**：`/Applications/Mclash.app` 内嵌的 `Contents/MacOS/FlClashCore` 保持普通用户权限与完整 Developer ID 签名，日常代理直接启动该普通权限进程。
2. **原子化授权安装**：首次开启深度代理时，通过 `osascript ... with administrator privileges` 在临时目录校验随包核心满足 `identifier "com.follow.mclash.core"` 且 Team ID 为 `42M7GZT4B7` 的苹果代码签名约束后，原子移动至 `/Library/PrivilegedHelperTools/com.follow.mclash.core`（`root:wheel`，`04755`）。
3. **版本字节级强一致**：`MacosCoreHelper.isReady()` 每次校验目录/文件无附加 ACL、无组/其他写权限，并用 `/usr/bin/cmp -s` 比对随包核心与已安装 Helper 字节完全一致；客户端升级内核后下次启动深度代理自动平滑更新 Helper。
4. **双向安全边界**：
   - **父进程 XNU 代码签名鉴权**：特权 Helper 启动后校验父进程及 IPC 对端的签名身份，拒绝非官方 Mclash 客户端借壳提权；
   - **目录与特权配置范围限制（`os.Root` + `validatePrivilegedRawConfigScope`）**：内核配置读取、订阅侧载与临时校验文件（统一限定在 `<homeDir>/temp`）全部走 `os.Root` 沙箱，拒绝符号链接、Windows NTFS Junction 重解析点、越界证书/私钥路径以及 `tunnels` / `tuic-server` / `iptables` 等任意入站转发原语。
5. **Windows 独立特权服务安全边界**（`services/helper`）：`MclashHelperService.exe` 通过 PowerShell UTF-16LE `-EncodedCommand` 安全提权安装并锁定二进制与 `%PROGRAMDATA%\com.follow.mclash\helper.secret` 的交互式用户 DACL（拒绝重解析点与硬链接劫持），并在运行期双重校验 `FlClashCore.exe` 同目录路径与 SHA-256 哈希。

### 2.3 APFS 数据目录继承 ACL（根治 `root` 文件属主污染）
当特权核心（`euid=0`）运行时，其写入的 `cache.db` 与远程下载的 `.mrs` 规则集文件属主为 `root`。若无额外保护，切回普通权限日常代理后会出现更新订阅/规则集 `Permission denied`。
- **架构解法**：在 [controller.dart](../../lib/core/controller.dart) 执行 `initClash` 告知内核 `homeDir` **之前**，调用 `System.grantHomeDirAccess(homeDirPath)`（[system.dart](../../lib/common/system.dart)）执行幂等 `/bin/chmod -R +a "user:$USER allow list,search,add_file,add_subdirectory,delete,delete_child,file_inherit,directory_inherit"`。此后 `root` 核心在该目录新建的任何子目录与文件均自动继承当前用户的完整读写删除权限。

---

## 3. 深度代理（TUN）与 macOS 原生 DNS 架构

### 3.1 废弃 `networksetup` 改写，全面启用 `tun.dns-mode: native`
旧版基座通过 `route -n get default` + `networksetup -setdnsservers` 改写物理网卡 DNS，存在三大结构性缺陷：`utun` 接管默认路由后查不到物理服务名、空格分割截断 `"USB 10/100/1000 LAN"` 等多词网卡名、以及进程崩溃后系统 DNS 永久残留。

`0.9.2+` 升级至 `mihomo v1.19.34-mclash.1`（集成 `sing-tun v0.4.29`）后采用原生动态存储方案：
1. **配置合成层**（[task.dart](../../lib/common/task.dart)）：在 macOS 下依据用户 `autoSetSystemDns` 开关向运行态 YAML 注入 `tun.dns-mode: "native"`（关闭时强制 `"disabled"`；若订阅显式指定非空模式如 `"hijack"` 且开关开启则予以尊重），同时固定注入 `tun.auto-detect-interface: true` 保障 Wi-Fi / 扩展坞有线切换时出口网卡自动重绑。
2. **内核执行层**（[common.go](../../core/common.go)）：`applyConfig` 与实时 `updateConfig` 均解析并传递 `DNSMode`。`sing-tun` 在 `native` 模式下直接向 macOS `configd`（`SCDynamicStore`）注册虚拟网卡级动态 DNS，**核心进程退出或崩溃时由 macOS 内核态 `configd` 自动清空回收**，零持久化污染。
3. **跨进程归属识别**：通过引擎补丁 `0003` 引入 `libproc` 同用户文件描述符扫描与最近命中缓存，解决新版 macOS 隐藏跨进程 `pcblist_n` 导致的 `PROCESS-NAME` 分流规则失效问题。

### 3.2 公网绕过修复与配置平滑迁移
默认系统代理绕过列表 `defaultBypassDomain` 已将错误的 `'172.2*'`（会误匹配 `172.2.0.0/16` 与 `172.200.0.0–172.255.255.255` 公网段）精确收敛为 RFC1918 私网段 `'172.20.*'`～`'172.29.*'`，并在 `Config.realFromJson` 反序列化时无损替换老用户持久化的历史 `'172.2*'` 与拼写错误的 `'*.msftnsci.com'` 条目。

---

## 4. 核心并发状态机与原子模式切换设计

代理客户端最易发生隐蔽故障的区域是「异步授权弹窗、内核进程重启、防抖配置更新与用户连续点击」的交叠竞态。Mclash 通过四道机制保证强一致：

```mermaid
sequenceDiagram
  participant User as 用户 (日常代理运行中)
  participant BHC as BeginnerHomeController
  participant SA as SetupAction (_statusUpdateIdle)
  participant CM as CoreManager (Debounce)
  participant Core as Privileged Helper Core

  User->>BHC: 点击「启用深度代理」
  BHC->>BHC: 快照当前状态 (systemProxy=true, selectedMap, SmartPolicy.daily)
  BHC->>BHC: configureMode(deep, deferSystemProxyDisable=true)<br/>保持 systemProxy=true 不断网，预置 tun.enable=true
  BHC->>SA: updateStatus(true) [_activeStatusUpdates: 0→1]
  CM->>SA: updateConfigDebounce 触发，阻塞等待 _statusUpdateIdle
  alt 用户取消密码框 或 TUN 启动失败
    SA-->>BHC: 返回 false (未开启监听器)
    BHC->>BHC: restorePreviousMode()<br/>完整回滚 tun.enable=false, selectedMap 与 daily 护航，保留已选 deep 节点
    SA-->>CM: _statusUpdateIdle 释放 (tun.enable==realTunEnable==false，零多余重载)
  else 授权通过且 TUN 监听启动成功
    SA->>Core: restartAfterAuthorization (重入计数 1→2→1) + setupConfig + startListener
    SA->>SA: 置位 realTunEnable = true
    SA-->>BHC: 返回 true [_activeStatusUpdates: 1→0，释放 _statusUpdateIdle]
    SA-->>CM: 唤醒防抖检查 (tun.enable==realTunEnable==true，跳过重复 applyProfile)
    BHC->>BHC: 关闭 systemProxy=false + 重新确认 SmartProxyPolicy.deep 归属权
  end
```

1. **代际淘汰（`_setupGeneration` / `_runGeneration` / `_laneGeneration`）**：任何订阅切换、配置变更或停止指令均递增代际号；异步 `await` 返回后第一时间校验 `isCurrent()`，过期任务禁止写入磁盘或改写运行态。
2. **串行写尾链（`_setupWriteTail`）**：确保 `config.yaml` 落盘、`setupConfig`、`updateConfig` 与全局模式出口确认严格按序排队，杜绝并发写坏内核运行态。
3. **可重入启停门闩（`_activeStatusUpdates` + `_statusUpdateIdle`）**：覆盖从 `updateStatus(true)`（含内部提权触发 `restartAfterAuthorization` 重入调用 `updateStatus`）直到 `_handleStart` 完成 `startListener` 并更新 `realTunEnableProvider` 的完整生命周期，彻底消灭防抖器在半启动窗口触发二次全量重载的竞态。
4. **智能护航归属权联动**：`SmartProxyProbeController` 监听手动改选点、改模式或改 `systemProxy` 时自动释放旧护航计划；在深度代理延迟关闭 `systemProxy` 收尾处显式重申 `SmartProxyPolicy.deep` 归属权，保证后台同国容灾无缝衔接。

---

## 5. 配置编译与场景专线合成流水线

`makeRealProfileTask`（[task.dart](../../lib/common/task.dart)）是纯函数式配置编译器，输入不可变 `MakeRealProfileState`（内部对 `rawConfig['tun']` 等嵌套 Map 做防御性深拷贝，绝不污染输入缓存），按固定顺序合成最终 `config.yaml`：
1. 应用基础端口、进程查找模式、覆写规则/脚本与 DNS 策略；
2. 合成桌面/移动 `tun` 参数，注入 `auto-detect-interface: true` 与平台默认 `dns-mode`；
3. 遍历当前订阅启用的 `ProxyLane`：
   - 名称冲突避让：若订阅已存在同名组或 `rule-provider`，自动追加递增后缀并将实际生效路由名回传 `activeLaneRoutesProvider`；
   - 节点存在性校验：检查目标节点是否存在于静态 `proxies`、代理组或可加载 `proxy-providers`（provider-only 订阅采用精确正则 `^escaped$` 过滤）；流媒体等常规专线失效节点自动降级为 `['DIRECT']`，而 **`LaneScene.ai`（AI 护航）严格执行 Fail-Closed**：绑定节点不可用或触发熔断时锁定 `['REJECT']` + DNS `rcode://refused`（绝不降级 `DIRECT`），同时剥离订阅原始输入中的高危入站键并按需挂载 `127.0.0.1:27890` 禁 UDP 专口与 `Mclash-AI-Relay` 两跳拨号链；
   - 规则前置注入：将专线自定义域名与 `RULE-SET` 插入通用规则最前方；若 `tun.enable` 且配置缺失 `sniffer`，自动补齐 TLS/HTTP/QUIC 域名嗅探以保障 Fake-IP/TUN 命中率。

---

## 6. 数据持久化与兼容性架构

| 存储介质 | 路径（macOS 正式版） | 版本与并发策略 | 容错与演进铁律 |
| :--- | :--- | :--- | :--- |
| **Drift / SQLite** | `~/Library/Application Support/com.follow.mclash/database.sqlite` | `schemaVersion = 3`；开启 `PRAGMA journal_mode = WAL` + `busy_timeout = 5000` | 承载 `Profiles`、`Scripts`、`Rules`、`ProfileRuleLinks`、`ProxyGroups`、`IconRecords`、`SmartProxyProbeRecords` 7 张表。后续演进必须在 `3` 之上幂等递增（`4, 5...`），严禁套用上游 `schemaVersion = 26` |
| **应用偏好配置** | `~/Library/Preferences/com.follow.mclash.plist`（键 `flutter.config`） | `Config.realFromJson` 子树级异常隔离 | `davProps`、`networkProps`、`vpnProps`、`patchClashConfig`、`beginnerHomeProps`、`hotKeyActions` 各自独立 `try/catch` 解析；单一旧枚举或损坏字段仅回退该子模块默认值，绝不连坐清空 `currentProfileId` 与用户预设 |
| **构建溯源清单** | `Mclash.app/Contents/Resources/mclash-build.json` | 打包封签前由 [mclash_build_manifest.py](../../tools/mclash_build_manifest.py) 生成 | 固化 `clientCommit`、`clientTrackedChanges: false`、`engineCommit`、`engineTree`、`engineDirty: false`、`coreSha256` 与 `go version -m` 依赖树，支撑线上问题 100% 精确复现 |

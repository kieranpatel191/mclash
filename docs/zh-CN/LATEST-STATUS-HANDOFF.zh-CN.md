# Mclash 当前状态与交接卡 · 2026-12-08

当前工作区与 GitHub 仓库 `main` 分支已推进至 **`0.9.26+2026120803`**（线上发行号与 Release 标签 `v0.9.26-2026120803`）。全仓文档导航见 [文档中心](README.md)，AI Agent 接入与自动配置见 [Agent 接入全指南](AGENT-INTEGRATION-GUIDE.zh-CN.md) 与 [Agent 一键部署执行手册](AGENT-BOOTSTRAP-PLAYBOOK.zh-CN.md)，产品规范见 [PRD](PRD.zh-CN.md)，系统设计见 [HLD](HLD.zh-CN.md)，回滚操作见 [阶段台账与回滚手册](ROLLBACK-AND-RELEASES.zh-CN.md)。

## 1. 版本与内核权威核对表

| 项目 | 当前权威值（`0.9.26+2026120803` 正式版） |
| :--- | :--- |
| **客户端版本** | `pubspec.yaml`：`0.9.26+2026120803` · `website/VERSION`：`0.9.26-2026120803` |
| **代理内核基线** | `mihomo v1.19.34-mclash.1`（提交 `4c3a99e03c0fb4eaa76998290aab8a07a826c349`，树哈希 `d79d0da43cafe5e80cad59340714d30a2a196e46`，`sing-tun v0.4.29`） |
| **GitHub 仓库与发行版** | `https://github.com/kieranpatel191/mclash` · Release `v0.9.26-2026120803` · 官网 `https://mclash.morewater.top/` |
| **公证与校验制品摘要** | `macos-arm64.dmg`：`785386a89b9c14bd33e8f3e0fe327e4bf5b237f56c066260ce452b35a27f225a`<br/>`macos-x64.dmg`：`2c30f7ca6b0d8c19e108d06731e625a492e5b638486c907c2e0b2b7cf61895a0`<br/>`macos-arm64.zip`：`fbe3a953e6de37dc6baf18c2fe9b5cc5b01d1ead3fa9d93768f0a65ee106baec`<br/>`macos-x64.zip`：`08115cd53dcea5a4a86952e0f8a566c16f1421e0186e500c44093dea18a10938`<br/>`windows-x64-setup.exe`：`c4993e0d7abe6e80ac76b3b751d848ad1460ba115a5b66388a0e6355d1a18138`<br/>`windows-x64-portable.zip`：`0b5ee35844a559a8cc011d49a7ada876fa7d1265fef016b04fafa750968fc140` |
| **自动化验证矩阵** | Flutter 根工程 **`598 / 598`** 单元/组件/真核测试全绿 + `plugins/proxy` `10 / 10` 全绿 + `build_tool` `12 / 12` 全绿（共 **`620 / 620`**）；Go `core` 控制面隔离、接口探测限流与背压容灾单测全绿；Rust `rust_api` 与 Windows `services/helper` 单测全绿；`mclash-agent` 零依赖 CLI 与 `mclash_agent_config.dart` Schema 校验通过 |

## 2. `0.9.7 → 0.9.26` 已闭环关键能力里程碑

1. **AI 护航 v6 四大正交核心板块与总汇实时状态机（`0.9.11`–`0.9.15`）**：
   - 将复杂的网络防漏工程收敛为「① AI 专线护航 · ② AI 环境与 IP 检测 · ③ 支持双向独立开关的自动断网保护 · ④ AI 隐私遥测静默」四大板块与实时交互状态机；
   - 打通新手首页与护航子专页的跨页 **「1 秒恢复 AI 联网」** 危机横幅，识别纯独立家宽运行态，消除首屏底层工程黑话。
2. **独享静态家宽多格式一键导入与两跳链式隔离（`0.9.8`–`0.9.15`）**：
   - 原生支持 `socks5://`、`http://`、`ip:port:user:pass`、`user:pass@ip:port`、`ip:port user pass` 及主流现代协议容错粘贴与剪贴板识别；
   - 自动构建 `日常梯子 (Mclash-AI-Relay) -> 独享家宽` 两跳 `dialer-proxy` 链路，并为订阅内 `include-all` 策略组注入 `exclude-filter` 严防日常流量吸走计费家宽。
3. **三师协同网络环境链路与并发安全加固（`0.9.15`）**：
   - 修复 Mihomo `nameserver-policy` `OrderedMap` 保序优先级（独立家宽 Bootstrap → 显式 AI 域 → AI 规则集 → 原订阅策略），同步写入 `proxy-server-nameserver-policy`；
   - 新增双栈宽带/5G 热点下的 TUN `inet6-address` 捕获与首条 `IP-CIDR6` 阻断、WebRTC STUN 端口拦截、`mtu: 1500` 防分片黑洞、`深度 → 日常` 切换零空窗等待、Clash Verge `:7892` 动态避让端口透传沙盒、有界子进程 `runBoundedProcess` 及体检 `_auditGeneration` 代际令牌。
4. **AI Agent 双平面接入与控制指南体系（`0.9.15`）**：
   - 补齐 [AGENT-INTEGRATION-GUIDE.zh-CN.md](AGENT-INTEGRATION-GUIDE.zh-CN.md) 与 `mclash_agent_config.dart` 完整 `aiShield` Schema，统一覆盖 CLI/IDE/SDK 数据面接入与控制面自动化编排。
5. **AI 护航自动联动深度代理（TUN）与跨电脑首次订阅导入零越界修复（`0.9.16`）**：
   - 开启 AI 护航在冷启动、日常代理运行态及纯独立静态家宽底座下均自动晋升至「深度代理（虚拟网卡 TUN）」，延迟拆桥不断流，取消授权原子回滚，并打通「工具 → 网络 → 虚拟网卡」与首页模式卡双向实时同步；
   - 将订阅下载与校验暂存统一收敛至 `<homeDir>/temp` 数据沙盒内，外部文件导入自动中转校验，兼容 Windows 重定向 `Roaming` 目录、NTFS 8.3 短路径、UTF-8 BOM、Base64 / V2Ray URI 订阅转换与多路由下载回退，彻底根除 `escapes data root` 报错。
6. **方案 A 全栈特权边界加固、全入口原子 TUN 事务与性能提速（`0.9.17`）**：
   - 恢复全局标准 TLS 根证书校验并脱敏日志；特权内核升级 `os.Root` 限域读取、拦截 NTFS Junction 重解析点与 `tunnels` / `tuic-server` 等高危入站原语；订阅拉取新增 16 MiB 流式上限、SSRF 重定向拦截与 YAML 锚点炸弹防护；Windows 特权服务升级为 PowerShell UTF-16LE 安全提权与 `ProgramData` 密钥重解析点锁死；
   - 网络设置页、仪表盘与系统托盘的 TUN 开关统一接入 `setTunEnabledAtomically` 状态事务，补齐 AI 护航同步重入锁与熔断 `Mode.rule` 强制修正；空闲态暂停后台子进程轮询，测速批量写库并幂等建立 `idx_probe_created_at` 索引。
7. **应用内 SHA-256 更新中心、`mclash-agent` 零依赖 CLI、官网剧场重构与熔断/TUN 全链路根治（`0.9.18`–`0.9.19`）**：
   - 新增双阶段 SHA-256 进度更新中心与零依赖 `tools/mclash-agent` CLI，升级官网双首屏 57s 有声导览与 KV 视觉体系；
   - 补齐 macOS Seatbelt `/private/var/run/mDNSResponder` 符号链接封堵与旧 `.sb` 自动升级自愈，修复 `strictFailClosed=false` 下 Mihomo `empty-fallback` 禁填策略组校验及冷启动首次 TUN 提权 `_inPrivilegeEscalation` 衔接。
8. **国内分流海外 DoH 死锁根治、PR #1 端口漂移合入、Codex 全链路畅通与免二次密码时区锁（`0.9.20`）**：
   - 自动清洗订阅未挂代理的海外被封 DoH 并补齐国内高速 DNS、放行三大运营商公网 IPv6 段（`2408::/2409::/240e::`）与微信/火山方舟 `fake-ip-filter` 豁免，实现淘宝、小红书、B 站、微信图片与 `Stype` 满速直连且 AI 零泄露；
   - 合入并加固 PR `#1`（根除 `TIME_WAIT` 与自家 Helper 导致的 `:7890` 漂移），消除机场跨合规国分流误拉闸，补齐 Codex `.openai.org` 鉴权域并解除 `codex` 嵌套沙盒冲突；
   - 新增复用首次授权（免二次输密码）的系统自动时区锁与多国时区一键切换、AI 多国出口继承与胶囊秒切、Claude 卡片内联云端隐私闭环及跨机 `mclash-agent doctor / fix-env` 一键诊断修复。
9. **Windows TUN `gvisor` + 三层防火墙放行、全系 AI Agent 精准域名收口、单家宽硬锁与跨版本覆盖升级自愈（`0.9.21`）**：
   - Windows 默认升级 `TunStack.gvisor` 并在 Inno Setup、PowerShell 提权与 `MclashHelperService` 三层幂等注册 `FlClashCore.exe` 入出站防火墙放行规则，根治公用网络下 WFP 拦截导致 `198.18.0.x` 虚拟网卡超时；
   - 补齐 Antigravity（`daily-cloudcode-pa.googleapis.com` / `antigravity.google` / `oauth2.googleapis.com`）、Codex Azure/LiveKit/Statsig/Arkose（置顶于 `microsoft,DIRECT` 之前）、Claude 与 Cursor 完整域名矩阵，剥离 `fake-ip-filter` 父域通配穿透，共享 `.mrs` 规则缓存并修复 `.cn` 子串误判；
   - 默认锁死单家宽唯一出口（`allowSameCountryFailover: false`），重构熔断 12s 启动宽限期、180s 巡检二次确认防抖、仅精准断开 AI 连接与 `killswitch-history.jsonl` 持久化溯源；
   - 新增跨版本覆盖安装无损自愈引擎（`UpgradeSelfHeal` 自动清理污染 `cache.db` 与残损 `.mrs` 并恢复安全开关）、启动前 `:7890` + `:27890` + 外部虚拟网卡冲突避让盾、空转 `clash-verge-service` 误报过滤及全界面通俗代理术语收敛。
10. **Windows 特权服务零单点故障自愈、内核态 WFP 防直连守卫与 GitHub Issues #2/#3/#4 全闭环（`0.9.22`）**：
   - 终结 `MclashHelperService` 单点故障：安装包与 PowerShell 提权脚本同步配置 `sc failure` 秒级自动拉起 + `failureflag 1`（覆盖 `TerminateProcess` 退出码 `1067`）+ 最小权限服务唤醒 SDDL，配合 `CoreManager.onCrash` 静默等待与特权通道复位，实现免 UAC 秒级无感重连；
   - 新增 Windows 内核级 WFP 防直连守卫（`Mclash AI Fail-Closed Guard`）：开启深度代理与自动断网保护后，在物理网卡出站层对已安装及运行中的全系 AI 客户端进程挂载公网兜底拦截（精确豁免 `Mclash` 虚拟网卡、`127.0.0.1` 专口、局域网与 Fake-IP），即使特权服务与内核同时崩溃，AI 流量也绝不回落家宽裸奔；
   - 修复 Issue `#2`（Windows Debug 构建仅按仓库路径回收调试进程，绝不误杀已安装系统服务）、Issue `#3`（`mclash-agent` 在 `--home` 下严格隔离 Windows `APPDATA` 并内置宿主机防写哨兵）及 Issue `#4`（规则模式下显式挂代理的海外 DoH 不再混入国内 DNS，改为通过 `nameserver-policy` 定向解析国内直连域名，彻底阻断通用海外 DNS/EDNS 地域暴露）。
11. **长时运行与睡眠唤醒四连环断连根治、四维热自愈看门狗与后台 60 倍降耗（`0.9.23`）**：
   - **Go + Rust IPC 控制面/遥测面彻底解耦**：`core/server.go` 引入 `asyncEventCh`（`cap=256` 满载丢弃旧遥测，绝不反压阻塞控制流）、唤醒洪峰 `RequestMessage` 限流（`<=80/s`）、`512 KB` `AF_UNIX` 读写缓冲与 `0` 字节写超时免断连重试，杜绝 UI/GPU 瞬时繁忙撑爆 `8 KB` 套接字导致 `utun` 隧道自毁；
   - **防系统清扫 IPC 路径与特权二次握手**：Unix 套接字从 `/var/folders/.../T/`（macOS `dirhelper` 定时清理区）迁至 `0700` `~/Library/Caches/mclash/`，启动前核验磁盘节点，非 `exit(78)` 瞬态异常自动重建监听重试特权 Helper；
   - **不可磨灭运行意图与全链路自愈看门狗**：`SetupAction.runPreservingIntent` 保护 `_desiredStart` 在重连抖动下绝不被清空，`CoreManager.onCrash` 升级为 6 级退避（覆盖 ~74s 唤醒窗口），新增 `CoreAction.ensureRuntimeHealthy` 在系统唤醒、网络切换、窗口激活与 45s 后台心跳中探活并无感恢复 IPC、`utun` 网卡与 `:27890` AI 专口；
   - **后台静默降耗与黑匣子持久化**：新增 `ambientMotionActiveNotifier` + 后台页签 `TickerMode` 冻结与托盘更新去重，托盘隐藏态 CPU 从 `~60.3%` 骤降至 `0.2%–1.1%`；新增 `512 KB` 自动轮转脱敏黑匣子 `logs/mclash-runtime.jsonl`。
12. **AI 护航 v7 深空流光实时总控台、零死锁双通道加密 DNS、零误杀超时识别与 CDHash 434ms 免密热升级（`0.9.24`）**：
   - **AI 护航 v7 三层渐进流光总控台**：重构为「深空墨岩流光主舞台 + 三张零冗余能力舱 + 按需展开拓扑示波抽屉」，内嵌实时贝塞尔光子流双轨导管、环形连接表盘、明文 IPv4 自动脱敏掩码（`108.241.*.*`）与微抬全圆角胶囊操控坞，失焦自动停帧维持 `0%` 空闲 GPU 占用；
   - **零泄露且零死锁黄金分流 DNS**：海外域名 `100%` 经代理链加密 DoH 解析，代理节点入口域名并入纯 IP 字面量 `DoH (#h3=false) + DoT (:853)` 加密双通道冗余，国内白名单走高速 UDP + 纯 IP DoH 秒解，策略组健康检查自动升级 HTTPS TLS，根除弱网与网卡重绑 DNS 死锁；
   - **探测超时与受限区精准解耦**：区分网络拥塞 `0/6` 超时（`supportedRegion: null`）与真实落入受限国家代码（`CN`/`HK`/`RU`），彻底消除带宽打满时误拉起持久化 `emergencyKillSwitch`；
   - **特权内核 CDHash 密码学直连与二次确认自愈看门狗**：macOS 特权 Helper 在严格校验 Developer ID 指定签名策略下支持 `CDHash` 代码页等价直连，覆盖升级后 `434ms` 免密码弹窗直接启动 `utun` 虚拟网卡；看门狗端口与网卡探活升级为双次确认防抖并避让配置事务，过期订阅拉取失败自动进入 6 小时退避。
13. **全局右上角零打扰三态微胶囊更新中心、双源分级灰度控场与 macOS 免拖 DMG 原位热升级（`0.9.25`）**：
   - **右上角三态静默微胶囊（`MorewaterAmbientUpdatePill`）**：移除启动强弹窗与「取消即永久关闭更新」陷阱，统一覆盖首页、AI 护航顶栏、Windows/Linux 窗口栏（兼容无 `Overlay`/`Navigator` 顶层节点）与系统托盘菜单；支持 `silent` / `normal` / `critical` / `readyToInstall` 递进、`headline` 一句话悬停气泡与单版本静音持久化（`update-state.json`）；
   - **官网与 GitHub 双源互备 + ETag/灰度协议**：清单与安装包流式支持 `mclash.morewater.top` 与 GitHub Releases 镜像无缝回退（全程校验同一份 64 位 SHA-256 并拦截 `download['file']` 路径穿越），首查推迟至代理内核就绪 8s 后并支持 HTTP `If-None-Match (304)` 与 `rollout (0..100)` 灰度；
   - **macOS 免拖 DMG 三重签名原位热替换**：客户端自动优先下载公证 `.app.zip`，经双阶段 SHA-256 与 Apple Developer ID OID + Team `42M7GZT4B7` 三重 `codesign` 核验后，由零字符串插值 POSIX 原子脚本等待旧进程退出、原位替换（失败自动回滚）并重启，配合 `CDHash` 特权直连实现免拖 DMG、免输开机密码 3 秒恢复虚拟网卡护航。
14. **Wi-Fi 闪断四重防假熔断根治、原家宽 0 秒自动重连、AnyTLS 防假死引擎与 GitHub/DeepSeek Harness 纯净专线（`0.9.26`）**：
   - **单节点严格锁定消除 `fallback -> REJECT` 60s 自锁与测速中态红灯误闪**：单节点防漂移锁定下 `Mclash-AI-Ingress` 编译为零后台探活 `select`（`proxies: [pinnedNode, 'REJECT']` + `empty-fallback: 'REJECT'` + `disable-udp: true`），`Mclash-AI-Relay` 移除末尾 `REJECT` 成员仅保留 `empty-fallback: 'REJECT'`，在 100% 零直连泄露下彻底消除 1–2s Wi-Fi 抖动误锁 `REJECT` 60s–300s 的假熔断，Wi-Fi 恢复第 1 毫秒原家宽 IP 自动恢复直通、绝不强制换节点；同时修正测速进行中 `delay == 0` 误判 `circuitBroken`；
   - **TUN 物理网卡真实在线识别、唤醒/重绑窗口防抖与内核日志风暴聚合**：新增 `NetworkConnectivityGuard` 精准过滤虚拟网卡 `[ConnectivityResult.vpn]` 伪在线态，在断网与重绑 `3.5s–4.3s` 稳定窗口内拦截空枪测速并对已健康锁定的 AI 家宽节点做单次超时吸收与 `2.2s` 二次确认；Go `core/hub.go` 与 `ServiceLogBuffer` 对 `[TUN] Auto detect interface` 洪峰实行 `<=2/s` IPC 限流与 `O(1)` 状态转换聚合，保护 `mclash-runtime.jsonl` 黑匣子不被冲刷；
   - **AnyTLS 防 NAT 僵尸会话、订阅广告纠偏与闲置旧订阅静默**：在 `makeRealProfileTask` 自动将 AnyTLS 节点收敛为 `min-idle-session: 0`、`idle-session-timeout <= 60s`；自动把订阅模板误指派至代理组的纯广告规则集（`RULE-SET,ads` / `GEOSITE,category-ads-all` 等）纠偏为本地 `REJECT`；后台自动更新仅轮询当前激活及跨订阅容灾备份订阅，并将过期订阅非 YAML 文本转化为单行中文提示；
   - **GitHub 全系与 DeepSeek Harness 插件生态并入锁定美区 AI 池**：开启 AI 护航后，`github.com`、`githubusercontent.com`、`codeload.github.com`、`ghcr.io`、`npmjs.org` 及 `awesome-dsh-plugin.com` 自动锁定走 `Mclash-AI-Ingress` 与代理链加密 DoH，同时保持 `deepseek.com` 国内模型直连；`mclash-agent doctor / fix-env` 支持无损备份配齐 `~/.dsh/.env`、`.dsh-market/state.json` 与 profile 级 `.npmrc`。

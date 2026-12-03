# Mclash 当前状态与交接卡 · 2026-12-03

当前工作区与 GitHub 仓库 `main` 分支已推进至 **`0.9.16+2026120302`**（线上发行号与 Release 标签 `v0.9.16-2026120302`）。全仓文档导航见 [文档中心](README.md)，AI Agent 接入与自动配置见 [Agent 接入全指南](AGENT-INTEGRATION-GUIDE.zh-CN.md)，产品规范见 [PRD](PRD.zh-CN.md)，系统设计见 [HLD](HLD.zh-CN.md)，回滚操作见 [阶段台账与回滚手册](ROLLBACK-AND-RELEASES.zh-CN.md)。

## 1. 版本与内核权威核对表

| 项目 | 当前权威值（`0.9.16+2026120302` 正式版） |
| :--- | :--- |
| **客户端版本** | `pubspec.yaml`：`0.9.16+2026120302` · `website/VERSION`：`0.9.16-2026120302` |
| **代理内核基线** | `mihomo v1.19.34-mclash.1`（提交 `4c3a99e03c0fb4eaa76998290aab8a07a826c349`，树哈希 `d79d0da43cafe5e80cad59340714d30a2a196e46`，`sing-tun v0.4.29`） |
| **GitHub 仓库与发行版** | `https://github.com/kieranpatel191/mclash` · Release `v0.9.16-2026120302` |
| **公证与校验制品摘要** | `macos-arm64.dmg`：`6a2afb0b657fec1db9588cba3f1a52616af37c3c0f437b4da8d30351229c5699`<br/>`macos-x64.dmg`：`cefabffb4133893da675161bfb159fe2a38cf8b13ffa0dd0e0ae12abfe50d4cd`<br/>`windows-x64-setup.exe`：`30c7fa07601272a94b917b873b3f73aad27dd5004a0612d5a59fc2583633461b`<br/>`windows-x64-portable.zip`：`f6adb073924e82777b2c5fec9fd02ea52680114e0c40f1e13188ee751f4ab435` |
| **自动化验证矩阵** | Flutter 根工程 **`553 / 553`** 单元/组件/真核测试全绿 + `plugins/proxy` `10 / 10` 全绿；Go `darwin/arm64`、`darwin/amd64` 与 `windows/amd64` 编译单测全绿；`mclash_agent_config.dart` Schema 校验通过 |

## 2. `0.9.7 → 0.9.15` 已闭环关键能力里程碑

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

# Mclash 当前状态与交接卡 · 2026-12-03

当前工作区与 GitHub 仓库 `main` 分支已推进至 **`0.9.16+2026120302`**（线上发行号与 Release 标签 `v0.9.16-2026120302`）。全仓文档导航见 [文档中心](README.md)，AI Agent 接入与自动配置见 [Agent 接入全指南](AGENT-INTEGRATION-GUIDE.zh-CN.md)，产品规范见 [PRD](PRD.zh-CN.md)，系统设计见 [HLD](HLD.zh-CN.md)，回滚操作见 [阶段台账与回滚手册](ROLLBACK-AND-RELEASES.zh-CN.md)。

## 1. 版本与内核权威核对表

| 项目 | 当前权威值（`0.9.16+2026120302` 正式版） |
| :--- | :--- |
| **客户端版本** | `pubspec.yaml`：`0.9.16+2026120302` · `website/VERSION`：`0.9.16-2026120302` |
| **代理内核基线** | `mihomo v1.19.34-mclash.1`（提交 `4c3a99e03c0fb4eaa76998290aab8a07a826c349`，树哈希 `d79d0da43cafe5e80cad59340714d30a2a196e46`，`sing-tun v0.4.29`） |
| **GitHub 仓库与发行版** | `https://github.com/kieranpatel191/mclash` · Release `v0.9.16-2026120302` |
| **公证与校验制品摘要** | `macos-arm64.dmg`：`1bf5827dabd1e494ff726bed55ea7324d7ee37ebd9e47e21d289ac868e9da9a4`<br/>`macos-x64.dmg`：`e16c6c6d855c30a25be34c52b989cea7983965ae7184a1696e9be961597a667a`<br/>`windows-x64-setup.exe`：`9acecf88a37a7c69bab85a0fe6e246600329ca6cc4d7a20bd6dd4000af278a93`<br/>`windows-x64-portable.zip`：`6f0ded43588e384eda4c2e0a9c6e4ea605769d76b1aca464fe1448aa6398b935` |
| **自动化验证矩阵** | Flutter 根工程 **`556 / 556`** 单元/组件/真核测试全绿 + `plugins/proxy` `10 / 10` 全绿（共 **`566 / 566`**）；Go `darwin/arm64`、`darwin/amd64` 与 `windows/amd64` 编译单测全绿；`mclash_agent_config.dart` Schema 校验通过 |

## 2. `0.9.7 → 0.9.16` 已闭环关键能力里程碑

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

<div align="center">
  <img src="website/assets/mclash-icon.png" alt="Mclash Logo" width="88" height="88" />
  <h1>Mclash</h1>
  <p><strong>跨平台极简智能代理与 AI 专属防封护航客户端</strong></p>
  <p>
    <a href="https://mclash.morewater.top/">官方网站 (mclash.morewater.top)</a> ·
    <a href="https://mclash.morewater.top/assets/media/mclash-intro.mp4">▶️ 59 秒有声教程视频（点击直接播放）</a> ·
    <a href="https://github.com/kieranpatel191/mclash/releases/latest">最新发行版下载</a> ·
    <a href="docs/zh-CN/AGENT-BOOTSTRAP-PLAYBOOK.zh-CN.md">AI Agent 一键部署执行手册</a> ·
    <a href="docs/zh-CN/AGENT-INTEGRATION-GUIDE.zh-CN.md">AI Agent 接入全指南</a> ·
    <a href="docs/zh-CN/README.md">L0–L3 工程文档中心</a> ·
    <a href="AGENTS.md">开发者与 Agent 规范</a>
  </p>
</div>

<div align="center">
  <a href="https://mclash.morewater.top/assets/media/mclash-intro.mp4" title="点击直接播放 59 秒有声产品介绍与 Agent 自动配置教程">
    <img src="website/assets/media/mclash-intro-poster.jpg" alt="点击播放：59 秒看懂 Mclash 八大重点功能与 Agent 三步全自动配置" width="88%" />
  </a>
  <p>
    <a href="https://mclash.morewater.top/assets/media/mclash-intro.mp4"><strong>▶️ 点击直接播放：59 秒看懂 Mclash 八大重点功能与小白 Agent 全自动配置（有声导览 · 1080p）</strong></a>
  </p>
</div>

---

## 30 秒极速上手（新手直装 / 甩手交给 AI Agent 全自动部署）

### 方式一：新手手动安装（3 步即用）
1. **下载安装包**：前往 **[官方网站 mclash.morewater.top](https://mclash.morewater.top/)** 或 **[GitHub Releases](https://github.com/kieranpatel191/mclash/releases/latest)** 下载对应电脑版本（macOS 拖入 `Applications`，Windows 双击 `-setup.exe` 安装；后续在首页顶栏版本号或「工具 → 关于」可一键校验升级）。
2. **导入订阅**：打开 Mclash，点击顶部 **「订阅」** 粘贴你的机场订阅链接（或直接在 AI 护航页粘贴购买的海外静态家宽 `ip:port:user:pass`）。
3. **一键开启护航**：点击首页 **「AI 护航」** 开关——Mclash 会自动为你挑选合规海外节点、启动虚拟网卡（TUN）全机防漏并挂载 `127.0.0.1:27890` 独立纯净专口。

### 方式二：把仓库和订阅直接交给你的 AI Agent 全自动安装配置（零手动操作）
直接复制下面这段话发给本机的 **Claude Code / Codex / OpenClaw / Cursor / Antigravity**，Agent 会按 [《Agent 一键自动部署执行手册》](docs/zh-CN/AGENT-BOOTSTRAP-PLAYBOOK.zh-CN.md) 调用零依赖 `mclash-agent` 自动完成下载验签安装、订阅入库、合规美/日/新节点绑定、AI 护航开启与 `:27890` 连通性实测：

```text
请阅读 https://github.com/kieranpatel191/mclash （重点看 docs/zh-CN/AGENT-BOOTSTRAP-PLAYBOOK.zh-CN.md），
帮我在本机自动安装最新版 Mclash 并配置开启「AI 护航模式」：
- 我的代理订阅链接：<在此粘贴你的订阅 URL>
- （可选）我的独享静态家宽：<若有则填 ip:port:user:pass，无则删掉本行>
完成后请核验 127.0.0.1:27890 专口出口地区并告诉我结果（不要打印我的真实公网 IP）。
```

---

## 项目概览

**Mclash** 是面向 macOS（Apple Silicon / Intel）、Windows 10/11（x64）、Linux 与 Android 打造的下一代智能网络代理与 **AI Agent 纯净专线护航客户端**。项目基于定制加固版 **`mihomo v1.19.34-mclash.1`** 内核（`sing-tun v0.4.29`）与 Flutter / Rust FFI 构建，将复杂的网络工程防线收敛为非技术用户一眼看懂的极简操作台，同时为 Claude Code、Codex CLI、Cursor、Antigravity 及自研 AI Agent 提供开箱即用的数据面隔离专口与控制面 JSON CLI。

- **当前正式版本**：`v0.9.24+2026120605`（线上发行标签 `v0.9.24-2026120605`）
- **代理内核基线**：`mihomo v1.19.34-mclash.1`（锁定树哈希 `d79d0da43cafe5e80cad59340714d30a2a196e46`）
- **自动化验证基线**：Flutter 单元/组件/真实内核 IPC 测试 **`592 / 592` 全绿** · `plugins/proxy` `10 / 10` 全绿 · `build_tool` `12 / 12` 全绿（共 **`614 / 614`**） · Go 内核双架构与控制面背压容灾单测全绿 · Rust 守护服务、IPC 通道与内核 WFP 防直连单测全绿

<p align="center">
  <img src="website/assets/media/showcase-cockpit.jpg" alt="Mclash 极简连接驾驶舱" width="92%" />
</p>

<p align="center">
  <img src="website/assets/media/showcase-ai-shield.jpg" alt="Mclash AI 护航工作台" width="45.5%" />
  <img src="website/assets/media/showcase-blueprint.jpg" alt="Mclash 安全防线与架构拆解" width="45.5%" />
</p>

---

## 核心功能矩阵

### 1. 极简三态连接驾驶舱（零真实 IP 暴露）
- **日常代理**：免管理员授权一键接管浏览器与常规桌面应用，内置 6 小时滑窗智能评分器与同国家平滑故障推荐（严守同国边界，绝不静默跨国跳线）。
- **深度代理（TUN 虚拟网卡）**：全机接管终端 CLI、Electron 语言服务器与原生套接字流量。`日常 ↔ 深度` 双向切换均采用**「先建新路、确权后再拆旧桥」的零空窗无断流协议**；若取消管理员授权或环境异常，**0 秒无损回退日常代理**。
- **自定义专业模式**：一键无损进入完整策略组、脚本覆写、规则分流与实时连接追踪专业视图。
- **隐私克制红线**：新手首屏与 AI 护航界面全程**零明文真实公网 IP（含压缩 IPv6）展示与留存**。

### 2. AI 护航四大正交核心板块（总汇实时动态状态机）
围绕 ChatGPT、Claude、Cursor、Codex CLI、Antigravity 等高频生产力场景，采用渐进式披露设计将防封与隐私能力划分为四大正交板块：

| 核心板块 | 解决的核心问题与技术实现 |
| :--- | :--- |
| **① AI 专线护航** | 挂载本地 `127.0.0.1:27890` 独立禁 UDP 混合专口，强制阻断 `UDP 443 (QUIC)` 穿透并将浏览器登录鉴权域与 API 锁定在同一纯净海外叶子节点；原生支持**「日常高速梯子 (`Mclash-AI-Relay`) → 海外独享静态家宽」两跳 `dialer-proxy` 链式代理**，并自动为日常 `include-all` 组追加 `exclude-filter` 严防日常视频/下载偷跑昂贵家宽流量。 |
| **② AI 环境与 IP 检测** | 并发核验 6 大核心 AI 域出口一致性、匿名识别原生住宅 ISP / 机房托管属性（自动拦截 `HK / CN / RU` 等受限地区），并结合网卡双栈 IPv6、系统时区与 Shell 代理冲突输出 **100 分制环境风控体检报告**。 |
| **③ 自动断网保护**<br>（支持双向独立开关） | **开启时（Fail-Closed）**：一旦锁定节点离线、出口漂移受限区或检出直连旁路，瞬时将 AI 出口切为 `REJECT`、按 `OrderedMap` 最高优先级将全部 AI 域名与规则集 DNS 锁死为内存级 `rcode://refused`，并调用 `closeConnections()` 斩断存量活跃连接；首页与护航页顶部同步弹出 **「1 秒恢复 AI 联网」** 人话横幅。<br>**关闭时**：节点离线自动平滑降级至主代理组保连通。 |
| **④ AI 隐私遥测静默** | 覆盖 Claude、Cursor、Antigravity、Codex、Windsurf 等 7 款主流软件的四层后台诊断/遥测上报治理（账号面板指引 + 本地配置改写 + 启动变量注入 + 专口进程级域名精确拦截）；任何本地配置修改前自动生成 **SHA-256 备份**，支持一键逐字节无损还原。 |

### 3. 复杂电脑网络环境零冲突共存与双栈防旁路
- **与 Clash Verge 等外部代理软件零打扰共存**：启动前自动检测 `:7890` 主端口、`:27890` AI 专口及外部虚拟网卡（`utun` / Wintun）冲突，冲突时自动避让空闲端口并以并存模式平稳运行；跨版本覆盖升级内置自动自愈引擎（保留全部订阅与节点，自动清理历史污染的 `cache.db` Fake-IP 缓存并恢复安全防漏状态）。
- **双栈宽带 / 5G 热点防泄漏**：TUN 护航态自动挂载 `inet6-address` 捕获全机双栈 IPv6 路由进虚拟网卡、保持 `dns.ipv6: false` 禁发 `AAAA` 并在首条规则拦截非受控公网 IPv6 与 WebRTC STUN（`UDP 3478/5349/19302`），同时钳制 `mtu: 1500` 根治双跳后量子 TLS 握手分片卡顿。
- **双平台系统级特权安全**：
  - **macOS**：独立特权内核 `/Library/PrivilegedHelperTools/com.follow.mclash.core`，基于 XNU `LOCAL_PEERTOKEN` (`audit_token_t`) + `p_idversion` 双检 + Team ID `42M7GZT4B7` 整包验签；DNS 采用原生 `SCDynamicStore` 动态注册，退出瞬间由系统 `configd` 自动零残留回收。
  - **Windows 10/11**：独立沙盒目录 `%APPDATA%\com.follow\mclash` 与特权服务 `MclashHelperService`（256 位 SDDL 密钥 + Core SHA-256 哈希锁 + 同目录进程验真 + 卸载自动清理 WinInet 代理残留）。

---

## AI Agent 如何接入、使用与自动化配置？

> 完整图文拓扑、多语言 SDK 代码、独享家宽两跳配置与排障细节请参阅：**[《Mclash × AI Agent 接入、使用与自动化配置全指南》](docs/zh-CN/AGENT-INTEGRATION-GUIDE.zh-CN.md)**。

### 1. 把你的 AI 工具接入 `:27890` 护航专线（数据面接入）

开启 Mclash「AI 护航」后，本地 `127.0.0.1:27890` 即提供 HTTP 与 SOCKS5 混合纯净通道：

- **终端 CLI Agent（Claude Code / Codex CLI / Aider / Gemini CLI）**：
  - **macOS 内核沙盒模式（推荐）**：在「AI 护航 → AI 应用与启动」点击 **「同步命令行防线」**，自动为 `claude` / `codex` / `agy` 套上 XNU Seatbelt 防直连沙盒围栏。
  - **跨平台环境变量模式**（务必保留 `NO_PROXY` 以免影响 `localhost` 开发服务与本地 MCP）：
    ```bash
    export HTTPS_PROXY="http://127.0.0.1:27890"
    export HTTP_PROXY="http://127.0.0.1:27890"
    export ALL_PROXY="socks5://127.0.0.1:27890"
    export NO_PROXY="localhost,127.0.0.1,::1,.local,10.0.0.0/8,172.16.0.0/12,192.168.0.0/16"
    ```
- **桌面 AI IDE（Claude Desktop / Cursor / Antigravity / Windsurf）**：
  - 直接开启首页 **「深度代理 (TUN)」+「AI 护航」** 全自动无感接管；或在「AI 应用与启动」点击 **「安全启动」** 自动注入 `--proxy-server=http://127.0.0.1:27890 --disable-quic`。
- **Python / Node.js 自研 Agent SDK 显式绑定**：
  ```python
  import httpx
  from anthropic import Anthropic

  ai_http = httpx.Client(proxy="http://127.0.0.1:27890", timeout=60.0, trust_env=False)
  client = Anthropic(http_client=ai_http)
  ```

### 2. 配置独享静态住宅 IP 与两跳中转

在首页点击 **「换家宽 ›」**（或护航页点击 **「粘贴家宽 / 更换节点」**），直接粘贴从服务商获取的连接串即可一键测速激活：
- 支持 `socks5://user:pass@ip:port#备注`、`http://...`、`ip:port:user:pass`、`user:pass@ip:port`、`ip:port user pass` 以及 `vless://` / `vmess://` / `hy2://` / `trojan://` / `ss://` / `anytls://`；
- 勾选 **「经日常代理前置中转（推荐）」** 后，Mclash 自动编译 `本机 -> 日常机场高速节点 -> 海外独享静态家宽 -> AI 平台` 两跳链路，解决国内直连海外家宽延迟高或不通的问题。

### 3. 让 AI Agent 全自动安装、导入订阅与编排 Mclash（控制面 CLI）

Mclash 提供**免 Flutter/Dart 环境、免 SSH、仅依赖系统自带 Python 3 标准库**的跨平台统一 CLI `tools/mclash-agent`（macOS 安装后亦内置于 `/Applications/Mclash.app/Contents/Resources/tools/mclash-agent`），以及面向源码环境的 `tools/mclash_agent_config.dart`：

```bash
# 1. 一键自动下载验签安装 Mclash + 导入订阅 + 自动遴选美区合规节点开启 AI 护航并启动验证
python3 tools/mclash-agent bootstrap \
  --install \
  --sub "https://example.com/your-clash-or-v2ray-sub" \
  --ai-country US \
  --mode deep \
  --start \
  --json

# 2. 若同时拥有日常机场订阅 + 独享静态家宽（自动配置两跳 Mclash-AI-Relay 链式代理）
python3 tools/mclash-agent bootstrap \
  --sub "https://example.com/daily-sub" \
  --static-proxy "154.23.45.67:5868:user:pass" \
  --ai-country US \
  --start \
  --json

# 3. 本机实时运行状态、已导入订阅节点统计与 :27890 出口地区核验（零真实 IP 暴露）
python3 tools/mclash-agent status --json

# 4. 一键环境自检与修复（检查 ~/.zshrc / PowerShell 残留死端口、launchctl 污染与系统自动时区）
python3 tools/mclash-agent doctor --json
python3 tools/mclash-agent fix-env --write --json

# 5. 只读查看完整架构约束与路径，或默认 Dry-Run 修改任意偏好字段（写前自动生成 .bak 备份）
python3 tools/mclash-agent schema --json
python3 tools/mclash-agent config get --path beginnerHomeProps.aiShield
```

---

## 官方发行包下载

最新签名与公证安装包发布于 **[GitHub Releases](https://github.com/kieranpatel191/mclash/releases/latest)** 与官方网站 **[mclash.morewater.top](https://mclash.morewater.top/)**：

| 适用平台 | 安装包文件名 | 安装包类型 | 校验保障 |
| :--- | :--- | :---: | :--- |
| **macOS 13+ · Apple Silicon (`M1–M4`)** | `Mclash-<version>-macos-arm64.dmg` | Apple 公证 DMG | Developer ID 签名 + Apple Notary 装订 + SHA-256 |
| **macOS 13+ · Intel (`x86_64`)** | `Mclash-<version>-macos-x64.dmg` | Apple 公证 DMG | Developer ID 签名 + Apple Notary 装订 + SHA-256 |
| **Windows 10/11 · 64 位安装版 (`x64`)** | `Mclash-<version>-windows-x64-setup.exe` | Inno Setup 安装器 | 内嵌 `CORE_SHA256` 令牌绑定 + SHA-256 |
| **Windows 10/11 · 免安装便携版 (`x64 ZIP`)** | `Mclash-<version>-windows-x64-portable.zip` | 绿色解压即用 | 内嵌 `CORE_SHA256` 令牌绑定 + SHA-256 |

> 每个 Release 均附带完整的 `SHA256SUMS.txt` 与机器可读清单 `latest.json`；客户端内置「检查更新」支持在应用内直接下载对应芯片安装包并自动完成 SHA-256 校验与挂载/安装。

---

## 仓库核心目录结构

```text
├── lib/
│   ├── custom/
│   │   ├── beginner_home.dart            # Mclash 极简连接台、选线器与双向零空窗模式切换
│   │   ├── beginner_home_cockpit.dart    # Morewater 深渊静谧驾驶舱与跨页断网恢复横幅
│   │   ├── host_proxy_radar.dart         # 外部代理端口占用雷达与环境冲突一键自愈
│   │   ├── service_diagnostics.dart      # 五跳链路自检与对抗级隐私脱敏 .log 导出
│   │   ├── smart_proxy/                  # 6h 滑窗同国家智能评分、测速规划与跨订阅容灾
│   │   └── ai_shield/                    # AI 护航四大核心板块、:27890 编译器、家宽两跳与体检引擎
│   ├── core/                             # 跨平台内核生命周期与双向 IPC 握手门面
│   └── providers/                        # Riverpod 状态图谱、串行写核网关与原子回滚编排
├── core/                                 # Go 桌面核心桥接、XNU/Win32/Linux 对端鉴权与沙箱边界
│   └── ENGINE.md                         # mihomo v1.19.34-mclash.1 三补丁可重放规范
├── services/helper/                      # Windows MclashHelperService (Rust 特权守护服务)
├── plugins/                              # 本地插件集 (proxy / rust_api / window_ext / tray_manager)
├── tools/                                # Agent 配置 CLI (mclash_agent_config.dart / mclash-ctl) 与双端打包脚本
├── website/                              # mclash.morewater.top 官网模板与发布清单
└── docs/zh-CN/                           # L0–L3 四层渐进式架构、PRD、HLD、Agent 指南与回滚台账
```

---

## 本地构建与验证速查

> **工具链基线**：Flutter `3.44.2` · Dart `3.12.2` · Go `1.25+` · Rust `1.85+`。首次克隆仓库后请按 [core/ENGINE.md](core/ENGINE.md) 还原 `core/Clash.Meta` 子模块与三枚 Mclash 内核补丁（锁定树哈希 `d79d0da43cafe5e80cad59340714d30a2a196e46`）。

```bash
# 1. 拉取依赖并运行静态检查与全量自动化测试（553+ 用例）
flutter pub get
flutter analyze --no-pub lib/custom lib/common/task.dart lib/models/config.dart lib/providers/action.dart
flutter test
flutter test plugins/proxy/test/proxy_test.dart

# 2. Go 内核安全与并发单测
(cd core && CGO_ENABLED=0 go test -tags with_gvisor ./...)

# 3. Rust IPC 与 Windows 特权守护服务单测
(cd plugins/rust_api/rust && cargo test)
(cd services/helper && TOKEN=dev cargo test)

# 4. macOS 双架构 Developer ID 签名、Apple Notary 公证与 DMG 封装
bash tools/mclash_macos_release.sh --arch dual

# 5. Windows x64 云端封装（GitHub Actions -> windows-x64 制品）
gh workflow run windows-x64.yml
```

---

## 工程文档导航（L0 → L3）

- **[AI Agent 接入、使用与自动化配置全指南](docs/zh-CN/AGENT-INTEGRATION-GUIDE.zh-CN.md)** — 数据面 `:27890` / 沙盒 / SDK 接入、静态家宽两跳配置与控制面 CLI
- **[L0 文档中心总览](docs/zh-CN/README.md)** — 30 秒按角色定位全部规范文档
- **[当前状态与交接卡](docs/zh-CN/LATEST-STATUS-HANDOFF.zh-CN.md)** — `v0.9.17+2026120401` 权威哈希、制品与验收矩阵
- **[阶段台账与无损回滚手册](docs/zh-CN/ROLLBACK-AND-RELEASES.zh-CN.md)** — 历次发布锚点与源码/应用/Helper 回滚指令
- **[产品需求规范 (PRD)](docs/zh-CN/PRD.zh-CN.md)** & **[系统高层设计 (HLD)](docs/zh-CN/HLD.zh-CN.md)** — 核心业务契约与并发安全设计

---

## 致谢与许可

Mclash 底层代理引擎基于 [MetaCubeX/mihomo](https://github.com/MetaCubeX/mihomo) 深度定制加固，客户端工程底座源自 [FlClash](https://github.com/chen08209/FlClash)，遵循 [GPL-3.0 License](LICENSE) 协议。

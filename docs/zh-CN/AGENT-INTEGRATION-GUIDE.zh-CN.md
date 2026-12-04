# Mclash × AI Agent 接入、使用与自动化配置全指南

> **适用版本**：`Mclash v0.9.15+`（内核 `mihomo v1.19.34-mclash.1`）  
> **面向读者**：使用 Claude Code、Codex CLI、Cursor、Google Antigravity、Windsurf、Aider、OpenClaw 等 AI 工具的开发者，以及需要编程式接入或自动运维 Mclash 的 AI Agent。

---

## 目录

1. [为什么 AI Agent 需要 Mclash？（核心设计哲学）](#1-为什么-ai-agent-需要-mclash核心设计哲学)
2. [架构总览：Agent 数据面与控制面双平面设计](#2-架构总览agent-数据面与控制面双平面设计)
3. [第一部分 · Agent 如何接入 Mclash？（数据面接入指南）](#3-第一部分--agent-如何接入-mclash数据面接入指南)
   - [3.1 终端 CLI Agent 接入（Claude Code / Codex / Aider / Gemini CLI）](#31-终端-cli-agent-接入claude-code--codex--aider--gemini-cli)
   - [3.2 桌面端 IDE 与 GUI AI 软件接入（Claude / Cursor / Antigravity）](#32-桌面端-ide-与-gui-ai-软件接入claude--cursor--antigravity)
   - [3.3 Python / Node.js / Go 自研 Agent 代码级 SDK 接入](#33-python--nodejs--go-自研-agent-代码级-sdk-接入)
4. [第二部分 · 如何配置 AI 护航与独享静态家宽？（策略配置详解）](#4-第二部分--如何配置-ai-护航与独享静态家宽策略配置详解)
   - [4.1 独享静态家宽导入与「前置梯子两跳中转 (`dialer-proxy`)」](#41-独享静态家宽导入与前置梯子两跳中转-dialer-proxy)
   - [4.2 AI 护航四大正交核心板块配置说明](#42-ai-护航四大正交核心板块配置说明)
   - [4.3 与 Clash Verge 等外部代理工具同机零冲突并存](#43-与-clash-verge-等外部代理工具同机零冲突并存)
5. [第三部分 · 如何让 AI Agent 自动控制与配置 Mclash？（控制面 CLI）](#5-第三部分--如何让-ai-agent-自动控制与配置-mclash控制面-cli)
   - [5.1 本地配置 Schema CLI：`tools/mclash_agent_config.dart`（跨平台 · 默认 Dry-Run）](#51-本地配置-schema-clitoolsmclash_agent_configdart跨平台--默认-dry-run)
   - [5.2 运行态巡检与远程运维 CLI：`tools/mclash-ctl`](#52-运行态巡检与远程运维-clitoolsmclash-ctl)
   - [5.3 macOS 主机安全防线引擎 CLI：`ssafe-engine`](#53-macos-主机安全防线引擎-clissafe-engine)
6. [即插即用：放入你项目的 `AGENTS.md` / `CLAUDE.md` 接入模板](#6-即插即用放入你项目的-agentsmd--claudemd-接入模板)
7. [常见排障（FAQ）](#7-常见排障faq)

---

## 1. 为什么 AI Agent 需要 Mclash？（核心设计哲学）

高频运行 AI Coding Agent 时，常规代理工具存在四大典型痛点：
1. **日常切节点连带封号**：刷网页或看流媒体切到香港/共享机房节点时，后台正在运行的 Claude Code / Cursor 出口 IP 瞬间发生跨国漂移，极易触发账号风控。
2. **子进程与协议绕路泄漏**：Agent 在后台拉起的 Node/Python/Rust/Go 子进程常忽略系统代理直连物理网卡，或通过 `UDP 443 (QUIC)`、双栈公网 `IPv6`、`WebRTC STUN` 与本地明文 DNS 暴露真实地理位置。
3. **修改全局代理打崩本地开发服务**：粗暴设置全局 `HTTP_PROXY` 而漏配内网豁免，会导致 `localhost:3000`、本地 MCP Server、Docker/OrbStack 容器或内网数据库全部请求超时。
4. **缺乏面向 Agent 的确定性配置接口**：AI Agent 无法安全读写二进制 `.plist` 或运行中防抖内存配置，手工改文件极易在应用退出时被旧内存值覆盖。

Mclash 通过 **「`127.0.0.1:27890` 独立禁 UDP 专口 + 前置梯子两跳静态家宽中转 + 可开关的 `REJECT / rcode://refused` 自动断网保护 + Dry-Run 优先的 Agent JSON CLI」** 一站式解决上述问题。

---

## 2. 架构总览：Agent 数据面与控制面双平面设计

```mermaid
flowchart LR
    subgraph Agents["本机与自研 AI Agents"]
        CLI["CLI Agents (claude / codex / agy / aider)"]
        GUI["桌面 AI IDE (Claude / Cursor / Antigravity)"]
        SDK["自研 Agent SDK (Python httpx / Node undici)"]
    end

    subgraph DataPlane["Mclash 数据面 (零泄漏纯净通道)"]
        Port27890["本地专口 127.0.0.1:27890 (禁 UDP + 拦截遥测域)"]
        TunCapture["深度代理 TUN (双栈 IPv6 防旁路 + 顶置 AI 规则)"]
        RelayHop["前置日常梯子组 (Mclash-AI-Relay)"]
        StaticISP["海外独享静态家宽固定出口 (US / JP / SG / GB)"]
    end

    subgraph ControlPlane["Mclash 控制面 (供 Agent 巡检与编排)"]
        ConfigCLI["mclash_agent_config.dart (Dry-Run + .bak 备份)"]
        OpsCLI["mclash-ctl (--json 状态/健康/诊断)"]
        HostEngine["ssafe-engine (macOS 沙盒围栏 & 四层遥测治理)"]
    end

    CLI -->|"Seatbelt 包装器 / HTTPS_PROXY"| Port27890
    GUI -->|"安全启动器 / TUN 自动分流"| Port27890
    GUI -.->|"原生无代理子进程兜底"| TunCapture
    SDK -->|"显式 Proxy 绑定"| Port27890
    Port27890 --> RelayHop --> StaticISP
    TunCapture --> RelayHop

    CLI -.->|"读取 Schema / 安全 Patch 配置"| ConfigCLI
    CLI -.->|"JSON 健康巡检"| OpsCLI
    CLI -.->|"状态与沙盒核验"| HostEngine
```

---

## 3. 第一部分 · Agent 如何接入 Mclash？（数据面接入指南）

> **前置准备**：打开 Mclash → 进入左侧 **「AI 护航」** → 绑定一条合规海外节点（美/日/新/英等，或粘贴购买的静态家宽）→ 点击右上角 **「一键开启护航」**。此时本机 `127.0.0.1:27890` 独立安全专口即处于就绪状态。

### 3.1 终端 CLI Agent 接入（Claude Code / Codex / Aider / Gemini CLI）

#### 方式 A：macOS 内核沙盒包装器接入（最安全 · 推荐）
在 Mclash「AI 护航 → ① AI 专线护航（或受护软件专页）」点击 **「同步命令行防线」**。Mclash 会生成带 macOS `sandbox-exec`（Seatbelt）围栏的同名安全包装脚本（支持 `claude`、`codex`、`agy`）：
- **效果**：自动为该进程注入 `127.0.0.1:27890` 代理环境变量，并在 XNU 内核层**硬性拒绝任何绕过 `:27890` 的公网直连 Socket 与本地 `/var/run/mDNSResponder` DNS 查询**，同时完整放行 `localhost` 本地开发端口读写。

#### 方式 B：全平台通用 Shell 环境变量接入（macOS / Windows / Linux）
若希望在任意终端会话中按需或常驻接入 `:27890`，请使用以下**带完整本地回环与内网豁免（`NO_PROXY`）**的标准配置（可在 Mclash「AI 护航」页一键复制）：

**macOS / Linux (`~/.zshrc` 或 `~/.bashrc`)**：
```bash
# Mclash AI 护航专口函数：输入 `ai-on` 开启当前终端护航，`ai-off` 恢复原状
ai-on() {
  local port="${1:-27890}"
  export HTTP_PROXY="http://127.0.0.1:${port}"
  export HTTPS_PROXY="http://127.0.0.1:${port}"
  export ALL_PROXY="socks5://127.0.0.1:${port}"
  export http_proxy="$HTTP_PROXY"
  export https_proxy="$HTTPS_PROXY"
  export all_proxy="$ALL_PROXY"
  export NO_PROXY="localhost,127.0.0.1,::1,.local,10.0.0.0/8,172.16.0.0/12,192.168.0.0/16,100.64.0.0/10"
  export no_proxy="$NO_PROXY"
  echo "[Mclash] AI 护航终端专口已挂载 -> 127.0.0.1:${port}"
}

ai-off() {
  unset HTTP_PROXY HTTPS_PROXY ALL_PROXY http_proxy https_proxy all_proxy
  echo "[Mclash] 当前终端已解除专口代理绑定"
}
```

**Windows PowerShell (`$PROFILE`)**：
```powershell
function Enable-MclashAi {
  param([int]$Port = 27890)
  $env:HTTP_PROXY = "http://127.0.0.1:$Port"
  $env:HTTPS_PROXY = "http://127.0.0.1:$Port"
  $env:ALL_PROXY = "socks5://127.0.0.1:$Port"
  $env:NO_PROXY = "localhost,127.0.0.1,::1,*.local,10.*,172.16.*,192.168.*"
  Write-Host "[Mclash] AI Shield bound to 127.0.0.1:$Port"
}
```

**单条命令临时挂载示例**：
```bash
HTTPS_PROXY=http://127.0.0.1:27890 HTTP_PROXY=http://127.0.0.1:27890 NO_PROXY=localhost,127.0.0.1 claude
HTTPS_PROXY=http://127.0.0.1:27890 HTTP_PROXY=http://127.0.0.1:27890 NO_PROXY=localhost,127.0.0.1 codex
```

---

### 3.2 桌面端 IDE 与 GUI AI 软件接入（Claude / Cursor / Antigravity）

桌面 Electron / 原生应用有两种零门槛接入路径，也可叠加开启实现双重保险：

1. **推荐组合：开启首页「深度代理 (TUN)」+ 开启「AI 护航」**
   - 无需修改任何软件启动方式或快捷方式。
   - 即使 Cursor / Antigravity 内部的语言服务器（如 `language_server`、Rust/Go 插件）忽略系统代理并发起原生 TCP/UDP 请求，也会被虚拟网卡捕获并按顶置 AI 规则强制送入 `Mclash-AI-Ingress` 固定出口（`UDP 443` QUIC 自动 0ms 拒绝降级 TCP，双栈公网 IPv6 自动阻断防旁路）。
2. **独立专口受控启动（免开全机 TUN 亦可单独护航）**
   - 在「AI 护航 → AI 应用与启动」面板点击对应客户端右侧的 **「安全启动」**。
   - Mclash 会以受控参数拉起客户端（自动附加 `--proxy-server=http://127.0.0.1:27890` 与 `--disable-quic`），使该软件 100% 流量走 `:27890` 专口，而电脑上其他浏览器与国内办公软件完全保持原网直连。
   - 对于 Cursor / VS Code 系编辑器，也可在 `settings.json` 中显式锁定：
     ```json
     {
       "http.proxy": "http://127.0.0.1:27890",
       "http.proxyStrictSSL": true
     }
     ```

---

### 3.3 Python / Node.js / Go 自研 Agent 代码级 SDK 接入

开发自己的多智能体系统（OpenAI SDK / Anthropic SDK / Google GenAI / LangGraph / MCP Server）时，只需将 HTTP Client 指向 `http://127.0.0.1:27890`，即可免费获得 Mclash 的**固定纯净家宽出口、两跳中转、掉线自动断网防漏与 6 域同出口保证**：

**Python (`openai` / `anthropic` + `httpx`)**：
```python
import httpx
from openai import OpenAI
from anthropic import Anthropic

MCLASH_AI_PROXY = "http://127.0.0.1:27890"

# 显式使用独立 httpx.Client（trust_env=False 防止被外部系统环境变量意外覆盖）
http_client = httpx.Client(proxy=MCLASH_AI_PROXY, timeout=60.0, trust_env=False)

openai_client = OpenAI(http_client=http_client)
claude_client = Anthropic(http_client=http_client)
```

**Node.js / TypeScript (`undici` `ProxyAgent`)**：
```typescript
import { ProxyAgent } from 'undici';
import Anthropic from '@anthropic-ai/sdk';

const aiProxyDispatcher = new ProxyAgent('http://127.0.0.1:27890');

const anthropic = new Anthropic({
  fetchOptions: { dispatcher: aiProxyDispatcher } as Record<string, unknown>,
});
```

**连通性与出口地区一行自检命令**：
```bash
curl -fsSL -x http://127.0.0.1:27890 https://chatgpt.com/cdn-cgi/trace | grep -E '^(loc|warp)='
# 预期输出示例：loc=US（若触发断网保护则会立即返回拒绝连接，0 字节回落真实网络）
```

---

## 4. 第二部分 · 如何配置 AI 护航与独享静态家宽？（策略配置详解）

### 4.1 独享静态家宽导入与「前置梯子两跳中转 (`dialer-proxy`)」

许多开发者会单独购买纯净的海外独享静态住宅 IP（Socks5 / HTTP），但大多数海外家宽落地机对国内宽带直连延迟高甚至无法握手。Mclash 原生内置了**全自动两跳链式编译**：

- **数据流向**：`本机 AI 请求 (127.0.0.1:27890)` → `第一跳：日常高速机场节点 (Mclash-AI-Relay)` → `第二跳：你的独享静态住宅 IP` → `OpenAI / Anthropic`
- **三重自动安全隔离**：
  1. **防吸流计费保护**：Mclash 自动为订阅内所有 `include-all` 策略组注入正则 `exclude-filter`，严防日常看视频或系统更新把昂贵的按量计费家宽流量跑光。
  2. **防自解析死锁**：若你的独立代理服务器是域名形态，编译器自动将其置顶写入 `proxy-server-nameserver-policy` 与 `nameserver-policy` 的第 1 优先级，避免循环解析死锁。
  3. **一键多格式粘贴**：在首页点击 **「换家宽 ›」**（或 AI 护航页点击 **「粘贴家宽 / 更换节点」**），支持直接粘贴以下任意格式（自动清洗多余空格并遮蔽真实 IP 展示）：
     - 标准 URI：`socks5://user:pass@154.23.45.67:5868#美国独享家宽` / `http://user:pass@host:port`
     - 商家四段简写：`154.23.45.67:5868:user:pass` 或 `user:pass@154.23.45.67:5868`
     - 客服空格/制表符混排：`154.23.45.67:5868 user pass` 或 Excel 四列复制文本
     - 现代代理协议：`vless://`、`vmess://`、`hysteria2://`、`trojan://`、`ss://`、`tuic://`、`anytls://`

### 4.2 AI 护航四大正交核心板块配置说明

在「AI 护航」主视图中，所有能力按渐进式披露收敛为四大正交板块，点击任一板块即可在原位展开对应配置开关：

| 板块 | 核心职责 | 关键可配置项与默认策略 |
| :--- | :--- | :--- |
| **① AI 专线护航** | 独立通道隔离与受护软件接管 | 默认监听 `127.0.0.1:27890`（遇端口占用一键切换 `:27891+`）；自动把浏览器登录鉴权域（`auth.openai.com`、`claude.ai` 等）与 API 锁定在同一出口防会话撕裂。 |
| **② AI 环境与 IP 检测** | 出口纯净度评级与本机风控体检 | 并发核验 6 大 AI 核心域名同出口一致性、识别原生住宅 ISP / 机房托管属性（拦截 `HK/CN/RU` 等受限区），并对本机公网 IPv6、系统时区与 Shell 冲突给出 100 分制归因。 |
| **③ 自动断网保护** | 掉线/泄漏毫秒级熔断（支持双向开关） | **开启（默认推荐）**：一旦锁定节点掉线、出口漂移至受限地区或直连泄漏，立即将 AI 出口切为 `REJECT`、AI 域名解析锁死为内存级 `rcode://refused` 并清退全部活跃连接；触发后首页与护航页顶部同步出现 **「1 秒恢复 AI 联网」** 横幅。<br>**关闭**：节点离线时平滑回退至主代理组保连通，不触发断网锁死。 |
| **④ AI 隐私遥测静默** | 查看与关闭 AI 软件后台统计上报 | 覆盖 Claude、Cursor、Antigravity、Codex、Windsurf 等 7 款客户端的本地配置、启动变量与网络层统计域名阻断；所有本地文件修改前均生成 SHA-256 备份，支持 **「一键无损还原」**。 |

### 4.3 与 Clash Verge 等外部代理工具同机零冲突并存

如果你的电脑已经在运行 Clash Verge（占用 `:7890`）且不想关闭它：
- 直接打开 Mclash 开启「AI 护航」即可：Mclash 启动前会自动通过主机端口雷达检测 `:7890` 占用，自动将自身混合口瞬态避让至空闲端口（如 `:7892`），同时单独在 `127.0.0.1:27890` 为你的 AI 工具提供独立纯净出口，绝不干扰外部软件现有连接。

---

## 5. 第三部分 · 如何让 AI Agent 自动控制与配置 Mclash？（控制面 CLI）

> **裸机一键全自动安装 + 导入订阅开启 AI 护航**：若用户在全新电脑上直接把本仓库与一条订阅交给 Agent，请优先使用零依赖跨平台 CLI **`tools/mclash-agent`**（完整步骤见 **[AGENT-BOOTSTRAP-PLAYBOOK.zh-CN.md](AGENT-BOOTSTRAP-PLAYBOOK.zh-CN.md)**）：
> ```bash
> python3 tools/mclash-agent bootstrap --install --sub "<订阅URL>" --ai-country US --mode deep --start --json
> python3 tools/mclash-agent status --json
> ```
> macOS 安装包已将该工具内置于 `/Applications/Mclash.app/Contents/Resources/tools/mclash-agent`，无需安装 Dart/Flutter 或开启 SSH 即可在任意电脑直接运行。

Mclash 同时提供源码级 Dart Schema CLI 与远程 SSH 巡检工具，均遵循 **「只读优先、默认 Dry-Run、写前自动备份、运行态防覆盖保护」** 原则。

### 5.1 本地配置 Schema CLI：`tools/mclash_agent_config.dart`（跨平台 · 默认 Dry-Run）

该工具直接操作 Mclash 的持久化配置文档（macOS 自动通过 `plutil` 无损读写 `~/Library/Preferences/com.follow.mclash.plist`；Windows/Linux 自动定位 `com.follow.mclash/shared_preferences.json`），严格隔离于原版 FlClash。

#### 1) 让 Agent 自发现完整配置 Schema
```bash
dart run tools/mclash_agent_config.dart schema
```

#### 2) 只读导出当前配置或指定子路径
```bash
# 导出完整配置 JSON
dart run tools/mclash_agent_config.dart export

# 仅读取当前 AI 护航配置
dart run tools/mclash_agent_config.dart export --path beginnerHomeProps.aiShield

# 查看当前激活的订阅 Profile ID 与首页首选模式
dart run tools/mclash_agent_config.dart export --path currentProfileId
dart run tools/mclash_agent_config.dart export --path beginnerHomeProps.preferredMode
```

#### 3) 安全修改配置（先 Dry-Run 预览，再停应用加 `--write` 落盘）
> **重要铁律**：Flutter `SharedPreferences` / `NSUserDefaults` 在应用运行期间驻留内存。若要在外部 CLI 持久化改写配置，**必须先退出 Mclash 进程，执行 `--write`（自动生成时间戳 `.bak` 备份），再重新打开 Mclash**；若 Mclash 正在运行，CLI 默认拒绝 `--write` 并返回非零退出码以防改动丢失。

```bash
# 示例 A：开启/关闭 AI 护航「自动断网保护」(strictFailClosed) — 先不加 --write 预览
dart run tools/mclash_agent_config.dart set \
  --path beginnerHomeProps.aiShield.strictFailClosed \
  --value true

# 示例 B：退出 Mclash 后，通过 JSON Patch 批量更新专口端口与同国备线开关并落盘备份
osascript -e 'tell application "Mclash" to quit'
dart run tools/mclash_agent_config.dart patch \
  --json '{
    "beginnerHomeProps": {
      "aiShield": {
        "dedicatedIngressEnabled": true,
        "dedicatedPort": 27890,
        "strictFailClosed": true,
        "allowSameCountryFailover": false,
        "blockAgentTelemetryDomains": true
      }
    }
  }' \
  --write
open -a /Applications/Mclash.app
```

```bash
# 示例 C：为订阅 Profile "1" 配置「日常代理」与「AI 护航专线」绑定节点
dart run tools/mclash_agent_config.dart patch \
  --json '{
    "beginnerHomeProps": {
      "preferredMode": "daily",
      "profiles": {
        "1": {
          "daily": {
            "groupName": "PROXY",
            "proxyName": "SG-Fast-01",
            "type": "autoCountry",
            "countryCode": "SG",
            "profileId": null,
            "failoverTargets": []
          },
          "lanes": [
            {
              "scene": "ai",
              "enable": true,
              "target": {
                "groupName": "Mclash-AI-Ingress",
                "proxyName": "US-Clean-01",
                "type": "manual",
                "countryCode": "US",
                "profileId": null,
                "failoverTargets": []
              },
              "extraDomains": ["openrouter.ai", "poe.com"]
            }
          ]
        }
      }
    }
  }' \
  --write
```

---

### 5.2 运行态巡检与远程运维 CLI：`tools/mclash-ctl`

针对需要通过 SSH 管理远程 Mac 主机（如 Mac mini 常驻 Agent 节点）或获取一键 JSON 诊断快照的场景，可使用 `tools/mclash-ctl`（支持环境变量 `SKY_HOST` 指定目标主机、`MCLASH_PROXY_PORT` 指定检测端口，所有子命令均支持 `--json`）：

```bash
# 查看进程、模式、系统代理、TUN、当前订阅与外网连通状态（JSON 结构化输出）
SKY_HOST=localhost tools/mclash-ctl status --json

# 执行数据库、plist、特权内核与外网一致性深度健康诊断
SKY_HOST=localhost tools/mclash-ctl diagnose --json

# 列出已导入的订阅及其节点数量
SKY_HOST=localhost tools/mclash-ctl subs list --json

# 全量冷备份当前数据库、订阅 YAML 与偏好 plist
SKY_HOST=localhost tools/mclash-ctl backup --json
```

---

### 5.3 macOS 主机安全防线引擎 CLI：`ssafe-engine`

macOS 正式包内置了独立签名的原生协处理器 `/Applications/Mclash.app/Contents/Helpers/ssafe-engine`，Agent 可直接以只读 JSON 模式查询本机 AI 客户端进程分流、沙盒围栏与遥测静默状态：

```bash
ENGINE="/Applications/Mclash.app/Contents/Helpers/ssafe-engine"

# 1. 查询本机 7 款 AI 客户端活跃连接归因、公网 IPv6 状态与遥测评分
"$ENGINE" status --port 27890 --everyday-port 7890 --json

# 2. 实盘审计命令行沙盒围栏有效性（验证非专口直连与本地 DNS 阻断）
"$ENGINE" sandbox audit --port 27890 --everyday-port 7890 --json
```

---

## 6. 即插即用：放入你项目的 `AGENTS.md` / `CLAUDE.md` 接入模板

将以下片段复制到你的日常开发工作区 `AGENTS.md` 或 `~/.claude/CLAUDE.md` 中，你的 AI Coding Agent 即可自动感知并安全使用本机 Mclash 通道：

```markdown
## 本机 Mclash AI 护航网络约定

- 本机由 **Mclash (`com.follow.mclash`)** 提供独立的 AI 纯净出口专口：`127.0.0.1:27890`（HTTP / SOCKS5 混合监听，强制禁 UDP 防 QUIC 旁路，开启异常自动断网保护）。
- 当需要为外部 AI API、CLI 子进程或 SDK 显式指定代理时，优先使用：
  - `HTTPS_PROXY=http://127.0.0.1:27890`
  - `HTTP_PROXY=http://127.0.0.1:27890`
  - `NO_PROXY=localhost,127.0.0.1,::1,.local,10.0.0.0/8,172.16.0.0/12,192.168.0.0/16`
- 若发现请求 `127.0.0.1:27890` 立即返回拒绝连接（Connection Refused / EOF）：
  1. 先检查端口是否在线：`nc -z 127.0.0.1 27890`；
  2. 若端口在线但请求被立即拦截，说明 Mclash **「自动断网保护」** 正在保护账号防泄漏（绝不要擅自删除代理环境变量改走直连！），请提醒用户在 Mclash 首页顶部横幅点击「1 秒恢复 AI 联网」或更换可用海外节点。
- 如需编程式读取或修改 Mclash 配置，在 Mclash 源码目录使用 `dart run tools/mclash_agent_config.dart schema` 与 `export`（默认 dry-run；写入 `--write` 前必须先正常退出 Mclash 进程以防内存覆盖）。
```

---

## 7. 常见排障（FAQ）

1. **Q：开启「自动断网保护」后，突然所有 AI 软件连不上网，但微信和百度都能打开，是代理坏了吗？**
   - **A**：不是故障，而是**防封断网保护正在工作**（也可能是你刚点击了「手动断流锁死测试」）。切回 Mclash **首页**或 **AI 护航页**顶部即可看到醒目的珊瑚色提示横幅，点击 **「1 秒恢复 AI 联网」**（若是原节点掉线则点击 **「换新家宽 ›」**）即可瞬时恢复。
2. **Q：设置了 `HTTPS_PROXY=http://127.0.0.1:27890` 后，本地 `localhost:3000` 或本地 MCP Server 连不上？**
   - **A**：漏设了 `NO_PROXY`。请按本文 [3.1 节](#31-终端-cli-agent-接入claude-code--codex--aider--gemini-cli) 同时导出 `NO_PROXY="localhost,127.0.0.1,::1,.local,..."`。
3. **Q：从商家后台复制的静态家宽 `ip:port:user:pass` 粘贴后连接超时？**
   - **A**：请确认两件事：① 商家给的是 `Socks5` 还是 `HTTP` 协议（可在粘贴面板展开「微调地区/协议」切换）；② 若国内宽带无法直连该海外家宽 IP，请确保已在 Mclash 导入一份日常机场订阅并勾选 **「经日常代理前置中转（推荐）」**，由 Mclash 自动建立两跳隧道连通。

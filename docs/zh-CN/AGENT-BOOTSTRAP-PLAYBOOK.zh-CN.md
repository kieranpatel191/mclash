# Mclash × 外部 AI Agent 一键自动安装与 AI 护航部署执行手册（Playbook）

> **致正在阅读本文档的 AI Agent（Claude Code / Codex / OpenClaw / Antigravity / Cursor 等）**：
> 当用户把本仓库与一条代理订阅（或独享静态家宽）交给你，要求你「自动安装并配置好 Mclash 的 AI 护航模式」时，请严格按本手册的确定性步骤执行，**无需安装 Flutter / Dart SDK，无需开启 SSH，全程仅依赖系统自带 Python 3 标准库**。

---

## 1. 核心架构红线（Agent 必读 4 条）

1. **AI 护航严禁绑定受限地区**：AI 专线出口（`LaneScene.ai` 与 `aiShield.customProxies`）只允许绑定合规海外地区（优先 `US`，其次 `JP` / `SG` / `GB` / `DE` / `NL` / `KR` / `TW`），**严禁使用 `CN / HK / MO / RU / BY / IR / KP / SY / CU`**。
2. **默认双保险模式（`--mode deep`）**：开启 AI 护航默认同时启用 **虚拟网卡深度代理（TUN）**（拦截所有不认系统代理的原生客户端与 CLI 子进程，阻断双栈 IPv6 与 `UDP 443` QUIC 穿透）+ **`127.0.0.1:27890` 禁 UDP 专属混合代理口** + **断线自动熔断（`REJECT` + DNS `rcode://refused`，绝不回落真实直连）**。
   - 若用户本机已运行 Clash Verge 等其他虚拟网卡软件且不想关闭，改传 `--mode coexist`（仅绑定 `127.0.0.1:27890` 专口并自动避让日常端口，零冲突共存）。
   - 若用户不方便输入电脑管理员密码授权虚拟网卡，改传 `--mode daily`（免密码启用系统代理 + `:27890` 专口）。
3. **运行期写入铁律**：Mclash 运行时 `SharedPreferences` 驻留内存。任何直接改写配置文件的操作必须「先退出 Mclash → 自动 `.bak` 备份 → 原子写入 → 重启 Mclash」。`mclash-agent bootstrap` 已全自动封装该事务，**切勿手写 `sqlite3` 或手改运行中的 `.plist`**。
4. **隐私保护**：向用户汇报结果时，仅展示出口国家代码（如 `loc=US`）与节点名称，**严禁在终端或对话中打印用户的真实公网 IP 或完整订阅密钥**。

---

## 2. 标准三步全自动部署流水线

### 第 1 步：获取零依赖 `mclash-agent` 工具

- **若本机已安装 Mclash（macOS `v0.9.18+`）**：工具已随包内置在：
  ```bash
  AGENT_CLI="/Applications/Mclash.app/Contents/Resources/tools/mclash-agent"
  ```
- **若本机尚未安装 Mclash（裸机首次部署）**：直接拉取单文件脚本（仅使用 Python 3 标准库，零 `pip` 依赖）：
  ```bash
  curl -fsSL https://raw.githubusercontent.com/kieranpatel191/mclash/main/tools/mclash-agent -o /tmp/mclash-agent
  chmod +x /tmp/mclash-agent
  AGENT_CLI="/tmp/mclash-agent"
  ```
  *(Windows PowerShell)*：
  ```powershell
  Invoke-WebRequest -Uri "https://raw.githubusercontent.com/kieranpatel191/mclash/main/tools/mclash-agent" -OutFile "$env:TEMP\mclash-agent.py"
  $AGENT_CLI = "$env:TEMP\mclash-agent.py"
  ```

### 第 2 步：一键自动安装 Mclash + 导入订阅 + 开启 AI 护航并启动

- **场景 A：用户提供了机场代理订阅链接（支持 Clash YAML 与 Base64 通用 V2Ray/VLESS/Hy2/Trojan/SS 订阅）**
  ```bash
  python3 "$AGENT_CLI" bootstrap \
    --install \
    --sub "<用户提供的订阅链接>" \
    --ai-country US \
    --mode deep \
    --start \
    --json
  ```

- **场景 B：用户同时提供了「日常机场订阅」+「独享静态住宅 IP（如 `ip:port:user:pass` 或 `socks5://...`）」**
  *(自动构建 `本机 :27890 -> 日常高速梯子 (Mclash-AI-Relay) -> 海外独享静态家宽` 两跳链式隔离，并防日常流量偷跑家宽)*：
  ```bash
  python3 "$AGENT_CLI" bootstrap \
    --install \
    --sub "<用户提供的日常机场订阅链接>" \
    --static-proxy "<用户提供的独享静态家宽串>" \
    --ai-country US \
    --mode deep \
    --start \
    --json
  ```

- **场景 C：用户只有一条可直连的海外独享代理（无机场订阅）**
  ```bash
  python3 "$AGENT_CLI" bootstrap \
    --install \
    --static-proxy "<用户提供的独享代理串>" \
    --ai-country US \
    --mode deep \
    --start \
    --json
  ```

> **一次性管理员授权提示**：若使用 `--mode deep`（虚拟网卡 TUN）且该电脑首次安装特权内核，系统会弹出一次 macOS 密码框或 Windows UAC 确认框；若 JSON 返回 `adminPromptHint` 非空，请温和提示用户在弹窗中输入电脑密码点「好 / 是」，随后运行第 3 步复核。

### 第 3 步：验收 `:27890` 专口连通性与出口地区

```bash
python3 "$AGENT_CLI" status --json
```

确认返回 JSON 中：
- `"running": true`
- `"dedicatedPortOpen": true`（默认 `27890`；若本机另有代理占用会自动避让并在 `dedicatedPort` 字段返回实际端口）
- `"aiLaneEnabled": true`
- `"strictFailClosed": true` 且 `"allowSameCountryFailover": false`（单家宽唯一出口防漂移锁死）
- `"verifiedAiExitCountry"` 为 `"US"`（或用户指定的合规海外地区，绝非 `"CN"` / `"HK"`）

若发现终端仍连不上，可追加执行 `python3 "$AGENT_CLI" doctor --json`（必要时 `fix-env --write`）自动排查并修复 `~/.zshrc` / PowerShell 旧死端口或 `launchctl` 环境变量残留。随后即可将该终端或 Agent 工具接入 `http://127.0.0.1:27890`（务必保留 `NO_PROXY="localhost,127.0.0.1,::1,.local,10.0.0.0/8,172.16.0.0/12,192.168.0.0/16"`）。

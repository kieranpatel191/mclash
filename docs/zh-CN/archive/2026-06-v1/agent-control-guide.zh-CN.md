# 给 AI Agent 的 mclash 控制指南（安全规程 + 故障排查手册）

> 适用对象：任何 AI agent（Codex / OpenClaw / Hermes / Claude 等）需要在 skyMini 上**查看或修改** mclash（正式版 `com.follow.mclash`）的订阅 / 推荐 / 配置时。
> 版本：v1.0.1 正式版（已公证、可外发；主分支 HEAD `de6650f`，mclash-ctl `5b34378` + Hero 水线优化 `e2c4c25` 均已合入，见 §10）。
> 配套读：`PROJECT-HANDOFF.zh-CN.md`（项目续接）、`dev-notes-lessons.zh-CN.md`（踩坑复盘）、`ROADMAP.zh-CN.md`（待办）。
> **本文每个结论都取自源码 `tools/mclash-ctl` 实测 + skyMini 只读核对，不是凭空设定。**

---

## ⚠️ 给 agent 的一句话铁律（先读这一句）

**你控制 mclash 的唯一合法入口是 `tools/mclash-ctl`。绝不直连 sqlite/plist 手改、绝不在用户本机跑 mclash、绝不擅自改/删用户订阅 url。改任何数据前先 `backup`，改订阅前先向用户确认 url。**

这个用户的订阅是**自有地址、配置逻辑特殊**（自有机场 / 可能含局域网自建订阅服务）。他明确担心"agent 改订阅或配置会出大事"。所以本文是 playbook 化、清单化、可照抄的——照着做就不会搞坏数据。

---

## 1. 唯一入口原则：一切走 `tools/mclash-ctl`

`tools/mclash-ctl` 是一个 Python3 CLI，封装了对 `ssh skymini` 的所有操作，**内建"退出 app → 备份 → 改 → 重启 → 验证"安全流程**。所有命令支持 `--json`（给 agent 解析）。

### 1.1 为什么严禁直连 sqlite / plist 手改

这一路因直接改数据出过事故（详见 `dev-notes-lessons.zh-CN.md` §2/§5）：

- **app 是 root 运行**（TUN setuid），普通 `pkill` 杀不掉；不彻底退出 app 直接改数据，**app 退出时会用内存里的旧值覆盖你的写入**（防抖落盘机制），你以为改了其实白改。用户的专线设置就这么丢过一次。
- **改错 bundle = 白改且看不到效果**：debug（`com.follow.mclash.debug`）与 release（`com.follow.mclash`）是**两套完全隔离**的数据，手改极易翻错目录。
- **plist 里 `flutter.config` 是一段 JSON 字符串**，订阅在 sqlite、节点在 yaml、推荐在 plist，手改任一处都可能让 app 启动时反序列化异常 → 配置被强制重置。

`mclash-ctl` 把所有"正确且安全"的操作方法固化成了子命令。**用它，别自己拼 ssh+sqlite+plutil。**

### 1.2 命令清单（用途 + 示例 + `--json`）

调用前缀统一是 `tools/mclash-ctl`（在仓库根 `~/Documents/mclash-vpn/FlClash` 下）。

#### 只读命令（安全无副作用，随便跑）

| 命令 | 用途 | 示例 |
|---|---|---|
| `status` | 进程 / 模式 / 系统代理 / TUN / 当前订阅+节点 / 外网（经代理） | `tools/mclash-ctl status` |
| `health` | 健康检查：进程 / setuid root / 订阅数 / 推荐数 / 外网 / TUN | `tools/mclash-ctl health --json` |
| `subs list` | 列订阅（id / label / url / 节点数） | `tools/mclash-ctl subs list` |
| `recommends list` | 列推荐（name / url / remark） | `tools/mclash-ctl recommends list` |
| `config show` | 生效配置摘要（模式 / 系统代理 / TUN / 当前出口 / 场景分流） | `tools/mclash-ctl config show` |
| `config raw` | dump `config.yaml` 原文（只读） | `tools/mclash-ctl config raw` |
| `logs [n]` | 进程信息 + 最近 n 行系统日志（默认 30） | `tools/mclash-ctl logs 50` |
| `diagnose` | 故障诊断（进程 / setuid / 外网 / DB 完整性 / plist / DB↔yaml 一致性 / 异常关键词计数） | `tools/mclash-ctl diagnose --json` |
| `data dump` | 只读导出订阅 + 推荐 + 关键设置（始终输出 JSON） | `tools/mclash-ctl data dump` |
| `backup` | 全量备份数据到 skyMini `~/mclash_backup_<ts>_fullbackup/`（只复制不改） | `tools/mclash-ctl backup` |

#### 写入命令（内建安全流程：退出 app → 备份 → 改 → 重启 → 验证）

| 命令 | 用途 | 风险 | 示例 |
|---|---|---|---|
| `recommends add <url> <name> [remark]` | 加首页推荐书签（改 plist，自动去重） | **低**，安全可逆 | `tools/mclash-ctl recommends add https://example.com 示例机场 "备注"` |
| `recommends remove <url>` | 删推荐 | **低**，安全可逆 | `tools/mclash-ctl recommends remove https://example.com` |
| `subs add <url> [name]` | 加订阅 | **高**（当前为框架 + TODO，**故意拒绝执行半成品写入**，见 §10） | — |
| `subs remove <id>` | 删订阅 | **高**（当前为框架 + TODO，**故意拒绝执行**） | — |

> `--json`：所有命令加 `--json` 输出结构化 JSON，agent 应优先用 `--json` 解析而非读人类文本。
> 环境变量：`SKY_HOST`（默认 `skymini`）、`MCLASH_PROXY_PORT`（默认 `7890`）。
> **退出码**：0 成功；非 0 失败。写入类失败会在 stderr / JSON 的 `backup_dir` 字段给出备份路径用于回滚。agent 必须检查退出码，别只看屏幕输出。

---

## 2. 数据与 bundle 模型（关键，操作前必懂）

### 2.1 bundle id 认准 `com.follow.mclash`（不是 `.debug`）

```
正式版（release）= com.follow.mclash      ← 用户在用的，所有真实订阅在这
调试版（debug）   = com.follow.mclash.debug ← 隔离的，看不到正式版数据
```

`mclash-ctl` 源码已硬编码 `BUNDLE_ID = "com.follow.mclash"`，正常情况下你不会翻错。但你必须**知道**这条隔离，否则排查"用户说他设的东西不见了"会走偏。

> 实测旁证：skyMini 的 `~/Library/Application Support/` 下同时存在 `com.follow.mclash`（正式版，本指南目标）和 `com.follow.clash`（上游原版，**与本项目无关，别碰**）。多 bundle 共存是常态，认准目标 id。

### 2.2 数据落点（release `com.follow.mclash`，已 skyMini 实测）

| 数据 | 位置 | 内容 |
|---|---|---|
| **订阅（元数据）** | `~/Library/Application Support/com.follow.mclash/database.sqlite` 的 `profiles` 表 | 每行一个订阅：`id / label / url / selected_map / order / overwrite_type / auto_update …` |
| **订阅（节点内容）** | `~/Library/Application Support/com.follow.mclash/profiles/<id>.yaml` | 每个订阅一个 yaml，含 proxies / proxy-groups。还有 `profiles/providers/` 子目录 |
| **生效配置** | `~/Library/Application Support/com.follow.mclash/config.yaml` | 当前合成的运行配置（`config raw` 读它） |
| **推荐 / 设置 / 偏好** | `~/Library/Preferences/com.follow.mclash.plist` 的 `flutter.config`（一段 JSON 字符串） | `beginnerHomeProps → recommendations`（首页推荐书签）、`patchClashConfig`（模式 / TUN / 端口）、`networkProps`、`currentProfileId` 等 |

> `profiles` 表与 yaml **必须一一对应**（DB 行数 = yaml 文件数）。`diagnose` 会做这个一致性检查；不一致即数据损坏信号。
> ⚠️ **再次警示**：debug 与 release 是两套隔离数据。改错 bundle = 白改且看不到效果（**踩过的坑**）。`mclash-ctl` 默认只动 release，别手工去 `.debug` 目录改东西再回来 release 看。

---

## 3. ⚠️ 特殊配置警示（用户最在意，务必逐条遵守）

**这个用户的订阅含自有 / 自建地址的源，配置逻辑特殊。** skyMini 实测当前 release 版有 **8 个订阅，全部是用户自有机场的真实订阅 url**（带 token / 私有 CDN 伪装地址），例如（节选，token 已在真实数据里、此处不复述敏感串）：三文鱼、SSRDOG、瀚海网络Ai、TAGMeta、VVCloud、速鹰666、Flower_SS、SSRDOG(2)。另外用户可能存在**局域网自建订阅服务**（如某内网 IP 上自建的订阅分发）和其它自有机场。

### 铁规（不可违反）

1. **不得擅自删除 / 修改 / 覆盖任何现有订阅的 url 或内容。** 这些是用户花钱 / 自建的真实订阅，删一个可能让他丢一个机场。
2. **新增订阅前必须向用户确认 url。** 绝不用"通用公共订阅"的假设去操作——用户的 url 是私有的、带 token 的、甚至是自建内网地址，不存在"标准默认订阅"。
3. **绝不假设订阅地址。** 看到一个不认识的 url（私有 CDN / 内网 IP / 带 token）**不是异常**，是用户的真实配置，**别"纠正"它**。
4. **改订阅是高危操作**：必须先 `tools/mclash-ctl backup`，再向用户逐条确认要改什么、为什么改，得到明确同意后才动。
5. **拿不准就停下问用户**，不要默默选一种解释执行（这条 = 工作原则"编码前思考"）。

> 提示：`subs add` / `subs remove` 当前在 `mclash-ctl` 里**故意只给框架、拒绝执行**（见 §10），正是为了防止 agent 半成品写入破坏这 8 个订阅。这是设计上的护栏，别绕过它去手改 sqlite。

---

## 4. 安全操作规程（改数据必走的 SOP 步骤卡）

所有写入操作，`mclash-ctl` 已把下面 6 步**内建进代码**。你用它就自动安全；理解这 6 步是为了出问题时知道卡在哪。

### 4.1 写入安全流程（6 步，mclash-ctl 已自动执行）

```
① 改任何持久化数据前 → backup（全量备份 DB+yaml+plist 到 skyMini ~/mclash_backup_<ts>_<label>/）
② 彻底退出 app → 进程必须归零
     mclash 是 root 运行，普通 pkill 杀不掉；
     mclash-ctl 用 osascript quit 温和退 → sudo -n pkill -x mclash / FlClashCore 强制退；
     退不到 0 会中止写入以保护数据（退出码 2）。
③ 改数据 → 退出后重读磁盘最终值再改（避免改到内存旧值），写回。
④ 重启 app → 用 open -a 走正常生命周期，让 root setuid 链路正确建立。
⑤ 验证 → 重启后读回，确认改动生效（如新 url 在、总数对）；验证失败提示备份路径回滚（退出码 5）。
⑥ ⚠️ 代理重连提示 → 见 4.2。
```

### 4.2 ⚠️ 写入后代理会断开，需在 GUI 手动恢复（固有限制，不是 bug）

**任何"重启 app"的写入命令完成后，代理（mixed-port 7890）默认不会自动重连**——它需要在 skyMini 的 mclash GUI 里点"连接 / 启动"开关才会监听。SSH / 无头上下文下**无法程序化触发这个 GUI 动作**（release 版无 Dart VM Service、external-controller 是 unix socket 非 TCP、osascript GUI scripting 被 TCC 拒、screencapture 不可用——已逐一实证，无法绕过）。

- `mclash-ctl` 写入命令会在输出里给出 `proxy_reconnect_hint` 字段提示这一点。
- **数据写入本身是安全且已验证的；断的只是代理连接态。**
- agent 看到这个提示，应**明确告诉用户**："数据已改好，但代理连接被本次重启打断了，请去 skyMini 的 mclash GUI 点'连接/启动'恢复上网。"——别默认"已经全好了"。

### 4.3 改推荐 SOP 步骤卡（低危，可照抄）

```
1. tools/mclash-ctl recommends list            # 先看现状
2. tools/mclash-ctl backup                      # 备份（写入命令其实会自动备份，这步是双保险/留快照）
3. tools/mclash-ctl recommends add <url> <name> [remark]   # 或 remove <url>
4. tools/mclash-ctl recommends list             # 确认改动生效
5. 读输出里的 proxy_reconnect_hint → 若代理断了，提醒用户去 GUI 重连
```

### 4.4 改订阅 SOP 步骤卡（高危，先确认）

```
0. 【先停】向用户确认：要改哪个订阅?改成什么 url?为什么改?——拿到明确同意
1. tools/mclash-ctl subs list                   # 记录现状（id / label / url）
2. tools/mclash-ctl backup                       # 全量备份（必须）
3. ⚠️ subs add/remove 当前是框架+TODO、会拒绝执行（见 §10）
   → 在它完整实现前，订阅增删请走 app GUI，agent 不要手改 sqlite/yaml 替代
4. 若将来 subs 写入已实现：执行后 subs list 核对数量与 url，diagnose 核对 DB↔yaml 一致性
5. 提醒用户 GUI 重连代理
```

---

## 5. 🔧 故障审查与排查手册（playbook）

每条："症状 → 用什么命令查 → 怎么定位 → 怎么恢复"，命令可照抄。

### 5.1 首页空白

- **症状**：mclash 首页一片空白 / 渲染不出来。
- **查**：
  ```
  tools/mclash-ctl diagnose --json
  ```
  看 `facts.exception_keyword_count`（30 分钟内系统日志中"反序列化 / 布局"异常关键词计数）、`facts.plist_parsable`、`facts.db_integrity`。
- **定位**：真因**多为 UI 布局崩溃或持久化脏数据**，而非"代理问题"。历史事故真因是 `Row(stretch)` 在 `SingleChildScrollView` 无限高约束下崩溃（已用 `IntrinsicHeight` 修复，见 `dev-notes-lessons.zh-CN.md` §3）。若 `plist_parsable=false` 或 `db_integrity≠ok`，则是持久化脏数据。
- **恢复**：
  - 持久化脏数据 → 从最近 `backup` 回滚（见 §6）。
  - 布局类 / 代码类 → 不是数据问题，agent 不要改数据"碰运气"，应升级给开发处理（这超出 mclash-ctl 数据层职责）。

### 5.2 订阅 / 推荐看不到

- **症状**：用户说"我设的订阅 / 推荐不见了"。
- **查**：
  ```
  tools/mclash-ctl status          # 先确认 bundle_id 与进程
  tools/mclash-ctl subs list       # 对比数据层真实订阅
  tools/mclash-ctl recommends list # 对比数据层真实推荐
  ```
- **定位**：**多半是改错 bundle（debug vs release）或没重启 app**。`mclash-ctl` 始终读 release，所以若 `subs list` 里有、用户 GUI 里没有 → 让用户确认他打开的是不是正式版 app；若 `subs list` 里也没有 → 可能写到了 debug，或确实被误删。
- **恢复**：确认 bundle 后重启 app 即显示；若疑似误删，从 `backup` 回滚。

### 5.3 代理连不上 / 断了

- **症状**：外网打不开 / 网速为 0。
- **查**：
  ```
  tools/mclash-ctl health          # 进程 / setuid root / 外网(经代理) / TUN
  tools/mclash-ctl config show     # 模式 / 系统代理 / 当前出口节点 / 场景分流
  ```
- **定位**：看 `health` 的 `external_ok`（经 7890 测 google 204）、`core_setuid_root`、`process_running`。
  - 进程在、setuid 正常，但 `external_ok=false` → **多半是刚做过写入 / 重启，代理需 GUI 手动连**（见 §4.2）。
  - `core_setuid_root=false` → TUN 提权失效，见 5.5。
- **恢复**：让用户在 skyMini 的 mclash GUI 点"连接 / 启动"。SSH 无法代替这一步（固有限制）。

### 5.4 数据不一致（DB vs yaml）

- **症状**：怀疑订阅元数据与节点文件对不上。
- **查**：
  ```
  tools/mclash-ctl diagnose
  ```
  看 `facts.db_profiles` vs `facts.yaml_files`，以及 `db_integrity`。
- **定位**：`db_profiles ≠ yaml_files` 即不一致（多半是此前有过半成品写入 / 手改 sqlite 没同步 yaml——**这正是禁止手改的原因**）。
- **恢复**：从最近一次良好的 `backup` 全量回滚（DB + yaml 一起回，保持成对）。

### 5.5 app 起不来 / TUN 失效

- **症状**：app 启动失败，或代理走不了全局 / 路由不对。
- **查**：
  ```
  tools/mclash-ctl health          # core_setuid_root 字段 + setuid_detail
  tools/mclash-ctl logs 80         # 进程 + 最近系统日志
  ```
- **定位**：`core_setuid_root=false` → `FlClashCore` 不是 setuid root（应为 `-rwsr-sr-x root admin`），TUN 必失效。这是 macOS TUN 提权的老坑（脆弱 + 失败静默吞，见 `dev-notes-lessons.zh-CN.md` §8）。
- **恢复**：需要在 skyMini 上对 `FlClashCore` 复刻 setuid（`sudo chown root:admin + chmod +sx`）。这属于部署 / 提权范畴，**超出 mclash-ctl 数据层职责**，agent 应把 `health` 的 `setuid_detail` 原文交给用户 / 开发处理，不要自行乱动系统文件。

---

## 6. 数据备份与回滚（标准流程）

### 6.1 备份（任何写入前）

```
tools/mclash-ctl backup
```

把 `database.sqlite`、`config.yaml`、`com.follow.mclash.plist`、整个 `profiles/` 复制到 skyMini 的 `~/mclash_backup_<时间戳>_fullbackup/`（**只复制不改原数据**）。输出会给出备份目录路径，记下它。写入命令（`recommends add/remove`）也会**自动**做一次带 label 的备份（如 `recadd` / `recremove`），失败时在 `backup_dir` 字段给路径。

### 6.2 回滚（出问题时）

回滚 = 把备份目录里的文件复制回原位，**且必须先彻底退出 app 再复制、复制完再重启**（否则又被内存覆盖）。标准做法：

```
# 1. 先彻底退出 app（root 进程）
ssh skymini 'osascript -e "quit app \"mclash\"" 2>/dev/null; sleep 2; sudo -n pkill -x mclash; sudo -n pkill -x FlClashCore; sleep 1'
# 2. 从备份目录复制回原位（B=你的备份目录绝对路径）
ssh skymini 'B="$HOME/mclash_backup_<ts>_<label>"; D="$HOME/Library/Application Support/com.follow.mclash"; \
  cp -p "$B/database.sqlite" "$D/database.sqlite"; \
  cp -p "$B/config.yaml" "$D/config.yaml"; \
  cp -pR "$B/profiles/." "$D/profiles/"; \
  cp -p "$B/com.follow.mclash.plist" "$HOME/Library/Preferences/com.follow.mclash.plist"'
# 3. 重启 app
ssh skymini 'open -a "$HOME/Applications/Mclash.app"'
# 4. 验证
tools/mclash-ctl diagnose
# 5. 提醒用户去 GUI 重连代理
```

> 回滚是少数 `mclash-ctl` 暂未封装的操作（写入命令失败时它只提示备份路径、不自动回滚，留人工决策）。回滚务必遵守"退出 app → 复制 → 重启"的顺序铁律，DB 与 yaml 要**成对**一起回。

---

## 7. 🚫 绝对禁止清单（违反任一条都可能毁数据 / 毁上网）

1. **绝不在用户本机运行 mclash。** 会改用户本机系统代理、毁掉他正在用的上网。所有运行测试只走 `skymini`（`mclash-ctl` 已固定 `SKY_HOST=skymini`）。
2. **不关 app 直接改数据。** app root 运行 + 防抖落盘，会用内存旧值覆盖你的写入（白改 + 可能丢用户设置）。
3. **不直连 sqlite / plist 绕过 mclash-ctl。** 极易翻错 bundle、漏掉退出/备份/重启/验证步骤、破坏 DB↔yaml 一致性。
4. **不擅自改 / 删用户订阅 url。** 这些是自有 / 自建的真实订阅，删一个丢一个机场；新增订阅前必须向用户确认 url（见 §3）。
5. **不混 debug / release bundle。** 认准 `com.follow.mclash`，别去 `.debug` 改了再回 release 看（白改）。
6. **改数据不备份 = 禁止。** 任何写入前先 `backup`。

---

## 8. 已知限制（agent 必须预期）

- **写入后代理需手动连**：release 版在 SSH / 无头上下文下无法程序化起代理；任何重启 app 的写入完成后，用户需在 GUI 点"连接 / 启动"恢复上网（见 §4.2）。
- **release 无 VM Service**：无法远程截图（`_flutter.screenshot` 仅 debug 版有）、无法程序化触发 GUI 动作。`mclash-ctl screenshot` 只会输出这条说明。
- **`subs add/remove` 暂未实现**：当前是"框架 + TODO"，会**主动拒绝执行**以保护现有 8 个订阅（见 §10）。订阅增删暂走 app GUI。
- **若需 agent 全自动起停代理**：见 `ROADMAP.zh-CN.md` 待办——暴露 clash external-controller / unix socket 封装，让 `mclash-ctl` 写入后能程序化恢复代理连接。

---

## 9. 给 agent 的标准工作流（照抄）

```
# 任何会话开始，先体检（只读，安全）
tools/mclash-ctl status
tools/mclash-ctl health --json

# 用户问"我有哪些订阅 / 推荐"
tools/mclash-ctl subs list
tools/mclash-ctl recommends list

# 用户说"出问题了"
tools/mclash-ctl diagnose --json     # 按 §5 playbook 对症

# 用户要加一个推荐书签（低危，可做）
tools/mclash-ctl backup
tools/mclash-ctl recommends add <url> <name> "备注"
tools/mclash-ctl recommends list      # 核对
# → 读 proxy_reconnect_hint，必要时提醒用户 GUI 重连

# 用户要改订阅（高危）
# → 先停下确认 url + 原因 + 同意，再 backup；当前 subs 写入未实现，走 GUI
```

---

## 10. 版本状态（如实标注，勿误判）

- **v1.0.1 正式版（已公证、可外发）**：主分支 `codex/smart-proxy-home-20260613-174714`，**HEAD `de6650f`**，tag `freeze/morewater-v1.0.1-20260623`。本指南即基于此版源码。
- **mclash-ctl `5b34378`**：已在主分支。
- **Hero 水线优化 `e2c4c25`**（已连接态横向流动青色水线 + 删注入光柱）：**已合入主分支 HEAD `de6650f`**（通过 merge commit `de6650f`），并随 v1.0.1 公证版打包。`git merge-base --is-ancestor e2c4c25 HEAD` 实测为是。
- **`subs add/remove` 完整实现**：ROADMAP 待办。在它实现前，订阅增删走 app GUI，agent 不得手改 sqlite/yaml 替代。
- **agent 程序化恢复代理连接**：ROADMAP 待办（暴露 external-controller / unix socket 封装）。在它实现前，写入后代理需用户 GUI 手动连。
</content>
</invoke>

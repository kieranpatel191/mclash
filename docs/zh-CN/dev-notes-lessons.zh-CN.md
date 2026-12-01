# mclash 踩坑与经验复盘（dev notes / lessons）

> 给后人避雷。基于 v1.0 冻结（HEAD `84f5efb`）开发过程中的真实教训，每条都是付出过代价的。
> 与 `PROJECT-HANDOFF.zh-CN.md` §1「环境与工作流」配合读。

---

## 1. 工具输出污染——别信屏幕，信退出码

**现象**：长会话里 token 接续 / 上下文压缩导致工具输出在显示层错乱、串行，看起来"某文件改了 / 没改"与实际不符，差点据此下错结论。

**避雷**：
- **用机器锚定真相，不用肉眼读屏**：`git log --oneline` / `git show --stat` / `grep -c`（计数）/ `md5`（比对内容）/ `wc -l`（行数）/ 退出码（`echo $?`）。这些是确定性的，不受显示污染影响。
- **怀疑被污染时，开独立 subagent 重跑关键命令**——干净上下文绕开污染，交叉验证。本套冻结文档本身就是用独立干净环境、全程退出码 / grep 实证产出的。
- 例：核对"v10 改了几个文件"用 `git show --stat 84f5efb`；核对"测试几项"用 `grep -cE '^\s*test\(|testWidgets\('`（实测 7+11+5=23）。

---

## 2. 多 bundle 数据隔离——操作前先认 bundle id（最贵的坑）

**核心事实**：debug 包 `com.follow.mclash.debug` 与 release 包 `com.follow.mclash` 的数据 / plist **完全不通**。在一个 bundle 里设的订阅 / 节点 / 推荐，另一个 bundle 看不到。

**数据落点**（按 release bundle `com.follow.mclash`）：
- **订阅 / 配置**：`~/Library/Application Support/com.follow.mclash/`（含 `config.yaml`、各订阅文件）。
- **设置 / 推荐 / 偏好**：`~/Library/Preferences/com.follow.mclash.plist` 的 `flutter.config`（一段 JSON，含 `beginnerHomeProps`、`recommendations` 等）。
- debug 对应换成 `com.follow.mclash.debug` 两个路径。

**避雷**：
- 排查"用户说他设的东西不见了"前，**先确认他用的是哪个 bundle**——多半是 debug 设的、用 release 看（或反之）。
- 改 / 读用户数据前先认准 bundle id，别在 debug 路径里翻找 release 的数据。
- 别假设"装一个 app 就一份数据"——这里是两份，互不影响（也意味着调试不会污染用户正式数据，是好事）。

---

## 3. 首页空白真因是布局，不是反序列化（一度归错因）

**错误归因（已更正）**：早先把首页全白写成"反序列化（countryCode）/ skyMini 跑过时崩溃二进制"——**是错的**。

**真因（布局）**：某版把场景分流三块从 `Wrap` 改成 `Row(crossAxisAlignment: stretch)`。该 Row 在 `SingleChildScrollView` 内——`SingleChildScrollView` 沿主轴下传**无限高约束**；`stretch` 把无限高沿交叉轴传给三个 `Expanded` 内的 `Column` → 触发 `BoxConstraints forces an infinite height` → 首帧布局崩溃 → 级联 7 条 `RenderBox NEEDS-PAINT` → 整页空白。

**修复**：用 `IntrinsicHeight` 包住该 Row（给 stretch 有限高度参照，保留三块等高）。冻结版场景方块布局即 `IntrinsicHeight + Row/Expanded`，**别再改回裸 Row(stretch)**。

**教训**：
- ① **静态 UI 审查会漏掉运行时布局崩溃**——`Row+stretch` 在无限高约束下崩溃只在真实 build+运行时暴露，读 diff 看不出。**必须真实运行验证**。
- ② **grep stderr 验布局问题要覆盖布局异常类**：`CAUGHT BY`、`BoxConstraints`、`not laid out`、`NEEDS-PAINT`、`forces an infinite height`——**别只查 `Unhandled Exception`**（布局崩溃常以 `EXCEPTION CAUGHT BY rendering library` 报告，不带 `Unhandled Exception` 字样）。
- ③ **反序列化加固虽不是空白真因，但确实有价值**：`countryCode` 改可空 + `safeFromJson` 防火墙，防的是"持久化缺字段 / 跨版本枚举改名"——是真实的附带加固，别误以为"既然不是空白真因就没用"而回退。

---

## 4. skyMini 无头机截图——靠 Flutter VM Service 自渲染，别用系统 screencapture

**事实**：测试机 = SSH host `skymini`（Mac mini，无人值守，只有 SSH，无图形会话）。SSH 下系统 `screencapture` **必失败**（没有可截的图形会话）。

**避雷**：改走 mclash（Flutter debug）的 VM Service `_flutter.screenshot`，让 **app 自渲染**出 PNG——**零系统权限、零图形会话**。工具封装在 `tools/skymini-ui-shot.sh`。

---

## 5. 改用户数据前必先关 app + 备份

**避雷**：
- 改 plist / Application Support 前**先优雅退出 app**（`osascript -e 'quit app "mclash"'` + `sleep 3`），别在 app 运行时改它的数据——会被 app 的防抖落盘覆盖回去。
- root 操作需 `sudo`（skyMini 免密 sudo 可用；用户机靠弹密码框）。
- **改前先备份**。持久化靠防抖落盘，`pkill` 有窗口——**用户测试期间不要 redeploy**（pkill 可能在存盘前杀掉会话，用户的专线设置就这么丢过一次）。部署用 `osascript quit + sleep 3` 优雅退出，不强杀。
- **回滚**：全量备份分支 `backup/stable-20260621`；各阶段 `git tag -l "checkpoint/*"`；`git reset --hard <tag>`。

---

## 6. headless 启动不触发 applyProfile

**事实**：headless（无 GUI 点击）启动**不触发 applyProfile → config.yaml 不重生成**。

**避雷**：专线 / 配置类改动的真实端到端**只能用户 GUI 点一下验证**；headless 只能验"app 起来、核心 root、外网通"。验证生成的 config.yaml 直接 `ssh skymini` 读 `~/Library/Application Support/com.follow.mclash/config.yaml`，**不要 redeploy**（会杀用户会话）。

---

## 7. 三方专家审查法（UI 打磨有效）

**做法**：让"时尚 / 交互 / 小白"三类专家视角分别审同一版 UI，综合优化。

**实际收益**（v7 `fbfffa7` 一次综合优化即落地）：
- 交互专家 → 砍掉跟随光标 tooltip，改常驻人话副文（更简单、消灭"hover 才知道用途"）。
- 小白专家 → "暂无可用节点"改自解释态、危险操作（关国内直连）加二次确认、状态差异不只靠颜色（加水位高度 + 文字）。
- 时尚专家 → 水位线状态语言、静水通透玻璃、统一 glyph 笔触 + sand 暖金签名。

**心得**：单一视角容易陷在自己关注的维度；三方视角能同时覆盖"好不好看 / 好不好用 / 小白懂不懂"，对 UI 收敛特别有效。

---

## 8. macOS TUN 提权、原生 DNS 与文件权限（0.9.0–0.9.2 彻底根治记录）

**早期老坑（已废弃）**：6 月初版曾在 `.app` 包内对 `FlClashCore` 执行 `chown root:admin + chmod +sx`，不仅在 Hardened Runtime 公证包上触发 macOS TCC `SystemPolicyAppBundles` 拦截，且旧版 `MacOS.updateDns` 在 `utun` 改路由后查不到网卡、按空格截断 `"USB 10/100/1000 LAN"`，还有 `root` 核心写文件导致普通用户模式无权更新的问题。

**现行标准解法（`0.9.2+`，勿回退旧做法）**：
- **独立签名 Helper**：特权核心安装至 `/Library/PrivilegedHelperTools/com.follow.mclash.core`（XNU 父进程签名强校验 + `cmp -s` 字节一致性检查），绝不修改 `.app` 包内文件。
- **原生 `SCDynamicStore` DNS**：内核 `mihomo v1.19.34-mclash.1` 默认开启 `tun.dns-mode: "native"`，由 `sing-tun` 向 `configd` 动态注册并在进程退出/崩溃时自动清理，彻底停用 `networksetup -setdnsservers`。
- **APFS 继承 ACL**：`CoreController.init` 前自动执行幂等 `chmod -R +a "user:$USER allow ... file_inherit,directory_inherit"`，根治 `root` 属主污染。

---

## 9. mclash-ctl 入口固化了正确操作法——agent 别再手拼 ssh+sqlite

**背景**：上面 §2/§5/§6 那一堆"认 bundle、关 app 再改、改前备份、改后重启、headless 不触发 applyProfile、代理需 GUI 手动连"——每条都是踩出来的，但散落各处、agent 容易漏一步就出事。

**做法**：把这套正确且安全的操作法**固化进一个 CLI** `tools/mclash-ctl`（commit `5b34378`），作为 agent 控制 mclash 的**唯一推荐入口**。它把写入流程内建为代码：`_quit_app_fully()`（root 进程用 `sudo -n pkill`，退不到 0 就中止以保护数据）→ `_backup()` → 改 → `_restart_app()`（`open -a` 走正常生命周期建 setuid 链路）→ 读回验证 → 给 `proxy_reconnect_hint`。只读命令零副作用、写入命令安全可逆（`recommends add/remove`），高危的 `subs add/remove` **故意只给框架、拒绝执行半成品写入**以保护用户的 8 个自有订阅。

**心得**：
- **把血泪经验固化成工具，比写进文档更可靠**——文档 agent 会跳读，代码护栏 agent 绕不过。
- agent 控制 mclash **一律走 `mclash-ctl`，别手拼 `ssh + sqlite3 + plutil`**：手拼极易翻错 bundle、漏掉退出/备份/重启/验证、破坏 DB↔yaml 一致性。
- 配套写了**安全规程 + 故障排查手册** `docs/zh-CN/agent-control-guide.zh-CN.md`（唯一入口原则 / bundle 数据模型 / 特殊配置警示 / 写入 SOP 步骤卡 / 故障 playbook / 绝对禁止清单）。改订阅 / 配置前必读。

---

## 10. release 无头限制——写入后代理需 GUI 手动连，无法远程截图/程序化起代理

**事实（已逐一实证，无法绕过）**：正式版（release `com.follow.mclash`）在 SSH / 无头上下文下：
- **无 Dart VM Service**：`_flutter.screenshot` 仅 debug 版有，release 无法远程截图、无法读 VM 状态。
- **external-controller 是 unix socket 非 TCP**：无法像普通 clash 那样 `curl http://127.0.0.1:9090` 程序化控制。
- **osascript GUI scripting 被 TCC 拒**（SSH 会话 -1719 不允许辅助访问）、**screencapture 不可用**（无图形会话）。
- 结论：**任何"重启 app"的写入完成后，代理（7890）默认断开，需用户在 skyMini 的 mclash GUI 点"连接/启动"才恢复**。`autoRun=true` / `launchctl asuser` 均无法让无头会话自动起代理（试过）。

**避雷**：
- 写入命令完成后**别默认"全好了"**——`mclash-ctl` 会给 `proxy_reconnect_hint`，agent 要据此明确提醒用户去 GUI 重连。**数据写入本身是安全且已验证的；断的只是代理连接态。**
- 要 agent 全自动起停代理，得先暴露 clash external-controller / unix socket 封装（ROADMAP 待办）。在那之前，这是固有限制不是 bug。
- debug 版的截图 / VM Service 能力别拿来当 release 的能力用（`tools/skymini-ui-shot.sh` 仅 debug 有效）。

---

## 11. 本机绝不跑 mclash——会改系统代理、毁用户上网

**事实**：在用户本机（开发机）运行 mclash 会**改本机系统代理 / 路由**，直接影响用户正在进行的工作和上网。

**避雷**：
- **所有运行 / 测试一律走 SSH host `skymini`**（`mclash-ctl` 已硬编码 `SKY_HOST=skymini`，从入口杜绝在本机跑）。本机只做编译 / git / 读代码。
- 这条已升格为 `agent-control-guide.zh-CN.md` §7「绝对禁止清单」第 1 条：**绝不在用户本机运行 mclash**。
- 同理，改用户数据也只在 skyMini 上、经 `mclash-ctl` 做，不在本机模拟。

---

## 12. release build 必须 `brew unlink rust`——否则 x86_64 找不到标准库

**现象**：跑 release 公证流水线（`tools/mclash_macos_release.sh`）编 `x86_64-apple-darwin` 时报 **`error[E0463] can't find crate for core/std`**，release build 必失败。debug build 不受影响。

**根因**：本机有**两套 rust**——
- homebrew：`/opt/homebrew/bin`，1.94，**无 x86_64 std**（只装了本机 arm64 target）。
- rustup：`~/.cargo`，1.95，**有 x86_64**。

homebrew 在 PATH 里更靠前 → release 要编 x86_64 时用到 homebrew 那套就缺标准库。debug 只编本机 arm64，所以察觉不到。

**避雷**：
- **发布前** `brew unlink rust`（让 rustup 那套接管，它有 x86_64）。
- **发布后** `brew link rust` 恢复（别让别的依赖 homebrew rust 的东西断掉）。
- 已写进 `release-runbook.zh-CN.md` §1.3 / §5.1 的发布前置与检查清单。

---

## 13. Claude Code CLI 有自己的 TCC 身份——授权「终端」无效，要给 `claude` 二进制开「完全磁盘访问」

**现象**：Claude Code CLI 读 `~/Documents`（含本仓库）全报 **`Operation not permitted`**，即使「终端」已被授予完全磁盘访问。

**根因**：Claude Code CLI **不是**跑在终端 App 身份下的脚本，而是**独立的原生二进制** `/opt/homebrew/bin/claude`（→ `@anthropic-ai/claude-code/bin/claude.exe`，**Mach-O**）。它**有自己的 TCC 身份**，权限算在它自己头上，不继承「终端」的授权。

**避雷**：
- 系统设置 → 隐私与安全性 → **完全磁盘访问** 里**加 `claude` 这个二进制**（不是终端）。
- **改后必须完全退出 claude 再重启**才生效（TCC 变更对运行中的进程不生效）。
- 对比记忆里另一条（全局 CLAUDE.md）：「终端」被授予辅助功能 + 屏幕录制是给 `cu`（cliclick/screencapture）用的——那套继承自终端；但 `claude` 二进制读盘的 TCC 是另一码事，别搞混。

---

## 14. 核对测试机身份

早期联调使用过两台不同的 Mac mini，测试机和日常用机分别持有独立配置。远程部署前检查当前 SSH 配置、目标主机名和目标应用的 bundle ID。现行部署与接手步骤见[工程交接](PROJECT-HANDOFF.zh-CN.md)。

---

## 15. 单机出差开发与锁文件依赖避雷（2026-11-30 增补）

1. **`flutter pub get --enforce-lockfile` 严禁混用 `PUB_HOSTED_URL` 镜像**：本仓 `pubspec.lock` 记录官方源 `https://pub.dev`；若环境变量设置了 `PUB_HOSTED_URL=https://pub.flutter-io.cn`，`--enforce-lockfile` 会判定全部 218 个包源地址不匹配而退出（exit 65）。仅保留 `FLUTTER_STORAGE_BASE_URL` 加速引擎制品下载，执行前 `unset PUB_HOSTED_URL`。
2. **Rust 双工具链 PATH 顺序**：无需每次手动 `brew unlink rust`，只需确保 `$HOME/.cargo/bin` 在 `PATH` 中位于 `/opt/homebrew/bin` **之前**，Xcode 通用编译即可直接命中带 `x86_64-apple-darwin` 标准库的 `rustup` 工具链。
3. **单机后台挂第三方代理（如 `Clash Verge`）时的绝对隔离原则**：自动化测试一律通过隔离临时目录（`mclash_core_smoke.py`、`MCLASH_TEST_CORE` 回环端口，`tun.enable: false`）执行，严禁在自动化脚本里改本机 `scutil --proxy`、杀 `verge-mihomo` 或直接覆盖正在运行的用户态数据目录；人工真机测 Mclash 深度代理前，先手动暂停第三方客户端的 TUN/系统代理避免双 `utun` 抢默认路由。

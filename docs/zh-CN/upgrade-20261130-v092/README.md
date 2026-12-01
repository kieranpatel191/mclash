# Mclash 0.9.2（2026-11-30）升级与深度代理（TUN）根治档案

**里程碑版本**：`0.9.2+2026113001` · **代码锚点**：`stage/0.9.2-code-2026113001`（`955361d`） · **完整基线**：`release/v0.9.2-2026113001`

---

## 1. 背景与解决的核心问题

本次迭代承接 `0.9.1+2026100202` 交接包，完成了**全仓架构健康审计修复**、**深度代理（TUN 虚拟网卡模式）不可用的五重根因根治**，以及**上游 `mihomo v1.19.34` 与 `FlClash v0.9.5` 关键更新的无损对齐**。

### 1.1 第一批：工程交接与边界加固（`stage/0.9.1-hardened` · `504e48a`）
1. **Go 外部 Provider 热更新修复**（[core/common.go](../../../core/common.go)）：修复 `sideUpdateExternalProvider` 吞掉更新错误以及 `*rp.RuleSetProvider` 值/指针类型断言不匹配导致 `.mrs` 规则集侧载无法立即重刷缓存的问题；`core/server.go` 在 IPC EOF 断开时主动调用 `handleShutdown()` 防止孤儿内核驻留。
2. **跨订阅测速归属权保护**（[beginner_home.dart](../../../lib/custom/beginner_home.dart)、[smart_proxy_provider.dart](../../../lib/custom/smart_proxy/smart_proxy_provider.dart)）：`testFailoverTargets` 临时切订阅测速后完整恢复原 `SmartProxyProbeController` 归属权与 `_autoLaneAllowed` 状态。
3. **配置反序列化子树隔离**（[config.dart](../../../lib/models/config.dart)）：重构 `Config.realFromJson`，令单个子结构损坏或旧枚举变更不再清空 `currentProfileId` 与新手首页预设。
4. **Agent CLI macOS 原生支持**（[mclash_agent_config.dart](../../../tools/mclash_agent_config.dart)）：支持直接解析/写回 macOS 二进制/XML `com.follow.mclash.plist`，并在 `--write` 时拦截运行中的 Mclash 进程防止防抖覆盖。

### 1.2 第二批：深度代理（TUN）根治与上游 `v1.19.34` 对齐（`stage/0.9.2-code-2026113001` · `955361d`）
1. **内核升级至 `mihomo v1.19.34-mclash.1`**（commit `4c3a99e0` / tree `d79d0da4`，含 `sing-tun v0.4.29`、Go 1.27 `tfo-go` 修复、`CVE-2026-97031`、Snell v6 与 macOS `libproc` 跨进程 Socket 查找补丁 `0003`）。
2. **macOS 原生 `SCDynamicStore` TUN DNS**：打通 `MakeRealProfileState.defaultTunDnsMode` → `task.dart` → `core/common.go`，在 macOS 下默认启用 `tun.dns-mode: "native"`，移除旧版在 `utun` 路由接管后失效且截断含空格网卡名（如 `"USB 10/100/1000 LAN"`）的 `MacOS.updateDns(false)` 调用。
3. **APFS 数据目录继承 ACL**：在 `CoreController.init` 前执行幂等 `System.grantHomeDirAccess`，赋予当前用户 `file_inherit,directory_inherit` 权限，消除 `root` 核心写入 `cache.db` 与 `.mrs` 后的权限污染。
4. **深度代理无缝原子切换与防抖门闩**：
   - 日常代理运行中切深度代理时延迟关闭 `systemProxy`，待 `realTunEnable == true` 后再关闭并重申 `SmartProxyPolicy.deep` 护航归属权；取消授权或启动失败时 100% 回滚至原日常代理不断网；
   - `SetupAction` 引入可重入计数门闩 `_activeStatusUpdates` + `_statusUpdateIdle`，消除 TUN 启动窗口被 `updateConfigDebounce` 二次全量重载的竞态。
5. **客户端安全与性能同步**：修复 `defaultBypassDomain` 的 `'172.2*'` 公网泄漏并自动平滑迁移老配置；开启 Drift SQLite `WAL` 模式与 `busy_timeout = 5000`。

---

## 2. 验收证据摘要

| 检查项 | 结果 |
| :--- | :--- |
| Go 核心与子模块单测 | `core`、`component/process`、`adapter/outboundgroup` 全部 `PASS` |
| 真实内核隔离 IPC 冒烟 | `python3 tools/mclash_core_smoke.py libclash/macos/FlClashCore` 返回 `status: passed, tun_native_dns_mode: true` |
| Flutter 根工程测试（含真实内核） | **`483 / 483` 全部通过** |
| Bundled Proxy 插件测试 | **`10 / 10` 全部通过**（总计 **`493 / 493`**） |
| macOS Release 签名与本机原位部署 | `Developer ID Application: feng yang (42M7GZT4B7)` 严格校验通过，`mclash_helper_policy_smoke.dart` 通过，已原位更新 `/Applications/Mclash.app`，本地订阅库 2 份订阅完好保留 |

# Mclash 吸收上游 FlClash / mihomo 更新的分层无损升级规范

**基准核查日期**：2026-11-30  
**对比基线**：本地 Mclash `0.9.2+2026113001`（分叉自 `chen08209/FlClash v0.8.93`） vs 上游 `chen08209/FlClash v0.9.5` + `MetaCubeX/mihomo v1.19.34`

---

## 1. 核心架构裁决：严禁直接 `git merge / rebase` 上游客户端主干

上游 `FlClash` 从 `v0.9.0` 至 `v0.9.5` 进行了破坏性重构，与 Mclash 存在**四道不可直接合并的硬断层**：

| 断层维度 | Mclash 现行架构 (`0.9.2`) | 上游 FlClash (`v0.9.5`) | 强行合并的破坏性后果 |
| :--- | :--- | :--- | :--- |
| **1. UI 组件体系** | Material 3 + Morewater「深渊静谧」自绘视觉 + `CommonCard` | 全面替换为私有子模块 `plugins/prism_ui`（Liquid Glass） | 新手首页（`lib/custom/`）与推荐弹层全量编译报错 |
| **2. 数据库 Schema** | `schemaVersion = 3`（含 `smart_proxy_probe_records` 与 `profile_rule_mapping`） | `schemaVersion = 26`（删除 `profile_rule_mapping`，`v3` 语义冲突） | 老用户数据库版本号已是 `3`，升库会跳过列创建导致崩溃并丢失规则映射 |
| **3. IPC 与特权模型** | 长度前缀 `Action/ActionResult` IPC + 独立签名 `MacosCoreHelper` XNU 鉴权 | `MethodCall/MethodResponse` 新 RPC 协议 | 推翻已验证的 macOS 特权安全边界与 `493` 项回归测试 |
| **4. 工具链门槛** | Flutter `3.44.2` / Dart `3.12.2` / `freezed ^3.2` | 强制 Flutter `>=3.50.0` / Dart `>=3.13.2` / `freezed ^4.0` | 全量锁文件与桌面打包链需推倒重配 |

**标准工程策略**：将「**底层内核引擎升级**」与「**客户端高价值修复移植**」彻底解耦——内核跟随官方 `MetaCubeX/mihomo` 标签滚动升级并重放 3 个轻量宿主补丁；客户端仅从上游提交中**单点摘桃（Cherry-Pick / Backport）**不依赖 `prism_ui` 和 `schema 26` 的纯逻辑改进。

---

## 2. 已在 `0.9.2` 完成吸收的上游能力清单

1. **内核直升 `MetaCubeX/mihomo v1.19.34`（`v1.19.34-mclash.1`）**：
   - 修复 Go `1.26.9+ / 1.27.2+` 下 `tfo-go` 失效、修复 `CVE-2026-97031`、支持 Snell v6、配置重载保留 Fake-IP 映射池、限制超时 DoH 拨号堆积、修复亚毫秒级 `URLTest` 误判；
   - 引入 `sing-tun v0.4.29` 原生 `tun.dns-mode: native`（macOS `SCDynamicStore` 动态 DNS 托管）；
   - 合入上游宿主适配补丁 `0002`（`msftncsi` 拼写修正）与 `0003`（新版 macOS `libproc` 跨进程 Socket 归属查找）。
2. **客户端高价值单点回移**：
   - 修复 `defaultBypassDomain` 中 `'172.2*'` 误放行公网 IP 的安全缺陷并支持旧配置无损迁移（对齐上游 `80cc61b`）；
   - 注入 macOS 数据目录 APFS 继承 ACL `System.grantHomeDirAccess`，根治特权核心 `root` 文件属主污染（对齐上游 `v0.9.5`）；
   - 启用 Drift SQLite `PRAGMA journal_mode = WAL` 与 `busy_timeout = 5000`（`schemaVersion` 保持 `3` 不变）。

---

## 3. 后续继续吸收上游更新的标准 SOP

### 3.1 内核子模块升级 SOP（当官方发布 `mihomo v1.19.35+` 时）
1. 进入 `core/Clash.Meta` 拉取官方 `MetaCubeX/mihomo` 新标签，切新分支 `mclash/v1.19.xx`；
2. 依次应用 `tools/engine-patches/0001..0003*.patch`；若有微小上下文偏移，修正后重新 `git format-patch` 更新 `tools/engine-patches/` 并同步 [core/ENGINE.md](../../core/ENGINE.md) 树哈希；
3. 更新 `build_config.yaml` 版本标识，依次跑通：
   - `(cd core && go mod tidy && CGO_ENABLED=0 go test -tags with_gvisor ./...)`
   - `bash plugins/setup/buildkit/run_build_tool.sh macos && python3 tools/mclash_core_smoke.py libclash/macos/FlClashCore`
   - `MCLASH_TEST_CORE="$PWD/libclash/macos/FlClashCore" flutter test --no-pub`

### 3.2 客户端候选摘桃池（供下一阶段大版本按需选入）
以下上游 `v0.9.5` 改进均不依赖 `prism_ui` 与 `schema 26`，可在下一阶段独立合入：
- **窗口最小化 / 锁屏休眠降频**（参考上游 `0981835` / `edc6709`）：桌面窗口隐藏或进入后台时暂停 1s 流量轮询与重绘，降低常驻功耗。
- **系统代理 PAC 模式与防误清外部代理**（参考上游 `7633c3c` / `6928521`）：仅在 Mclash 自身设置过系统代理时执行清理。
- **内置 CA 根证书包**（参考上游 `5984c16`）：规避极端系统环境下拉取订阅/规则集 TLS 证书链校验失败。

### 3.3 数据库演进防丢订阅铁律
未来若新增表或字段（如自定义单节点、出口 IP 质量缓存）：
1. 版本号严格沿 Mclash 自有序列递增（`3 → 4 → 5`），**绝不跳号至 `26`**；
2. 所有 `CREATE TABLE` / `ALTER TABLE` 必须具备幂等存在性检查；
3. 必须附带基于真实 `v3` 库样本的内存迁移单测，证明 `profiles`、`selectedMap`、`rules` 与 `smart_proxy_probe_records` 零丢失。

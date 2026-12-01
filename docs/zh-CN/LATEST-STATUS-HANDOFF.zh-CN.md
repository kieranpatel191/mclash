# Mclash 当前状态与交接卡 · 2026-11-30

当前工作区与本机安装版本已演进至 **`0.9.2+2026113001`**（标签 `release/v0.9.2-2026113001`）。全仓文档导航见 [文档中心](README.md)，产品规范见 [PRD](PRD.zh-CN.md)，系统设计见 [HLD](HLD.zh-CN.md)，回滚操作见 [阶段台账与回滚手册](ROLLBACK-AND-RELEASES.zh-CN.md)。

## 版本与产物核对表

| 项目 | 当前权威值（`0.9.2` 本地封签版） | 线上官网当前已发版（`0.9.1` 参照） |
| --- | --- | --- |
| 客户端版本 | `pubspec.yaml`：`0.9.2+2026113001` | `website/VERSION`：`0.9.1-2026100202` |
| 代码锚点 | 代码提交 `955361d`（`stage/0.9.2-code-2026113001`），`clientTrackedChanges: false` | 交接快照 `95d4db0`（`handoff/0.9.1-2026100202`） |
| 代理内核 | `mihomo v1.19.34-mclash.1`（提交 `4c3a99e0`，树 `d79d0da4`，`sing-tun v0.4.29`） | `mihomo v1.19.32-mclash.1`（提交 `ee6853e4`，树 `373bbfd9`） |
| 签名与打包产物 | `dist/macos-release/Mclash-0.9.2-2026113001-macos.dmg` | `dist/macos-release/Mclash-0.9.1-2026100202-macos-arm64.dmg` |
| DMG SHA-256 | `558e32823421e096103c864b5f22009256f77e4a203eed0dc69445c351a70b2f` | `f900956d75e5907ed0b432ae6c1117514efc88828330ac08eeb2e7775381bc75` |
| 内嵌签名 Core SHA-256 | `7d4006cb1841d23a5b7f4603deeb37ced0353c0deb21419a5aed7c2b85714e64` | `4cd362dad2b35449cf31820049fe40dea8391f0ad2fbd3ab93e5ef967ff0bf26` |
| 本机 `/Applications/Mclash.app` | **已原位覆盖升级至 `0.9.2+2026113001`**（`codesign` 严格校验通过，本地 2 份订阅完好保留） | 已备份留存 DMG 供随时秒级降级 |

## 已有验收与待办边界

| 范围 | 当前状态与证据 |
| --- | --- |
| `0.9.2` 深度代理 TUN 与 `v1.19.34` 升级 | Go 核心单测、隔离 IPC `tun_native_dns_mode` 冒烟、根工程 **483 项**（含真实内核 HTTP 全局路由回归）及 `plugins/proxy` **10 项**（合计 **493/493**）全绿。[0.9.2 验收档案](upgrade-20261130-v092/README.md) |
| `0.9.2` 公证与官网同步 | 已完成 Developer ID 签名与本机安装（因出差单机环境执行了 `--skip-notary`）；待正式外发时执行不带 `--skip-notary` 的 `tools/mclash_macos_release.sh` 与 `appops submit mclash`。[回滚与外发门禁](ROLLBACK-AND-RELEASES.zh-CN.md) |
| `0.9.1` 官网与全局路由 | 2026-10-02 完成 AppOps 公证发布（任务 `20261002-201557-21b8998f`）。[0.9.1 发布记录](global-mode-20261002/README.md) |
| 多平台支持边界 | 仓库完整保留 Android、Windows、Linux 源码与构建钩子；当前签名发布闭环聚焦 macOS（Apple Silicon / Universal Runner），其余平台待独立实机验收。 |

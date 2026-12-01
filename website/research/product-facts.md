# 官网事实核查

核查日期：2026-10-02。来源：当前源码、正式验收、AppOps 已发布清单与在线 latest.json。

| 事实 | 来源 |
| --- | --- |
| 正式版 0.9.0+2026100201，发布日期北京时间 2026-10-02 | 官网 latest.json；docs/zh-CN/upgrade-20261001/RELEASE-20261002.md |
| 正式包为 Apple Silicon/macOS 13+；已签名公证 | 同上；AppOps 正式任务 20261002-011331-14c4cae6 |
| 日常模式开系统代理、关 TUN；深度模式反之，两者都可规则分流 | lib/custom/beginner_home.dart:478 |
| 高级控制来自侧栏仪表盘，不是第三种网络接管技术 | lib/custom/beginner_home.dart:5771；lib/views/dashboard |
| AI、流媒体、直连场景通过规则与代理组实现 | lib/common/task.dart:283 |
| 手动锁定只提醒；自动同国切换；跨厂商只用明确备用项；主线恢复不自动切回 | lib/custom/smart_proxy/smart_proxy_provider.dart:351、479 |
| 本地 ZIP、可选 WebDAV；备份含配置/数据库/订阅/脚本 | lib/views/backup_and_restore.dart:62；lib/common/task.dart:619 |
| Flutter/Riverpod 界面与状态；Drift/SQLite 本地数据；Rust 桌面 IPC；Go mihomo 代理内核 | AGENTS.md:128；lib/core/transport.dart:33；core/ENGINE.md |
| 提权辅助工具按需运行、核验签名与版本；更新为通知后访问官网 | lib/common/macos_core_helper.dart；lib/providers/action.dart:103 |
| 代理探测历史保留 14 天；订阅、测速、国家检测、WebDAV 会产生相应外部请求 | lib/custom/smart_proxy/smart_proxy_provider.dart:15；lib/common/task.dart |

文案边界：不承诺免费节点、匿名、固定 IP、永不掉线、必定解锁、不产生任何外部请求；不把 AI 专线称为 AI 模型服务；不把跨平台源码支持称为全平台正式发布。未使用真实用户订阅或访问内容作为公开展示素材。

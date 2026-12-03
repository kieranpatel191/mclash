import 'dart:io' show Platform;
import 'dart:ui' as ui;

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/custom/ai_shield/ai_shield_models.dart';
import 'package:fl_clash/custom/ai_shield/ai_shield_provider.dart';
import 'package:fl_clash/custom/ai_shield/ai_shield_sidecar_stub.dart';
import 'package:fl_clash/custom/morewater_theme.dart';
import 'package:fl_clash/custom/service_diagnostics.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 「动态日志与快照」子页签：完整保全原版三视图日志与自动化控制中心
/// （详细脱敏 JSONL 诊断日志 · 实时状态机变更时间轴 · SHA-256 配置备份快照与快捷调度命令）。
class AiLogsBackupsTab extends ConsumerStatefulWidget {
  const AiLogsBackupsTab({super.key});

  @override
  ConsumerState<AiLogsBackupsTab> createState() => _AiLogsBackupsTabState();
}

class _AiLogsBackupsTabState extends ConsumerState<AiLogsBackupsTab> {
  int _subPane = 0;
  String _levelFilter = 'all';
  String _eventFilter = 'all';
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final theme = MorewaterTheme.of(context);
    final runtime = ref.watch(aiShieldRuntimeProvider);
    final ctrl = ref.read(aiShieldControllerProvider);
    final logsSnap = runtime.logsSnapshot;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        MorewaterPanel(
          padding: const EdgeInsets.all(15),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '实时观测日志、状态机事件与无损备份中心',
                          style: TextStyle(
                            color: theme.ink,
                            fontSize: 15.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '滚动 JSONL 诊断日志 + 状态机跃迁时间轴 + SHA-256 备份快照账本（全程脱敏，零明文 IP 与密钥）。',
                          style: TextStyle(color: theme.soft, fontSize: 11.5),
                        ),
                      ],
                    ),
                  ),
                  OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: theme.glow,
                      side: BorderSide(
                        color: theme.glow.withValues(alpha: 0.45),
                      ),
                    ),
                    onPressed: () => showServiceDiagnosticsSheet(context),
                    child: const Text(
                      '全链路体检与自愈',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: theme.ink,
                      side: BorderSide(color: theme.line),
                    ),
                    onPressed: ctrl.copyRedactedAuditReport,
                    child: const Text(
                      '复制脱敏排障摘要',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  _subTabPill(
                    theme,
                    0,
                    '详细诊断日志 (${logsSnap?.logs.length ?? 0})',
                  ),
                  const SizedBox(width: 8),
                  _subTabPill(
                    theme,
                    1,
                    '状态机变更流 (${runtime.statusEvents.length})',
                  ),
                  const SizedBox(width: 8),
                  _subTabPill(
                    theme,
                    2,
                    '备份快照与命令 (${logsSnap?.backups.length ?? runtime.hostSnapshot?.backupEntryCount ?? 0})',
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        if (_subPane == 0)
          _buildDetailedLogsPane(theme, logsSnap, ctrl)
        else if (_subPane == 1)
          _buildEventsTimelinePane(theme, runtime.statusEvents)
        else
          _buildBackupsAndBridgePane(theme, logsSnap, ctrl),
      ],
    );
  }

  Widget _buildDetailedLogsPane(
    MorewaterTheme theme,
    AiLogsAndBackupsSnapshot? snap,
    AiShieldController ctrl,
  ) {
    // 合并本机内存脱敏事件环（serviceLogBuffer）中与 AI 护航 / 深度 TUN / 内核相关的实时诊断记录，
    // 确保即使未安装外部守护扩展，用户也能直接看到完整链路日志与人话诊断。
    final inMemoryAiLogs = serviceLogBuffer.entries.reversed
        .where(
          (e) =>
              e.source == ServiceLogSource.aiShield ||
              e.source == ServiceLogSource.tun ||
              e.source == ServiceLogSource.privilege ||
              e.isProblem,
        )
        .take(60)
        .map(
          (e) => AiDiagnosticLogEntry(
            id: 'mem-${e.timestamp.microsecondsSinceEpoch}-${e.message.hashCode}',
            timestamp: e.timestamp,
            level: e.level == LogLevel.error
                ? 'error'
                : (e.level == LogLevel.warning ? 'warn' : 'info'),
            levelLabel: e.level == LogLevel.error
                ? '错误'
                : (e.level == LogLevel.warning ? '警告' : '信息'),
            category: e.source.name,
            categoryLabel: e.source.label,
            title: e.plainDiagnosis ?? ServiceLogBuffer.redactSensitiveText(e.message),
            detail: e.plainDiagnosis != null
                ? ServiceLogBuffer.redactSensitiveText(e.message)
                : '',
          ),
        )
        .toList();
    final allLogs = <AiDiagnosticLogEntry>[
      ...(snap?.logs ?? const <AiDiagnosticLogEntry>[]),
      ...inMemoryAiLogs,
    ];
    final filtered = allLogs.where((e) {
      if (_levelFilter != 'all' && e.level != _levelFilter) return false;
      if (_query.trim().isNotEmpty) {
        final q = _query.trim().toLowerCase();
        final hay = '${e.title} ${e.detail} ${e.categoryLabel}'.toLowerCase();
        if (!hay.contains(q)) return false;
      }
      return true;
    }).toList();

    return Column(
      children: [
        MorewaterPanel(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              Expanded(
                child: SizedBox(
                  height: 34,
                  child: TextField(
                    onChanged: (v) => setState(() => _query = v),
                    style: TextStyle(color: theme.ink, fontSize: 12),
                    decoration: InputDecoration(
                      hintText: '搜索日志关键字（如 沙盒 / 备份 / 27890 / codex）…',
                      hintStyle: TextStyle(color: theme.muted, fontSize: 11.5),
                      prefixIcon: Icon(
                        Icons.search_rounded,
                        size: 15,
                        color: theme.muted,
                      ),
                      filled: true,
                      fillColor: theme.background.withValues(alpha: 0.5),
                      contentPadding: const EdgeInsets.symmetric(horizontal: 10),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(9),
                        borderSide: BorderSide(color: theme.line),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(9),
                        borderSide: BorderSide(color: theme.glow),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              for (final lv in const [
                ('all', '全部'),
                ('info', '信息'),
                ('warn', '警告'),
                ('error', '错误'),
              ]) ...[
                _filterChip(
                  theme: theme,
                  label: lv.$2,
                  active: _levelFilter == lv.$1,
                  onTap: () => setState(() => _levelFilter = lv.$1),
                ),
                const SizedBox(width: 5),
              ],
              OutlinedButton(
                style: OutlinedButton.styleFrom(
                  foregroundColor: theme.ink,
                  side: BorderSide(color: theme.line),
                  visualDensity: VisualDensity.compact,
                ),
                onPressed: ctrl.refreshLogsAndBackups,
                child: const Text('刷新', style: TextStyle(fontSize: 11)),
              ),
              const SizedBox(width: 6),
              OutlinedButton(
                style: OutlinedButton.styleFrom(
                  foregroundColor: theme.soft,
                  side: BorderSide(color: theme.line),
                  visualDensity: VisualDensity.compact,
                ),
                onPressed: allLogs.isEmpty ? null : ctrl.clearHostLogs,
                child: const Text('清空今日', style: TextStyle(fontSize: 11)),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        MorewaterPanel(
          deep: true,
          padding: const EdgeInsets.all(14),
          child: filtered.isEmpty
              ? Padding(
                  padding: const EdgeInsets.symmetric(vertical: 18),
                  child: Center(
                    child: Text(
                      '当前筛选下暂无主机诊断日志；执行体检、沙盒同步或遥测加固时会自动记录。',
                      style: TextStyle(color: theme.muted, fontSize: 12),
                    ),
                  ),
                )
              : Column(
                  children: [
                    for (var i = 0; i < filtered.length; i++) ...[
                      if (i > 0) Divider(height: 14, color: theme.line),
                      _logRow(theme, filtered[i]),
                    ],
                  ],
                ),
        ),
      ],
    );
  }

  Widget _logRow(MorewaterTheme theme, AiDiagnosticLogEntry e) {
    final c = e.level == 'error'
        ? const Color(0xFFFF7A7A)
        : (e.level == 'warn' ? theme.sand : theme.aqua);
    final stamp =
        '${e.timestamp.hour.toString().padLeft(2, '0')}:${e.timestamp.minute.toString().padLeft(2, '0')}:${e.timestamp.second.toString().padLeft(2, '0')}';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
              decoration: BoxDecoration(
                color: c.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                e.levelLabel,
                style: TextStyle(
                  color: c,
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const SizedBox(width: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
              decoration: BoxDecoration(
                color: theme.background.withValues(alpha: 0.55),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                e.categoryLabel,
                style: TextStyle(color: theme.soft, fontSize: 10),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                e.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: theme.ink,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            Text(
              stamp,
              style: TextStyle(
                color: theme.muted,
                fontSize: 10.5,
                fontFeatures: const [ui.FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
        if (e.detail.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(
            e.detail,
            style: TextStyle(color: theme.soft, fontSize: 11),
          ),
        ],
      ],
    );
  }

  Widget _buildEventsTimelinePane(
    MorewaterTheme theme,
    List<AiStatusEvent> events,
  ) {
    final filtered = events.where((e) {
      if (_eventFilter == 'alerts') {
        return e.severity == 'bad' || e.severity == 'warn';
      }
      if (_eventFilter == 'ok') return e.severity == 'ok';
      return true;
    }).toList();

    return MorewaterPanel(
      deep: true,
      padding: const EdgeInsets.all(15),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                '实时状态机变更时间轴',
                style: TextStyle(
                  color: theme.ink,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const Spacer(),
              _filterChip(
                theme: theme,
                label: '全部',
                active: _eventFilter == 'all',
                onTap: () => setState(() => _eventFilter = 'all'),
              ),
              const SizedBox(width: 6),
              _filterChip(
                theme: theme,
                label: '异常与提醒',
                active: _eventFilter == 'alerts',
                onTap: () => setState(() => _eventFilter = 'alerts'),
              ),
              const SizedBox(width: 6),
              _filterChip(
                theme: theme,
                label: '正常就绪',
                active: _eventFilter == 'ok',
                onTap: () => setState(() => _eventFilter = 'ok'),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (filtered.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Text(
                '本次会话暂无状态机跃迁事件；开关通道、切换节点或执行体检后会自动记录在此。',
                style: TextStyle(color: theme.muted, fontSize: 11.5),
              ),
            )
          else
            for (var i = 0; i < filtered.length; i++) ...[
              if (i > 0) Divider(height: 14, color: theme.line),
              Row(
                children: [
                  Container(
                    width: 7,
                    height: 7,
                    decoration: BoxDecoration(
                      color: filtered[i].severity == 'bad'
                          ? const Color(0xFFFF7A7A)
                          : (filtered[i].severity == 'warn'
                                ? theme.sand
                                : theme.aqua),
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          filtered[i].title,
                          style: TextStyle(
                            color: theme.ink,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          filtered[i].detail,
                          style: TextStyle(color: theme.soft, fontSize: 11),
                        ),
                      ],
                    ),
                  ),
                  Text(
                    '${filtered[i].at.hour.toString().padLeft(2, '0')}:${filtered[i].at.minute.toString().padLeft(2, '0')}:${filtered[i].at.second.toString().padLeft(2, '0')}',
                    style: TextStyle(
                      color: theme.muted,
                      fontSize: 10.5,
                      fontFeatures: const [ui.FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ],
        ],
      ),
    );
  }

  Widget _buildBackupsAndBridgePane(
    MorewaterTheme theme,
    AiLogsAndBackupsSnapshot? snap,
    AiShieldController ctrl,
  ) {
    final backups = snap?.backups ?? const <AiBackupSnapshotEntry>[];

    return Column(
      children: [
        MorewaterPanel(
          padding: const EdgeInsets.all(15),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '客户端配置自动备份账本（SHA-256 逐字节校验）',
                          style: TextStyle(
                            color: theme.ink,
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '首次加固客户端配置前自动留存原始快照，点「一键无损还原」即可逐字节恢复。',
                          style: TextStyle(color: theme.muted, fontSize: 11),
                        ),
                      ],
                    ),
                  ),
                  if (Platform.isMacOS &&
                      (snap?.backupsDirPath.isNotEmpty ?? false))
                    OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: theme.ink,
                        side: BorderSide(color: theme.line),
                      ),
                      onPressed: () =>
                          ctrl.revealFinderPath(snap!.backupsDirPath),
                      child: const Text(
                        '打开备份目录',
                        style: TextStyle(fontSize: 11.5),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              if (backups.isEmpty)
                Text(
                  '当前暂无备份文件记录；当你点击「一键关闭全部本机遥测」修改本地配置时将自动生成。',
                  style: TextStyle(color: theme.soft, fontSize: 11.5),
                )
              else
                for (final b in backups)
                  Container(
                    margin: const EdgeInsets.only(bottom: 7),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 11,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: theme.background.withValues(alpha: 0.5),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: theme.line),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                b.fileName,
                                style: TextStyle(
                                  color: theme.ink,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              if (b.sha256 != null && b.sha256!.length >= 16)
                                Text(
                                  'SHA-256: ${b.sha256!.substring(0, 16)}…',
                                  style: TextStyle(
                                    color: theme.muted,
                                    fontSize: 10,
                                  ),
                                ),
                            ],
                          ),
                        ),
                        if (Platform.isMacOS)
                          TextButton(
                            onPressed: () => ctrl.revealFinderPath(b.path),
                            child: Text(
                              'Finder 查看',
                              style: TextStyle(
                                color: theme.glow,
                                fontSize: 11,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        MorewaterPanel(
          deep: true,
          padding: const EdgeInsets.all(15),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '常用终端与排障快捷复制',
                style: TextStyle(
                  color: theme.ink,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 10,
                runSpacing: 8,
                children: [
                  OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: theme.ink,
                      side: BorderSide(color: theme.line),
                    ),
                    onPressed: ctrl.copyShellProxyEnv,
                    child: const Text(
                      '复制单次终端专口代理命令',
                      style: TextStyle(fontSize: 11.5),
                    ),
                  ),
                  OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: theme.ink,
                      side: BorderSide(color: theme.line),
                    ),
                    onPressed: ctrl.copySafeZshrcSnippet,
                    child: const Text(
                      '复制 ~/.zshrc 防覆盖写法',
                      style: TextStyle(fontSize: 11.5),
                    ),
                  ),
                  OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: theme.ink,
                      side: BorderSide(color: theme.line),
                    ),
                    onPressed: ctrl.copyRedactedAuditReport,
                    child: const Text(
                      '复制 12 项脱敏体检报告',
                      style: TextStyle(fontSize: 11.5),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _subTabPill(MorewaterTheme theme, int idx, String label) {
    final active = _subPane == idx;
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: () => setState(() => _subPane = idx),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: active ? theme.glow : theme.background.withValues(alpha: 0.5),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: active ? theme.glow : theme.line),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: active ? const Color(0xFF041017) : theme.soft,
            fontSize: 11.5,
            fontWeight: active ? FontWeight.w700 : FontWeight.w500,
          ),
        ),
      ),
    );
  }

  Widget _filterChip({
    required MorewaterTheme theme,
    required String label,
    required bool active,
    required VoidCallback onTap,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(999),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
        decoration: BoxDecoration(
          color: active
              ? theme.glow.withValues(alpha: 0.16)
              : theme.background.withValues(alpha: 0.45),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: active ? theme.glow : theme.line),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: active ? theme.glow : theme.muted,
            fontSize: 10.5,
            fontWeight: active ? FontWeight.w700 : FontWeight.w500,
          ),
        ),
      ),
    );
  }
}

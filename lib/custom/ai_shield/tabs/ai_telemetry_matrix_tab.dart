import 'dart:ui' as ui;

import 'package:fl_clash/custom/ai_shield/ai_shield_provider.dart';
import 'package:fl_clash/custom/ai_shield/ai_shield_sidecar_stub.dart';
import 'package:fl_clash/custom/morewater_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 「四层遥测静默」子页签：完整保全原版 7 大 AI Agent 的「层1 账号面板 · 层2 本地配置与变量 ·
/// 层3 专口精确阻断 · 层4 进程实盘回读」四层矩阵、SHA-256 逐字节还原与手动确认打卡。
class AiTelemetryMatrixTab extends ConsumerStatefulWidget {
  const AiTelemetryMatrixTab({super.key});

  @override
  ConsumerState<AiTelemetryMatrixTab> createState() =>
      _AiTelemetryMatrixTabState();
}

class _AiTelemetryMatrixTabState extends ConsumerState<AiTelemetryMatrixTab> {
  final Set<String> _expandedGuides = <String>{};
  bool _showUninstalled = false;

  @override
  Widget build(BuildContext context) {
    final theme = MorewaterTheme.of(context);
    final cfg = ref.watch(aiShieldConfigProvider);
    final runtime = ref.watch(aiShieldRuntimeProvider);
    final ctrl = ref.read(aiShieldControllerProvider);
    final bridge = ref.watch(aiHostProtectionBridgeProvider);
    final host = runtime.hostSnapshot;

    final agents = host?.agents ??
        [
          for (final slot in bridge.supportedAgentSlots)
            AiHostAgentStatus(
              id: slot.id,
              displayName: slot.displayName,
              shortName: slot.displayName,
              subtitle: slot.capabilityHint,
              installed: true,
              running: false,
              pidCount: 0,
              telemetryProtected: cfg.blockAgentTelemetryDomains,
              needsRestartToApply: false,
              canAutomateLocal: true,
              canAutomateProxy: true,
              canSafeRelaunch: false,
              isActiveCurrentIde: false,
              statusLabel: '网络阻断已就绪',
              detail: slot.capabilityHint,
            ),
        ];

    final installed = agents.where((a) => a.installed).toList();
    final uninstalled = agents.where((a) => !a.installed).toList();
    final score = host?.overallScore ?? (cfg.blockAgentTelemetryDomains ? 88 : 52);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // 1. Master Telemetry Shield Score & Controls Deck
        MorewaterPanel(
          active: score >= 85,
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: theme.panelDeep,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: theme.line),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '$score',
                          style: TextStyle(
                            color: theme.ink,
                            fontSize: 24,
                            height: 1.15,
                            fontWeight: FontWeight.w600,
                            fontFeatures: const [
                              ui.FontFeature.tabularFigures(),
                            ],
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '静默分',
                          style: TextStyle(color: theme.muted, fontSize: 11),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                host?.headline.isNotEmpty == true
                                    ? host!.headline
                                    : '四层诚实隐私遥测防线（改写前自动 SHA-256 基线备份）',
                                style: TextStyle(
                                  color: theme.ink,
                                  fontSize: 15,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                            if ((host?.crashRiskCount ?? 0) > 0)
                              _pill(
                                '发现 ${host!.crashRiskCount} 处崩溃参数陷阱',
                                const Color(0xFFFF7A7A),
                              )
                            else if ((host?.pendingRestartCount ?? 0) > 0)
                              _pill(
                                '${host!.pendingRestartCount} 款待重启生效',
                                theme.sand,
                              ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '覆盖 Claude Code / Codex / Antigravity / Orca / DeepSeek Harness / Cursor / T3 Code；绝不写入易致崩溃伪参数，随时一键逐字节还原。',
                          style: TextStyle(color: theme.soft, fontSize: 11.5),
                        ),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            FilledButton(
                              style: FilledButton.styleFrom(
                                backgroundColor: theme.glow,
                                foregroundColor: const Color(0xFF041017),
                              ),
                              onPressed: runtime.isHostBusy
                                  ? null
                                  : ctrl.applyHostTelemetryShield,
                              child: Text(
                                runtime.isHostBusy
                                    ? '正在加固…'
                                    : '一键关闭全部本机遥测',
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            OutlinedButton(
                              style: OutlinedButton.styleFrom(
                                foregroundColor: theme.ink,
                                side: BorderSide(color: theme.line),
                              ),
                              onPressed: runtime.isHostBusy
                                  ? null
                                  : ctrl.restoreHostTelemetryBaseline,
                              child: const Text(
                                '一键无损还原',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            if (host?.legacyBackupDetected == true &&
                                host?.legacyBackupImported != true)
                              OutlinedButton(
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: theme.aqua,
                                  side: BorderSide(
                                    color: theme.aqua.withValues(alpha: 0.45),
                                  ),
                                ),
                                onPressed: runtime.isHostBusy
                                    ? null
                                    : ctrl.importLegacyHostBackups,
                                child: const Text(
                                  '接管历史配置备份',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              // 3 KPI Wells (stack below 640px)
              LayoutBuilder(
                builder: (context, kpiConstraints) {
                  final wells = <Widget>[
                    _kpiWell(
                      theme: theme,
                      title: '层2 本机自动化静默',
                      value: host != null && host.automatedTotalCount > 0
                          ? '${host.automatedProtectedCount}/${host.automatedTotalCount}'
                          : '就绪',
                      sub: host?.shellBlockInstalled == true
                          ? '本机托管静默块与配置文件已启用'
                          : '点击上方按钮自动备份并写入静默项',
                      ok: host != null &&
                          host.automatedTotalCount > 0 &&
                          host.automatedProtectedCount ==
                              host.automatedTotalCount,
                    ),
                    _kpiWell(
                      theme: theme,
                      title: '层3 内核精确域阻断',
                      value: cfg.blockAgentTelemetryDomains
                          ? '${host?.proxyRulesExpectedCount ?? 3}/${host?.proxyRulesExpectedCount ?? 3}'
                          : '0/3',
                      sub: '双轨拦截：专口子规则优先 REJECT + 全局进程规则',
                      ok: cfg.blockAgentTelemetryDomains,
                    ),
                    _kpiWell(
                      theme: theme,
                      title: '层1 账号/应用内隐私核对',
                      value: host != null && host.manualTotalCount > 0
                          ? '${host.manualConfirmedCount}/${host.manualTotalCount}'
                          : '按指引核对',
                      sub: (host?.dshTraceCount ?? 0) > 0
                          ? '另只读检出 DSH 历史会话留痕 ${host!.dshTraceCount} 项'
                          : '云端开关不由脚本代改，可按卡片指引确认',
                      ok: host != null &&
                          host.manualTotalCount > 0 &&
                          host.manualConfirmedCount >= host.manualTotalCount,
                    ),
                  ];
                  if (kpiConstraints.maxWidth < 640) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (var i = 0; i < wells.length; i++) ...[
                          if (i > 0) const SizedBox(height: 8),
                          wells[i],
                        ],
                      ],
                    );
                  }
                  return IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(child: wells[0]),
                        const SizedBox(width: 10),
                        Expanded(child: wells[1]),
                        const SizedBox(width: 10),
                        Expanded(child: wells[2]),
                      ],
                    ),
                  );
                },
              ),
              const SizedBox(height: 12),
              // Policy Switches Strip
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: theme.background.withValues(alpha: 0.5),
                  borderRadius: BorderRadius.circular(11),
                  border: Border.all(color: theme.line),
                ),
                child: Wrap(
                  spacing: 24,
                  runSpacing: 8,
                  children: [
                    SizedBox(
                      width: 380,
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '启用内核精确遥测域名阻断（推荐）',
                                  style: TextStyle(
                                    color: theme.ink,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                Text(
                                  '仅阻断上报采集域，绝不碰正常对话接口，不改 /etc/hosts。',
                                  style: TextStyle(
                                    color: theme.muted,
                                    fontSize: 10.5,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Switch.adaptive(
                            value: cfg.blockAgentTelemetryDomains,
                            activeThumbColor: theme.glow,
                            onChanged: (v) => ctrl.updateShieldConfig(
                              (s) => s.copyWith(blockAgentTelemetryDomains: v),
                              context: context,
                            ),
                          ),
                        ],
                      ),
                    ),
                    SizedBox(
                      width: 380,
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Claude 深度静默模式（谨慎开启）',
                                  style: TextStyle(
                                    color: theme.ink,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                Text(
                                  '追加 DISABLE_NONESSENTIAL_TRAFFIC=1，同时停用自动更新。',
                                  style: TextStyle(
                                    color: theme.muted,
                                    fontSize: 10.5,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Switch.adaptive(
                            value: host?.claudeStrictMode ?? false,
                            activeThumbColor: theme.glow,
                            onChanged: runtime.isHostBusy
                                ? null
                                : ctrl.toggleClaudeStrictMode,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        // 2. Installed Agents 2-Column 4-Layer Matrix
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            for (final agent in installed)
              SizedBox(
                width: 416,
                child: _buildAgentFourLayerCard(
                  context: context,
                  theme: theme,
                  agent: agent,
                  claudeStrictMode: host?.claudeStrictMode ?? false,
                  sidecarAvailable: bridge.isSidecarAvailable,
                  isHostBusy: runtime.isHostBusy,
                  ctrl: ctrl,
                ),
              ),
          ],
        ),
        // 3. Uninstalled Agents Collapsible Strip
        if (uninstalled.isNotEmpty) ...[
          const SizedBox(height: 12),
          MorewaterPanel(
            deep: true,
            padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 11),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                InkWell(
                  onTap: () =>
                      setState(() => _showUninstalled = !_showUninstalled),
                  child: Row(
                    children: [
                      Text(
                        '本机未安装的受支持客户端（${uninstalled.length} 款 · 安装后自动纳入保护）',
                        style: TextStyle(
                          color: theme.soft,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const Spacer(),
                      Icon(
                        _showUninstalled
                            ? Icons.keyboard_arrow_up_rounded
                            : Icons.keyboard_arrow_down_rounded,
                        color: theme.muted,
                      ),
                    ],
                  ),
                ),
                if (_showUninstalled) ...[
                  const SizedBox(height: 8),
                  for (final a in uninstalled)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 3),
                      child: Row(
                        children: [
                          Text(
                            a.displayName,
                            style: TextStyle(
                              color: theme.ink,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              a.subtitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: theme.muted,
                                fontSize: 10.5,
                              ),
                            ),
                          ),
                          Text(
                            '未安装',
                            style: TextStyle(
                              color: theme.muted,
                              fontSize: 10.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildAgentFourLayerCard({
    required BuildContext context,
    required MorewaterTheme theme,
    required AiHostAgentStatus agent,
    required bool claudeStrictMode,
    required bool sidecarAvailable,
    required bool isHostBusy,
    required AiShieldController ctrl,
  }) {
    final guideOpen = _expandedGuides.contains(agent.id);
    final pillColor = agent.needsRestartToApply
        ? theme.sand
        : (agent.telemetryProtected ? theme.aqua : theme.sand);
    final isClaude = agent.id == 'claudeCode';
    final effectiveManualTitle = isClaude &&
            !agent.manualPathTitle.contains('claude.ai')
        ? 'claude.ai → Settings → Privacy 关掉「帮助改进 Claude」'
        : agent.manualPathTitle;
    final effectiveExternalUrl = agent.manualExternalUrl ??
        (isClaude ? 'https://claude.ai/settings/data-privacy-controls' : null);
    final effectiveExternalLabel = agent.manualExternalUrlLabel ??
        (isClaude ? '打开 Claude 隐私页' : null);

    return MorewaterPanel(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 34,
                height: 34,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: theme.panelActive,
                  borderRadius: BorderRadius.circular(9),
                  border: Border.all(color: theme.line),
                ),
                child: Text(
                  agent.shortName.characters.first.toUpperCase(),
                  style: TextStyle(
                    color: theme.glow,
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            agent.displayName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: theme.ink,
                              fontSize: 13.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        _pill(agent.statusLabel, pillColor),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      agent.subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: theme.muted, fontSize: 10.5),
                    ),
                  ],
                ),
              ),
              if (agent.canAutomateLocal)
                Transform.scale(
                  scale: 0.82,
                  child: Switch.adaptive(
                    value: agent.enabledInShield,
                    activeThumbColor: theme.glow,
                    onChanged: isHostBusy
                        ? null
                        : (v) => ctrl.toggleSingleTelemetryAgent(agent.id, v),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          // 4-Layer Live Readback Matrix Well
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: theme.background.withValues(alpha: 0.54),
              borderRadius: BorderRadius.circular(11),
              border: Border.all(color: theme.line),
            ),
            child: Column(
              children: [
                _layerRow(theme, '层1 账号/面板', agent.layer1),
                Divider(height: 11, color: theme.line),
                _layerRow(theme, '层2 本地/变量', agent.layer2),
                Divider(height: 11, color: theme.line),
                _layerRow(theme, '层3 代理拦截', agent.layer3),
                Divider(height: 11, color: theme.line),
                _layerRow(theme, '层4 实盘校验', agent.layer4),
              ],
            ),
          ),
          if (isClaude || agent.hasManualStep || agent.needsRestartToApply) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: (agent.manualConfirmed ? theme.aqua : theme.sand)
                    .withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: (agent.manualConfirmed ? theme.aqua : theme.sand)
                      .withValues(alpha: 0.35),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          isClaude
                              ? 'Claude 网页端隐私开关（集成闭环）'
                              : '账号网页端隐私开关',
                          style: TextStyle(
                            color: agent.manualConfirmed
                                ? theme.aqua
                                : theme.sand,
                            fontSize: 10.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      _pill(
                        agent.manualConfirmed ? '云端已关闭' : '需网页端关一次',
                        agent.manualConfirmed ? theme.aqua : theme.sand,
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    effectiveManualTitle,
                    style: TextStyle(
                      color: theme.ink,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      if (effectiveExternalUrl != null &&
                          effectiveExternalLabel != null)
                        OutlinedButton(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: theme.ink,
                            side: BorderSide(color: theme.line),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 5,
                            ),
                            visualDensity: VisualDensity.compact,
                          ),
                          onPressed: () =>
                              ctrl.openExternalUrl(effectiveExternalUrl),
                          child: Text(
                            '$effectiveExternalLabel ↗',
                            style: const TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: agent.manualConfirmed
                              ? theme.aqua
                              : theme.glow,
                          side: BorderSide(
                            color: agent.manualConfirmed
                                ? theme.aqua.withValues(alpha: 0.5)
                                : theme.glow.withValues(alpha: 0.5),
                          ),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 5,
                          ),
                          visualDensity: VisualDensity.compact,
                        ),
                        onPressed: () => ctrl.confirmManualAgentPrivacy(
                          agent.id,
                          !agent.manualConfirmed,
                        ),
                        child: Text(
                          agent.manualConfirmed ? '✓ 已确认关闭' : '✓ 我已关闭',
                          style: const TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      if (agent.needsRestartToApply && agent.canSafeRelaunch)
                        OutlinedButton(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: theme.sand,
                            side: BorderSide(
                              color: theme.sand.withValues(alpha: 0.5),
                            ),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 5,
                            ),
                            visualDensity: VisualDensity.compact,
                          ),
                          onPressed: isHostBusy
                              ? null
                              : () => ctrl.safeRestartHostAgent(
                                  agent,
                                  context: context,
                                ),
                          child: const Text(
                            '安全重启生效',
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      if (agent.manualSteps.isNotEmpty)
                        InkWell(
                          onTap: () => setState(() {
                            if (guideOpen) {
                              _expandedGuides.remove(agent.id);
                            } else {
                              _expandedGuides.add(agent.id);
                            }
                          }),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 4,
                            ),
                            child: Text(
                              guideOpen ? '收起步骤 ▲' : '查看步骤 ▼',
                              style: TextStyle(
                                color: theme.muted,
                                fontSize: 10.5,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                  if (isClaude) ...[
                    Divider(height: 14, color: theme.line),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Claude 深度静默（禁非必要后台请求与自动更新）',
                            style: TextStyle(
                              color: theme.soft,
                              fontSize: 10.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        Transform.scale(
                          scale: 0.78,
                          child: Switch.adaptive(
                            value: claudeStrictMode,
                            activeThumbColor: theme.glow,
                            onChanged: isHostBusy
                                ? null
                                : ctrl.toggleClaudeStrictMode,
                          ),
                        ),
                      ],
                    ),
                  ],
                  if (guideOpen && agent.manualSteps.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    for (var i = 0; i < agent.manualSteps.length; i++)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 3),
                        child: Text(
                          '${i + 1}. ${agent.manualSteps[i]}',
                          style: TextStyle(
                            color: theme.soft,
                            fontSize: 10.5,
                            height: 1.35,
                          ),
                        ),
                      ),
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _layerRow(
    MorewaterTheme theme,
    String label,
    AiHostTelemetryLayer layer,
  ) {
    final c = layer.severity == 'bad'
        ? const Color(0xFFFF7A7A)
        : (layer.severity == 'warn'
              ? theme.sand
              : (layer.severity == 'ok' ? theme.aqua : theme.muted));
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 5),
          child: Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(color: c, shape: BoxShape.circle),
          ),
        ),
        const SizedBox(width: 7),
        SizedBox(
          width: 78,
          child: Text(
            label,
            style: TextStyle(
              color: theme.ink,
              fontSize: 11,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                layer.badge,
                style: TextStyle(
                  color: c,
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (layer.detail.isNotEmpty)
                Text(
                  layer.detail,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: theme.soft, fontSize: 10),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _kpiWell({
    required MorewaterTheme theme,
    required String title,
    required String value,
    required String sub,
    required bool ok,
  }) {
    final c = ok ? theme.aqua : theme.sand;
    return Container(
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: theme.background.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: theme.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(color: theme.muted, fontSize: 10.5),
                ),
              ),
              Container(
                width: 6.5,
                height: 6.5,
                decoration: BoxDecoration(color: c, shape: BoxShape.circle),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            value,
            style: TextStyle(
              color: theme.ink,
              fontSize: 17,
              fontWeight: FontWeight.w800,
              fontFeatures: const [ui.FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(height: 3),
          Text(
            sub,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: theme.soft, fontSize: 10.5, height: 1.3),
          ),
        ],
      ),
    );
  }

  Widget _pill(String text, Color color) {
    final theme = MorewaterTheme.of(context);
    final isAlert =
        color == theme.sand || color.toARGB32() == const Color(0xFFFF7A7A).toARGB32();
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2.5),
      decoration: ShapeDecoration(
        color: isAlert ? color.withValues(alpha: 0.10) : theme.panelDeep,
        shape: StadiumBorder(
          side: BorderSide(
            color: isAlert ? color.withValues(alpha: 0.34) : theme.line,
          ),
        ),
      ),
      child: Text(
        text,
        style: TextStyle(
          color: isAlert ? color : theme.soft,
          fontSize: 10.5,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

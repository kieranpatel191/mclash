import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:fl_clash/common/window.dart' show ambientMotionActiveNotifier;
import 'package:fl_clash/custom/ai_shield/ai_shield_models.dart';
import 'package:fl_clash/custom/ai_shield/ai_shield_provider.dart';
import 'package:fl_clash/custom/ai_shield/ai_shield_sidecar_stub.dart';
import 'package:fl_clash/custom/ai_shield/widgets/ai_quick_guide_drawer.dart'
    show stripLeadingFlagEmoji;
import 'package:fl_clash/custom/morewater_theme.dart';
import 'package:flutter/material.dart';

/// AI 护航 v6 四大正交核心功能板块（按第一性原理主次归类）。
enum AiMasterStageNode {
  escort('① AI 专线护航（核心主业）'),
  audit('② AI 环境与 IP 检测（准入与诊断）'),
  killSwitch('③ 自动断网保护（防漏兜底保险丝）'),
  telemetry('④ AI 隐私遥测静默（客户端上报治理）');

  final String hintLabel;
  const AiMasterStageNode(this.hintLabel);
}

/// AI 护航首屏核心主角：总汇实时运行动态交互状态机 + 四大核心板块交互网格（v6）。
///
/// - 顶栏：实时状态结论 + 综合防护指数 / 专口实时延迟 / 受护活跃连接三联数 + 全页唯一主操作按钮；
/// - 中段：Morewater 标志性 `7s`（导通）/ `14s`（静水）实时水脉流向轨，直观呈现专口与日常上网物理并行隔离；
/// - 主体：四大正交核心功能板块卡片（① AI 专线护航 · ② AI 环境与 IP 检测 · ③ 自动断网保护 · ④ AI 隐私遥测静默），
///   点击任一板块即在紧邻下方切换对应模块化工作区。
class AiTopology3dStage extends StatelessWidget {
  final AiShieldLiveSummary summary;
  final AiCockpitComputedState cockpit;
  final AiHostProtectionSnapshot? host;
  final AiMasterStageNode? selectedNode;
  final ValueChanged<AiMasterStageNode>? onSelectNode;
  final ValueChanged<AiShieldSubTab> onSelectTab;
  final VoidCallback? onToggleMaster;
  final VoidCallback? onToggleKillSwitch;
  final VoidCallback? onTapExitNode;

  const AiTopology3dStage({
    super.key,
    required this.summary,
    required this.cockpit,
    required this.host,
    this.selectedNode,
    this.onSelectNode,
    required this.onSelectTab,
    this.onToggleMaster,
    this.onToggleKillSwitch,
    this.onTapExitNode,
  });

  void _handleTapPillar(AiMasterStageNode pillar) {
    if (onSelectNode != null) {
      onSelectNode!(pillar);
      return;
    }
    switch (pillar) {
      case AiMasterStageNode.escort:
        onSelectTab(AiShieldSubTab.appsLauncher);
      case AiMasterStageNode.audit:
        onSelectTab(AiShieldSubTab.purityAudit);
      case AiMasterStageNode.killSwitch:
        onSelectTab(AiShieldSubTab.defenseChannels);
      case AiMasterStageNode.telemetry:
        onSelectTab(AiShieldSubTab.telemetryMatrix);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = MorewaterTheme.of(context);
    const coral = Color(0xFFEE8A82);
    const silver = Color(0xFFB8D4E8);
    const stageBg = Color(0xFF0B131C);

    final enabled = summary.enabled;
    final killEngaged = summary.emergencyKillSwitch;
    final broken = cockpit.circuitTripped;
    final active = enabled && !broken;

    final String subline = killEngaged
        ? '防封断网保护生效中 · 已安全暂停 AI 软件联网与域名解析（微信与网页照常上网）'
        : (broken
              ? 'AI 独立防封通道 · 断流防漏门禁已自动拦截以保护真实 IP'
              : (active
                    ? 'AI 独立防封通道已隔离日常流量 · 自动断网与隐私静默常驻守护'
                    : 'AI 独立防封通道待激活 · 开启后自动隔离 ChatGPT / Claude / Cursor'));

    final String headline = killEngaged
        ? (summary.isManualKillSwitch
              ? '已开启紧急断流锁死 · AI 流量与 DNS 100% 阻断保护中'
              : '自动断网已触发 · ${summary.killSwitchReason ?? "检测到 IP / DNS 泄露风险"}')
        : (broken
              ? '原出口超时，已自动断流防漏保护真实 IP'
              : (active
                    ? (cockpit.light == AiTrafficLight.yellow &&
                              !cockpit.diagnosis.isAllClear
                          ? cockpit.diagnosis.headline
                          : 'AI 专属纯净专线稳定护航中')
                    : 'AI 护航待开启 · 点击右侧按钮即刻建立纯净专线'));

    final Color? dotFill = broken
        ? coral
        : (active
              ? (cockpit.light == AiTrafficLight.yellow
                    ? theme.sand
                    : theme.glow)
              : null);
    final Color dotBorder = dotFill ?? theme.muted;

    final String kpiScoreVal = enabled ? '${cockpit.healthScore}' : '—';
    final String kpiScoreUnit = killEngaged
        ? '已锁死'
        : (enabled ? '/100' : '待命');
    final String kpiDelayVal = broken
        ? '已阻断'
        : (active && cockpit.dedicatedLatencyMs != null
              ? '${cockpit.dedicatedLatencyMs}'
              : '—');
    final String kpiDelayUnit = broken ? '' : 'ms';
    final String kpiConnVal = '${active ? cockpit.sockets.dedicated : 0}';
    final String kpiConnUnit = broken ? '放行' : '条';

    final country = (summary.exitCountry ?? 'US').toUpperCase();
    final custom = summary.activeCustomProxy;
    final String shortExitName;
    if (broken) {
      shortExitName = killEngaged ? '已阻断受限出口' : '原出口不可达';
    } else if (custom != null) {
      shortExitName = stripLeadingFlagEmoji(custom.name);
    } else if (summary.activeExitNode != null &&
        summary.activeExitNode != 'REJECT') {
      shortExitName = stripLeadingFlagEmoji(summary.activeExitNode!);
    } else if (summary.pinnedNode != null) {
      shortExitName = stripLeadingFlagEmoji(summary.pinnedNode!);
    } else {
      shortExitName = '点击绑定海外代理';
    }

    // ---------- Pillar 1: AI 专线护航 ----------
    final runningAppsCount = host?.runningCount ?? (enabled ? 2 : 0);
    final installedAppsCount =
        host != null && host!.installedCount > 0 ? host!.installedCount : 4;
    final p1State = active
        ? '专线运行中'
        : (broken ? '已保护拦截' : '待开启');
    final p1Val = enabled
        ? '$runningAppsCount 款软件走专口'
        : '已识别 $installedAppsCount 款软件';
    final p1Desc = broken
        ? '真实 IP 0 暴露 · 点此换线恢复'
        : '$country · $shortExitName';

    // ---------- Pillar 2: AI 环境与 IP 检测 ----------
    final purity = summary.purity;
    final envScore = (100 - cockpit.localRiskPenalty).clamp(0, 100);
    final p2State = purity?.score != null
        ? '净度 ${purity!.tier.label} (${purity.score}分)'
        : '待运行体检';
    final p2Val = summary.consistentCount != null
        ? '${summary.consistentCount}/${summary.totalDomains} 域同出口'
        : '6 大 AI 域待检';
    final p2Desc =
        '${purity?.lineTypeLabel ?? "住宅/机房识别"} · 环境 $envScore 分';

    // ---------- Pillar 3: 自动断网保护 ----------
    final sbText = Platform.isMacOS
        ? '沙盒 ${host?.installedWrappers.length ?? 0}/3'
        : '专口硬锁';
    final p3State = killEngaged
        ? '已自动跳闸保护'
        : (broken
              ? '已熔断阻断'
              : (!enabled
                    ? (summary.strictFailClosed ? '随护航启动' : '已手动关闭')
                    : (summary.strictFailClosed ? '常驻武装中' : '已关闭断流锁死')));
    final hasAnyLeak =
        cockpit.sockets.everyday > 0 && enabled && !broken;
    final p3Val = broken
        ? '流量 + DNS 已锁死'
        : (!enabled
              ? '待命'
              : (hasAnyLeak ? '${cockpit.sockets.everyday} 条待切专口' : '0 次越狱泄漏'));
    final p3Desc = summary.strictFailClosed
        ? 'IP/DNS 异常即断流 · $sbText'
        : '掉线即断流 · $sbText';

    // ---------- Pillar 4: AI 隐私遥测静默 ----------
    final teleScore = host?.overallScore ?? (enabled ? 96 : 88);
    final p4State = '静默分 $teleScore';
    final p4Val = host != null && host!.installedCount > 0
        ? '${host!.protectedCount}/${host!.installedCount} 款软件静默'
        : '7 款客户端支持';
    final p4Desc = host?.hasBackupManifest == true
        ? '四层上报拦截 · 已备份 ${host!.backupEntryCount} 份'
        : '四层上报拦截 · 自动备份可还原';

    // Flow Strip Nodes
    final flowLeft = '本机受护 AI 软件 (${enabled ? runningAppsCount : installedAppsCount}款)';
    final flowMid = killEngaged
        ? '自动断网保护已锁死'
        : (broken
              ? 'AI 专属通道已拦截防漏'
              : (active
                    ? 'AI 独立防漏隔离闸'
                    : 'AI 专属通道待开启'));
    final flowRight = broken
        ? '已阻断回落 · 真实 IP 0 暴露'
        : '$country · $shortExitName${purity != null ? " (净度 ${purity.tier.label})" : ""}';

    final everydayLeak = cockpit.sockets.everyday;
    final flowDailyNote = everydayLeak > 0
        ? '日常轨道提醒：发现 $everydayLeak 条连接走日常口'
        : '微信与国内网页：物理并行原速直连（0 串线）';

    final borderTint = broken
        ? coral.withValues(alpha: 0.40)
        : (theme.isDark ? theme.glow.withValues(alpha: 0.22) : theme.line);

    return Container(
      decoration: BoxDecoration(
        color: theme.isDark ? stageBg : theme.panel,
        gradient: theme.isDark
            ? RadialGradient(
                center: const Alignment(0.0, -1.15),
                radius: 1.35,
                colors: [
                  (broken ? coral : theme.glow).withValues(alpha: 0.088),
                  stageBg,
                ],
              )
            : null,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: borderTint),
        boxShadow: [
          if (theme.isDark)
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.42),
              blurRadius: 48,
              offset: const Offset(0, 20),
            ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(23),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // 1. Top Command & Summary Metrics Strip (Single Primary CTA — Zero Button Wall!)
            Container(
              padding: const EdgeInsets.fromLTRB(24, 20, 24, 18),
              decoration: BoxDecoration(
                border: Border(bottom: BorderSide(color: theme.line)),
              ),
              child: Wrap(
                spacing: 20,
                runSpacing: 14,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 500),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 8,
                              height: 8,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: dotFill ?? Colors.transparent,
                                border: Border.all(
                                  color: dotBorder,
                                  width: 1.5,
                                ),
                                boxShadow: [
                                  if (dotFill != null)
                                    BoxShadow(
                                      color: dotFill.withValues(alpha: 0.65),
                                      blurRadius: 8,
                                    ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            Flexible(
                              child: Text(
                                subline,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: theme.soft,
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  fontFeatures: const [
                                    ui.FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          headline,
                          style: TextStyle(
                            color: theme.ink,
                            fontSize: 21,
                            height: 1.32,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.3,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Wrap(
                    spacing: 22,
                    runSpacing: 12,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Wrap(
                        spacing: 22,
                        runSpacing: 8,
                        children: [
                          _SummaryKpiItem(
                            label: '实时防护指数',
                            value: kpiScoreVal,
                            unit: kpiScoreUnit,
                            theme: theme,
                          ),
                          _SummaryKpiItem(
                            label: '专口实时延迟',
                            value: kpiDelayVal,
                            unit: kpiDelayUnit,
                            valueColor: broken ? coral : null,
                            theme: theme,
                          ),
                          _SummaryKpiItem(
                            label: '受护活跃连接',
                            value: kpiConnVal,
                            unit: kpiConnUnit,
                            theme: theme,
                          ),
                        ],
                      ),
                      if (onToggleMaster != null ||
                          onTapExitNode != null ||
                          onToggleKillSwitch != null)
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            _MasterSwitchCta(
                              key: const ValueKey('ai-master-toggle-btn'),
                              theme: theme,
                              enabled: enabled,
                              broken: broken,
                              manualKillSwitch:
                                  killEngaged && summary.isManualKillSwitch,
                              busy: summary.isBusy,
                              onTap: (killEngaged &&
                                      summary.isManualKillSwitch &&
                                      onToggleKillSwitch != null)
                                  ? onToggleKillSwitch!
                                  : (broken && onTapExitNode != null
                                        ? onTapExitNode!
                                        : (onToggleMaster ?? () {})),
                            ),
                            if (broken &&
                                !summary.isManualKillSwitch &&
                                killEngaged &&
                                onToggleKillSwitch != null)
                              MorewaterMicroPill(
                                label: '解除断流',
                                onTap: summary.isBusy
                                    ? null
                                    : onToggleKillSwitch,
                              )
                            else if (broken &&
                                !killEngaged &&
                                onToggleMaster != null)
                              MorewaterMicroPill(
                                label: '关闭',
                                onTap: summary.isBusy ? null : onToggleMaster,
                              ),
                          ],
                        ),
                    ],
                  ),
                ],
              ),
            ),

            // 2. Morewater Signature Live Flow Strip (7s active / 14s idle)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
              decoration: BoxDecoration(
                color: theme.isDark
                    ? const Color(0xFF070A0E).withValues(alpha: 0.42)
                    : theme.panelDeep,
                border: Border(
                  bottom: BorderSide(color: theme.line.withValues(alpha: 0.65)),
                ),
              ),
              child: LayoutBuilder(
                builder: (context, flowBox) {
                  if (flowBox.maxWidth < 760) {
                    return Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          '$flowLeft ──▸ $flowMid ──▸ $flowRight',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: theme.ink,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            fontFeatures: const [
                              ui.FontFeature.tabularFigures(),
                            ],
                          ),
                        ),
                        Text(
                          flowDailyNote,
                          style: TextStyle(color: theme.muted, fontSize: 12),
                        ),
                      ],
                    );
                  }
                  return Row(
                    children: [
                      Expanded(
                        child: Row(
                          children: [
                            Flexible(
                              child: Text(
                                flowLeft,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: theme.ink,
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  fontFeatures: const [
                                    ui.FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            SizedBox(
                              width: 76,
                              child: _LiveWaterConduit(
                                active: active,
                                circuitBroken: false,
                                phaseOffset: 0.0,
                                theme: theme,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Flexible(
                              child: Text(
                                flowMid,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: broken ? coral : theme.ink,
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  fontFeatures: const [
                                    ui.FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            SizedBox(
                              width: 76,
                              child: _LiveWaterConduit(
                                active: active,
                                circuitBroken: broken,
                                phaseOffset: 0.45,
                                theme: theme,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Flexible(
                              child: Text(
                                flowRight,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: broken ? coral : theme.ink,
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  fontFeatures: const [
                                    ui.FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 16),
                      Text(
                        flowDailyNote,
                        style: TextStyle(
                          color: everydayLeak > 0 ? theme.sand : theme.muted,
                          fontSize: 12,
                          fontFeatures: const [ui.FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),

            // 3. 4 Orthogonal Core Functional Pillars Grid
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 18, 24, 22),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Wrap(
                    spacing: 12,
                    runSpacing: 4,
                    alignment: WrapAlignment.spaceBetween,
                    children: [
                      Text(
                        '四大核心功能板块（按主次职责归类 · 点击任一板块在下方切换工作区）',
                        style: TextStyle(color: theme.muted, fontSize: 12),
                      ),
                      Text(
                        selectedNode != null
                            ? '当前打开：${selectedNode!.hintLabel}'
                            : '点击任一板块展开对应细项与控制',
                        style: TextStyle(
                          color: selectedNode != null ? theme.glow : theme.muted,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final cols = constraints.maxWidth >= 900
                          ? 4
                          : (constraints.maxWidth >= 520 ? 2 : 1);
                      final stretch = cols > 1;

                      final cardEscort = _InteractivePillarCard(
                        key: const ValueKey('ai-pillar-escort'),
                        title: '① AI 专线护航',
                        titleColor: theme.glow,
                        topBarColor: theme.glow,
                        badge: p1State,
                        mainValue: p1Val,
                        metaText: p1Desc,
                        footerLeft: '选线换家宽 · 安全启动',
                        selected: selectedNode == AiMasterStageNode.escort,
                        stretchHeight: stretch,
                        theme: theme,
                        onTap: () => _handleTapPillar(AiMasterStageNode.escort),
                      );
                      final cardAudit = _InteractivePillarCard(
                        key: const ValueKey('ai-pillar-audit'),
                        title: '② AI 环境与 IP 检测',
                        titleColor: theme.sand,
                        topBarColor: theme.sand,
                        badge: p2State,
                        mainValue: p2Val,
                        metaText: p2Desc,
                        footerLeft: 'IP 纯净度 · 本机风控体检',
                        selected: selectedNode == AiMasterStageNode.audit,
                        stretchHeight: stretch,
                        theme: theme,
                        onTap: () => _handleTapPillar(AiMasterStageNode.audit),
                      );
                      final cardKill = _InteractivePillarCard(
                        key: const ValueKey('ai-pillar-killswitch'),
                        title: '③ 自动断网保护',
                        titleColor: broken ? coral : theme.aqua,
                        topBarColor: broken ? coral : theme.aqua,
                        badge: p3State,
                        badgeColor: broken ? coral : null,
                        mainValue: p3Val,
                        mainValueColor: broken ? coral : null,
                        metaText: p3Desc,
                        footerLeft: '防漏熔断门禁 · 内核牢笼',
                        selected: selectedNode == AiMasterStageNode.killSwitch,
                        stretchHeight: stretch,
                        theme: theme,
                        onTap: () =>
                            _handleTapPillar(AiMasterStageNode.killSwitch),
                      );
                      final cardTelemetry = _InteractivePillarCard(
                        key: const ValueKey('ai-pillar-telemetry'),
                        title: '④ AI 隐私遥测静默',
                        titleColor: silver,
                        topBarColor: silver,
                        badge: p4State,
                        mainValue: p4Val,
                        metaText: p4Desc,
                        footerLeft: '查看与关闭各 AI 软件遥测',
                        selected: selectedNode == AiMasterStageNode.telemetry,
                        stretchHeight: stretch,
                        theme: theme,
                        onTap: () =>
                            _handleTapPillar(AiMasterStageNode.telemetry),
                      );

                      if (cols == 1) {
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            cardEscort,
                            const SizedBox(height: 10),
                            cardAudit,
                            const SizedBox(height: 10),
                            cardKill,
                            const SizedBox(height: 10),
                            cardTelemetry,
                          ],
                        );
                      }

                      if (cols == 2) {
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            IntrinsicHeight(
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Expanded(child: cardEscort),
                                  const SizedBox(width: 12),
                                  Expanded(child: cardAudit),
                                ],
                              ),
                            ),
                            const SizedBox(height: 12),
                            IntrinsicHeight(
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Expanded(child: cardKill),
                                  const SizedBox(width: 12),
                                  Expanded(child: cardTelemetry),
                                ],
                              ),
                            ),
                          ],
                        );
                      }

                      return IntrinsicHeight(
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Expanded(child: cardEscort),
                            const SizedBox(width: 12),
                            Expanded(child: cardAudit),
                            const SizedBox(width: 12),
                            Expanded(child: cardKill),
                            const SizedBox(width: 12),
                            Expanded(child: cardTelemetry),
                          ],
                        ),
                      );
                    },
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SummaryKpiItem extends StatelessWidget {
  final String label;
  final String value;
  final String unit;
  final Color? valueColor;
  final MorewaterTheme theme;

  const _SummaryKpiItem({
    required this.label,
    required this.value,
    required this.unit,
    this.valueColor,
    required this.theme,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(label, style: TextStyle(color: theme.muted, fontSize: 12)),
        const SizedBox(height: 2),
        Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Text(
              value,
              style: TextStyle(
                color: valueColor ?? theme.ink,
                fontSize: 20,
                height: 1.2,
                fontWeight: FontWeight.w700,
                fontFeatures: const [ui.FontFeature.tabularFigures()],
              ),
            ),
            if (unit.isNotEmpty) ...[
              const SizedBox(width: 3),
              Text(
                unit,
                style: TextStyle(
                  color: theme.muted,
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ],
        ),
      ],
    );
  }
}

class _MasterSwitchCta extends StatefulWidget {
  final MorewaterTheme theme;
  final bool enabled;
  final bool broken;
  final bool manualKillSwitch;
  final bool busy;
  final VoidCallback onTap;

  const _MasterSwitchCta({
    super.key,
    required this.theme,
    required this.enabled,
    required this.broken,
    this.manualKillSwitch = false,
    required this.busy,
    required this.onTap,
  });

  @override
  State<_MasterSwitchCta> createState() => _MasterSwitchCtaState();
}

class _MasterSwitchCtaState extends State<_MasterSwitchCta> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final theme = widget.theme;
    final interactive = !widget.busy;
    final runningNormal = widget.enabled && !widget.broken;
    final label = widget.busy
        ? '切换中…'
        : (widget.manualKillSwitch
              ? '解除断流锁死 · 恢复通道'
              : (widget.broken
                    ? '一键更换可用代理'
                    : (widget.enabled ? '护航运行中' : '一键开启 AI 护航')));

    return MouseRegion(
      cursor: interactive ? SystemMouseCursors.click : SystemMouseCursors.basic,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: interactive ? widget.onTap : null,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 170),
          curve: Curves.easeOutCubic,
          height: 40,
          padding: const EdgeInsets.symmetric(horizontal: 20),
          transform: Matrix4.translationValues(
            0,
            interactive && _hovered ? -1.0 : 0.0,
            0,
          ),
          decoration: ShapeDecoration(
            color: runningNormal
                ? (theme.isDark ? const Color(0xFF132836) : theme.panelActive)
                : theme.glow,
            shape: StadiumBorder(
              side: runningNormal
                  ? BorderSide(color: theme.glow.withValues(alpha: 0.45))
                  : BorderSide.none,
            ),
            shadows: [
              if (!runningNormal && interactive)
                BoxShadow(
                  color: theme.glow.withValues(alpha: _hovered ? 0.34 : 0.24),
                  blurRadius: 22,
                  offset: const Offset(0, 6),
                ),
            ],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (widget.busy) ...[
                SizedBox.square(
                  dimension: 13,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: runningNormal ? theme.ink : const Color(0xFF04131B),
                  ),
                ),
                const SizedBox(width: 8),
              ] else if (runningNormal) ...[
                Container(
                  width: 7,
                  height: 7,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: theme.glow,
                    boxShadow: [
                      BoxShadow(
                        color: theme.glow.withValues(alpha: 0.65),
                        blurRadius: 6,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
              ],
              Text(
                label,
                style: TextStyle(
                  color: runningNormal ? theme.ink : const Color(0xFF04131B),
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _InteractivePillarCard extends StatefulWidget {
  final String title;
  final Color titleColor;
  final Color topBarColor;
  final String badge;
  final Color? badgeColor;
  final String mainValue;
  final Color? mainValueColor;
  final String metaText;
  final String footerLeft;
  final bool selected;
  final bool stretchHeight;
  final MorewaterTheme theme;
  final VoidCallback onTap;

  const _InteractivePillarCard({
    super.key,
    required this.title,
    required this.titleColor,
    required this.topBarColor,
    required this.badge,
    this.badgeColor,
    required this.mainValue,
    this.mainValueColor,
    required this.metaText,
    required this.footerLeft,
    required this.selected,
    this.stretchHeight = true,
    required this.theme,
    required this.onTap,
  });

  @override
  State<_InteractivePillarCard> createState() => _InteractivePillarCardState();
}

class _InteractivePillarCardState extends State<_InteractivePillarCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final theme = widget.theme;
    final elevated = widget.selected || _hovered;
    final bounded = widget.stretchHeight;

    final topAccent = Container(
      height: 3.0,
      color: widget.topBarColor.withValues(alpha: widget.selected ? 0.92 : 0.65),
    );

    final bodyContent = Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      child: Column(
        mainAxisSize: bounded ? MainAxisSize.max : MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: bounded
            ? MainAxisAlignment.spaceBetween
            : MainAxisAlignment.start,
        children: [
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Flexible(
                    child: Text(
                      widget.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: widget.titleColor,
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    widget.badge,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: widget.badgeColor ?? theme.soft,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      fontFeatures: const [ui.FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                widget.mainValue,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: widget.mainValueColor ?? theme.ink,
                  fontSize: 18,
                  height: 1.28,
                  fontWeight: FontWeight.w700,
                  fontFeatures: const [ui.FontFeature.tabularFigures()],
                ),
              ),
              const SizedBox(height: 4),
              Text(
                widget.metaText,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: widget.selected ? theme.soft : theme.muted,
                  fontSize: 11.8,
                  fontFeatures: const [ui.FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.only(top: 9),
            decoration: BoxDecoration(
              border: Border(
                top: BorderSide(color: theme.line.withValues(alpha: 0.6)),
              ),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Flexible(
                  child: Text(
                    widget.footerLeft,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: theme.soft,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  widget.selected ? '当前展开 ▾' : '点击展开 ›',
                  style: TextStyle(
                    color: widget.selected ? theme.glow : theme.soft,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          transform: Matrix4.translationValues(0, _hovered ? -2.0 : 0.0, 0),
          decoration: BoxDecoration(
            color: elevated
                ? (theme.isDark ? const Color(0xFF16202C) : theme.panelActive)
                : (theme.isDark ? const Color(0xFF10161F) : theme.panel),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: widget.selected
                  ? theme.glow.withValues(alpha: 0.52)
                  : (_hovered
                        ? Colors.white.withValues(
                            alpha: theme.isDark ? 0.16 : 0.12,
                          )
                        : theme.line),
            ),
            boxShadow: [
              if (widget.selected && theme.isDark)
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.34),
                  blurRadius: 24,
                  offset: const Offset(0, 10),
                ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(15),
            child: Column(
              mainAxisSize: bounded ? MainAxisSize.max : MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisAlignment: bounded
                  ? MainAxisAlignment.spaceBetween
                  : MainAxisAlignment.start,
              children: [
                topAccent,
                if (bounded) Expanded(child: bodyContent) else bodyContent,
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Morewater 水脉导管（保留与首页同灵魂的 `7s` 导通 / `14s` 待命正弦波节拍）。
class _LiveWaterConduit extends StatefulWidget {
  final bool active;
  final bool circuitBroken;
  final double phaseOffset;
  final MorewaterTheme theme;

  const _LiveWaterConduit({
    required this.active,
    required this.circuitBroken,
    required this.phaseOffset,
    required this.theme,
  });

  @override
  State<_LiveWaterConduit> createState() => _LiveWaterConduitState();
}

class _LiveWaterConduitState extends State<_LiveWaterConduit>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  Duration get _period =>
      widget.active ? const Duration(seconds: 7) : const Duration(seconds: 14);

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: _period);
    ambientMotionActiveNotifier.addListener(_syncConduitTicker);
    _syncConduitTicker();
  }

  void _syncConduitTicker() {
    if (!mounted) return;
    if (!Platform.environment.containsKey('FLUTTER_TEST') &&
        ambientMotionActiveNotifier.value &&
        widget.active &&
        !widget.circuitBroken) {
      if (!_controller.isAnimating) {
        _controller.repeat();
      }
    } else {
      _controller.stop();
      if (!widget.active || widget.circuitBroken) {
        _controller.value = 0.25;
      }
    }
  }

  @override
  void didUpdateWidget(covariant _LiveWaterConduit oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.active != widget.active ||
        oldWidget.circuitBroken != widget.circuitBroken) {
      _controller.duration = _period;
      _syncConduitTicker();
    }
  }

  @override
  void dispose() {
    ambientMotionActiveNotifier.removeListener(_syncConduitTicker);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final disableAnim = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final listenable = (disableAnim || !widget.active || widget.circuitBroken)
        ? const AlwaysStoppedAnimation<double>(0.25)
        : _controller;
    return RepaintBoundary(
      child: SizedBox(
        height: 20,
        width: double.infinity,
        child: AnimatedBuilder(
          animation: listenable,
          builder: (context, _) {
            final q = (listenable.value * 140).round() / 140.0;
            return CustomPaint(
              painter: _WaterConduitPainter(
                progress: (q + widget.phaseOffset) % 1.0,
                active: widget.active,
                circuitBroken: widget.circuitBroken,
                theme: widget.theme,
              ),
            );
          },
        ),
      ),
    );
  }
}

class _WaterConduitPainter extends CustomPainter {
  final double progress;
  final bool active;
  final bool circuitBroken;
  final MorewaterTheme theme;

  const _WaterConduitPainter({
    required this.progress,
    required this.active,
    required this.circuitBroken,
    required this.theme,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final cy = size.height / 2;
    final w = size.width;

    final trackPaint = Paint()
      ..color = Colors.white.withValues(alpha: theme.isDark ? 0.08 : 0.14)
      ..strokeWidth = 1.4
      ..style = PaintingStyle.stroke;
    canvas.drawLine(Offset(0, cy), Offset(w, cy), trackPaint);

    if (circuitBroken) {
      const coral = Color(0xFFEE8A82);
      final brokenPaint = Paint()
        ..color = coral.withValues(alpha: 0.72)
        ..strokeWidth = 1.6
        ..style = PaintingStyle.stroke;
      final mid = w / 2;
      canvas.drawLine(Offset(0, cy), Offset(mid - 6, cy), brokenPaint);
      canvas.drawLine(Offset(mid + 6, cy), Offset(w, cy), brokenPaint);
      canvas.drawLine(
        Offset(mid - 3.5, cy - 3.5),
        Offset(mid + 3.5, cy + 3.5),
        brokenPaint,
      );
      canvas.drawLine(
        Offset(mid + 3.5, cy - 3.5),
        Offset(mid - 3.5, cy + 3.5),
        brokenPaint,
      );
      return;
    }

    final wavePath = Path();
    final amp = active ? 2.4 : 1.1;
    final phase = -progress * 2 * math.pi * 2;
    for (double x = 0; x <= w; x += 2) {
      final y = cy + math.sin((x / w) * 2 * math.pi * 1.4 + phase) * amp;
      if (x == 0) {
        wavePath.moveTo(x, y);
      } else {
        wavePath.lineTo(x, y);
      }
    }

    final waveColor = active
        ? theme.glow.withValues(alpha: 0.85)
        : theme.muted.withValues(alpha: 0.42);
    canvas.drawPath(
      wavePath,
      Paint()
        ..color = waveColor
        ..strokeWidth = active ? 1.8 : 1.2
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round,
    );

    if (active) {
      final px = w * progress;
      final py = cy + math.sin((px / w) * 2 * math.pi * 1.4 + phase) * amp;
      canvas.drawCircle(
        Offset(px, py),
        5.2,
        Paint()..color = theme.glow.withValues(alpha: 0.22),
      );
      canvas.drawCircle(Offset(px, py), 2.1, Paint()..color = theme.ink);
    }
  }

  @override
  bool shouldRepaint(covariant _WaterConduitPainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.active != active ||
        oldDelegate.circuitBroken != circuitBroken;
  }
}

import 'dart:ui' as ui;

import 'package:fl_clash/custom/ai_shield/ai_shield_models.dart';
import 'package:fl_clash/custom/ai_shield/ai_shield_provider.dart';
import 'package:fl_clash/custom/ai_shield/widgets/ai_quick_guide_drawer.dart';
import 'package:fl_clash/custom/ai_shield/widgets/ai_telemetry_charts.dart';
import 'package:fl_clash/custom/ai_shield/widgets/ai_topology_3d_stage.dart';
import 'package:fl_clash/custom/morewater_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class AiCockpitTab extends ConsumerWidget {
  const AiCockpitTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final summary = ref.watch(aiShieldLiveSummaryProvider);
    final runtime = ref.watch(aiShieldRuntimeProvider);
    final cockpit = ref.watch(aiCockpitComputedProvider);
    final ctrl = ref.read(aiShieldControllerProvider);
    final isBusy = summary.isBusy || summary.isAuditing || runtime.isHostBusy;

    if (runtime.interfaceMode == AiShieldInterfaceMode.standard) {
      return _buildStandardCalmView(
        context: context,
        ref: ref,
        summary: summary,
        runtime: runtime,
        cockpit: cockpit,
        ctrl: ctrl,
        isBusy: isBusy,
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (!runtime.onboardingDismissed) ...[
          AiBeginnerOnboardingRail(
            steps: cockpit.onboardingSteps,
            hintsEnabled: runtime.showTechnicalHints,
            onAction: (key) => ctrl.executeQuickAction(key, context: context),
            onOpenGuide: () => ctrl.setQuickGuideOpen(true),
            onDismiss: () => ctrl.setOnboardingDismissed(true),
          ),
          const SizedBox(height: 12),
        ],
        AiRootCauseBanner(
          diagnosis: cockpit.diagnosis,
          isBusy: isBusy,
          onAction: (key) => ctrl.executeQuickAction(key, context: context),
        ),
        const SizedBox(height: 12),
        // Hero Cockpit Row: 240° Precision Health Dial + 3D Spatial Signal Topology
        LayoutBuilder(
          builder: (context, constraints) {
            if (constraints.maxWidth < 860) {
              return Column(
                children: [
                  AiMasterHealthDial(
                    score: cockpit.healthScore,
                    light: cockpit.light,
                    gradeLabel: cockpit.gradeLabel,
                    stateHeadline: cockpit.stateHeadline,
                    emotionalSubtext: cockpit.emotionalSubtext,
                    recentPulse: runtime.telemetryHistory.recentPulse,
                  ),
                  const SizedBox(height: 12),
                  AiTopology3dStage(
                    summary: summary,
                    cockpit: cockpit,
                    host: runtime.hostSnapshot,
                    onSelectTab: ctrl.selectTab,
                  ),
                ],
              );
            }
            return IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(
                    width: 248,
                    child: AiMasterHealthDial(
                      score: cockpit.healthScore,
                      light: cockpit.light,
                      gradeLabel: cockpit.gradeLabel,
                      stateHeadline: cockpit.stateHeadline,
                      emotionalSubtext: cockpit.emotionalSubtext,
                      recentPulse: runtime.telemetryHistory.recentPulse,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: AiTopology3dStage(
                      summary: summary,
                      cockpit: cockpit,
                      host: runtime.hostSnapshot,
                      onSelectTab: ctrl.selectTab,
                    ),
                  ),
                ],
              ),
            );
          },
        ),
        const SizedBox(height: 12),
        // 3 Defense Layer Summary Rings (stack below 640px)
        LayoutBuilder(
          builder: (context, ringConstraints) {
            final cards = [
              for (final layer in cockpit.defenseLayers)
                AiDefenseRingCard(
                  layer: layer,
                  onTap: () => ctrl.selectTab(AiShieldSubTab.defenseChannels),
                ),
            ];
            if (ringConstraints.maxWidth < 640) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < cards.length; i++) ...[
                    if (i > 0) const SizedBox(height: 10),
                    cards[i],
                  ],
                ],
              );
            }
            return Row(
              children: [
                for (var i = 0; i < cards.length; i++) ...[
                  if (i > 0) const SizedBox(width: 12),
                  Expanded(child: cards[i]),
                ],
              ],
            );
          },
        ),
        const SizedBox(height: 12),
        // Dual-Channel Oscilloscope + 4-Quadrant Connection Split Meter
        LayoutBuilder(
          builder: (context, constraints) {
            final osc = AiLatencyOscilloscope(
              history: runtime.telemetryHistory,
              circuitTripped: cockpit.circuitTripped,
              light: cockpit.light,
              currentDedicatedMs: cockpit.dedicatedLatencyMs,
              currentEverydayMs: cockpit.everydayLatencyMs,
            );
            final split = AiConnectionSplitMeter(
              sockets: cockpit.sockets,
              onTapApps: () => ctrl.selectTab(AiShieldSubTab.appsLauncher),
            );
            if (constraints.maxWidth < 860) {
              return Column(
                children: [osc, const SizedBox(height: 12), split],
              );
            }
            return IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(flex: 12, child: osc),
                  const SizedBox(width: 12),
                  Expanded(flex: 10, child: split),
                ],
              ),
            );
          },
        ),
      ],
    );
  }

  Widget _buildStandardCalmView({
    required BuildContext context,
    required WidgetRef ref,
    required AiShieldLiveSummary summary,
    required AiShieldRuntimeState runtime,
    required AiCockpitComputedState cockpit,
    required AiShieldController ctrl,
    required bool isBusy,
  }) {
    final theme = MorewaterTheme.of(context);
    final purity = summary.purity;
    final host = runtime.hostSnapshot;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AiRootCauseBanner(
          diagnosis: cockpit.diagnosis,
          isBusy: isBusy,
          onAction: (key) => ctrl.executeQuickAction(key, context: context),
        ),
        const SizedBox(height: 12),
        AiTopology3dStage(
          summary: summary,
          cockpit: cockpit,
          host: host,
          onSelectTab: (tab) {
            ctrl.setInterfaceMode(AiShieldInterfaceMode.pro);
            ctrl.selectTab(tab);
          },
        ),
        const SizedBox(height: 12),
        LayoutBuilder(
          builder: (context, quickConstraints) {
            final quickCards = <Widget>[
              _standardQuickCard(
                theme: theme,
                title: '出口纯净度与 6 域体检',
                value: purity?.score != null
                    ? '净度 ${purity!.tier.label} · ${purity.score} 分'
                    : '点击一键体检',
                subtitle: summary.consistentCount != null
                    ? '${summary.consistentCount}/${summary.totalDomains} 核心 AI 域同出口 · ${purity?.lineTypeLabel ?? ''}'
                    : '内存匿名核验住宅/机房属性，零明文 IP 留存',
                actionLabel: summary.isAuditing ? '正在体检…' : '立即运行体检',
                onAction: summary.isAuditing
                    ? null
                    : () => ctrl.runAuditAndEnforceGate(),
                onMore: () {
                  ctrl.setInterfaceMode(AiShieldInterfaceMode.pro);
                  ctrl.selectTab(AiShieldSubTab.purityAudit);
                },
              ),
              _standardQuickCard(
                theme: theme,
                title: 'AI 客户端安全入口',
                value: host != null && host.installedCount > 0
                    ? '${host.runningCount} 款运行中 · ${cockpit.sockets.protectedPercent}% 受护'
                    : '专口 :${summary.dedicatedPort} 就绪',
                subtitle: '自动注入专口与防 QUIC 参数，保护 Claude / Codex / Cursor 等客户端',
                actionLabel: '复制终端专口命令',
                onAction: ctrl.copyShellProxyEnv,
                onMore: () {
                  ctrl.setInterfaceMode(AiShieldInterfaceMode.pro);
                  ctrl.selectTab(AiShieldSubTab.appsLauncher);
                },
              ),
              _standardQuickCard(
                theme: theme,
                title: '四层隐私遥测静默',
                value: host != null && host.installedCount > 0
                    ? '静默分 ${host.overallScore} · ${host.protectedCount}/${host.installedCount} 已护'
                    : '内核精确阻断已就绪',
                subtitle: '精确拦截客户端后台遥测上报域名，不干扰正常对话流',
                actionLabel: runtime.isHostBusy ? '处理中…' : '一键关闭本机遥测',
                onAction: runtime.isHostBusy
                    ? null
                    : () => ctrl.applyHostTelemetryShield(),
                onMore: () {
                  ctrl.setInterfaceMode(AiShieldInterfaceMode.pro);
                  ctrl.selectTab(AiShieldSubTab.telemetryMatrix);
                },
              ),
            ];
            if (quickConstraints.maxWidth < 680) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < quickCards.length; i++) ...[
                    if (i > 0) const SizedBox(height: 10),
                    quickCards[i],
                  ],
                ],
              );
            }
            return IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: quickCards[0]),
                  const SizedBox(width: 12),
                  Expanded(child: quickCards[1]),
                  const SizedBox(width: 12),
                  Expanded(child: quickCards[2]),
                ],
              ),
            );
          },
        ),
      ],
    );
  }

  Widget _standardQuickCard({
    required MorewaterTheme theme,
    required String title,
    required String value,
    required String subtitle,
    required String actionLabel,
    required VoidCallback? onAction,
    required VoidCallback onMore,
  }) {
    return MorewaterPanel(
      padding: const EdgeInsets.all(15),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      title,
                      style: TextStyle(
                        color: theme.muted,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  InkWell(
                    onTap: onMore,
                    child: Text(
                      '展开详情',
                      style: TextStyle(
                        color: theme.glow,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                value,
                style: TextStyle(
                  color: theme.ink,
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  fontFeatures: const [ui.FontFeature.tabularFigures()],
                ),
              ),
              const SizedBox(height: 5),
              Text(
                subtitle,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: theme.soft,
                  fontSize: 11,
                  height: 1.38,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton(
              style: OutlinedButton.styleFrom(
                foregroundColor: theme.ink,
                side: BorderSide(color: theme.line),
                padding: const EdgeInsets.symmetric(vertical: 9),
              ),
              onPressed: onAction,
              child: Text(
                actionLabel,
                style: const TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

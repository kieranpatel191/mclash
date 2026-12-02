import 'dart:async';
import 'dart:io' show Platform;
import 'dart:ui' as ui;

import 'package:fl_clash/custom/ai_shield/ai_shield_models.dart';
import 'package:fl_clash/custom/ai_shield/ai_shield_provider.dart';
import 'package:fl_clash/custom/ai_shield/tabs/ai_apps_launcher_tab.dart';
import 'package:fl_clash/custom/ai_shield/tabs/ai_cockpit_tab.dart';
import 'package:fl_clash/custom/ai_shield/tabs/ai_defense_channels_tab.dart';
import 'package:fl_clash/custom/ai_shield/tabs/ai_logs_backups_tab.dart';
import 'package:fl_clash/custom/ai_shield/tabs/ai_purity_audit_tab.dart';
import 'package:fl_clash/custom/ai_shield/tabs/ai_telemetry_matrix_tab.dart';
import 'package:fl_clash/custom/ai_shield/widgets/ai_quick_guide_drawer.dart';
import 'package:fl_clash/custom/morewater_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 左侧一级导航「AI 护航」全维人性化工作台。
///
/// 采用「顶部状态指挥栏 + 横向 6 大子页签 + 简洁/专业双层视角 + 30 秒滑出图解指南」架构，
/// 100% 保全全链路纯净度与 IP 属性体检、实时状态机、3D 空间透视路由拓扑、双通道示波器、
/// 四层遥测静默与受护应用启动能力，全程遵循 Morewater 深渊静谧设计语言与零明文 IP 红线。
class AiShieldView extends ConsumerStatefulWidget {
  const AiShieldView({super.key});

  @override
  ConsumerState<AiShieldView> createState() => _AiShieldViewState();
}

class _AiShieldViewState extends ConsumerState<AiShieldView> {
  Timer? _liveSampleTimer;
  bool _samplingInFlight = false;

  Future<void> _sampleHostOnce() async {
    if (_samplingInFlight || !mounted) return;
    _samplingInFlight = true;
    try {
      await ref.read(aiShieldControllerProvider).refreshHostStatus();
    } finally {
      _samplingInFlight = false;
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(_sampleHostOnce());
      // 在真实桌面运行态开启轻量采样以驱动示波器与实时连接表；最小化/后台暂停采样，防子进程堆积。
      if (!Platform.environment.containsKey('FLUTTER_TEST')) {
        _liveSampleTimer = Timer.periodic(const Duration(seconds: 5), (_) {
          if (!mounted) return;
          final lifecycle = WidgetsBinding.instance.lifecycleState;
          if (lifecycle != null && lifecycle != AppLifecycleState.resumed) {
            return;
          }
          unawaited(_sampleHostOnce());
        });
      }
    });
  }

  @override
  void dispose() {
    _liveSampleTimer?.cancel();
    super.dispose();
  }

  Color _lightColor(MorewaterTheme theme, AiTrafficLight light) {
    switch (light) {
      case AiTrafficLight.green:
        return theme.aqua;
      case AiTrafficLight.yellow:
        return theme.sand;
      case AiTrafficLight.red:
        return const Color(0xFFFF7A7A);
    }
  }

  String? _badgeForTab(
    AiShieldSubTab tab,
    AiShieldLiveSummary summary,
    AiShieldRuntimeState runtime,
    AiCockpitComputedState cockpit,
  ) {
    switch (tab) {
      case AiShieldSubTab.cockpit:
        return '${cockpit.healthScore}分';
      case AiShieldSubTab.purityAudit:
        return summary.purity?.score != null
            ? summary.purity!.tier.label
            : '12项';
      case AiShieldSubTab.defenseChannels:
        final pass = cockpit.domains
            .where((d) => d.severity == 'ok' || d.severity == 'idle')
            .length;
        return '$pass/${cockpit.domains.length}';
      case AiShieldSubTab.appsLauncher:
        final run = runtime.hostSnapshot?.runningCount ?? 0;
        return run > 0 ? '$run运行' : null;
      case AiShieldSubTab.telemetryMatrix:
        return runtime.hostSnapshot != null
            ? '${runtime.hostSnapshot!.overallScore}分'
            : null;
      case AiShieldSubTab.logsBackups:
        final ev = runtime.statusEvents.length;
        return ev > 0 ? '$ev' : null;
    }
  }

  Widget _buildActiveTabBody(
    AiShieldSubTab tab,
    AiShieldInterfaceMode mode,
  ) {
    if (mode == AiShieldInterfaceMode.standard) {
      return const AiCockpitTab(key: ValueKey('standard-cockpit'));
    }
    switch (tab) {
      case AiShieldSubTab.cockpit:
        return const AiCockpitTab(key: ValueKey('tab-cockpit'));
      case AiShieldSubTab.purityAudit:
        return const AiPurityAuditTab(key: ValueKey('tab-purity'));
      case AiShieldSubTab.defenseChannels:
        return const AiDefenseChannelsTab(key: ValueKey('tab-defense'));
      case AiShieldSubTab.appsLauncher:
        return const AiAppsLauncherTab(key: ValueKey('tab-apps'));
      case AiShieldSubTab.telemetryMatrix:
        return const AiTelemetryMatrixTab(key: ValueKey('tab-telemetry'));
      case AiShieldSubTab.logsBackups:
        return const AiLogsBackupsTab(key: ValueKey('tab-logs'));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = MorewaterTheme.of(context);
    final summary = ref.watch(aiShieldLiveSummaryProvider);
    final runtime = ref.watch(aiShieldRuntimeProvider);
    final cockpit = ref.watch(aiCockpitComputedProvider);
    final ctrl = ref.read(aiShieldControllerProvider);
    final lightColor = _lightColor(theme, cockpit.light);

    final activeNodeRaw =
        summary.activeExitNode != null && summary.activeExitNode != 'REJECT'
        ? summary.activeExitNode!
        : (summary.pinnedNode ?? '选择海外节点');

    return Material(
      type: MaterialType.transparency,
      child: MorewaterSurface(
        child: Stack(
        children: [
          Column(
            children: [
              // 1. Sticky Top Command Header + Horizontal Sub-Navigation Bar
              Container(
                padding: const EdgeInsets.fromLTRB(22, 16, 22, 12),
                decoration: BoxDecoration(
                  color: theme.backgroundAlt.withValues(alpha: 0.76),
                  border: Border(bottom: BorderSide(color: theme.line)),
                ),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 1120),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Row 1: Title + Live Status Capsule + Quick Node Chip + Mode Switcher + Master Button
                        Wrap(
                          spacing: 10,
                          runSpacing: 10,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          alignment: WrapAlignment.spaceBetween,
                          children: [
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    MorewaterShieldGlyph(
                                      size: 25,
                                      color: summary.enabled
                                          ? theme.glow
                                          : theme.ink,
                                      active: summary.enabled,
                                    ),
                                    const SizedBox(width: 10),
                                    Text(
                                      'AI 护航',
                                      style: TextStyle(
                                        color: theme.ink,
                                        fontSize: 20,
                                        fontWeight: FontWeight.w800,
                                        letterSpacing: -0.3,
                                      ),
                                    ),
                                  ],
                                ),
                                // Live State Machine Pill
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 4.5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: lightColor.withValues(alpha: 0.13),
                                    borderRadius: BorderRadius.circular(999),
                                    border: Border.all(
                                      color: lightColor.withValues(alpha: 0.36),
                                    ),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      MorewaterPulseDot(
                                        color: lightColor,
                                        pulsing: summary.enabled,
                                        sweeping:
                                            summary.isBusy ||
                                            summary.isAuditing,
                                        size: 7.5,
                                      ),
                                      const SizedBox(width: 7),
                                      Text(
                                        '${cockpit.stateHeadline} · ${cockpit.healthScore}分',
                                        style: TextStyle(
                                          color: lightColor,
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w700,
                                          fontFeatures: const [
                                            ui.FontFeature.tabularFigures(),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                // Clickable Active Exit Node Capsule (Opens Visual Node Sheet)
                                InkWell(
                                  borderRadius: BorderRadius.circular(999),
                                  onTap: () =>
                                      showAiNodePickerSheet(context, ref),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 4.5,
                                    ),
                                    decoration: BoxDecoration(
                                      color: theme.panel,
                                      borderRadius: BorderRadius.circular(999),
                                      border: Border.all(color: theme.line),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(
                                          summary.exitCountry?.toUpperCase() ??
                                              'US',
                                          style: TextStyle(
                                            color: theme.glow,
                                            fontSize: 10.5,
                                            fontWeight: FontWeight.w800,
                                          ),
                                        ),
                                        const SizedBox(width: 6),
                                        ConstrainedBox(
                                          constraints: const BoxConstraints(
                                            maxWidth: 136,
                                          ),
                                          child: Text(
                                            stripLeadingFlagEmoji(
                                              activeNodeRaw,
                                            ),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              color: theme.soft,
                                              fontSize: 11,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 4),
                                        Icon(
                                          Icons.unfold_more_rounded,
                                          size: 14,
                                          color: theme.muted,
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            // Right Controls: Standard/Pro Switch + Guide + Primary Enable/Disable
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                _buildInterfaceModeToggle(
                                  theme,
                                  runtime.interfaceMode,
                                  ctrl,
                                ),
                                OutlinedButton(
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: theme.soft,
                                    side: BorderSide(color: theme.line),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 11,
                                      vertical: 9,
                                    ),
                                    visualDensity: VisualDensity.compact,
                                  ),
                                  onPressed: () => ctrl.setQuickGuideOpen(
                                    !runtime.quickGuideOpen,
                                  ),
                                  child: const Text(
                                    '30 秒图解',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                                FilledButton(
                                  style: FilledButton.styleFrom(
                                    backgroundColor: summary.enabled
                                        ? theme.panelActive
                                        : theme.glow,
                                    foregroundColor: summary.enabled
                                        ? theme.ink
                                        : const Color(0xFF041017),
                                    side: summary.enabled
                                        ? BorderSide(
                                            color: theme.glow.withValues(
                                              alpha: 0.45,
                                            ),
                                          )
                                        : BorderSide.none,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 14,
                                      vertical: 10,
                                    ),
                                  ),
                                  onPressed: summary.isBusy
                                      ? null
                                      : () {
                                          if (summary.enabled) {
                                            ctrl.disableAiShield();
                                          } else {
                                            ctrl.enableAiShield(
                                              context: context,
                                            );
                                          }
                                        },
                                  child: Text(
                                    summary.isBusy
                                        ? '正在切换…'
                                        : (summary.enabled
                                              ? '关闭护航'
                                              : '一键开启护航'),
                                    style: const TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                        // Row 2: Horizontal 6-Section Sub-Navigation Bar (in Pro Workbench Mode)
                        if (runtime.interfaceMode ==
                            AiShieldInterfaceMode.pro) ...[
                          const SizedBox(height: 12),
                          SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: Row(
                              children: [
                                for (final tab in AiShieldSubTab.values) ...[
                                  _buildHorizontalTabButton(
                                    theme: theme,
                                    tab: tab,
                                    active: runtime.activeTab == tab,
                                    badge: _badgeForTab(
                                      tab,
                                      summary,
                                      runtime,
                                      cockpit,
                                    ),
                                    onTap: () => ctrl.selectTab(tab),
                                  ),
                                  const SizedBox(width: 8),
                                ],
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
              // 2. Spacious Scrollable Sub-Page Stage
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(22, 16, 22, 28),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 1120),
                      child: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 180),
                        switchInCurve: Curves.easeOutCubic,
                        switchOutCurve: Curves.easeInCubic,
                        child: _buildActiveTabBody(
                          runtime.activeTab,
                          runtime.interfaceMode,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
          // 3. Slide-Over 30-Second Quick Guide & Glossary Drawer
          if (runtime.quickGuideOpen) ...[
            Positioned.fill(
              child: GestureDetector(
                onTap: () => ctrl.setQuickGuideOpen(false),
                child: Container(color: Colors.black.withValues(alpha: 0.28)),
              ),
            ),
            Positioned(
              top: 0,
              bottom: 0,
              right: 0,
              child: AiQuickGuideDrawer(
                showTechnicalHints: runtime.showTechnicalHints,
                onboardingDismissed: runtime.onboardingDismissed,
                onToggleHints: ctrl.toggleTechnicalHints,
                onRestoreOnboarding: () {
                  ctrl.setOnboardingDismissed(false);
                  ctrl.setInterfaceMode(AiShieldInterfaceMode.pro);
                  ctrl.selectTab(AiShieldSubTab.cockpit);
                  ctrl.setQuickGuideOpen(false);
                },
                onClose: () => ctrl.setQuickGuideOpen(false),
              ),
            ),
          ],
        ],
      ),
    ),
    );
  }

  Widget _buildInterfaceModeToggle(
    MorewaterTheme theme,
    AiShieldInterfaceMode current,
    AiShieldController ctrl,
  ) {
    return Container(
      padding: const EdgeInsets.all(2.5),
      decoration: BoxDecoration(
        color: theme.panel,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: theme.line),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final mode in AiShieldInterfaceMode.values)
            InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () => ctrl.setInterfaceMode(mode),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: current == mode
                      ? theme.glow.withValues(alpha: 0.18)
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  mode.label,
                  style: TextStyle(
                    color: current == mode ? theme.glow : theme.muted,
                    fontSize: 11,
                    fontWeight: current == mode
                        ? FontWeight.w700
                        : FontWeight.w500,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildHorizontalTabButton({
    required MorewaterTheme theme,
    required AiShieldSubTab tab,
    required bool active,
    required String? badge,
    required VoidCallback onTap,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
        decoration: BoxDecoration(
          color: active ? theme.panelActive : theme.panel,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: active ? theme.glow.withValues(alpha: 0.65) : theme.line,
            width: active ? 1.2 : 1.0,
          ),
          boxShadow: [
            if (active)
              BoxShadow(
                color: theme.glow.withValues(alpha: 0.12),
                blurRadius: 14,
                spreadRadius: -4,
              ),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              tab.label,
              style: TextStyle(
                color: active ? theme.ink : theme.soft,
                fontSize: 12.5,
                fontWeight: active ? FontWeight.w800 : FontWeight.w600,
              ),
            ),
            if (badge != null) ...[
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 6,
                  vertical: 1.5,
                ),
                decoration: BoxDecoration(
                  color: active
                      ? theme.glow.withValues(alpha: 0.20)
                      : theme.background.withValues(alpha: 0.55),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  badge,
                  style: TextStyle(
                    color: active ? theme.glow : theme.muted,
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    fontFeatures: const [ui.FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

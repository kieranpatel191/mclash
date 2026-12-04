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
import 'package:fl_clash/custom/service_diagnostics.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 左侧一级导航「AI 护航」v5 渐进式披露主工作台。
///
/// - 默认进入总汇状态机主视图（`AiShieldSubTab.cockpit`）：顶栏仅保留标题 + 水脉体检 + 线路胶囊 + 30 秒图解，
///   页面唯一总开关收拢进首屏总汇状态机内，杜绝多处重复按钮与 6 页签挤压；
/// - 当用户从单点细项点击进入任一深度子专页时，顶栏平滑呈现「‹ 返回实时总汇」与同级子专页切换条，100% 保留全部能力。
class AiShieldView extends ConsumerStatefulWidget {
  const AiShieldView({super.key});

  @override
  ConsumerState<AiShieldView> createState() => _AiShieldViewState();
}

class _AiShieldViewState extends ConsumerState<AiShieldView> {
  Timer? _liveSampleTimer;
  Timer? _leakWatchdogTimer;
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
      if (!Platform.environment.containsKey('FLUTTER_TEST')) {
        _liveSampleTimer = Timer.periodic(const Duration(seconds: 5), (_) {
          if (!mounted) return;
          final lifecycle = WidgetsBinding.instance.lifecycleState;
          if (lifecycle != null && lifecycle != AppLifecycleState.resumed) {
            return;
          }
          if (!ref.read(aiShieldLiveSummaryProvider).enabled) {
            return;
          }
          unawaited(_sampleHostOnce());
        });
        _leakWatchdogTimer = Timer.periodic(const Duration(seconds: 180), (_) {
          if (!mounted) return;
          final lifecycle = WidgetsBinding.instance.lifecycleState;
          if (lifecycle != null && lifecycle != AppLifecycleState.resumed) {
            return;
          }
          final summary = ref.read(aiShieldLiveSummaryProvider);
          final cfg = ref.read(aiShieldConfigProvider);
          if (summary.enabled &&
              summary.isRunning &&
              !summary.isAuditing &&
              !summary.emergencyKillSwitch &&
              cfg.strictFailClosed &&
              cfg.autoVerifyPurityOnSwitch) {
            unawaited(
              ref.read(aiShieldControllerProvider).runAuditAndEnforceGate(),
            );
          }
        });
      }
    });
  }

  @override
  void dispose() {
    _liveSampleTimer?.cancel();
    _leakWatchdogTimer?.cancel();
    super.dispose();
  }

  Widget _buildActiveTabBody(AiShieldSubTab tab) {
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
    final theme = MorewaterTheme.obsidianOf(context);
    final summary = ref.watch(aiShieldLiveSummaryProvider);
    final runtime = ref.watch(aiShieldRuntimeProvider);
    final ctrl = ref.read(aiShieldControllerProvider);
    const coral = Color(0xFFEE8A82);

    final isBroken = summary.status == AiShieldChannelStatus.circuitBroken;
    final inSubPage = runtime.activeTab != AiShieldSubTab.cockpit;
    final activeNodeRaw = summary.emergencyKillSwitch
        ? (summary.isManualKillSwitch ? '手动断网保护中 · 点右侧恢复' : '防漏断网保护中 · 点此换代理')
        : (isBroken
              ? '代理已失效 · 点此换新'
              : (summary.activeExitNode != null &&
                        summary.activeExitNode != 'REJECT'
                    ? summary.activeExitNode!
                    : (summary.pinnedNode ?? '更换 / 导入海外代理')));

    return MorewaterScope(
      theme: theme,
      child: Material(
        type: MaterialType.transparency,
        child: MorewaterSurface(
          child: Stack(
            children: [
              Column(
                children: [
                  // 1. Clean Minimal Top Page Bar
                  Container(
                    padding: EdgeInsets.fromLTRB(
                      24,
                      18,
                      24,
                      inSubPage ? 0 : 16,
                    ),
                    decoration: BoxDecoration(
                      color: theme.backgroundAlt,
                      border: Border(bottom: BorderSide(color: theme.line)),
                    ),
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 1080),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Wrap(
                              spacing: 12,
                              runSpacing: 10,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              alignment: WrapAlignment.spaceBetween,
                              children: [
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    if (inSubPage) ...[
                                      MorewaterStateCapsule(
                                        key: const ValueKey(
                                          'ai-back-to-master-btn',
                                        ),
                                        label: '‹ 返回实时总汇',
                                        showIndicator: false,
                                        onTap: () => ctrl.selectTab(
                                          AiShieldSubTab.cockpit,
                                        ),
                                      ),
                                      const SizedBox(width: 12),
                                    ],
                                    MorewaterShieldGlyph(
                                      size: 22,
                                      color: theme.ink.withValues(alpha: 0.92),
                                      active: false,
                                    ),
                                    const SizedBox(width: 10),
                                    Text(
                                      'AI 护航',
                                      style: TextStyle(
                                        color: theme.ink,
                                        fontSize: 20,
                                        fontWeight: FontWeight.w700,
                                        letterSpacing: -0.3,
                                      ),
                                    ),
                                  ],
                                ),
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 8,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    MorewaterStateCapsule(
                                      label: (isBroken ||
                                              summary.status ==
                                                  AiShieldChannelStatus
                                                      .portConflict)
                                          ? '待疏通'
                                          : '连接排障体检',
                                      tone: (isBroken ||
                                              summary.status ==
                                                  AiShieldChannelStatus
                                                      .portConflict)
                                          ? MorewaterCapsuleTone.warn
                                          : MorewaterCapsuleTone.aqua,
                                      onTap: () =>
                                          showServiceDiagnosticsSheet(context),
                                    ),
                                    InkWell(
                                      key: const ValueKey(
                                        'ai-header-node-capsule',
                                      ),
                                      borderRadius: BorderRadius.circular(999),
                                      onTap: () =>
                                          showAiNodePickerSheet(context, ref),
                                      child: Container(
                                        height: 34,
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 13,
                                        ),
                                        decoration: ShapeDecoration(
                                          color: isBroken
                                              ? const Color(0xFF171012)
                                              : theme.panel,
                                          shape: StadiumBorder(
                                            side: BorderSide(
                                              color: isBroken
                                                  ? coral.withValues(
                                                      alpha: 0.42,
                                                    )
                                                  : theme.line,
                                            ),
                                          ),
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Text(
                                              summary.exitCountry
                                                      ?.toUpperCase() ??
                                                  'US',
                                              style: TextStyle(
                                                color: isBroken
                                                    ? coral
                                                    : theme.muted,
                                                fontSize: 11.5,
                                                fontWeight: FontWeight.w600,
                                                fontFeatures: const [
                                                  ui.FontFeature.tabularFigures(),
                                                ],
                                              ),
                                            ),
                                            const SizedBox(width: 7),
                                            ConstrainedBox(
                                              constraints: const BoxConstraints(
                                                maxWidth: 168,
                                              ),
                                              child: Text(
                                                stripLeadingFlagEmoji(
                                                  activeNodeRaw,
                                                ),
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  color: isBroken
                                                      ? coral
                                                      : theme.ink,
                                                  fontSize: 12,
                                                  fontWeight: FontWeight.w600,
                                                ),
                                              ),
                                            ),
                                            const SizedBox(width: 7),
                                            Text(
                                              '换代理 ›',
                                              style: TextStyle(
                                                color: theme.muted,
                                                fontSize: 11.5,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                    MorewaterStateCapsule(
                                      label: '30 秒图解',
                                      showIndicator: false,
                                      tone: runtime.quickGuideOpen
                                          ? MorewaterCapsuleTone.active
                                          : MorewaterCapsuleTone.idle,
                                      onTap: () => ctrl.setQuickGuideOpen(
                                        !runtime.quickGuideOpen,
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                            // Sub-page contextual breadcrumb switcher ONLY when inside a deep sub-page!
                            if (inSubPage && summary.emergencyKillSwitch) ...[
                              const SizedBox(height: 10),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 8,
                                ),
                                decoration: BoxDecoration(
                                  color: coral.withValues(alpha: 0.12),
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(
                                    color: coral.withValues(alpha: 0.38),
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        summary.isManualKillSwitch
                                            ? '当前处于手动断网测试保护中，AI 软件已暂停联网（微信与普通网页不受影响）'
                                            : '自动断网保护生效中：${summary.killSwitchReason ?? "已拦截潜在泄漏风险"}',
                                        style: TextStyle(
                                          color: theme.ink,
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    MorewaterStateCapsule(
                                      label: '1 秒恢复联网',
                                      tone: MorewaterCapsuleTone.warn,
                                      showIndicator: false,
                                      onTap: () => ctrl
                                          .disengageEmergencyKillSwitch(
                                            context: context,
                                          ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                            if (inSubPage) ...[
                              const SizedBox(height: 10),
                              SingleChildScrollView(
                                scrollDirection: Axis.horizontal,
                                child: Row(
                                  children: [
                                    for (final tab in AiShieldSubTab.values) ...[
                                      InkWell(
                                        onTap: () => ctrl.selectTab(tab),
                                        child: Container(
                                          padding: const EdgeInsets.fromLTRB(
                                            2,
                                            6,
                                            2,
                                            10,
                                          ),
                                          decoration: BoxDecoration(
                                            border: Border(
                                              bottom: BorderSide(
                                                color: runtime.activeTab == tab
                                                    ? theme.glow
                                                    : Colors.transparent,
                                                width: 1.6,
                                              ),
                                            ),
                                          ),
                                          child: Text(
                                            tab.label,
                                            style: TextStyle(
                                              color: runtime.activeTab == tab
                                                  ? theme.ink
                                                  : theme.muted,
                                              fontSize: 13,
                                              fontWeight:
                                                  runtime.activeTab == tab
                                                  ? FontWeight.w600
                                                  : FontWeight.w500,
                                            ),
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 22),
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

                  // 2. Main Scrollable Stage
                  Expanded(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(24, 22, 24, 48),
                      child: Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 1080),
                          child: AnimatedSwitcher(
                            duration: const Duration(milliseconds: 180),
                            switchInCurve: Curves.easeOutCubic,
                            switchOutCurve: Curves.easeInCubic,
                            child: _buildActiveTabBody(runtime.activeTab),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),

              // 3. Slide-Over 30-Second Quick Guide Drawer
              if (runtime.quickGuideOpen) ...[
                Positioned.fill(
                  child: GestureDetector(
                    onTap: () => ctrl.setQuickGuideOpen(false),
                    child: Container(
                      color: Colors.black.withValues(alpha: 0.38),
                    ),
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
      ),
    );
  }
}

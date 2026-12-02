import 'dart:async';
import 'dart:io' show Platform, Process;

import 'package:fl_clash/custom/custom.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/lane_routes.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

enum AiConflictDecision { cancel, retryTakeover, useBackupPort }

class AiShieldRuntimeState {
  final bool isBusy;
  final bool isAuditing;
  final bool isHostBusy;
  final AiShieldSubTab activeTab;
  final AiShieldInterfaceMode interfaceMode;
  final bool showTechnicalHints;
  final bool onboardingDismissed;
  final bool quickGuideOpen;
  final double? auditProgress;
  final String? auditStepLabel;
  final int? activeDedicatedPort;
  final int? restoredMixedPortOnStop;
  final AiShieldAuditReport? latestReport;
  final AiHostProtectionSnapshot? hostSnapshot;
  final AiSandboxAuditSnapshot? sandboxAudit;
  final AiLogsAndBackupsSnapshot? logsSnapshot;
  final AiTelemetryRingBuffer telemetryHistory;
  final List<AiStatusEvent> statusEvents;
  final Map<String, AiPuritySummary> purityByProxy;
  final Set<String> quarantinedProxies;
  final AiPortConflictInfo? lastConflict;

  const AiShieldRuntimeState({
    this.isBusy = false,
    this.isAuditing = false,
    this.isHostBusy = false,
    this.activeTab = AiShieldSubTab.cockpit,
    this.interfaceMode = AiShieldInterfaceMode.pro,
    this.showTechnicalHints = true,
    this.onboardingDismissed = false,
    this.quickGuideOpen = false,
    this.auditProgress,
    this.auditStepLabel,
    this.activeDedicatedPort,
    this.restoredMixedPortOnStop,
    this.latestReport,
    this.hostSnapshot,
    this.sandboxAudit,
    this.logsSnapshot,
    this.telemetryHistory = const AiTelemetryRingBuffer(),
    this.statusEvents = const [],
    this.purityByProxy = const {},
    this.quarantinedProxies = const {},
    this.lastConflict,
  });

  AiShieldRuntimeState copyWith({
    bool? isBusy,
    bool? isAuditing,
    bool? isHostBusy,
    AiShieldSubTab? activeTab,
    AiShieldInterfaceMode? interfaceMode,
    bool? showTechnicalHints,
    bool? onboardingDismissed,
    bool? quickGuideOpen,
    double? auditProgress,
    bool clearAuditProgress = false,
    String? auditStepLabel,
    int? activeDedicatedPort,
    bool clearActivePort = false,
    int? restoredMixedPortOnStop,
    bool clearRestoredMixedPort = false,
    AiShieldAuditReport? latestReport,
    bool clearReport = false,
    AiHostProtectionSnapshot? hostSnapshot,
    AiSandboxAuditSnapshot? sandboxAudit,
    AiLogsAndBackupsSnapshot? logsSnapshot,
    AiTelemetryRingBuffer? telemetryHistory,
    List<AiStatusEvent>? statusEvents,
    Map<String, AiPuritySummary>? purityByProxy,
    Set<String>? quarantinedProxies,
    AiPortConflictInfo? lastConflict,
    bool clearConflict = false,
  }) {
    return AiShieldRuntimeState(
      isBusy: isBusy ?? this.isBusy,
      isAuditing: isAuditing ?? this.isAuditing,
      isHostBusy: isHostBusy ?? this.isHostBusy,
      activeTab: activeTab ?? this.activeTab,
      interfaceMode: interfaceMode ?? this.interfaceMode,
      showTechnicalHints: showTechnicalHints ?? this.showTechnicalHints,
      onboardingDismissed: onboardingDismissed ?? this.onboardingDismissed,
      quickGuideOpen: quickGuideOpen ?? this.quickGuideOpen,
      auditProgress: clearAuditProgress
          ? null
          : (auditProgress ?? this.auditProgress),
      auditStepLabel: clearAuditProgress
          ? null
          : (auditStepLabel ?? this.auditStepLabel),
      activeDedicatedPort: clearActivePort
          ? null
          : (activeDedicatedPort ?? this.activeDedicatedPort),
      restoredMixedPortOnStop: clearRestoredMixedPort
          ? null
          : (restoredMixedPortOnStop ?? this.restoredMixedPortOnStop),
      latestReport: clearReport ? null : (latestReport ?? this.latestReport),
      hostSnapshot: hostSnapshot ?? this.hostSnapshot,
      sandboxAudit: sandboxAudit ?? this.sandboxAudit,
      logsSnapshot: logsSnapshot ?? this.logsSnapshot,
      telemetryHistory: telemetryHistory ?? this.telemetryHistory,
      statusEvents: statusEvents ?? this.statusEvents,
      purityByProxy: purityByProxy ?? this.purityByProxy,
      quarantinedProxies: quarantinedProxies ?? this.quarantinedProxies,
      lastConflict: clearConflict ? null : (lastConflict ?? this.lastConflict),
    );
  }
}

final aiShieldAuditServiceProvider = Provider<AiShieldAuditService>(
  (_) => AiShieldAuditService(),
);

final aiShieldConflictDetectorProvider = Provider<AiShieldConflictDetector>(
  (_) => AiShieldConflictDetector(),
);

final aiHostProtectionBridgeProvider = Provider<AiHostProtectionBridge>(
  (_) => Platform.isMacOS
      ? MacosHostProtectionBridge()
      : const Phase1HostProtectionBridge(),
);

final aiShieldConfigProvider = Provider<AiShieldConfig>(
  (ref) => ref.watch(beginnerHomeProvider.select((s) => s.aiShield)),
);

final aiShieldRuntimeProvider =
    NotifierProvider<AiShieldRuntimeNotifier, AiShieldRuntimeState>(
      AiShieldRuntimeNotifier.new,
    );

class AiShieldRuntimeNotifier extends Notifier<AiShieldRuntimeState> {
  @override
  AiShieldRuntimeState build() {
    ref.listen(isStartProvider, (prev, next) {
      if (prev == true && !next) {
        final hasKeepRunIntent =
            ref.read(setupActionProvider.notifier).hasRunIntent;
        final restoreMixed = hasKeepRunIntent ? null : state.restoredMixedPortOnStop;
        state = state.copyWith(
          clearActivePort: true,
          clearRestoredMixedPort: !hasKeepRunIntent,
        );
        if (!hasKeepRunIntent) {
          ref
              .read(transientMixedPortOverrideProvider.notifier)
              .setOverride(null);
        }
        pushEvent(
          severity: 'warn',
          title: hasKeepRunIntent ? '正在切换内核状态' : '主代理已停止运行',
          detail: hasKeepRunIntent
              ? '内核切换完成后将自动恢复 AI 专口监听。'
              : 'AI 专口监听随之关闭，等待下次开启恢复护航。',
        );
        if (restoreMixed != null) {
          Future.microtask(() {
            if (ref.read(patchClashConfigProvider).mixedPort != restoreMixed) {
              ref
                  .read(patchClashConfigProvider.notifier)
                  .update((s) => s.copyWith(mixedPort: restoreMixed));
            }
          });
        }
      } else if (prev != true && next) {
        final key = ref.read(currentProfileIdProvider)?.toString();
        final homeProps = ref.read(beginnerHomeProvider);
        final aiEnabled =
            key != null &&
            (homeProps.profiles[key]?.lanes.any(
                  (l) => l.scene == LaneScene.ai && l.enable,
                ) ??
                false);
        if (aiEnabled && homeProps.aiShield.dedicatedIngressEnabled) {
          state = state.copyWith(
            activeDedicatedPort: homeProps.aiShield.dedicatedPort,
            clearConflict: true,
          );
        }
      }
    });
    return const AiShieldRuntimeState();
  }

  void setBusy(bool value) => state = state.copyWith(isBusy: value);

  void setAuditing(
    bool value, {
    double? progress,
    String? stepLabel,
  }) {
    state = state.copyWith(
      isAuditing: value,
      auditProgress: progress,
      auditStepLabel: stepLabel,
      clearAuditProgress: !value,
    );
  }

  void setAuditStep(double progress, String label) {
    state = state.copyWith(auditProgress: progress, auditStepLabel: label);
  }

  void setHostBusy(bool value) => state = state.copyWith(isHostBusy: value);

  void setActiveTab(AiShieldSubTab tab) {
    if (state.activeTab == tab) return;
    state = state.copyWith(activeTab: tab);
  }

  void setInterfaceMode(AiShieldInterfaceMode mode) {
    if (state.interfaceMode == mode) return;
    state = state.copyWith(interfaceMode: mode);
  }

  void setShowTechnicalHints(bool enabled) {
    state = state.copyWith(showTechnicalHints: enabled);
  }

  void setOnboardingDismissed(bool dismissed) {
    state = state.copyWith(onboardingDismissed: dismissed);
  }

  void setQuickGuideOpen(bool open) {
    state = state.copyWith(quickGuideOpen: open);
  }

  void recordHostSnapshot(AiHostProtectionSnapshot snapshot) {
    state = state.copyWith(isHostBusy: false, hostSnapshot: snapshot);
  }

  void recordSandboxAudit(AiSandboxAuditSnapshot snapshot) {
    state = state.copyWith(sandboxAudit: snapshot);
  }

  void recordLogsSnapshot(AiLogsAndBackupsSnapshot snapshot) {
    state = state.copyWith(logsSnapshot: snapshot);
  }

  void appendTelemetrySample(AiTelemetrySample sample) {
    state = state.copyWith(
      telemetryHistory: state.telemetryHistory.append(sample),
    );
  }

  void pushEvent({
    required String severity,
    required String title,
    required String detail,
  }) {
    final now = DateTime.now();
    if (state.statusEvents.isNotEmpty &&
        state.statusEvents.first.title == title &&
        now.difference(state.statusEvents.first.at).inSeconds < 8) {
      return;
    }
    final next = <AiStatusEvent>[
      AiStatusEvent(
        id: '${now.microsecondsSinceEpoch}',
        at: now,
        severity: severity,
        title: title,
        detail: detail,
      ),
      ...state.statusEvents,
    ];
    if (next.length > 120) {
      next.removeRange(120, next.length);
    }
    state = state.copyWith(statusEvents: next);
  }

  void recordActivePort(int? port) {
    state = port == null
        ? state.copyWith(clearActivePort: true)
        : state.copyWith(activeDedicatedPort: port, clearConflict: true);
  }

  void recordConflict(AiPortConflictInfo? conflict) {
    state = conflict == null
        ? state.copyWith(clearConflict: true)
        : state.copyWith(lastConflict: conflict);
  }

  void recordCoexistenceMixedPortRestore(int? originalMixedPort) {
    state = originalMixedPort == null
        ? state.copyWith(clearRestoredMixedPort: true)
        : state.copyWith(restoredMixedPortOnStop: originalMixedPort);
  }

  void recordAuditReport(AiShieldAuditReport report) {
    final nextCache = Map<String, AiPuritySummary>.from(state.purityByProxy);
    final proxy = report.proxyName;
    if (proxy != null && proxy.isNotEmpty && proxy != 'REJECT') {
      nextCache[proxy] = report.purity;
    }
    state = state.copyWith(
      isAuditing: false,
      clearAuditProgress: true,
      latestReport: report,
      purityByProxy: nextCache,
    );
    final ok = report.allDomainsConsistent && report.purity.supportedRegion == true;
    pushEvent(
      severity: ok ? 'ok' : 'warn',
      title: ok
          ? '完成全链路纯净度体检 · 净度 ${report.purity.tier.label}'
          : '体检发现待优化项 · ${report.consistentDomainCount}/${report.domainChecks.length} 域同出口',
      detail: '${report.purity.lineTypeLabel} · ${report.purity.regionLabel}',
    );
  }

  void quarantineProxy(String proxyName) {
    if (proxyName.isEmpty || state.quarantinedProxies.contains(proxyName)) {
      return;
    }
    state = state.copyWith(
      quarantinedProxies: {...state.quarantinedProxies, proxyName},
    );
  }

  void resetQuarantine() {
    if (state.quarantinedProxies.isEmpty) return;
    state = state.copyWith(quarantinedProxies: const {});
  }
}

/// 为指定订阅计算「同国高洁净度备线」候选节点名列表（供 `SetupAction.getProfile` 编译时读取）。
final aiShieldVerifiedBackupsProvider = Provider.family<List<String>, int?>((
  ref,
  profileId,
) {
  final shield = ref.watch(aiShieldConfigProvider);
  if (!shield.allowSameCountryFailover || profileId == null) {
    return const <String>[];
  }
  final preset = ref.watch(
    beginnerHomeProvider.select((s) => s.profiles[profileId.toString()]),
  );
  ProxyLane? aiLane;
  for (final lane in preset?.lanes ?? const <ProxyLane>[]) {
    if (lane.scene == LaneScene.ai) {
      aiLane = lane;
      break;
    }
  }
  if (aiLane == null || !aiLane.enable || aiLane.target == null) {
    return const <String>[];
  }
  final pinnedName = aiLane.target!.proxyName;
  final countryCode =
      (aiLane.target!.countryCode?.trim().isNotEmpty == true
              ? aiLane.target!.countryCode
              : inferSmartProxyCountryCode(pinnedName))
          ?.toUpperCase();
  if (countryCode == null || isAiSupportedRegion(countryCode) != true) {
    return const <String>[];
  }

  final runtime = ref.watch(aiShieldRuntimeProvider);
  final candidates = ref.watch(smartProxyCandidatesProvider(countryCode));
  final verifiedTierBPlus = <String>[];
  final pendingUntested = <String>[];

  for (final c in candidates) {
    final name = c.proxyName;
    if (name == pinnedName || runtime.quarantinedProxies.contains(name)) {
      continue;
    }
    if (c.countryCode.toUpperCase() != countryCode) continue;
    final delay = ref.watch(delayProvider(proxyName: name, testUrl: null));
    if (delay != null && delay <= 0) continue;

    final cachedPurity = runtime.purityByProxy[name];
    if (cachedPurity != null) {
      if (cachedPurity.supportedRegion == true &&
          cachedPurity.tier.isFailoverQualified &&
          cachedPurity.torOrAbuseFlag != true) {
        if (!verifiedTierBPlus.contains(name)) {
          verifiedTierBPlus.add(name);
        }
      }
      continue;
    }
    if (!pendingUntested.contains(name)) {
      pendingUntested.add(name);
    }
  }

  // Decision A4 backup qualification: Tier B+ audited nodes take top priority;
  // untested same-country supported-region leaf nodes follow so Mihomo fallback
  // + runAuditAndEnforceGate() can audit and auto-quarantine any <B node over :27890,
  // while quarantined or cached <B nodes are permanently excluded.
  return [...verifiedTierBPlus, ...pendingUntested].take(4).toList();
});

/// 派生当前 AI 护航实时展示状态（供「AI 护航」页签与首页 AI 微动效卡片同源订阅）。
class AiShieldLiveSummary {
  final bool enabled;
  final bool isRunning;
  final bool isBusy;
  final bool isAuditing;
  final int dedicatedPort;
  final bool dedicatedIngressEnabled;
  final AiShieldChannelStatus status;
  final String? pinnedNode;
  final String? activeExitNode;
  final String? exitCountry;
  final int? exitDelay;
  final AiPuritySummary? purity;
  final int? consistentCount;
  final int totalDomains;

  const AiShieldLiveSummary({
    required this.enabled,
    required this.isRunning,
    required this.isBusy,
    required this.isAuditing,
    required this.dedicatedPort,
    required this.dedicatedIngressEnabled,
    required this.status,
    this.pinnedNode,
    this.activeExitNode,
    this.exitCountry,
    this.exitDelay,
    this.purity,
    this.consistentCount,
    this.totalDomains = 6,
  });
}

final aiShieldLiveSummaryProvider = Provider<AiShieldLiveSummary>((ref) {
  final cfg = ref.watch(aiShieldConfigProvider);
  final runtime = ref.watch(aiShieldRuntimeProvider);
  final isStart = ref.watch(isStartProvider);
  final mode = ref.watch(patchClashConfigProvider.select((s) => s.mode));
  final profileId = ref.watch(currentProfileIdProvider)?.toString();
  final lane = ref.watch(
    beginnerHomeProvider.select((s) {
      if (profileId == null) return null;
      for (final l in s.profiles[profileId]?.lanes ?? const <ProxyLane>[]) {
        if (l.scene == LaneScene.ai) return l;
      }
      return null;
    }),
  );
  final enabled = lane?.enable ?? false;
  final pinnedNode = lane?.target?.proxyName;
  final routeGroup =
      ref.watch(activeLaneRoutesProvider)[LaneScene.ai] ??
      kAiShieldBaseGroupName;
  final groups = ref.watch(groupsProvider);
  final aiGroup = groups.getGroup(routeGroup);
  final resolvedExit = aiGroup != null
      ? resolveLaneExit(routeGroup, groups)
      : null;
  bool allRealCandidatesDead = false;
  if (enabled && isStart && aiGroup != null) {
    final realMembers = aiGroup.all
        .where((p) => p.name != 'REJECT' && p.name != 'DIRECT')
        .toList();
    if (realMembers.isNotEmpty) {
      allRealCandidatesDead = realMembers.every((p) {
        final d = ref.watch(delayProvider(proxyName: p.name, testUrl: null));
        return d != null && d <= 0;
      });
    }
  }
  final activeExit = enabled && isStart
      ? (allRealCandidatesDead ? 'REJECT' : resolvedExit)
      : null;
  final country =
      activeExit != null && activeExit != 'REJECT' && activeExit != 'DIRECT'
      ? (inferSmartProxyCountryCode(activeExit) ?? lane?.target?.countryCode)
      : lane?.target?.countryCode;
  final delayTarget = activeExit != null && activeExit != 'REJECT'
      ? activeExit
      : pinnedNode;
  final delay = delayTarget == null
      ? null
      : ref.watch(delayProvider(proxyName: delayTarget, testUrl: null));

  final AiShieldChannelStatus status;
  if (!enabled) {
    status = AiShieldChannelStatus.disabled;
  } else if (runtime.lastConflict?.hasConflict == true) {
    status = AiShieldChannelStatus.portConflict;
  } else if (!isStart || runtime.isBusy) {
    status = AiShieldChannelStatus.starting;
  } else if (aiGroup == null ||
      activeExit == null ||
      activeExit.isEmpty ||
      activeExit == 'REJECT' ||
      activeExit == 'DIRECT') {
    status = AiShieldChannelStatus.circuitBroken;
  } else if (mode != Mode.rule) {
    status = AiShieldChannelStatus.nonRuleHardLocked;
  } else {
    status = AiShieldChannelStatus.protecting;
  }

  final report = runtime.latestReport;
  final cachedPurity =
      (activeExit != null ? runtime.purityByProxy[activeExit] : null) ??
      (pinnedNode != null ? runtime.purityByProxy[pinnedNode] : null) ??
      report?.purity;

  return AiShieldLiveSummary(
    enabled: enabled,
    isRunning: isStart,
    isBusy: runtime.isBusy,
    isAuditing: runtime.isAuditing,
    dedicatedPort: cfg.dedicatedPort,
    dedicatedIngressEnabled: cfg.dedicatedIngressEnabled,
    status: status,
    pinnedNode: pinnedNode,
    activeExitNode: activeExit,
    exitCountry: country,
    exitDelay: delay,
    purity: cachedPurity,
    consistentCount: report?.consistentDomainCount,
    totalDomains: report?.domainChecks.length ?? kAiShieldAuditedDomains.length,
  );
});

/// 驾驶舱单一事实源：聚合通道运行态、主机状态机、100 权重归因、根因折叠诊断与新手引导进度。
class AiCockpitComputedState {
  final int healthScore;
  final AiTrafficLight light;
  final String gradeLabel;
  final String stateHeadline;
  final String emotionalSubtext;
  final bool circuitTripped;
  final int? dedicatedLatencyMs;
  final int? everydayLatencyMs;
  final AiHostSocketSummary sockets;
  final List<AiDefenseLayerSummary> defenseLayers;
  final List<AiDomainStateItem> domains;
  final List<AiLocalRiskSignal> localRiskSignals;
  final int localRiskPenalty;
  final String localRiskGrade;
  final AiRootCauseDiagnosis diagnosis;
  final List<AiOnboardingStep> onboardingSteps;

  const AiCockpitComputedState({
    required this.healthScore,
    required this.light,
    required this.gradeLabel,
    required this.stateHeadline,
    required this.emotionalSubtext,
    required this.circuitTripped,
    this.dedicatedLatencyMs,
    this.everydayLatencyMs,
    required this.sockets,
    required this.defenseLayers,
    required this.domains,
    required this.localRiskSignals,
    required this.localRiskPenalty,
    required this.localRiskGrade,
    required this.diagnosis,
    required this.onboardingSteps,
  });

  int get completedOnboardingCount =>
      onboardingSteps.where((s) => s.completed).length;
}

final aiCockpitComputedProvider = Provider<AiCockpitComputedState>((ref) {
  final summary = ref.watch(aiShieldLiveSummaryProvider);
  final cfg = ref.watch(aiShieldConfigProvider);
  final runtime = ref.watch(aiShieldRuntimeProvider);
  final realTun = ref.watch(realTunEnableProvider);
  final mode = ref.watch(patchClashConfigProvider.select((s) => s.mode));
  final host = runtime.hostSnapshot;
  final report = runtime.latestReport;

  final protecting =
      summary.status == AiShieldChannelStatus.protecting ||
      summary.status == AiShieldChannelStatus.nonRuleHardLocked;
  final circuitBroken = summary.status == AiShieldChannelStatus.circuitBroken;
  final dedicatedPortOpen =
      (cfg.dedicatedIngressEnabled && protecting) ||
      (host?.dedicatedPortOpen == true && summary.enabled);
  final tunRuleProtecting =
      realTun && mode == Mode.rule && summary.enabled && !circuitBroken;
  final portOpen = dedicatedPortOpen || tunRuleProtecting;
  final tunBypassingAiRules = realTun && mode != Mode.rule && summary.enabled;

  // Merge live Mclash channel facts onto host 11-domain state machine (or synthesize fallback on non-macOS).
  final domains = <AiDomainStateItem>[
    AiDomainStateItem(
      id: 'coreEngine',
      layer: 'channel',
      title: '代理核心引擎',
      phaseLabel: summary.isRunning ? '在线运行' : '待启动',
      severity: summary.isRunning ? 'ok' : 'warn',
      summary: summary.isRunning
          ? 'Mclash 代理内核响应正常，日常网络分流稳健运行'
          : '点击「一键开启护航」将自动联动拉起代理核心',
      technicalHint: '本地代理核心运行态与分流监听器',
    ),
    AiDomainStateItem(
      id: 'dedicatedListener',
      layer: 'channel',
      title: 'AI 专属安全通道',
      phaseLabel: dedicatedPortOpen && tunRuleProtecting
          ? ':${summary.dedicatedPort} + TUN双保险'
          : (dedicatedPortOpen
                ? ':${summary.dedicatedPort} 已锁定'
                : (tunRuleProtecting
                      ? 'TUN 规则级锁定'
                      : (cfg.dedicatedIngressEnabled ? '待开启' : '已关闭专口'))),
      severity: portOpen ? 'ok' : 'warn',
      summary: dedicatedPortOpen && tunRuleProtecting
          ? '本机 :${summary.dedicatedPort} 独立专口与深度代理(TUN)双层接管在线，原生与命令行应用零漏网'
          : (dedicatedPortOpen
                ? '本机 127.0.0.1:${summary.dedicatedPort} 独立专口在线（已禁 UDP 防穿透）'
                : (tunRuleProtecting
                      ? '深度代理(TUN)已在内核网卡层接管 AI 域名并强制走固定防封组'
                      : '开启后为本地 AI 工具提供独立隔离入口')),
      technicalHint: 'listeners: mixed 127.0.0.1:${summary.dedicatedPort} + utun L3 兜底',
    ),
    AiDomainStateItem(
      id: 'pinnedGroup',
      layer: 'channel',
      title: '固定海外出口与熔断',
      phaseLabel: circuitBroken
          ? '已熔断拦截'
          : (protecting
                ? '${summary.exitCountry ?? 'US'} 锁定'
                : (summary.pinnedNode != null ? '已选待启' : '待选节点')),
      severity: circuitBroken ? 'bad' : (protecting ? 'ok' : 'warn'),
      summary: circuitBroken
          ? '绑定节点不可达，已触发 Fail-Closed 静默拦截，零本地直连泄漏'
          : (protecting
                ? '已锁定「${summary.activeExitNode ?? summary.pinnedNode ?? ''}」，异常即熔断'
                : '节点失效时严格回落 REJECT，绝不退回 DIRECT'),
      technicalHint: '专属策略组末位固定为 REJECT，无任何 DIRECT 兜底',
    ),
    AiDomainStateItem(
      id: 'udp443Rule',
      layer: 'channel',
      title: '防暗道偷跑（QUIC）',
      phaseLabel: portOpen ? 'UDP 443 已封死' : '待激活',
      severity: portOpen ? 'ok' : 'warn',
      summary: '顶层规则强制 REJECT AI 域名 UDP 443 + 专口禁 UDP，阻止 HTTP/3 绕路或超时卡顿',
      technicalHint: '阻断 Chromium / Electron / TUN UDP 443 QUIC 穿透',
    ),
    AiDomainStateItem(
      id: 'telemetryBlock',
      layer: 'channel',
      title: '遥测上报精确静默',
      phaseLabel: !cfg.blockAgentTelemetryDomains
          ? '未开启'
          : (mode == Mode.rule ? '双轨阻断已启' : '非规则模式仅锁出口'),
      severity: !cfg.blockAgentTelemetryDomains
          ? 'warn'
          : (mode == Mode.rule ? 'ok' : 'idle'),
      summary: !cfg.blockAgentTelemetryDomains
          ? '建议开启精确遥测阻断，减少客户端环境特征上报'
          : (mode == Mode.rule
                ? '专口与全局双轨精确 REJECT 上报域名，绝不干扰正常对话接口'
                : '当前为非规则分流模式，专口优先硬绑定海外出口防漏，切回规则模式可恢复子规则遥测拦截'),
      technicalHint: '精确阻断 play.googleapis.com / OTel 采集域',
    ),
    AiDomainStateItem(
      id: 'cliSandbox',
      layer: 'isolation',
      title: Platform.isMacOS ? '命令行内核网络牢笼' : '终端专口与虚拟网卡隔离',
      phaseLabel: !Platform.isMacOS
          ? (portOpen ? '专口隔离已启' : '按需启用')
          : ((host?.sandboxInstalled == true &&
                    (host?.installedWrappers.isNotEmpty ?? false))
                ? '${host!.installedWrappers.length}/3 已同步'
                : '可一键同步'),
      severity: !Platform.isMacOS
          ? (portOpen ? 'ok' : 'idle')
          : ((host?.sandboxInstalled == true &&
                    (host?.installedWrappers.isNotEmpty ?? false))
                ? 'ok'
                : 'warn'),
      summary: !Platform.isMacOS
          ? 'Windows/Linux 终端工具通过 :${summary.dedicatedPort} PowerShell 专口变量或深度代理 Wintun 隧道隔离'
          : ((host?.sandboxInstalled == true)
                ? 'macOS Seatbelt 内核沙盒已封锁 CLI 外网直连、本机 DNS 与日常端口串线'
                : '同步后可在系统内核层给 claude / codex / agy 套上防绕路围栏'),
      technicalHint: Platform.isMacOS
          ? 'sandbox-exec (.sb) 阻断外网直连与 /var/run/mDNSResponder'
          : 'PowerShell HTTPS_PROXY 专口锁定 + Wintun 规则分流',
    ),
    AiDomainStateItem(
      id: 'desktopTakeover',
      layer: 'isolation',
      title: Platform.isMacOS ? '桌面单图标无感守护' : '桌面客户端专口保护',
      phaseLabel: !Platform.isMacOS
          ? (portOpen ? '规则/专口就绪' : '待开启')
          : (host?.desktopTakeoverActive == true ? '守护运行中' : '按需开启'),
      severity: !Platform.isMacOS
          ? (portOpen ? 'ok' : 'idle')
          : (host?.desktopTakeoverActive == true ? 'ok' : 'idle'),
      summary: !Platform.isMacOS
          ? '开启 AI 护航后，系统代理与深度代理下的 AI 流量自动锁定独立纯净出口组'
          : (host?.desktopTakeoverActive == true
                ? '从程序坞直接点击 Claude / Codex / Orca 时自动挂载 :${summary.dedicatedPort} 专口'
                : '开启后直接点程序坞图标也能自动注入专口环境变量'),
      technicalHint: Platform.isMacOS
          ? '监听 NSWorkspace 启动事件自动注入专口参数，保持单图标'
          : '顶层 AI 规则集与登录域同源绑定自动接管桌面客户端',
    ),
    AiDomainStateItem(
      id: 'shellClobber',
      layer: 'isolation',
      title: '子进程代理防覆盖',
      phaseLabel: host == null
          ? '待扫描'
          : ((host.shellClobberCount == 0)
                ? '零冲突'
                : '${host.shellClobberCount} 处覆盖'),
      severity: host == null
          ? 'idle'
          : (host.shellClobberCount == 0 ? 'ok' : 'warn'),
      summary: host == null
          ? '刷新后检测终端配置文件是否硬编码覆盖专口代理变量'
          : (host.shellClobberCount == 0
                ? '${Platform.isWindows ? "PowerShell Profile" : "~/.zshrc"} 未发现硬编码覆盖日常代理，AI 子进程专口不会被冲掉'
                : '检测到 ${host.shellClobberFiles.join('、')} 写死日常端口，建议改为条件保留写法'),
      technicalHint: Platform.isWindows
          ? '使用 if (-not \$env:HTTP_PROXY) 保留父进程专口代理'
          : '使用 \${HTTP_PROXY:-...} 保留父进程专口代理',
    ),
    AiDomainStateItem(
      id: 'ipv6Guard',
      layer: 'environment',
      title: '物理网卡 IPv6 防漏',
      phaseLabel: host == null
          ? '检测中'
          : (host.ipv6EnabledCount == 0
                ? '已全部防漏'
                : '${host.ipv6EnabledCount} 块开启'),
      severity: host == null
          ? 'idle'
          : (host.ipv6EnabledCount == 0 ? 'ok' : 'warn'),
      summary: host == null
          ? '正在检测本机活跃物理网卡是否存在公网 IPv6 双栈旁路'
          : (host.ipv6EnabledCount == 0
                ? '本机活跃物理网卡均无全局 IPv6 旁路，杜绝双栈地区分裂'
                : '检测到网卡开启公网 IPv6，建议关闭或启用深度代理以防真实地区旁路暴露'),
      technicalHint: '扫描本机活跃物理网卡全局 IPv6 地址状态',
    ),
    AiDomainStateItem(
      id: 'timeZoneAlign',
      layer: 'environment',
      title: '系统时区与语言特征',
      phaseLabel: host?.timeZoneId ?? '本机只读',
      severity: (host?.timeZoneId.startsWith('America/') ?? false)
          ? 'ok'
          : 'idle',
      summary:
          '当前时区 ${host?.timeZoneId ?? 'Local'} · 首选语言 ${host?.preferredLanguage ?? 'System'}（只读提醒，绝不篡改系统设置）',
      technicalHint: '浏览器与 Electron Intl API 可读取本机时区与语言请求头',
    ),
    AiDomainStateItem(
      id: 'locationAndDns',
      layer: 'environment',
      title: '系统定位与远端解析',
      phaseLabel: (host?.locationServicesState ?? 'unknown') == 'off'
          ? '定位已关 · 远端解析'
          : ((host?.locationServicesState ?? 'unknown') == 'unknown'
                ? '远端加密解析'
                : '定位开启（留意）'),
      severity: (host?.locationServicesState ?? 'unknown') == 'off'
          ? 'ok'
          : 'idle',
      summary: 'AI 域名经专口与隧道加密 DoH 在远端出口解析，且从不向系统申请地理定位权限',
      technicalHint: 'AI 域名强制绑定加密 DoH 隧道解析与远端 CONNECT',
    ),
  ];

  AiDefenseLayerSummary buildLayer(
    String id,
    String title,
    String okSub,
    String warnSub,
  ) {
    final items = domains.where((d) => d.layer == id).toList();
    final passed = items
        .where((d) => d.severity == 'ok' || d.severity == 'idle')
        .length;
    final strictOk = items.where((d) => d.severity == 'ok').length;
    final hasBad = items.any((d) => d.severity == 'bad');
    final hasWarn = items.any((d) => d.severity == 'warn');
    final sev = hasBad ? 'bad' : (hasWarn ? 'warn' : 'ok');
    return AiDefenseLayerSummary(
      id: id,
      title: title,
      subtitle: !hasBad && !hasWarn ? okSub : warnSub,
      passed: id == 'channel' ? strictOk : passed,
      total: items.length,
      severity: sev,
    );
  }

  final defenseLayers = <AiDefenseLayerSummary>[
    buildLayer('channel', '通道锁死', '专口·熔断·防穿透全绿', '待开启或修复专口'),
    buildLayer('isolation', '应用隔离', '沙盒·子进程防线就绪', '可一键同步命令行沙盒'),
    buildLayer('environment', '环境纯净', '零 IPv6 与定位暴露', '存在环境特征提醒'),
  ];

  // Local 8-signal 100-weight risk attribution (merge live channel state onto host signals).
  final localSignals = host != null && host.localRiskSignals.isNotEmpty
      ? [
          for (final sig in host.localRiskSignals)
            if (sig.id == 'udp443')
              AiLocalRiskSignal(
                id: sig.id,
                title: sig.title,
                weight: sig.weight,
                penalty: portOpen ? 0 : 12,
                visibilityLabel: sig.visibilityLabel,
                severity: portOpen ? 'ok' : 'warn',
                observedValue: portOpen ? 'UDP 443 已封死' : '待开启护航',
                detail: portOpen
                    ? '顶层规则与专口双重封死 AI 域名 UDP 443，配合 --disable-quic 阻断 QUIC 穿透。'
                    : '开启 AI 护航后将自动阻断 UDP 443 暗道。',
                fixCommand: portOpen ? null : 'enable-shield',
                fixLabel: portOpen ? null : '一键开启护航',
              )
            else if (sig.id == 'dns')
              AiLocalRiskSignal(
                id: sig.id,
                title: sig.title,
                weight: sig.weight,
                penalty: portOpen ? 0 : 6,
                visibilityLabel: sig.visibilityLabel,
                severity: portOpen ? 'ok' : 'warn',
                observedValue: portOpen ? '专口远端解析' : '待开启专口',
                detail: portOpen
                    ? '所有经专口发出的 AI 请求均在远端节点解析域名。'
                    : '开启专口后自动启用远端域名解析。',
              )
            else
              sig,
        ]
      : <AiLocalRiskSignal>[
          AiLocalRiskSignal(
            id: 'udp443',
            title: 'UDP 443 / QUIC 防穿透',
            weight: 30,
            penalty: portOpen ? 0 : 12,
            visibilityLabel: 'AI 平台可见',
            severity: portOpen ? 'ok' : 'warn',
            observedValue: portOpen ? '已生效' : '待开启',
            detail: '禁止 UDP 穿透可防止客户端静默绕过代理直连。',
            fixCommand: portOpen ? null : 'enable-shield',
            fixLabel: portOpen ? null : '一键开启护航',
          ),
        ];

  final localPenalty = localSignals.fold<int>(0, (acc, s) => acc + s.penalty);
  final localRiskGrade = localPenalty >= 36
      ? '高风险'
      : (localPenalty >= 14 ? '中低留意' : '极低风险');

  // Root-Cause Collapsing Diagnosis
  final baselines = <String>[
    if (summary.isRunning) '代理核心在线',
    if ((host?.ipv6EnabledCount ?? 0) == 0) '网卡无公网 IPv6 旁路',
    if (cfg.blockAgentTelemetryDomains) '遥测精确阻断就绪',
    if (host?.sandboxInstalled == true) '命令行内核沙盒就绪',
    if ((host?.shellClobberCount ?? 0) == 0) 'Shell 代理零冲突',
  ];

  final causes = <AiRootCauseItem>[];
  if (!summary.enabled || !portOpen) {
    if (circuitBroken) {
      causes.add(
        const AiRootCauseItem(
          id: 'circuit_broken',
          title: '当前绑定节点不可达，已自动触发断线熔断保护',
          detail: 'AI 护航已严格阻断流量回落本地直连（0 泄漏）。请切换一个延迟正常的海外高净度节点即可立即恢复。',
          severity: 'bad',
          actionKey: 'open_defense_tab',
          actionLabel: '去切换高净度节点',
        ),
      );
    } else {
      causes.add(
        AiRootCauseItem(
          id: 'shield_disabled',
          title: 'AI 专属安全通道尚未开启',
          detail:
              '当前各项待激活提示均由此引起；点击「一键开启护航」将自动建立 :${summary.dedicatedPort} 禁 UDP 专口、固定海外出口与断线熔断。',
          severity: 'warn',
          actionKey: 'enable_shield',
          actionLabel: '一键开启 AI 护航',
        ),
      );
    }
  } else {
    if (tunBypassingAiRules) {
      causes.add(
        AiRootCauseItem(
          id: 'tun_non_rule_mode',
          title: '深度代理(TUN)当前处于「${mode.name}」模式，透明流量未走 AI 分流规则',
          detail:
              '当前专口 :${summary.dedicatedPort} 仍锁定防封节点，但未配置专口的桌面/命令行应用经 TUN 会直接走全局或直连出口；建议切回规则分流模式。',
          severity: 'warn',
          actionKey: 'switch_to_rule_mode',
          actionLabel: '一键切回规则分流',
        ),
      );
    }
    if (report != null && !report.allDomainsConsistent) {
      causes.add(
        AiRootCauseItem(
          id: 'domain_split',
          title:
              '检测到节点后台存在多出口轮换（${report.consistentDomainCount}/${report.domainChecks.length} 域同出口）',
          detail: '机场负载均衡节点会在不同域名间切换后端出口 IP，易触发登录风控；建议更换单出口固定节点。',
          severity: 'warn',
          actionKey: 'open_defense_tab',
          actionLabel: '更换固定节点',
        ),
      );
    }
    if ((host?.ipv6EnabledCount ?? 0) > 0) {
      causes.add(
        AiRootCauseItem(
          id: 'ipv6_on',
          title: '检测到 ${host!.ipv6EnabledCount} 块物理网卡开启公网 IPv6',
          detail: '双栈网络可能导致部分请求从 IPv6 旁路暴露真实地区。',
          severity: 'warn',
          actionKey: 'disable_ipv6',
          actionLabel: '一键关闭 IPv6',
        ),
      );
    }
    if (Platform.isMacOS &&
        host != null &&
        (!host.sandboxInstalled || host.installedWrappers.isEmpty)) {
      causes.add(
        const AiRootCauseItem(
          id: 'sandbox_unsynced',
          title: '命令行内核防绕路沙盒尚未同步',
          detail: '同步后可在 macOS 内核层封锁终端 CLI 外网直连与本地 DNS 泄露（不改 ~/.zshrc）。',
          severity: 'warn',
          actionKey: 'sync_sandbox',
          actionLabel: '一键同步沙盒',
        ),
      );
    }
    if ((host?.shellClobberCount ?? 0) > 0) {
      causes.add(
        AiRootCauseItem(
          id: 'shell_clobber',
          title: '${host!.shellClobberFiles.join('、')} 存在无条件代理覆盖',
          detail: '会导致 Codex 等客户端拉起登录子进程时把专口冲回日常端口。',
          severity: 'warn',
          actionKey: 'fix_clobber',
          actionLabel: '备份并防覆盖修复',
        ),
      );
    }
  }

  final rawWarnCount = domains
      .where((d) => d.severity == 'bad' || d.severity == 'warn')
      .length;
  final cascading = (rawWarnCount - causes.length).clamp(0, 20);
  final isAllClear = causes.isEmpty && protecting && !circuitBroken;

  final String diagHeadline;
  final String diagExplain;
  if (isAllClear) {
    diagHeadline = '三层防线全部就绪 · 固定专线与日常网络完全隔离';
    diagExplain = '所有核心防漏规则、专口熔断与本机隔离均在线运行，国内网站与微信直连完全不受影响。';
  } else if (causes.length == 1 && cascading > 0) {
    diagHeadline =
        '系统并无多处故障：仅 1 项待办引发了 $cascading 项连带状态提醒';
    diagExplain = causes.first.detail;
  } else if (causes.isNotEmpty) {
    diagHeadline = causes.first.title;
    diagExplain = causes.first.detail;
  } else {
    diagHeadline = '核心通道在线 · 可按需运行 12 项纯净度体检';
    diagExplain = '点击体检即可匿名核验出口住宅/机房属性与 6 大 AI 域同出口一致性。';
  }

  final diagnosis = AiRootCauseDiagnosis(
    healthyBaselines: baselines,
    primaryCauses: causes,
    cascadingCount: cascading,
    isAllClear: isAllClear,
    headline: diagHeadline,
    explanation: diagExplain,
    primaryActionKey: causes.isNotEmpty ? causes.first.actionKey : 'run_audit',
    primaryActionLabel: causes.isNotEmpty
        ? causes.first.actionLabel
        : '运行 12 项体检',
  );

  // Compute unified 0..100 Health Score & Traffic Light
  final AiTrafficLight light;
  int score;
  final String gradeLabel;
  final String stateHeadline;
  final String emotionalSub;

  if (circuitBroken) {
    light = AiTrafficLight.red;
    score = 26;
    gradeLabel = '熔断拦截';
    stateHeadline = '已断线防漏';
    emotionalSub = '节点异常已自动切断外发 · 0 条请求回落本地真实网络';
  } else if (!summary.enabled || !portOpen) {
    light = AiTrafficLight.yellow;
    score = 58 + (baselines.length * 4).clamp(0, 20);
    gradeLabel = '待开启';
    stateHeadline = '静水待命';
    emotionalSub = '基础环境正常 · 一键开启即可锁定 AI 独立安全专线';
  } else {
    score = 98;
    if (report != null && !report.allDomainsConsistent) score -= 14;
    if (report?.purity.score != null && report!.purity.score! < 70) score -= 10;
    if ((host?.ipv6EnabledCount ?? 0) > 0) score -= 8;
    if (Platform.isMacOS && host != null && !host.sandboxInstalled) score -= 4;
    if ((host?.shellClobberCount ?? 0) > 0) score -= 4;
    if ((host?.sockets.everyday ?? 0) > 0) score -= 6;
    score = score.clamp(38, 100);
    if (score >= 86 && causes.isEmpty) {
      light = AiTrafficLight.green;
      gradeLabel = score >= 93 ? '极佳' : '优良';
      stateHeadline = '三层全护航';
      emotionalSub = 'AI 独走固定海外专线 · 日常浏览分流互不干扰';
    } else {
      light = AiTrafficLight.yellow;
      gradeLabel = '可优化';
      stateHeadline = '核心在线 · 待校准';
      emotionalSub = '专口保护已生效，处理上方提醒即可达到满分闭环';
    }
  }

  // 3-Step Beginner Onboarding Progress
  final step1Done = protecting && portOpen;
  final step2Done = !Platform.isMacOS ||
      ((host?.sandboxInstalled ?? false) &&
          (host?.protectedCount ?? 0) >= (host?.installedCount ?? 0).clamp(0, 1));
  final step3Done = report != null && report.consistentDomainCount > 0;

  final onboardingSteps = <AiOnboardingStep>[
    AiOnboardingStep(
      number: 1,
      title: '点亮 AI 专属安全通道',
      subtitle: '锁定 :${summary.dedicatedPort} 禁 UDP 专口与断线熔断，不影响日常上网。',
      technicalHint: '挂载 127.0.0.1:${summary.dedicatedPort} 独立监听器与 REJECT 熔断组',
      completed: step1Done,
      isCurrent: !step1Done,
      actionKey: 'enable_shield',
      actionLabel: '一键开启护航',
    ),
    AiOnboardingStep(
      number: 2,
      title: '同步沙盒与遥测静默',
      subtitle: '给命令行套上防绕路围栏，并一键备份关闭本地遥测上报。',
      technicalHint: '生成 Seatbelt (.sb) 沙盒包装器并执行 SHA-256 备份静默',
      completed: step2Done,
      isCurrent: step1Done && !step2Done,
      actionKey: 'harden_host',
      actionLabel: '一键同步本机防线',
    ),
    AiOnboardingStep(
      number: 3,
      title: '运行 12 项纯净度与 IP 体检',
      subtitle: '匿名核验住宅/机房属性、6 域同出口与 100 权重环境归因。',
      technicalHint: '内存比对 6 域 /cdn-cgi/trace 与匿名属性布尔特征（零 IP 留存）',
      completed: step3Done,
      isCurrent: step1Done && step2Done && !step3Done,
      actionKey: 'run_audit',
      actionLabel: '开始全链路体检',
    ),
  ];

  final dedicatedMs = summary.exitDelay != null && summary.exitDelay! > 0
      ? summary.exitDelay
      : host?.dedicatedLatencyMs;

  return AiCockpitComputedState(
    healthScore: score,
    light: light,
    gradeLabel: gradeLabel,
    stateHeadline: stateHeadline,
    emotionalSubtext: emotionalSub,
    circuitTripped: circuitBroken,
    dedicatedLatencyMs: dedicatedMs,
    everydayLatencyMs: host?.everydayLatencyMs,
    sockets: host?.sockets ?? AiHostSocketSummary.zero,
    defenseLayers: defenseLayers,
    domains: domains,
    localRiskSignals: localSignals,
    localRiskPenalty: localPenalty,
    localRiskGrade: localRiskGrade,
    diagnosis: diagnosis,
    onboardingSteps: onboardingSteps,
  );
});

final aiShieldControllerProvider = Provider<AiShieldController>(
  AiShieldController.new,
);

class AiShieldController {
  final Ref ref;
  bool _disposed = false;

  AiShieldController(this.ref) {
    ref.onDispose(() => _disposed = true);
  }

  ProxyLane? _currentAiLane() {
    final key = ref.read(currentProfileIdProvider)?.toString();
    if (key == null) return null;
    for (final lane
        in ref.read(beginnerHomeProvider).profiles[key]?.lanes ??
            const <ProxyLane>[]) {
      if (lane.scene == LaneScene.ai) return lane;
    }
    return null;
  }

  SmartProxyCandidate? _pickDefaultAiCandidate() {
    final us = ref.read(smartProxyCandidatesProvider('US'));
    if (us.isNotEmpty) return us.first;
    final all = ref.read(beginnerHomeControllerProvider).laneAllCandidates();
    for (final c in all) {
      if (isAiSupportedRegion(c.countryCode) == true) return c;
    }
    return all.isEmpty ? null : all.first;
  }

  void selectTab(AiShieldSubTab tab) {
    ref.read(aiShieldRuntimeProvider.notifier).setActiveTab(tab);
    if (tab == AiShieldSubTab.logsBackups) {
      unawaited(refreshLogsAndBackups());
    }
  }

  void setInterfaceMode(AiShieldInterfaceMode mode) {
    ref.read(aiShieldRuntimeProvider.notifier).setInterfaceMode(mode);
  }

  void toggleTechnicalHints(bool enabled) {
    ref.read(aiShieldRuntimeProvider.notifier).setShowTechnicalHints(enabled);
  }

  void setOnboardingDismissed(bool dismissed) {
    ref
        .read(aiShieldRuntimeProvider.notifier)
        .setOnboardingDismissed(dismissed);
  }

  void setQuickGuideOpen(bool open) {
    ref.read(aiShieldRuntimeProvider.notifier).setQuickGuideOpen(open);
  }

  /// 执行快速根因动作路由。
  Future<void> executeQuickAction(
    String actionKey, {
    BuildContext? context,
  }) async {
    switch (actionKey) {
      case 'enable_shield':
        await enableAiShield(context: context);
        break;
      case 'open_defense_tab':
        selectTab(AiShieldSubTab.defenseChannels);
        break;
      case 'sync_sandbox':
        await syncHostSandbox();
        break;
      case 'harden_host':
        await syncHostSandbox();
        await applyHostTelemetryShield();
        break;
      case 'fix_clobber':
        await fixHostShellClobber();
        break;
      case 'disable_ipv6':
        await disableHostIpv6();
        break;
      case 'switch_to_rule_mode':
        await ref.read(setupActionProvider.notifier).changeMode(Mode.rule);
        globalState.showNotifier('已切回规则分流模式，深度代理(TUN)与 AI 护航规则协同生效');
        break;
      case 'run_audit':
      default:
        selectTab(AiShieldSubTab.purityAudit);
        await runAuditAndEnforceGate();
        break;
    }
  }

  /// 开启 AI 护航（支持端口冲突引导接管 + 并存安全模式 + 自动 12 项体检）。
  Future<bool> enableAiShield({BuildContext? context}) async {
    if (ref.read(currentProfileProvider) == null) {
      ref.read(currentPageLabelProvider.notifier).toProfiles();
      globalState.showNotifier('请先添加一个订阅配置');
      return false;
    }
    final runtimeNotifier = ref.read(aiShieldRuntimeProvider.notifier);
    if (ref.read(aiShieldRuntimeProvider).isBusy) return false;

    final existingLane = _currentAiLane();
    BeginnerProxyTarget? target = existingLane?.target;
    if (target == null) {
      final candidate = _pickDefaultAiCandidate();
      if (candidate == null) {
        globalState.showNotifier('当前订阅暂无可用节点，请先更新订阅或检查节点列表');
        return false;
      }
      target = BeginnerProxyTarget(
        groupName: candidate.groupName,
        proxyName: candidate.proxyName,
        type: BeginnerProxyTargetType.autoCountry,
        countryCode: candidate.countryCode,
      );
    }

    var shieldCfg = ref.read(aiShieldConfigProvider);
    var coexistenceMode = false;
    if (shieldCfg.dedicatedIngressEnabled) {
      final res = await _ensurePortReadyOrResolve(
        port: shieldCfg.dedicatedPort,
        context: context,
      );
      if (!res.cleared) return false;
      coexistenceMode = res.coexistenceMode;
      shieldCfg = ref.read(aiShieldConfigProvider);
    }

    runtimeNotifier.setBusy(true);
    runtimeNotifier.resetQuarantine();
    try {
      _persistAiLane(
        ProxyLane(
          scene: LaneScene.ai,
          enable: true,
          target: target,
          extraDomains: existingLane?.extraDomains ?? const [],
        ),
      );

      final wasStarted = ref.read(isStartProvider);
      bool applied;
      if (!wasStarted) {
        final detector = ref.read(aiShieldConflictDetectorProvider);
        final currentMixedPort = ref.read(patchClashConfigProvider).mixedPort;
        final mainPortConflict = await detector.inspect(
          port: currentMixedPort,
          ownedByMclash: false,
        );
        if (coexistenceMode || mainPortConflict.hasConflict) {
          coexistenceMode = true;
          if (mainPortConflict.hasConflict) {
            final bypassMixed = await detector.findAvailableBackupPort(
              preferredStart: 17890,
            );
            runtimeNotifier.recordCoexistenceMixedPortRestore(currentMixedPort);
            ref
                .read(transientMixedPortOverrideProvider.notifier)
                .setOverride(bypassMixed);
          }
          ref
              .read(patchClashConfigProvider.notifier)
              .update(
                (s) => s.copyWith(mode: Mode.rule).copyWith.tun(enable: false),
              );
          ref
              .read(networkSettingProvider.notifier)
              .update((s) => s.copyWith(systemProxy: false));
          applied = await ref
              .read(setupActionProvider.notifier)
              .updateStatus(true, isInit: !ref.read(initProvider));
        } else {
          final homeCtrl = ref.read(beginnerHomeControllerProvider);
          final dailyTarget =
              homeCtrl.targetFor(BeginnerHomeMode.daily) ?? target;
          final configured = await homeCtrl.configureMode(
            BeginnerHomeMode.daily,
            dailyTarget,
          );
          if (!configured) return false;
          applied = await ref
              .read(setupActionProvider.notifier)
              .updateStatus(true, isInit: !ref.read(initProvider));
        }
      } else {
        applied = await ref
            .read(setupActionProvider.notifier)
            .applyProfileChecked(force: true, silence: true);
      }
      if (_disposed || !applied) {
        globalState.showNotifier('AI 护航配置未能生效，请检查本地端口或订阅状态');
        return false;
      }

      if (shieldCfg.dedicatedIngressEnabled) {
        runtimeNotifier.recordActivePort(shieldCfg.dedicatedPort);
      }
      runtimeNotifier.pushEvent(
        severity: 'ok',
        title: coexistenceMode
            ? '已开启无感并存体验模式 · 专口 :${shieldCfg.dedicatedPort}'
            : 'AI 护航已开启 · 专口 :${shieldCfg.dedicatedPort}',
        detail: '锁定节点：${target.proxyName}',
      );
      ref.read(checkIpNumProvider.notifier).add();
      globalState.showNotifier(
        coexistenceMode
            ? '已开启并存体验模式 · 专口 :${shieldCfg.dedicatedPort}（未改动现有系统代理）'
            : (wasStarted
                  ? 'AI 护航已开启 · 专口 :${shieldCfg.dedicatedPort}'
                  : '已联动开启日常代理与 AI 护航专口 :${shieldCfg.dedicatedPort}'),
      );

      unawaited(refreshHostStatus());
      if (shieldCfg.autoVerifyPurityOnSwitch) {
        unawaited(runAuditAndEnforceGate());
      }
      return true;
    } finally {
      if (!_disposed) runtimeNotifier.setBusy(false);
    }
  }

  Future<void> disableAiShield() async {
    final runtimeNotifier = ref.read(aiShieldRuntimeProvider.notifier);
    if (ref.read(aiShieldRuntimeProvider).isBusy) return;
    final existingLane = _currentAiLane();
    if (existingLane == null || !existingLane.enable) return;
    runtimeNotifier.setBusy(true);
    try {
      _persistAiLane(existingLane.copyWith(enable: false));
      await ref
          .read(setupActionProvider.notifier)
          .applyProfileChecked(force: true, silence: true);
      runtimeNotifier.recordActivePort(null);
      runtimeNotifier.recordConflict(null);
      runtimeNotifier.pushEvent(
        severity: 'idle',
        title: 'AI 护航已手动关闭',
        detail: '专属监听端口已释放，恢复常规分流。',
      );
      ref.read(checkIpNumProvider.notifier).add();
      globalState.showNotifier('AI 护航已关闭');
      unawaited(refreshHostStatus());
    } finally {
      if (!_disposed) runtimeNotifier.setBusy(false);
    }
  }

  Future<void> selectAiNode(
    SmartProxyCandidate candidate, {
    BuildContext? context,
  }) async {
    final runtimeNotifier = ref.read(aiShieldRuntimeProvider.notifier);
    final existing = _currentAiLane();
    final target = BeginnerProxyTarget(
      groupName: candidate.groupName,
      proxyName: candidate.proxyName,
      type: BeginnerProxyTargetType.autoCountry,
      countryCode: candidate.countryCode,
    );
    runtimeNotifier.resetQuarantine();
    if (existing == null || !existing.enable) {
      _persistAiLane(
        ProxyLane(
          scene: LaneScene.ai,
          enable: false,
          target: target,
          extraDomains: existing?.extraDomains ?? const [],
        ),
      );
      await enableAiShield(context: context);
      return;
    }

    runtimeNotifier.setBusy(true);
    try {
      _persistAiLane(existing.copyWith(target: target));
      final applied = await ref
          .read(setupActionProvider.notifier)
          .applyProfileChecked(force: true, silence: true);
      if (_disposed || !applied) return;
      runtimeNotifier.pushEvent(
        severity: 'ok',
        title: '已切换固定海外节点',
        detail: '${candidate.countryCode} · ${candidate.proxyName}',
      );
      ref.read(checkIpNumProvider.notifier).add();
      globalState.showNotifier('AI 护航出口已切换至 ${candidate.proxyName}');
      if (ref.read(aiShieldConfigProvider).autoVerifyPurityOnSwitch &&
          ref.read(isStartProvider)) {
        unawaited(runAuditAndEnforceGate());
      }
    } finally {
      if (!_disposed) runtimeNotifier.setBusy(false);
    }
  }

  Future<bool> updateShieldConfig(
    AiShieldConfig Function(AiShieldConfig current) transform, {
    BuildContext? context,
  }) async {
    final previous = ref.read(aiShieldConfigProvider);
    final next = transform(previous);
    if (next == previous) return true;

    final laneEnabled = _currentAiLane()?.enable == true;
    final runtimeNotifier = ref.read(aiShieldRuntimeProvider.notifier);
    if (laneEnabled &&
        next.dedicatedIngressEnabled &&
        (!previous.dedicatedIngressEnabled ||
            next.dedicatedPort != previous.dedicatedPort)) {
      final res = await _ensurePortReadyOrResolve(
        port: next.dedicatedPort,
        context: context,
      );
      if (!res.cleared) return false;
    }

    final resolvedNext =
        next.dedicatedPort != ref.read(aiShieldConfigProvider).dedicatedPort &&
            previous.dedicatedPort !=
                ref.read(aiShieldConfigProvider).dedicatedPort
        ? transform(ref.read(aiShieldConfigProvider))
        : next;

    ref
        .read(beginnerHomeProvider.notifier)
        .update((state) => state.copyWith(aiShield: resolvedNext));

    if (laneEnabled && ref.read(isStartProvider)) {
      runtimeNotifier.setBusy(true);
      try {
        final applied = await ref
            .read(setupActionProvider.notifier)
            .applyProfileChecked(force: true, silence: true);
        if (_disposed || !applied) return false;
        runtimeNotifier.recordActivePort(
          resolvedNext.dedicatedIngressEnabled
              ? resolvedNext.dedicatedPort
              : null,
        );
        if (resolvedNext.autoVerifyPurityOnSwitch &&
            resolvedNext.dedicatedIngressEnabled) {
          unawaited(runAuditAndEnforceGate());
        }
      } finally {
        if (!_disposed) runtimeNotifier.setBusy(false);
      }
    }
    return true;
  }

  /// 执行完整 12 项全链路风控体检（6 域同出口 + 匿名 IP 纯净度透视 + 4 项内核沙盒实测 + 100 权重环境归因）。
  Future<AiShieldAuditReport?> runAuditAndEnforceGate() async {
    final runtime = ref.read(aiShieldRuntimeProvider);
    if (runtime.isAuditing) return runtime.latestReport;
    final runtimeNotifier = ref.read(aiShieldRuntimeProvider.notifier);
    final cfg = ref.read(aiShieldConfigProvider);
    final routeGroup =
        ref.read(activeLaneRoutesProvider)[LaneScene.ai] ??
        kAiShieldBaseGroupName;
    final groups = ref.read(groupsProvider);
    final currentExit = groups.getGroup(routeGroup) != null
        ? resolveLaneExit(routeGroup, groups)
        : _currentAiLane()?.target?.proxyName;
    final mode = ref.read(patchClashConfigProvider).mode;

    runtimeNotifier.setAuditing(
      true,
      progress: 0.14,
      stepLabel: '步骤 1/4 · 正在采样本机硬件网卡、系统环境与内核沙盒探针…',
    );
    try {
      final bridge = ref.read(aiHostProtectionBridgeProvider);
      if (bridge.isSidecarAvailable) {
        final everydayPort = ref.read(patchClashConfigProvider).mixedPort;
        final results = await Future.wait([
          bridge.queryStatus(port: cfg.dedicatedPort, everydayPort: everydayPort),
          bridge.auditSandbox(port: cfg.dedicatedPort, everydayPort: everydayPort),
        ]);
        if (!_disposed) {
          final snap = results[0] as AiHostProtectionSnapshot?;
          final sb = results[1] as AiSandboxAuditSnapshot?;
          if (snap != null) runtimeNotifier.recordHostSnapshot(snap);
          if (sb != null) runtimeNotifier.recordSandboxAudit(sb);
        }
      }

      if (_disposed) return null;
      runtimeNotifier.setAuditStep(
        0.52,
        '步骤 2/4 · 正在经专口 :${cfg.dedicatedPort} 并发探测 6 大核心 AI 域与匿名线路属性…',
      );

      final report = await ref
          .read(aiShieldAuditServiceProvider)
          .runAudit(
            port: cfg.dedicatedPort,
            currentGroupExit: currentExit,
            dedicatedIngressEnabled: cfg.dedicatedIngressEnabled,
            allowAnonymousPurityCheck: cfg.allowAnonymousPurityCheck,
            isNonRuleMode: mode != Mode.rule,
          );
      if (_disposed) return report;

      runtimeNotifier.setAuditStep(
        0.90,
        '步骤 3/4 · 正在汇总 100 权重本机环境归因与备线洁净度门禁…',
      );
      runtimeNotifier.recordAuditReport(report);
      sampleLiveTelemetryTick();

      final pinnedName = _currentAiLane()?.target?.proxyName;
      if (cfg.allowSameCountryFailover &&
          currentExit != null &&
          currentExit != 'REJECT' &&
          pinnedName != null &&
          currentExit != pinnedName &&
          !report.isFailoverEligible) {
        runtimeNotifier.quarantineProxy(currentExit);
        await ref
            .read(setupActionProvider.notifier)
            .applyProfileChecked(force: true, silence: true);
        runtimeNotifier.pushEvent(
          severity: 'bad',
          title: '不合格备线已自动隔离熔断',
          detail: '备线「$currentExit」纯净度未达标，已阻断回落。',
        );
        globalState.showNotifier(
          '备线「$currentExit」纯净度未达标，已自动隔离并触发防漏保护',
        );
      }
      return report;
    } catch (_) {
      if (!_disposed) runtimeNotifier.setAuditing(false);
      return null;
    }
  }

  Future<void> copyRedactedAuditReport() async {
    final runtime = ref.read(aiShieldRuntimeProvider);
    final cockpit = ref.read(aiCockpitComputedProvider);
    final report = runtime.latestReport;
    if (report == null) {
      globalState.showNotifier('请先点击运行一次全链路体检后再复制报告');
      return;
    }
    final topIssues = cockpit.localRiskSignals
        .where((s) => s.penalty > 0)
        .take(2)
        .map((s) => '${s.title}(-${s.penalty}分)')
        .toList();
    final sb = runtime.sandboxAudit;
    final text = report.toRedactedReportText(
      localPenalty: cockpit.localRiskPenalty,
      localRiskGrade: cockpit.localRiskGrade,
      topIssues: topIssues,
      sandboxPassCount: sb?.passCount ?? (runtime.hostSnapshot?.sandboxInstalled == true ? 4 : 0),
      sandboxTotalCount: sb?.checks.length ?? 4,
    );
    await Clipboard.setData(ClipboardData(text: text));
    globalState.showNotifier('已复制 12 项脱敏体检报告（不含任何明文 IP）');
  }

  Future<void> copyShellProxyEnv() async {
    final port = ref.read(aiShieldConfigProvider).dedicatedPort;
    final cmd = ref.read(aiHostProtectionBridgeProvider).buildShellProxyExport(
      port,
    );
    await Clipboard.setData(ClipboardData(text: cmd));
    globalState.showNotifier('已复制终端专口代理命令（127.0.0.1:$port）');
  }

  Future<void> copySafeZshrcSnippet() async {
    final everydayPort = ref.read(patchClashConfigProvider).mixedPort;
    final text = ref
        .read(aiHostProtectionBridgeProvider)
        .buildSafeZshrcSnippet(everydayPort);
    await Clipboard.setData(ClipboardData(text: text));
    globalState.showNotifier(
      Platform.isWindows
          ? '已复制 PowerShell Profile 防覆盖代理写法'
          : '已复制 ~/.zshrc 防覆盖代理写法',
    );
  }

  Future<void> copyCliWrapperCommand(String cliName) async {
    final host = ref.read(aiShieldRuntimeProvider).hostSnapshot;
    final dir = host?.wrappersDirPath ?? '';
    if (dir.isNotEmpty && (host?.installedWrappers.contains(cliName) ?? false)) {
      await Clipboard.setData(ClipboardData(text: "'$dir/$cliName'"));
      globalState.showNotifier('已复制 $cliName 内核沙盒安全启动命令');
      return;
    }
    await copyShellProxyEnv();
  }

  /// 刷新主机状态并压入实时示波器采样点。
  Future<AiHostProtectionSnapshot?> refreshHostStatus({
    bool recordOscilloscopeSample = true,
  }) async {
    final bridge = ref.read(aiHostProtectionBridgeProvider);
    final runtimeNotifier = ref.read(aiShieldRuntimeProvider.notifier);
    final port = ref.read(aiShieldConfigProvider).dedicatedPort;
    final everydayPort = ref.read(patchClashConfigProvider).mixedPort;
    final snap = await bridge.queryStatus(port: port, everydayPort: everydayPort);
    if (!_disposed && snap != null) {
      runtimeNotifier.recordHostSnapshot(snap);
    }
    if (!_disposed && recordOscilloscopeSample) {
      sampleLiveTelemetryTick();
    }
    return snap;
  }

  void sampleLiveTelemetryTick() {
    if (_disposed) return;
    final cockpit = ref.read(aiCockpitComputedProvider);
    final sock = cockpit.sockets;
    ref.read(aiShieldRuntimeProvider.notifier).appendTelemetrySample(
      AiTelemetrySample(
        at: DateTime.now(),
        dedicatedLatencyMs: cockpit.circuitTripped
            ? null
            : cockpit.dedicatedLatencyMs,
        everydayLatencyMs: cockpit.everydayLatencyMs,
        dedicatedSockets: sock.dedicated,
        localSockets: sock.local,
        everydaySockets: sock.everyday,
        leakSockets: sock.offGuard,
        light: cockpit.light,
      ),
    );
  }

  Future<AiHostActionOutcome> applyHostTelemetryShield() async {
    final bridge = ref.read(aiHostProtectionBridgeProvider);
    final runtimeNotifier = ref.read(aiShieldRuntimeProvider.notifier);
    if (ref.read(aiShieldRuntimeProvider).isHostBusy) {
      return const AiHostActionOutcome(
        ok: false,
        title: '操作处理中',
        detail: '请等待当前本机防线任务完成。',
      );
    }
    runtimeNotifier.setHostBusy(true);
    try {
      final port = ref.read(aiShieldConfigProvider).dedicatedPort;
      final res = await bridge.applyTelemetryShield(port: port);
      await refreshHostStatus();
      runtimeNotifier.pushEvent(
        severity: res.ok ? 'ok' : 'warn',
        title: res.title,
        detail: res.detail,
      );
      globalState.showNotifier(res.title);
      return res;
    } finally {
      if (!_disposed) runtimeNotifier.setHostBusy(false);
    }
  }

  Future<AiHostActionOutcome> restoreHostTelemetryBaseline() async {
    final bridge = ref.read(aiHostProtectionBridgeProvider);
    final runtimeNotifier = ref.read(aiShieldRuntimeProvider.notifier);
    if (ref.read(aiShieldRuntimeProvider).isHostBusy) {
      return const AiHostActionOutcome(
        ok: false,
        title: '操作处理中',
        detail: '请等待当前本机防线任务完成。',
      );
    }
    runtimeNotifier.setHostBusy(true);
    try {
      final res = await bridge.restoreTelemetryBaseline();
      await refreshHostStatus();
      runtimeNotifier.pushEvent(
        severity: res.ok ? 'ok' : 'warn',
        title: res.title,
        detail: res.detail,
      );
      globalState.showNotifier(res.title);
      return res;
    } finally {
      if (!_disposed) runtimeNotifier.setHostBusy(false);
    }
  }

  Future<AiHostActionOutcome> importLegacyHostBackups() async {
    final bridge = ref.read(aiHostProtectionBridgeProvider);
    final runtimeNotifier = ref.read(aiShieldRuntimeProvider.notifier);
    runtimeNotifier.setHostBusy(true);
    try {
      final res = await bridge.importLegacyBackups();
      await refreshHostStatus();
      globalState.showNotifier(res.title);
      return res;
    } finally {
      if (!_disposed) runtimeNotifier.setHostBusy(false);
    }
  }

  Future<AiHostActionOutcome> toggleSingleTelemetryAgent(
    String agentId,
    bool enabled,
  ) async {
    final bridge = ref.read(aiHostProtectionBridgeProvider);
    final runtimeNotifier = ref.read(aiShieldRuntimeProvider.notifier);
    runtimeNotifier.setHostBusy(true);
    try {
      final port = ref.read(aiShieldConfigProvider).dedicatedPort;
      final res = await bridge.toggleAgentInShield(
        agentId: agentId,
        enabled: enabled,
        port: port,
      );
      await refreshHostStatus();
      globalState.showNotifier(res.title);
      return res;
    } finally {
      if (!_disposed) runtimeNotifier.setHostBusy(false);
    }
  }

  Future<AiHostActionOutcome> toggleClaudeStrictMode(bool enabled) async {
    final bridge = ref.read(aiHostProtectionBridgeProvider);
    final runtimeNotifier = ref.read(aiShieldRuntimeProvider.notifier);
    runtimeNotifier.setHostBusy(true);
    try {
      final port = ref.read(aiShieldConfigProvider).dedicatedPort;
      final res = await bridge.setClaudeStrictMode(
        enabled: enabled,
        port: port,
      );
      await refreshHostStatus();
      globalState.showNotifier(res.title);
      return res;
    } finally {
      if (!_disposed) runtimeNotifier.setHostBusy(false);
    }
  }

  Future<void> confirmManualAgentPrivacy(
    String agentId,
    bool confirmed,
  ) async {
    final bridge = ref.read(aiHostProtectionBridgeProvider);
    final res = await bridge.confirmManualPrivacy(
      agentId: agentId,
      confirmed: confirmed,
    );
    await refreshHostStatus(recordOscilloscopeSample: false);
    globalState.showNotifier(res.title);
  }

  Future<AiHostActionOutcome> syncHostSandbox({
    bool? enable,
    bool? allowLocalhostDev,
  }) async {
    final bridge = ref.read(aiHostProtectionBridgeProvider);
    final runtimeNotifier = ref.read(aiShieldRuntimeProvider.notifier);
    runtimeNotifier.setHostBusy(true);
    try {
      final port = ref.read(aiShieldConfigProvider).dedicatedPort;
      final everydayPort = ref.read(patchClashConfigProvider).mixedPort;
      final res = await bridge.syncSandbox(
        port: port,
        everydayPort: everydayPort,
        enable: enable,
        allowLocalhostDev: allowLocalhostDev,
      );
      final sb = await bridge.auditSandbox(
        port: port,
        everydayPort: everydayPort,
      );
      if (!_disposed && sb != null) {
        runtimeNotifier.recordSandboxAudit(sb);
      }
      await refreshHostStatus();
      runtimeNotifier.pushEvent(
        severity: res.ok ? 'ok' : 'warn',
        title: res.title,
        detail: res.detail,
      );
      globalState.showNotifier(res.title);
      return res;
    } finally {
      if (!_disposed) runtimeNotifier.setHostBusy(false);
    }
  }

  Future<AiHostActionOutcome> fixHostShellClobber() async {
    final bridge = ref.read(aiHostProtectionBridgeProvider);
    final runtimeNotifier = ref.read(aiShieldRuntimeProvider.notifier);
    runtimeNotifier.setHostBusy(true);
    try {
      final res = await bridge.fixShellClobber();
      await refreshHostStatus();
      runtimeNotifier.pushEvent(
        severity: res.ok ? 'ok' : 'warn',
        title: res.title,
        detail: res.detail,
      );
      globalState.showNotifier(res.title);
      return res;
    } finally {
      if (!_disposed) runtimeNotifier.setHostBusy(false);
    }
  }

  Future<AiHostActionOutcome> disableHostIpv6() async {
    final bridge = ref.read(aiHostProtectionBridgeProvider);
    final runtimeNotifier = ref.read(aiShieldRuntimeProvider.notifier);
    runtimeNotifier.setHostBusy(true);
    try {
      final res = await bridge.disableHardwareIpv6();
      await refreshHostStatus();
      globalState.showNotifier(res.title);
      return res;
    } finally {
      if (!_disposed) runtimeNotifier.setHostBusy(false);
    }
  }

  Future<void> openMacosNetworkSettings() async {
    if (!Platform.isMacOS) return;
    try {
      await Process.run('/usr/bin/open', [
        'x-apple.systempreferences:com.apple.Network-Settings.extension',
      ]);
    } catch (_) {}
  }

  Future<void> openExternalUrl(String url) async {
    if (!Platform.isMacOS) return;
    try {
      await Process.run('/usr/bin/open', [url]);
    } catch (_) {}
  }

  Future<void> revealFinderPath(String path) async {
    if (!Platform.isMacOS || path.isEmpty) return;
    try {
      await Process.run('/usr/bin/open', [path]);
    } catch (_) {}
  }

  Future<AiHostActionOutcome> launchProtectedHostApp(String appId) async {
    final bridge = ref.read(aiHostProtectionBridgeProvider);
    final runtimeNotifier = ref.read(aiShieldRuntimeProvider.notifier);
    runtimeNotifier.setHostBusy(true);
    try {
      final port = ref.read(aiShieldConfigProvider).dedicatedPort;
      final res = await bridge.launchProtectedApp(
        appId: appId,
        requirePort: port,
      );
      await refreshHostStatus();
      globalState.showNotifier(res.title);
      return res;
    } finally {
      if (!_disposed) runtimeNotifier.setHostBusy(false);
    }
  }

  Future<AiHostActionOutcome> toggleDesktopTakeover(bool enable) async {
    final bridge = ref.read(aiHostProtectionBridgeProvider);
    final runtimeNotifier = ref.read(aiShieldRuntimeProvider.notifier);
    runtimeNotifier.setHostBusy(true);
    try {
      final port = ref.read(aiShieldConfigProvider).dedicatedPort;
      final res = await bridge.setDesktopTakeover(enable: enable, port: port);
      await refreshHostStatus();
      globalState.showNotifier(res.title);
      return res;
    } finally {
      if (!_disposed) runtimeNotifier.setHostBusy(false);
    }
  }

  Future<AiHostActionOutcome> safeRestartHostAgent(
    AiHostAgentStatus agent, {
    BuildContext? context,
  }) async {
    return safeRestartById(
      targetId: agent.relaunchTargetId ?? agent.id,
      displayName: agent.displayName,
      isActiveCurrentIde: agent.isActiveCurrentIde,
    );
  }

  Future<AiHostActionOutcome> safeRestartById({
    required String targetId,
    required String displayName,
    required bool isActiveCurrentIde,
  }) async {
    final bridge = ref.read(aiHostProtectionBridgeProvider);
    final runtimeNotifier = ref.read(aiShieldRuntimeProvider.notifier);
    var allowSelfRestart = false;

    if (isActiveCurrentIde) {
      final confirmed = await globalState.showMessage(
        title: '确认安全重启 $displayName？',
        message: const TextSpan(
          text:
              '重启该客户端会中断正在运行的 AI 对话与未保存编辑。\n\n'
              '请先确认当前工作已保存；点击「确认重启」后将在 AI 专口门控保护下优雅退出并重拉起。',
        ),
        confirmText: '确认重启',
        cancelText: '暂不重启',
      );
      if (confirmed != true) {
        return const AiHostActionOutcome(
          ok: false,
          title: '已取消重启',
          detail: '当前运行中的会话保持不中断。',
        );
      }
      allowSelfRestart = true;
    }

    runtimeNotifier.setHostBusy(true);
    try {
      final port = ref.read(aiShieldConfigProvider).dedicatedPort;
      final res = await bridge.restartAgent(
        agentId: targetId,
        requirePort: port,
        allowSelfRestart: allowSelfRestart,
      );
      await refreshHostStatus();
      globalState.showNotifier(res.title);
      return res;
    } finally {
      if (!_disposed) runtimeNotifier.setHostBusy(false);
    }
  }

  Future<void> refreshLogsAndBackups() async {
    final bridge = ref.read(aiHostProtectionBridgeProvider);
    if (!bridge.isSidecarAvailable) return;
    final snap = await bridge.queryLogsAndBackups();
    if (!_disposed && snap != null) {
      ref.read(aiShieldRuntimeProvider.notifier).recordLogsSnapshot(snap);
    }
  }

  Future<void> clearHostLogs() async {
    final bridge = ref.read(aiHostProtectionBridgeProvider);
    if (!bridge.isSidecarAvailable) return;
    final snap = await bridge.clearLogs();
    if (!_disposed && snap != null) {
      ref.read(aiShieldRuntimeProvider.notifier).recordLogsSnapshot(snap);
      globalState.showNotifier('已清空今日诊断日志');
    }
  }

  void _persistAiLane(ProxyLane lane) {
    final key = ref.read(currentProfileIdProvider)?.toString();
    if (key == null) return;
    ref.read(beginnerHomeProvider.notifier).update((state) {
      final profiles = Map<String, BeginnerProfilePreset>.from(state.profiles);
      final preset = profiles[key] ?? const BeginnerProfilePreset();
      final lanes = List<ProxyLane>.from(preset.lanes)
        ..removeWhere((l) => l.scene == LaneScene.ai)
        ..add(lane);
      profiles[key] = preset.copyWith(lanes: lanes);
      return state.copyWith(profiles: profiles);
    });
  }

  Future<({bool cleared, bool coexistenceMode})> _ensurePortReadyOrResolve({
    required int port,
    BuildContext? context,
  }) async {
    final detector = ref.read(aiShieldConflictDetectorProvider);
    final runtimeNotifier = ref.read(aiShieldRuntimeProvider.notifier);

    while (true) {
      final isOwned =
          ref.read(isStartProvider) &&
          ref.read(aiShieldRuntimeProvider).activeDedicatedPort == port;
      final conflict = await detector.inspect(
        port: port,
        ownedByMclash: isOwned,
      );
      if (!conflict.hasConflict) {
        runtimeNotifier.recordConflict(null);
        return (cleared: true, coexistenceMode: false);
      }
      runtimeNotifier.recordConflict(conflict);
      final uiContext = context ?? globalState.navigatorKey.currentContext;
      if (uiContext == null || !uiContext.mounted) {
        globalState.showNotifier(
          '端口 :$port 正被「${conflict.ownerLabel}」占用，请先释放或前往 AI 护航页切换备用端口',
        );
        return (cleared: false, coexistenceMode: false);
      }

      final decision = await showAiPortConflictSheet(uiContext, conflict);
      if (decision == AiConflictDecision.retryTakeover) {
        continue;
      }
      if (decision == AiConflictDecision.useBackupPort) {
        ref
            .read(beginnerHomeProvider.notifier)
            .update(
              (state) => state.copyWith(
                aiShield: state.aiShield.copyWith(
                  dedicatedPort: conflict.suggestedBackupPort,
                ),
              ),
            );
        runtimeNotifier.recordConflict(null);
        return (cleared: true, coexistenceMode: true);
      }
      return (cleared: false, coexistenceMode: false);
    }
  }
}

Future<AiConflictDecision?> showAiPortConflictSheet(
  BuildContext context,
  AiPortConflictInfo conflict,
) {
  return showModalBottomSheet<AiConflictDecision>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (sheetCtx) {
      final theme = MorewaterTheme.of(sheetCtx);
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: MorewaterPanel(
            active: true,
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    MorewaterShieldGlyph(
                      size: 24,
                      color: theme.sand,
                      active: true,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        '检测到 AI 专口 :${conflict.port} 正被占用',
                        style: Theme.of(sheetCtx).textTheme.titleMedium
                            ?.copyWith(
                              color: theme.ink,
                              fontWeight: FontWeight.w700,
                            ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  '当前本机「${conflict.ownerLabel}」正在监听 127.0.0.1:${conflict.port}。'
                  '为防止端口抢占导致正在进行的连接中断，请选择接管方式：',
                  style: Theme.of(sheetCtx).textTheme.bodyMedium?.copyWith(
                    color: theme.soft,
                    height: 1.45,
                  ),
                ),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: theme.glow,
                      foregroundColor: const Color(0xFF041017),
                      padding: const EdgeInsets.symmetric(vertical: 13),
                    ),
                    onPressed: () => Navigator.of(
                      sheetCtx,
                    ).pop(AiConflictDecision.useBackupPort),
                    child: Text(
                      '使用空闲备用专口 :${conflict.suggestedBackupPort} 并存开启（不断开现有连接）',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: theme.ink,
                      side: BorderSide(color: theme.line),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                    ),
                    onPressed: () => Navigator.of(
                      sheetCtx,
                    ).pop(AiConflictDecision.retryTakeover),
                    child: Text(
                      '我已退出 ${conflict.ownerLabel}，立即接管 :${conflict.port}',
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    onPressed: () =>
                        Navigator.of(sheetCtx).pop(AiConflictDecision.cancel),
                    child: Text('暂不开启', style: TextStyle(color: theme.muted)),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

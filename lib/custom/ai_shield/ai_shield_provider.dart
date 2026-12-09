import 'dart:async';
import 'dart:convert' show jsonDecode, jsonEncode, utf8;
import 'dart:io' show Directory, File, FileMode, Platform, Process;

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/custom/custom.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/lane_routes.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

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
  final DateTime? transitionGraceUntil;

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
    this.transitionGraceUntil,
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
    DateTime? transitionGraceUntil,
    bool clearTransitionGrace = false,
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
      transitionGraceUntil: clearTransitionGrace
          ? null
          : (transitionGraceUntil ?? this.transitionGraceUntil),
    );
  }
}

final aiShieldAuditServiceProvider = Provider<AiShieldAuditService>(
  (_) => AiShieldAuditService(),
);

final aiShieldConflictDetectorProvider = Provider<AiShieldConflictDetector>(
  (_) => AiShieldConflictDetector(),
);

final aiShieldSystemProvider = Provider<System>((_) => system);

typedef AiExternalTunDetector = Future<String?> Function({
  required bool mclashTunActive,
});

final aiExternalTunDetectorProvider = Provider<AiExternalTunDetector>(
  (_) => AiShieldConflictDetector.detectExternalTunConflict,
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
  int _explicitProfileSwitchDepth = 0;
  int? _setupHandledForProfileId;

  bool get isInExplicitProfileSwitch => _explicitProfileSwitchDepth > 0;

  void beginExplicitProfileSwitch() {
    _explicitProfileSwitchDepth++;
  }

  void endExplicitProfileSwitch({int? handledProfileId}) {
    if (_explicitProfileSwitchDepth > 0) {
      _explicitProfileSwitchDepth--;
    }
    if (handledProfileId != null) {
      _setupHandledForProfileId = handledProfileId;
    }
  }

  bool consumeSetupHandledForProfile(int? profileId) {
    if (profileId != null && _setupHandledForProfileId == profileId) {
      _setupHandledForProfileId = null;
      return true;
    }
    return false;
  }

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
        final graceUntil = DateTime.now().add(const Duration(seconds: 12));
        final key = ref.read(currentProfileIdProvider)?.toString();
        final homeProps = ref.read(beginnerHomeProvider);
        final aiEnabled =
            key != null &&
            (homeProps.profiles[key]?.lanes.any(
                  (l) => l.scene == LaneScene.ai && l.enable,
                ) ??
                false);
        if (aiEnabled && homeProps.aiShield.dedicatedIngressEnabled) {
          final effectivePort =
              ref.read(transientAiPortOverrideProvider) ??
              homeProps.aiShield.dedicatedPort;
          state = state.copyWith(
            activeDedicatedPort: effectivePort,
            clearConflict: true,
            transitionGraceUntil: graceUntil,
          );
        } else {
          state = state.copyWith(transitionGraceUntil: graceUntil);
        }
        Future<void>.delayed(const Duration(seconds: 12), () {
          if (ref.mounted && state.transitionGraceUntil == graceUntil) {
            state = state.copyWith(clearTransitionGrace: true);
          }
        });
      }
    });

    // 跨订阅被动切换交接监听：仅当用户在「订阅」页被动点击切换配置（非显式跨配置事务且目标尚未开启 AI 专线）时触发，
    // 严格避开 SmartProxy 容灾、BeginnerHome 跨厂商切换与主动导入事务，彻底消除并发 _setupGeneration 竞态！
    ref.listen<int?>(currentProfileIdProvider, (prev, next) {
      if (prev == null || next == null || prev == next) return;
      markTransitionGrace();
      if (isInExplicitProfileSwitch ||
          beginnerHomeOperationNotifier.value != null) {
        return;
      }
      final homeProps = ref.read(beginnerHomeProvider);
      if (!homeProps.aiShield.autoHandoverOnProfileSwitch) return;
      ProxyLane? prevLane;
      for (final l
          in homeProps.profiles['$prev']?.lanes ?? const <ProxyLane>[]) {
        if (l.scene == LaneScene.ai) {
          prevLane = l;
          break;
        }
      }
      if (prevLane == null || !prevLane.enable) return;

      final nextHasEnabledAi =
          homeProps.profiles['$next']?.lanes.any(
            (l) => l.scene == LaneScene.ai && l.enable,
          ) ==
          true;
      if (nextHasEnabledAi) {
        // 目标配置已显式持有 AI 护航状态（如 SmartProxy 容灾或主动跨配置写入），不插手进行中的事务。
        return;
      }

      final capturedPrev = prevLane;
      Future.microtask(() {
        if (ref.read(currentProfileIdProvider) != next ||
            isInExplicitProfileSwitch) {
          return;
        }
        ref.read(beginnerHomeProvider.notifier).update((s) {
          final map = Map<String, BeginnerProfilePreset>.from(s.profiles);
          final preset = map['$next'] ?? const BeginnerProfilePreset();
          final lanes = List<ProxyLane>.from(preset.lanes)
            ..removeWhere((l) => l.scene == LaneScene.ai)
            ..add(capturedPrev);
          map['$next'] = preset.copyWith(lanes: lanes);
          return s.copyWith(profiles: map);
        });
        unawaited(
          ref
              .read(aiShieldControllerProvider)
              .resolveHandoverForProfile(
                next,
                prevLane: capturedPrev,
                silentIfValid: false,
              ),
        );
      });
    });

    if (!Platform.environment.containsKey('FLUTTER_TEST')) {
      Future.microtask(_loadPersistedKillSwitchEvents);
    }
    return const AiShieldRuntimeState();
  }

  void markTransitionGrace([Duration duration = const Duration(seconds: 12)]) {
    final graceUntil = DateTime.now().add(duration);
    state = state.copyWith(transitionGraceUntil: graceUntil);
    if (!Platform.environment.containsKey('FLUTTER_TEST')) {
      Future<void>.delayed(duration, () {
        if (ref.mounted && state.transitionGraceUntil == graceUntil) {
          state = state.copyWith(clearTransitionGrace: true);
        }
      });
    }
  }

  Future<void> _loadPersistedKillSwitchEvents() async {
    try {
      final homeDir = await appPath.homeDirPath;
      final file = File(
        p.join(homeDir, 'ai-shield-host', 'killswitch-history.jsonl'),
      );
      if (!await file.exists() || !ref.mounted) return;
      final lines = await file.readAsLines();
      final loaded = <AiStatusEvent>[];
      for (final raw in lines.reversed.take(30)) {
        final trimmed = raw.trim();
        if (trimmed.isEmpty) continue;
        try {
          final map = jsonDecode(trimmed);
          if (map is! Map) continue;
          final atStr = map['at']?.toString() ?? '';
          final at = DateTime.tryParse(atStr) ?? DateTime.now();
          final severity = map['severity']?.toString() ?? 'warn';
          final title = map['title']?.toString() ?? '';
          final detail = map['detail']?.toString() ?? '';
          if (title.isEmpty) continue;
          loaded.add(
            AiStatusEvent(
              id: 'disk-${at.microsecondsSinceEpoch}-${loaded.length}',
              at: at,
              severity: severity,
              title: title,
              detail: detail,
            ),
          );
        } catch (_) {}
      }
      if (loaded.isEmpty || !ref.mounted) return;
      final existingIds = state.statusEvents.map((e) => e.id).toSet();
      final merged = <AiStatusEvent>[
        ...state.statusEvents,
        for (final item in loaded)
          if (!existingIds.contains(item.id)) item,
      ]..sort((a, b) => b.at.compareTo(a.at));
      if (merged.length > 120) {
        merged.removeRange(120, merged.length);
      }
      state = state.copyWith(statusEvents: merged);
    } catch (_) {}
  }

  void setBusy(bool value) {
    if (!value && state.isBusy) {
      markTransitionGrace(const Duration(seconds: 8));
    }
    state = state.copyWith(isBusy: value);
  }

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
    final logLevel = severity == 'bad'
        ? LogLevel.error
        : (severity == 'warn' ? LogLevel.warning : LogLevel.info);
    serviceLogBuffer.record(
      '[ai-shield] $title — $detail',
      level: logLevel,
      source: ServiceLogSource.aiShield,
      timestamp: now,
    );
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
    if (report.channelStatus != AiShieldChannelStatus.circuitBroken &&
        proxy != null &&
        proxy.isNotEmpty &&
        proxy != 'REJECT') {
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

/// AI 线路住宅/机房分层等级（用于同国热备防降级隔离，严禁机房“原生 IP”污染真家宽养号出口）。
enum AiNodeLineGrade { residential, nativeIsp, standard }

final RegExp _kExplicitIpv4InNamePattern = RegExp(
  r'(?<![\d.])((?:25[0-5]|2[0-4]\d|1?\d?\d)(?:\.(?:25[0-5]|2[0-4]\d|1?\d?\d)){3})(?![\d.])',
);

final RegExp _kResidentialNamePattern = RegExp(
  r'(家宽|住宅|双\s*isp|residential|att\b|at&t|verizon|comcast|xfinity|spectrum|cox\b|frontier|starlink)',
  caseSensitive: false,
);

final RegExp _kNativeIspNamePattern = RegExp(
  r'(原生|独享|静态|native)',
  caseSensitive: false,
);

/// 从节点展示名中提取显式标注的出口 IPv4（如 `🇺🇸洛杉矶家宽 IP 108.241.85.47 ①` -> `108.241.85.47`）。
String? extractExplicitIpv4FromNodeName(String proxyName) {
  final m = _kExplicitIpv4InNamePattern.firstMatch(proxyName);
  return m?.group(1);
}

/// 综合节点名语义、是否为独立自定义代理以及实测纯净度缓存判定线路层级。
AiNodeLineGrade classifyAiNodeLineGrade(
  String proxyName, {
  bool isCustom = false,
  AiPuritySummary? purity,
}) {
  if (purity?.datacenterFlag == true) {
    return AiNodeLineGrade.standard;
  }
  if (isCustom ||
      (purity != null &&
          purity.datacenterFlag == false &&
          purity.vpnOrProxyFlag != true) ||
      _kResidentialNamePattern.hasMatch(proxyName)) {
    return AiNodeLineGrade.residential;
  }
  if (_kNativeIspNamePattern.hasMatch(proxyName)) {
    return AiNodeLineGrade.nativeIsp;
  }
  return AiNodeLineGrade.standard;
}

/// 判定候选节点是否允许作为当前锁定 AI 节点的自动热备（保护唯一家宽不漂移到机房节点）。
bool isCompatibleAiFailoverCandidate({
  required String pinnedName,
  required bool pinnedIsCustom,
  AiPuritySummary? pinnedPurity,
  required String candidateName,
  required bool candidateIsCustom,
  AiPuritySummary? candidatePurity,
  required bool hasSameExplicitIpSiblings,
}) {
  final pinnedIp = extractExplicitIpv4FromNodeName(pinnedName);
  final candidateIp = extractExplicitIpv4FromNodeName(candidateName);
  // 1. 若主节点带有显式出口 IP（如 108.241.85.47 ①）且池中存在同 IP 多入口兄弟节点（②/③），
  //    优先只允许同出口 IP 的冗余入口或用户显式添加的独立家宽进入自动热备，实现切换入口零换 IP！
  if (pinnedIp != null && hasSameExplicitIpSiblings) {
    if (candidateIp == pinnedIp) return true;
    if (candidateIsCustom && candidatePurity?.datacenterFlag != true) {
      return true;
    }
    return false;
  }

  // 2. 家宽不降级硬隔离：若主节点为真家宽/独立家宽，严禁将 `原生 IP`（如 38.114.x.x 机房广播段）或普通机房节点混入自动备线。
  final pinnedGrade = classifyAiNodeLineGrade(
    pinnedName,
    isCustom: pinnedIsCustom,
    purity: pinnedPurity,
  );
  if (pinnedGrade == AiNodeLineGrade.residential) {
    final candidateGrade = classifyAiNodeLineGrade(
      candidateName,
      isCustom: candidateIsCustom,
      purity: candidatePurity,
    );
    return candidateGrade == AiNodeLineGrade.residential &&
        candidatePurity?.datacenterFlag != true;
  }
  return true;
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

  final (quarantinedProxies, purityByProxy) = ref.watch(
    aiShieldRuntimeProvider.select(
      (s) => (s.quarantinedProxies, s.purityByProxy),
    ),
  );
  final candidates = ref.watch(smartProxyCandidatesProvider(countryCode));
  final pinnedIsCustom = shield.customProxies.any(
    (c) => c.name.trim() == pinnedName,
  );
  final pinnedPurity = purityByProxy[pinnedName];
  final pinnedIp = extractExplicitIpv4FromNodeName(pinnedName);
  final hasSameExplicitIpSiblings =
      pinnedIp != null &&
      candidates.any(
        (c) =>
            c.proxyName != pinnedName &&
            !quarantinedProxies.contains(c.proxyName) &&
            c.countryCode.toUpperCase() == countryCode &&
            extractExplicitIpv4FromNodeName(c.proxyName) == pinnedIp,
      );

  final sameIpSiblings = <String>[];
  final verifiedTierBPlus = <String>[];
  final pendingUntested = <String>[];

  // 同国家其他已通过连通与纯净度校验的独立家宽/单节点优先纳入热备池（严禁混入未测或受限污染项）。
  for (final custom in shield.customProxies) {
    final name = custom.name.trim();
    if (name.isEmpty ||
        name == pinnedName ||
        quarantinedProxies.contains(name)) {
      continue;
    }
    if (custom.countryCode.trim().toUpperCase() != countryCode) continue;
    final delay = ref.watch(delayProvider(proxyName: name, testUrl: null));
    if (delay == null || delay <= 0) continue;
    final cachedPurity = purityByProxy[name];
    if (cachedPurity != null) {
      if (cachedPurity.supportedRegion != true ||
          !cachedPurity.tier.isFailoverQualified ||
          cachedPurity.torOrAbuseFlag == true) {
        continue;
      }
    }
    if (!isCompatibleAiFailoverCandidate(
      pinnedName: pinnedName,
      pinnedIsCustom: pinnedIsCustom,
      pinnedPurity: pinnedPurity,
      candidateName: name,
      candidateIsCustom: true,
      candidatePurity: cachedPurity,
      hasSameExplicitIpSiblings: hasSameExplicitIpSiblings,
    )) {
      continue;
    }
    if (!verifiedTierBPlus.contains(name)) {
      verifiedTierBPlus.add(name);
    }
  }

  for (final c in candidates) {
    final name = c.proxyName;
    if (name == pinnedName || quarantinedProxies.contains(name)) {
      continue;
    }
    if (c.countryCode.toUpperCase() != countryCode) continue;
    final delay = ref.watch(delayProvider(proxyName: name, testUrl: null));
    if (delay != null && delay < 0) continue;

    final cachedPurity = purityByProxy[name];
    if (!isCompatibleAiFailoverCandidate(
      pinnedName: pinnedName,
      pinnedIsCustom: pinnedIsCustom,
      pinnedPurity: pinnedPurity,
      candidateName: name,
      candidateIsCustom: false,
      candidatePurity: cachedPurity,
      hasSameExplicitIpSiblings: hasSameExplicitIpSiblings,
    )) {
      continue;
    }

    if (pinnedIp != null && extractExplicitIpv4FromNodeName(name) == pinnedIp) {
      if (!sameIpSiblings.contains(name)) {
        sameIpSiblings.add(name);
      }
      continue;
    }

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

  return [
    ...sameIpSiblings,
    ...verifiedTierBPlus,
    ...pendingUntested,
  ].take(4).toList();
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
  final AiCustomProxyEntry? activeCustomProxy;
  final bool relayChainDead;
  final int? consistentCount;
  final int totalDomains;
  final bool strictFailClosed;
  final bool emergencyKillSwitch;
  final String? killSwitchReason;

  bool get isCustomProxy => activeCustomProxy != null;

  bool get isManualKillSwitch =>
      emergencyKillSwitch &&
      (killSwitchReason == null || killSwitchReason!.startsWith('手动'));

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
    this.activeCustomProxy,
    this.relayChainDead = false,
    this.consistentCount,
    this.totalDomains = 6,
    this.strictFailClosed = true,
    this.emergencyKillSwitch = false,
    this.killSwitchReason,
  });

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is AiShieldLiveSummary &&
        other.enabled == enabled &&
        other.isRunning == isRunning &&
        other.isBusy == isBusy &&
        other.isAuditing == isAuditing &&
        other.dedicatedPort == dedicatedPort &&
        other.dedicatedIngressEnabled == dedicatedIngressEnabled &&
        other.status == status &&
        other.pinnedNode == pinnedNode &&
        other.activeExitNode == activeExitNode &&
        other.exitCountry == exitCountry &&
        other.exitDelay == exitDelay &&
        other.purity == purity &&
        other.activeCustomProxy == activeCustomProxy &&
        other.relayChainDead == relayChainDead &&
        other.consistentCount == consistentCount &&
        other.totalDomains == totalDomains &&
        other.strictFailClosed == strictFailClosed &&
        other.emergencyKillSwitch == emergencyKillSwitch &&
        other.killSwitchReason == killSwitchReason;
  }

  @override
  int get hashCode => Object.hashAll([
    enabled,
    isRunning,
    isBusy,
    isAuditing,
    dedicatedPort,
    dedicatedIngressEnabled,
    status,
    pinnedNode,
    activeExitNode,
    exitCountry,
    exitDelay,
    purity,
    activeCustomProxy,
    relayChainDead,
    consistentCount,
    totalDomains,
    strictFailClosed,
    emergencyKillSwitch,
    killSwitchReason,
  ]);
}

final aiShieldLiveSummaryProvider = Provider<AiShieldLiveSummary>((ref) {
  final cfg = ref.watch(aiShieldConfigProvider);
  final runtime = ref.watch(
    aiShieldRuntimeProvider.select(
      (s) => (
        isBusy: s.isBusy,
        isAuditing: s.isAuditing,
        hasConflict: s.lastConflict?.hasConflict == true,
        latestReport: s.latestReport,
        purityByProxy: s.purityByProxy,
        transitionGraceUntil: s.transitionGraceUntil,
      ),
    ),
  );
  final isStart = ref.watch(isStartProvider);
  final isLoadingProxies = ref.watch(loadingProvider(LoadingTag.proxies));
  final inPrivilegeEscalation = ref.watch(inPrivilegeEscalationProvider);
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
  int? readNodeDelay(String proxyName) {
    final healthDelay = ref.watch(
      delayProvider(proxyName: proxyName, testUrl: kAiShieldHealthUrl),
    );
    final generalDelay = ref.watch(
      delayProvider(proxyName: proxyName, testUrl: null),
    );
    if (healthDelay != null && healthDelay > 0) return healthDelay;
    if (generalDelay != null && generalDelay > 0) return generalDelay;
    return healthDelay ?? generalDelay;
  }

  bool allRealCandidatesDead = false;
  if (enabled && isStart && aiGroup != null) {
    final realMembers = aiGroup.all
        .where((p) => p.name != 'REJECT' && p.name != 'DIRECT')
        .toList();
    if (realMembers.isNotEmpty) {
      // 注意：FlClash 在测速进行中会先写入 value == 0（加载动画态），仅 value < 0 (-1) 代表真实探测失败！
      allRealCandidatesDead = realMembers.every((p) {
        final d = readNodeDelay(p.name);
        return d != null && d < 0;
      });
    }
  }
  final willHardRejectOnDead =
      cfg.strictFailClosed ||
      cfg.emergencyKillSwitch ||
      resolvedExit == 'REJECT';
  final activeExit = cfg.emergencyKillSwitch
      ? 'REJECT'
      : (enabled && isStart
            ? (allRealCandidatesDead && willHardRejectOnDead
                  ? 'REJECT'
                  : resolvedExit)
            : null);
  AiCustomProxyEntry? matchedCustom;
  final lookupName =
      activeExit != null && activeExit != 'REJECT' && activeExit != 'DIRECT'
      ? activeExit
      : pinnedNode;
  if (lookupName != null && lookupName.isNotEmpty) {
    for (final item in cfg.customProxies) {
      if (item.name == lookupName) {
        matchedCustom = item;
        break;
      }
    }
  }
  final country =
      matchedCustom?.countryCode ??
      (activeExit != null && activeExit != 'REJECT' && activeExit != 'DIRECT'
          ? (inferSmartProxyCountryCode(activeExit) ??
                lane?.target?.countryCode)
          : lane?.target?.countryCode);
  final delayTarget = activeExit != null && activeExit != 'REJECT'
      ? activeExit
      : pinnedNode;
  final delay = delayTarget == null ? null : readNodeDelay(delayTarget);

  // 若当前激活节点开启了前置梯子中转 (`Mclash-AI-Relay`)，同时核验前置中转组（兼容碰撞后缀）是否全部离线或落入 REJECT！
  bool relayChainDead = false;
  if (enabled && isStart && matchedCustom?.relayViaDailyProxy == true) {
    Group? relayGroup;
    for (final g in groups) {
      if (g.name == kAiShieldRelayBaseGroupName ||
          g.name.startsWith('$kAiShieldRelayBaseGroupName (')) {
        relayGroup = g;
        break;
      }
    }
    if (relayGroup != null) {
      final relayExit = resolveLaneExit(relayGroup.name, groups);
      final relayMembers = relayGroup.all
          .where((p) => p.name != 'REJECT' && p.name != 'DIRECT')
          .toList();
      final endToEndCustomAlive = delay != null && delay > 0;
      final allRelayDead =
          !endToEndCustomAlive &&
          relayMembers.isNotEmpty &&
          relayMembers.every((p) {
            final d = readNodeDelay(p.name);
            return d != null && d < 0;
          });
      if (relayExit == 'REJECT' || allRelayDead) {
        relayChainDead = true;
      }
    }
  }

  final inStartupOrReloadGrace =
      isLoadingProxies ||
      inPrivilegeEscalation ||
      (runtime.transitionGraceUntil != null &&
          DateTime.now().isBefore(runtime.transitionGraceUntil!));
  final wouldTripTransientCircuitBreak =
      aiGroup == null ||
      activeExit == null ||
      activeExit.isEmpty ||
      activeExit == 'REJECT' ||
      activeExit == 'DIRECT' ||
      relayChainDead ||
      (delay != null && delay < 0 && allRealCandidatesDead);

  final AiShieldChannelStatus status;
  if (cfg.emergencyKillSwitch) {
    status = AiShieldChannelStatus.circuitBroken;
  } else if (!enabled) {
    status = AiShieldChannelStatus.disabled;
  } else if (runtime.hasConflict) {
    status = AiShieldChannelStatus.portConflict;
  } else if (!isStart || runtime.isBusy) {
    status = AiShieldChannelStatus.starting;
  } else if (wouldTripTransientCircuitBreak) {
    // 仅当通道尚未同步完 groups/delay 而即将误报熔断时，在启动/重载 12s 宽限期内保持 starting 探活态；
    // 一旦 aiGroup 与 activeExit 已健康就绪，0ms 立即进入 protecting！
    status = (inStartupOrReloadGrace && resolvedExit != 'REJECT')
        ? AiShieldChannelStatus.starting
        : AiShieldChannelStatus.circuitBroken;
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
    dedicatedPort:
        ref.watch(transientAiPortOverrideProvider) ?? cfg.dedicatedPort,
    dedicatedIngressEnabled: cfg.dedicatedIngressEnabled,
    status: status,
    pinnedNode: pinnedNode,
    activeExitNode: activeExit,
    exitCountry: country,
    exitDelay: delay,
    purity: cachedPurity,
    activeCustomProxy: matchedCustom,
    relayChainDead: relayChainDead,
    consistentCount: report?.consistentDomainCount,
    totalDomains: report?.domainChecks.length ?? kAiShieldAuditedDomains.length,
    strictFailClosed: cfg.strictFailClosed,
    emergencyKillSwitch: cfg.emergencyKillSwitch,
    killSwitchReason: cfg.killSwitchReason,
  );
});

/// 判定是否命中需要立即自动拉闸断网的真实 IP / DNS 泄露条件（零误报原则）。
String? detectAutoLeakCutoffReason({
  required AiShieldAuditReport? report,
  AiSandboxAuditSnapshot? sandboxAudit,
  bool tunDirectLeak = false,
}) {
  if (tunDirectLeak) {
    return '检测到深度代理切入直连模式，引发真实 IP 与本机 DNS 旁路泄露';
  }
  if (sandboxAudit != null &&
      sandboxAudit.sandboxEnabled &&
      sandboxAudit.sandboxInstalled) {
    for (final item in sandboxAudit.checks) {
      if (item.state != 'fail') continue;
      final idLow = item.id.toLowerCase();
      if (idLow.contains('dns') || item.title.contains('DNS')) {
        return '检测到本机 DNS 直连旁路泄露（${item.title}未通过）';
      }
      if (idLow.contains('direct') || item.title.contains('直连')) {
        return '检测到受护环境外网直连穿透风险（${item.title}未通过）';
      }
    }
  }
  if (report == null ||
      report.channelStatus == AiShieldChannelStatus.circuitBroken) {
    return null;
  }
  final domainRestricted = report.domainChecks
      .where(
        (c) =>
            c.supportedRegion == false &&
            (c.country?.trim().isNotEmpty ?? false) &&
            isAiSupportedRegion(c.country) == false,
      )
      .firstOrNull;
  final purityCode = report.purity.countryCode?.trim();
  final purityRestricted =
      report.purity.supportedRegion == false &&
      purityCode != null &&
      purityCode.isNotEmpty &&
      isAiSupportedRegion(purityCode) == false;
  if (domainRestricted != null || purityRestricted) {
    final leakedCountry = domainRestricted?.country ?? purityCode!;
    return '实测出口 IP 落地受限地区（$leakedCountry），存在高危封号与归属暴露风险';
  }
  if (report.purity.torOrAbuseFlag == true) {
    return '实测出口 IP 命中 Tor / 高危黑名单污染段';
  }
  // 注：主流机场订阅（如 SSRDOG / PPVPN）常在服务端将 OpenAI 与 Claude 分流至不同合规海外落地国（如 JP/KR 或 JP/US）；
  // 只要上方 `supportedRegion == false` 未命中（即全部属于安全合规海外地区，0 大陆/香港/俄罗斯泄露），
  // 绝不能因跨合规国解锁而误触发 REJECT 断网锁死导致 Codex / Claude 无法连接，仅在体检评分中做提示扣分。
  if (report.domainChecks.any((c) => c.detail.contains('双栈出口漂移'))) {
    return '检测到 IPv4 / IPv6 双栈出口 IP 漂移泄露';
  }
  return null;
}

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
  final (host, report) = ref.watch(
    aiShieldRuntimeProvider.select((s) => (s.hostSnapshot, s.latestReport)),
  );
  final realTun = ref.watch(realTunEnableProvider);
  final mode = ref.watch(patchClashConfigProvider.select((s) => s.mode));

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
      phaseLabel: summary.emergencyKillSwitch
          ? '已紧急断网'
          : (circuitBroken
                ? '已熔断拦截'
                : (protecting
                      ? '${summary.exitCountry ?? 'US'} 锁定'
                      : (summary.pinnedNode != null ? '已选待启' : '待选节点'))),
      severity: (summary.emergencyKillSwitch || circuitBroken)
          ? 'bad'
          : (protecting ? 'ok' : 'warn'),
      summary: summary.emergencyKillSwitch
          ? '${summary.killSwitchReason ?? "已开启紧急断网锁死"}（AI 流量与 DNS 100% 阻断）'
          : (circuitBroken
                ? '绑定节点不可达，已触发 Fail-Closed 静默拦截，零本地直连泄漏'
                : (protecting
                      ? '已锁定「${summary.activeExitNode ?? summary.pinnedNode ?? ''}」，异常即熔断'
                      : '节点失效时严格回落 REJECT，绝不退回 DIRECT')),
      technicalHint: '专属策略组末位固定为 REJECT + 断网态 DNS rcode://refused',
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
                ? (host!.wrapperPathActive
                      ? '${host.installedWrappers.length}/3 已生效'
                      : '待写入 PATH')
                : '可一键同步'),
      severity: !Platform.isMacOS
          ? (portOpen ? 'ok' : 'idle')
          : ((host?.sandboxInstalled == true &&
                    (host?.installedWrappers.isNotEmpty ?? false) &&
                    host?.wrapperPathActive == true)
                ? 'ok'
                : 'warn'),
      summary: !Platform.isMacOS
          ? 'Windows/Linux 终端工具通过 :${summary.dedicatedPort} PowerShell 专口变量或深度代理 Wintun 隧道隔离'
          : ((host?.sandboxInstalled == true && host?.wrapperPathActive == true)
                ? 'macOS Seatbelt 内核沙盒已封锁 CLI 外网直连、本机 DNS 与日常端口串线，且终端 PATH 已置顶生效'
                : (host?.sandboxInstalled == true
                      ? '包装器已生成但终端 PATH 尚未置顶，点一次「同步命令行防线」即可自动写入 ~/.zshrc 并生效'
                      : '同步后可在系统内核层给 claude / codex / agy 套上防绕路围栏')),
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
      title: '系统时区与自动时区锁',
      phaseLabel: host == null
          ? '检测中'
          : (host.autoTimeZoneActive == true
                ? '${host.timeZoneId} · 自动未关'
                : '${host.timeZoneId}${host.autoTimeZoneActive == false ? ' · 已锁死' : ''}'),
      severity: host == null
          ? 'idle'
          : (host.autoTimeZoneActive == true
                ? 'warn'
                : (isCompliantOverseasTimeZone(host.timeZoneId)
                      ? 'ok'
                      : 'warn')),
      summary: host == null
          ? '正在检测系统时区及自动时区开关状态'
          : (host.autoTimeZoneActive == true
                ? '当前时区 ${host.timeZoneId}，但系统「自动设置时区」仍开启（Wi-Fi 定位可能切回国内），可下方一键关闭并锁定目标时区'
                : '当前时区 ${host.timeZoneId}${host.autoTimeZoneActive == false ? '（自动时区已关闭锁死）' : ''} · 首选语言 ${host.preferredLanguage}'),
      technicalHint: '复用首次系统授权（无需重复输密码）一键关闭自动时区并切换美/日/新/英等目标时区',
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

  final purityUnsupportedRegion =
      report != null &&
      report.channelStatus != AiShieldChannelStatus.circuitBroken &&
      (report.purity.supportedRegion == false ||
          report.domainChecks.any((c) => c.supportedRegion == false));
  final purityHighRiskAbuse =
      report != null &&
      report.channelStatus != AiShieldChannelStatus.circuitBroken &&
      report.purity.torOrAbuseFlag == true;
  final modeDisplayName = switch (mode) {
    Mode.global => '全局模式',
    Mode.direct => '直连模式',
    Mode.rule => '规则分流',
  };

  final causes = <AiRootCauseItem>[];
  if (summary.emergencyKillSwitch) {
    if (summary.isManualKillSwitch) {
      causes.add(
        const AiRootCauseItem(
          id: 'manual_kill_switch',
          title: '已开启紧急断网保护 · AI 联网已安全暂停',
          detail:
              '已临时阻断全部 AI 软件联网与域名解析（0 直连泄漏），微信与日常网页照常上网。点击右侧按钮可 1 秒恢复。',
          severity: 'bad',
          actionKey: 'disengage_kill_switch',
          actionLabel: '解除断网 · 恢复护航',
        ),
      );
    } else {
      causes.add(
        AiRootCauseItem(
          id: 'auto_leak_kill_switch',
          title: '已触发自动断网保护 · ${summary.killSwitchReason ?? "检测到 IP / DNS 泄露风险"}',
          detail:
              '为防止真实 IP 或本地 DNS 暴露导致封号，系统已自动拉闸锁死全部 AI 流量与 DNS 并切断活跃连接；请更换安全代理后恢复。',
          severity: 'bad',
          actionKey: 'replace_ai_proxy',
          actionLabel: '更换安全代理并恢复',
        ),
      );
    }
  } else if (circuitBroken) {
    final customProxy = summary.activeCustomProxy;
    final directHomeBroadband =
        customProxy != null &&
        !customProxy.relayViaDailyProxy &&
        (customProxy.protocol == 'socks5' || customProxy.protocol == 'http');
    final relayedCustom = customProxy != null && customProxy.relayViaDailyProxy;
    causes.add(
      AiRootCauseItem(
        id: 'circuit_broken',
        title: '当前 AI 代理已失效或不可达，已自动触发断线熔断保护',
        detail: directHomeBroadband
            ? '已阻断流量回落本地真实网络（0 泄漏）。检测到当前为直连家宽，可点右侧开启「日常梯子中转」或直接更换新代理恢复。'
            : (relayedCustom
                  ? '已阻断流量回落本地真实网络（0 泄漏）。请检查前置日常梯子是否连通，或点右侧改用直连 / 更换新代理恢复。'
                  : '已严格阻断流量回落本地真实网络（0 泄漏）。点击右侧可直接粘贴新家宽/单节点、跨订阅挑节点或导入新订阅一键顶替。'),
        severity: 'bad',
        actionKey: 'replace_ai_proxy',
        actionLabel: '一键更换可用代理',
      ),
    );
  } else if (!summary.enabled || !portOpen) {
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
  } else {
    if (purityUnsupportedRegion || purityHighRiskAbuse) {
      causes.add(
        AiRootCauseItem(
          id: 'unsafe_exit_region',
          title: purityUnsupportedRegion
              ? '高危告警：实测出口落地受限地区（如 HK / CN / RU），存在封号风险'
              : '高危告警：实测出口命中 Tor / 滥用黑名单风险段',
          detail: '该节点实际出网地区或信誉不符合 AI 平台风控要求，请立即更换美/日/新/英等纯净合规代理。',
          severity: 'bad',
          actionKey: 'replace_ai_proxy',
          actionLabel: '立即更换合规代理',
        ),
      );
    }
    if (tunBypassingAiRules) {
      causes.add(
        AiRootCauseItem(
          id: 'tun_non_rule_mode',
          title: '深度代理(TUN)当前处于「$modeDisplayName」，透明流量未走 AI 分流规则',
          detail:
              '当前专口 :${summary.dedicatedPort} 仍锁定防封节点，但未配置专口的桌面/命令行应用经 TUN 会直接走全局或直连出口；建议切回规则分流模式。',
          severity: 'warn',
          actionKey: 'switch_to_rule_mode',
          actionLabel: '一键切回规则分流',
        ),
      );
    } else if (!realTun) {
      causes.add(
        AiRootCauseItem(
          id: 'tun_not_active',
          title: '虚拟网卡（深度代理 TUN）尚未开启，未配代理的桌面与命令行软件存在直连风险',
          detail:
              '仅靠 :${summary.dedicatedPort} 专口或系统代理无法自动接管全部原生套接字与 CLI 子进程；点击右侧即可一键升至深度代理（TUN）全机防漏保护。',
          severity: 'warn',
          actionKey: 'upgrade_to_tun',
          actionLabel: '一键开启深度代理 (TUN)',
        ),
      );
    }
    if (report != null && !report.allDomainsConsistent) {
      causes.add(
        AiRootCauseItem(
          id: 'domain_split',
          title:
              '检测到节点后台存在多出口轮换（${report.consistentDomainCount}/${report.domainChecks.length} 域同出口）',
          detail: '机场负载均衡节点会在不同域名间切换后端出口 IP，易触发登录风控；建议更换单出口固定节点或独立家宽。',
          severity: 'warn',
          actionKey: 'replace_ai_proxy',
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
  } else if (purityUnsupportedRegion || purityHighRiskAbuse) {
    light = AiTrafficLight.red;
    score = 32;
    gradeLabel = '高危告警';
    stateHeadline = '出口地区受限';
    emotionalSub = '实测出口位于受限区或风险段 · 请立即点击上方按钮更换合规代理';
  } else if (!summary.enabled || !portOpen) {
    light = AiTrafficLight.yellow;
    score = 58 + (baselines.length * 4).clamp(0, 20);
    gradeLabel = '待开启';
    stateHeadline = '尚未开启';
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
      stateHeadline = '专线护航中';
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

final aiShieldCoreProvider = Provider<CoreController>((ref) => coreController);

final aiSubscriptionImporterProvider =
    Provider<Future<Profile> Function(String url)>((ref) {
      return (url) => Profile.normal(url: url).update();
    });

final aiShieldControllerProvider = Provider<AiShieldController>(
  AiShieldController.new,
);

class AiShieldController {
  final Ref ref;
  bool _disposed = false;
  bool _shieldTransitionInFlight = false;
  int _auditGeneration = 0;
  int? _inFlightAuditGeneration;
  Future<AiHostProtectionSnapshot?>? _inFlightHostRefresh;
  Timer? _backgroundLeakWatchdogTimer;
  Timer? _transientRecoveryTimer;
  bool _recoveringPinnedNode = false;

  CoreController get _core => ref.read(aiShieldCoreProvider);

  bool isStandaloneBootstrapProfile([Profile? profile]) {
    final target = profile ?? ref.read(currentProfileProvider);
    if (target == null) return false;
    final bootstrapId =
        ref.read(aiShieldConfigProvider).standaloneBootstrapProfileId;
    return (bootstrapId != null && target.id == bootstrapId) ||
        target.label == 'AI 独立代理底座';
  }

  AiShieldController(this.ref) {
    if (!Platform.environment.containsKey('FLUTTER_TEST')) {
      _backgroundLeakWatchdogTimer = Timer.periodic(
        const Duration(seconds: 180),
        (_) => _onBackgroundLeakWatchdogTick(),
      );
      _transientRecoveryTimer = Timer.periodic(
        const Duration(seconds: 8),
        (_) => _onTransientRecoveryTick(),
      );
    }
    ref.onDispose(() {
      _disposed = true;
      _backgroundLeakWatchdogTimer?.cancel();
      _backgroundLeakWatchdogTimer = null;
      _transientRecoveryTimer?.cancel();
      _transientRecoveryTimer = null;
      _invalidateInFlightAudit();
    });
  }

  Future<void> _onTransientRecoveryTick() async {
    if (_disposed || !ref.mounted || _recoveringPinnedNode) return;
    final summary = ref.read(aiShieldLiveSummaryProvider);
    if (summary.enabled &&
        summary.isRunning &&
        !summary.isBusy &&
        !summary.emergencyKillSwitch &&
        summary.status == AiShieldChannelStatus.circuitBroken &&
        (summary.pinnedNode?.trim().isNotEmpty ?? false)) {
      await recoverPinnedNodeIfReachable(silent: true);
    }
  }

  /// 当 Wi-Fi 闪断恢复或瞬时探测超时后，优先对用户原本锁定的同一家宽/海外节点重新探活并无感恢复，
  /// 绝不强制用户更换 IP；仅当原节点多次实测仍不可达时才返回 false 供上层按需引导切换。
  Future<bool> recoverPinnedNodeIfReachable({bool silent = true}) async {
    if (_disposed || !ref.mounted) return false;
    if (ref.read(aiShieldConfigProvider).emergencyKillSwitch) return false;
    if (!ref.read(isStartProvider)) return false;
    if (silent &&
        !Platform.environment.containsKey('FLUTTER_TEST') &&
        NetworkConnectivityGuard.instance.isPhysicalOffline) {
      return false;
    }
    final lane = _currentAiLane();
    final pinnedNode = lane?.target?.proxyName.trim() ?? '';
    if (lane == null ||
        !lane.enable ||
        pinnedNode.isEmpty ||
        pinnedNode == 'DIRECT' ||
        pinnedNode == 'REJECT') {
      return false;
    }
    if (_recoveringPinnedNode) return false;
    _recoveringPinnedNode = true;
    try {
      Delay delay = await _core.getDelay(kAiShieldHealthUrl, pinnedNode);
      if (_disposed || !ref.mounted) return false;
      if ((delay.value ?? -1) <= 0 && !silent) {
        await Future<void>.delayed(const Duration(milliseconds: 500));
        if (_disposed || !ref.mounted) return false;
        delay = await _core.getDelay(kAiShieldHealthUrl, pinnedNode);
        if (_disposed || !ref.mounted) return false;
      }
      final ms = delay.value ?? -1;
      if (ms > 0) {
        NetworkConnectivityGuard.instance.markPositiveProbe(pinnedNode);
        ref.read(beginnerHomeControllerProvider).resetAiLaneFailureState();
        final delayNotifier = ref.read(delayDataSourceProvider.notifier);
        final defaultUrl = ref.read(appSettingProvider).testUrl;
        final aiTestUrl = laneSceneInfoOf(LaneScene.ai).availabilityTestUrl;
        delayNotifier.setDelay(
          Delay(name: pinnedNode, url: kAiShieldHealthUrl, value: ms),
        );
        if (defaultUrl.isNotEmpty && defaultUrl != kAiShieldHealthUrl) {
          delayNotifier.setDelay(
            Delay(name: pinnedNode, url: defaultUrl, value: ms),
          );
        }
        if (aiTestUrl.isNotEmpty &&
            aiTestUrl != kAiShieldHealthUrl &&
            aiTestUrl != defaultUrl) {
          delayNotifier.setDelay(
            Delay(name: pinnedNode, url: aiTestUrl, value: ms),
          );
        }
        // 若为两跳中转独立家宽，同步刷新前置 Mclash-AI-Relay 当前出口延迟，避免 relayChainDead 残留锁死。
        final groups = ref.read(groupsProvider);
        for (final g in groups) {
          if (g.name == kAiShieldRelayBaseGroupName ||
              g.name.startsWith('$kAiShieldRelayBaseGroupName (')) {
            final relayExit = resolveLaneExit(g.name, groups);
            if (relayExit != null &&
                relayExit.isNotEmpty &&
                relayExit != 'REJECT' &&
                relayExit != 'DIRECT') {
              NetworkConnectivityGuard.instance.markPositiveProbe(relayExit);
              delayNotifier.setDelay(
                Delay(name: relayExit, url: kAiShieldHealthUrl, value: ms),
              );
              if (defaultUrl.isNotEmpty && defaultUrl != kAiShieldHealthUrl) {
                delayNotifier.setDelay(
                  Delay(name: relayExit, url: defaultUrl, value: ms),
                );
              }
            }
            break;
          }
        }
        final routeGroup =
            ref.read(activeLaneRoutesProvider)[LaneScene.ai] ??
            kAiShieldBaseGroupName;
        final aiGroup = groups.getGroup(routeGroup);
        if (aiGroup != null &&
            aiGroup.type == GroupType.Selector &&
            aiGroup.now != pinnedNode &&
            aiGroup.all.any((p) => p.name == pinnedNode)) {
          await _core.changeProxy(
            ChangeProxyParams(groupName: routeGroup, proxyName: pinnedNode),
          );
        }
        unawaited(ref.read(proxiesActionProvider.notifier).updateGroups());
        commonPrint.log(
          '[ai-shield] 网络恢复，已自动重连原锁定专线「$pinnedNode」($ms ms)',
        );
        if (!silent) {
          globalState.showNotifier('网络已恢复，已重新连接当前锁定专线（$ms ms）');
        }
        return true;
      }
      return false;
    } catch (_) {
      return false;
    } finally {
      _recoveringPinnedNode = false;
    }
  }

  /// 用户点击「重连恢复」时：先尝试原位重连当前锁定的美国家宽/海外节点；
  /// 若原节点已恢复（如 Wi-Fi 重连成功），直接原地恢复护航、绝不弹窗逼用户换 IP；
  /// 仅当原节点确实离线不通时，才打开节点选择面板供用户抉择。
  Future<bool> tryRecoverPinnedNodeOrPick({
    required BuildContext context,
    FutureOr<void> Function()? onFallbackPick,
  }) async {
    final recovered = await recoverPinnedNodeIfReachable(silent: false);
    if (recovered) return true;
    if (!context.mounted) return false;
    if (onFallbackPick != null) {
      await onFallbackPick();
    }
    return false;
  }

  Future<void> _onBackgroundLeakWatchdogTick() async {
    if (_disposed || !ref.mounted) return;
    var summary = ref.read(aiShieldLiveSummaryProvider);
    final cfg = ref.read(aiShieldConfigProvider);
    if (summary.enabled &&
        !summary.isRunning &&
        !summary.isBusy &&
        ref.read(setupActionProvider.notifier).hasRunIntent) {
      await ref
          .read(coreActionProvider.notifier)
          .ensureRuntimeHealthy(reason: 'ai-shield-watchdog');
      if (_disposed || !ref.mounted) return;
      summary = ref.read(aiShieldLiveSummaryProvider);
    }
    if (summary.enabled &&
        summary.isRunning &&
        !summary.isBusy &&
        !summary.isAuditing &&
        !summary.emergencyKillSwitch &&
        !NetworkConnectivityGuard.instance.isInNetworkBlindWindow &&
        cfg.strictFailClosed &&
        cfg.autoVerifyPurityOnSwitch) {
      unawaited(runAuditAndEnforceGate());
    }
  }

  void _invalidateInFlightAudit() {
    _auditGeneration++;
    _inFlightAuditGeneration = null;
  }

  int _effectiveEverydayMixedPort() {
    return ref.read(transientMixedPortOverrideProvider) ??
        ref.read(patchClashConfigProvider).mixedPort;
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

  SmartProxyCandidate? _pickDefaultAiCandidate({String? preferredCountryCode}) {
    final all = ref.read(beginnerHomeControllerProvider).laneAllCandidates();

    SmartProxyCandidate? bestInCountry(String? rawCode) {
      final code = (rawCode ?? '').trim().toUpperCase();
      if (code.isEmpty || isAiSupportedRegion(code) != true) return null;
      final scoped = ref.read(smartProxyCandidatesProvider(code));
      if (scoped.isNotEmpty) return scoped.first;
      for (final c in all) {
        if (c.countryCode.toUpperCase() == code) return c;
      }
      return null;
    }

    // 1. 显式指定的目标国家（如用户点击「日本 / 新加坡 / 美国」快捷胶囊）
    final explicitHit = bestInCountry(preferredCountryCode);
    if (explicitHit != null) return explicitHit;

    // 2. 尊重用户在首页主开关已选中的合规国家（例如用户日常已在用日本 JP / 新加坡 SG / 英国 GB，绝不强行改回美国！）
    final profileKey = ref.read(currentProfileIdProvider)?.toString();
    if (profileKey != null) {
      final homePreset = ref.read(beginnerHomeProvider).profiles[profileKey];
      final homeTarget = ref.read(realTunEnableProvider)
          ? (homePreset?.deep ?? homePreset?.daily)
          : (homePreset?.daily ?? homePreset?.deep);
      final homeHit = bestInCountry(homeTarget?.countryCode);
      if (homeHit != null) return homeHit;
    }

    // 3. 若本机系统时区已对齐某个海外合规国家（如 Asia/Tokyo -> JP、Asia/Singapore -> SG），优先匹配同国节点
    final hostTz = ref.read(aiShieldRuntimeProvider).hostSnapshot?.timeZoneId;
    if (hostTz != null && hostTz.isNotEmpty) {
      final tzCountry = inferAiCountryFromTimeZone(hostTz);
      final tzHit = bestInCountry(tzCountry);
      if (tzHit != null) return tzHit;
    }

    // 4. 常规兜底优先级：US -> JP -> SG -> GB -> KR -> TW -> 任意合规海外地区
    for (final code in const ['US', 'JP', 'SG', 'GB', 'KR', 'TW']) {
      final hit = bestInCountry(code);
      if (hit != null) return hit;
    }
    for (final c in all) {
      if (isAiSupportedRegion(c.countryCode) == true) return c;
    }
    // 严禁回退至 HK / CN / RU 等受限地区节点！无合规节点时严格返回 null。
    return null;
  }

  /// 返回当前订阅与自定义家宽中可用的合规 AI 国家列表（用于人性化一键切换国家胶囊）。
  List<({String countryCode, String label, int count})> availableAiCountries() {
    const labels = <String, String>{
      'US': '美国',
      'JP': '日本',
      'SG': '新加坡',
      'GB': '英国',
      'KR': '韩国',
      'TW': '台湾',
      'DE': '德国',
      'CA': '加拿大',
      'AU': '澳大利亚',
    };
    final counts = <String, int>{};
    for (final entry in ref.read(aiShieldConfigProvider).customProxies) {
      final code = entry.countryCode.trim().toUpperCase();
      if (isAiSupportedRegion(code) == true) {
        counts[code] = (counts[code] ?? 0) + 1;
      }
    }
    for (final c in ref.read(beginnerHomeControllerProvider).laneAllCandidates()) {
      final code = c.countryCode.trim().toUpperCase();
      if (isAiSupportedRegion(code) == true) {
        counts[code] = (counts[code] ?? 0) + 1;
      }
    }
    // 始终至少展示主流四国（US / JP / SG / GB），即使 count == 0 点击后也可直接引导粘贴该国家宽或选节点。
    for (final pinned in const ['US', 'JP', 'SG', 'GB', 'KR']) {
      counts.putIfAbsent(pinned, () => 0);
    }
    final orderedCodes = <String>[
      'US',
      'JP',
      'SG',
      'GB',
      'KR',
      'TW',
      for (final k in counts.keys)
        if (!const ['US', 'JP', 'SG', 'GB', 'KR', 'TW'].contains(k)) k,
    ];
    return [
      for (final code in orderedCodes)
        if (counts.containsKey(code))
          (
            countryCode: code,
            label: labels[code] ?? code,
            count: counts[code] ?? 0,
          ),
    ];
  }

  /// 一键按国家/地区切换 AI 护航出口（优先选用该国已保存的独立家宽，其次选用该国最优评分节点；若无该国节点则弹出选节点/粘贴面板）。
  Future<bool> quickSwitchAiCountry(
    String countryCode, {
    BuildContext? context,
  }) async {
    final code = countryCode.trim().toUpperCase();
    if (isAiSupportedRegion(code) != true) {
      globalState.showNotifier('AI 护航仅支持合规海外地区（如美国、日本、新加坡、英国、韩国）');
      return false;
    }

    // 1. 优先匹配该国已保存的独立家宽节点
    final matchingCustom = ref
        .read(aiShieldConfigProvider)
        .customProxies
        .where((e) => e.countryCode.trim().toUpperCase() == code)
        .firstOrNull;
    if (matchingCustom != null) {
      final res = await upsertAndActivateCustomProxy(
        matchingCustom,
        context: context,
        replaceEntryId: matchingCustom.id,
      );
      return res.ok;
    }

    // 2. 匹配当前订阅下该国最佳候选节点
    final candidate = _pickDefaultAiCandidate(preferredCountryCode: code);
    if (candidate != null && candidate.countryCode.toUpperCase() == code) {
      await selectAiNode(candidate, context: context);
      return true;
    }

    // 3. 当前订阅没有该国节点时，友好引导粘贴该国家宽或查看全部节点
    globalState.showNotifier('当前配置暂无 $code 节点，可粘贴该地区家宽代理或切换订阅');
    if (context != null && context.mounted) {
      await showAiNodePickerSheetForController(context, ref);
    }
    return false;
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
      case 'upgrade_to_tun':
        await enableAiShield(context: context);
        break;
      case 'engage_kill_switch':
        await engageEmergencyKillSwitch(context: context);
        break;
      case 'disengage_kill_switch':
        await disengageEmergencyKillSwitch(context: context);
        break;
      case 'replace_ai_proxy':
        if (context != null && context.mounted) {
          await showAiNodePickerSheetForController(context, ref);
        } else {
          selectTab(AiShieldSubTab.defenseChannels);
        }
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
      case 'lock_timezone':
        final activeCode = ref.read(aiShieldLiveSummaryProvider).exitCountry;
        final currentTz =
            ref.read(aiShieldRuntimeProvider).hostSnapshot?.timeZoneId ?? '';
        final targetTz = isCompliantOverseasTimeZone(currentTz)
            ? normalizeHostTimeZoneId(currentTz)
            : recommendedTimeZoneForCountry(activeCode);
        await setHostTimeZone(targetTz, disableAuto: true);
        break;
      case 'copy_agent_repair':
        await copyAgentRepairPrompt();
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
  Future<bool> enableAiShield({
    BuildContext? context,
    bool internalCall = false,
  }) async {
    final callerNav = (context != null && context.mounted)
        ? Navigator.maybeOf(context)
        : null;
    final runtimeNotifier = ref.read(aiShieldRuntimeProvider.notifier);
    if (!internalCall) {
      if (_shieldTransitionInFlight || ref.read(aiShieldRuntimeProvider).isBusy) {
        return false;
      }
      _shieldTransitionInFlight = true;
      runtimeNotifier.setBusy(true);
    }

    var lockHeld = !internalCall;
    void releaseEntryLockForInteractiveSheet() {
      if (lockHeld) {
        lockHeld = false;
        _shieldTransitionInFlight = false;
        if (!_disposed) runtimeNotifier.setBusy(false);
      }
    }

    var setHomeOp = false;
    try {
      if (ref.read(currentProfileProvider) == null) {
        final hasCustom =
            ref.read(aiShieldConfigProvider).customProxies.isNotEmpty;
        if (hasCustom) {
          final bootstrapped = await _ensureBootstrapProfileExists();
          if (!bootstrapped) return false;
        } else {
          final uiCtx =
              (callerNav != null && callerNav.mounted
                  ? callerNav.context
                  : null) ??
              globalState.navigatorKey.currentContext;
          if (uiCtx != null && uiCtx.mounted) {
            releaseEntryLockForInteractiveSheet();
            await showAiNodePickerSheetForController(uiCtx, ref);
            return ref.read(aiShieldLiveSummaryProvider).enabled;
          }
          ref.read(currentPageLabelProvider.notifier).toProfiles();
          globalState.showNotifier('请先添加家宽节点或导入订阅配置');
          return false;
        }
      }

      final existingLane = _currentAiLane();
      BeginnerProxyTarget? target = existingLane?.target;
      if (target == null) {
        final customFirst =
            ref.read(aiShieldConfigProvider).customProxies.firstOrNull;
        if (customFirst != null) {
          target = BeginnerProxyTarget(
            groupName: kAiShieldBaseGroupName,
            proxyName: customFirst.name,
            type: BeginnerProxyTargetType.manual,
            countryCode: customFirst.countryCode,
          );
        } else {
          final candidate = _pickDefaultAiCandidate();
          if (candidate == null) {
            final uiCtx =
                (callerNav != null && callerNav.mounted
                    ? callerNav.context
                    : null) ??
                globalState.navigatorKey.currentContext;
            if (uiCtx != null && uiCtx.mounted) {
              releaseEntryLockForInteractiveSheet();
              await showAiNodePickerSheetForController(uiCtx, ref);
              return ref.read(aiShieldLiveSummaryProvider).enabled;
            }
            globalState.showNotifier('当前订阅暂无可用节点，请直接粘贴家宽代理或更换订阅');
            return false;
          }
          target = BeginnerProxyTarget(
            groupName: candidate.groupName,
            proxyName: candidate.proxyName,
            type: BeginnerProxyTargetType.autoCountry,
            countryCode: candidate.countryCode,
          );
        }
      }

      var shieldCfg = ref.read(aiShieldConfigProvider);
      var coexistenceMode = false;
      if (shieldCfg.dedicatedIngressEnabled) {
        final ({bool cleared, bool coexistenceMode}) res;
        if (callerNav != null && callerNav.mounted) {
          res = await _ensurePortReadyOrResolve(
            port: shieldCfg.dedicatedPort,
            context: callerNav.context,
          );
        } else {
          res = await _ensurePortReadyOrResolve(port: shieldCfg.dedicatedPort);
        }
        if (!res.cleared) return false;
        coexistenceMode = res.coexistenceMode;
        shieldCfg = ref.read(aiShieldConfigProvider);
      }

      // 默认强制联动开启「深度代理（虚拟网卡 TUN）」以确保全机应用与 CLI 零真实 IP 泄露。
      // 先检测本机是否已有外部软件（如 Clash Verge TUN）占用了 198.18.0.x 虚拟网卡隧道。
      final tunAlreadyActive = ref.read(realTunEnableProvider);
      if (!coexistenceMode && !tunAlreadyActive) {
        final detectTun = ref.read(aiExternalTunDetectorProvider);
        var externalTun = await detectTun(mclashTunActive: false);
        while (externalTun != null) {
          final uiCtx =
              (callerNav != null && callerNav.mounted
                  ? callerNav.context
                  : null) ??
              globalState.navigatorKey.currentContext;
          if (uiCtx == null || !uiCtx.mounted) {
            coexistenceMode = true;
            break;
          }
          final decision = await showDialog<String>(
            context: uiCtx,
            builder: (dCtx) {
              final theme = MorewaterTheme.obsidianOf(dCtx);
              return AlertDialog(
                backgroundColor: theme.backgroundAlt,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(18),
                  side: BorderSide(color: theme.glow.withValues(alpha: 0.28)),
                ),
                title: Text(
                  '检测到其他软件正在占用虚拟网卡（TUN）',
                  style: TextStyle(
                    color: theme.ink,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                content: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 440),
                  child: Text(
                    '为防止真实 IP / DNS 泄露并让全部 AI 软件直接可用，开启 AI 护航会自动启动「深度代理（虚拟网卡 TUN）」。\n\n'
                    '当前检测到另一张虚拟网卡（$externalTun，常见于 Clash Verge 的 TUN 模式）正在运行，双虚拟网卡同时开启会导致断网：\n'
                    '• 推荐：先关闭另一款软件的 TUN 开关，再点「重试深度护航」；\n'
                    '• 备选：仅开启 :${shieldCfg.dedicatedPort} 专口并存（不启虚拟网卡）。',
                    style: TextStyle(
                      color: theme.soft,
                      fontSize: 13,
                      height: 1.55,
                    ),
                  ),
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.of(dCtx).pop('cancel'),
                    child: Text('取消', style: TextStyle(color: theme.muted)),
                  ),
                  TextButton(
                    onPressed: () => Navigator.of(dCtx).pop('coexist'),
                    child: Text(
                      '仅开专口并存',
                      style: TextStyle(color: theme.sand),
                    ),
                  ),
                  FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: theme.aqua,
                      foregroundColor: const Color(0xFF062028),
                    ),
                    onPressed: () => Navigator.of(dCtx).pop('retry'),
                    child: const Text(
                      '重试深度护航',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
              );
            },
          );
          if (decision == 'retry') {
            externalTun = await detectTun(mclashTunActive: false);
            continue;
          } else if (decision == 'coexist') {
            coexistenceMode = true;
            break;
          } else {
            return false;
          }
        }
      }

      // 首次启用深度代理（TUN）需系统管理员授权：若尚未安装特权 Helper 且有图形上下文，提前一步温和告知原因。
      final sys = ref.read(aiShieldSystemProvider);
      if (!coexistenceMode &&
          !tunAlreadyActive &&
          callerNav != null &&
          callerNav.mounted &&
          !Platform.environment.containsKey('FLUTTER_TEST') &&
          !await sys.checkIsAdmin()) {
        final isWin = sys.isWindows;
        final confirmed = await globalState.showMessage(
          title: '开启 AI 护航将自动启用深度代理（TUN）',
          message: TextSpan(
            text: isWin
                ? '为彻底杜绝真实 IP 与 DNS 泄露，并让 Claude、ChatGPT、Cursor 与命令行工具免配置直接可用，AI 护航会自动启用虚拟网卡（Wintun）接管全机流量。\n\n'
                      '点「继续」后：请在弹出的 Windows「用户账户控制 (UAC)」窗口中点击「是」；授权一次后后续点开将自动秒进深度代理。'
                : '为彻底杜绝真实 IP 与 DNS 泄露，并让 Claude、ChatGPT、Cursor 与命令行工具免配置直接可用，AI 护航会自动启用虚拟网卡（TUN）接管全机流量。\n\n'
                      '点「继续」后：若弹出密码框，请输入电脑开机密码完成首次授权；授权一次后后续每次点开将直接秒进深度代理。',
          ),
          confirmText: '继续',
          cancelText: '取消',
        );
        if (confirmed != true) return false;
      }

      final wasStarted = ref.read(isStartProvider);
      final previousProfileId = ref.read(currentProfileIdProvider);
      final previousAiLane = existingLane;
      final previousSystemProxy = ref.read(networkSettingProvider).systemProxy;
      final previousTunEnable = ref.read(patchClashConfigProvider).tun.enable;
      final previousMode = ref.read(patchClashConfigProvider).mode;
      final previousPreferredMode =
          ref.read(beginnerHomeProvider).preferredMode;
      final previousStartedStandalone =
          ref.read(aiShieldConfigProvider).startedStandaloneByAiShield;
      final smartController = ref.read(smartProxyProbeControllerProvider);
      final previousSmart = smartController.captureOwnership();

      Future<void> rollbackAiTunActivation() async {
        if (_disposed) return;
        if (previousAiLane != null) {
          _persistAiLane(previousAiLane);
        } else if (previousProfileId != null) {
          final key = '$previousProfileId';
          ref.read(beginnerHomeProvider.notifier).update((s) {
            final map = Map<String, BeginnerProfilePreset>.from(s.profiles);
            final preset = map[key];
            if (preset != null) {
              map[key] = preset.copyWith(
                lanes:
                    preset.lanes.where((l) => l.scene != LaneScene.ai).toList(),
              );
            }
            return s.copyWith(profiles: map);
          });
        }
        ref
            .read(networkSettingProvider.notifier)
            .update((s) => s.copyWith(systemProxy: previousSystemProxy));
        ref
            .read(patchClashConfigProvider.notifier)
            .update(
              (s) => s
                  .copyWith(mode: previousMode)
                  .copyWith
                  .tun(enable: previousTunEnable),
            );
        ref.read(beginnerHomeProvider.notifier).update(
          (s) => s.copyWith(
            preferredMode: previousPreferredMode,
            aiShield: s.aiShield.copyWith(
              startedStandaloneByAiShield: previousStartedStandalone,
            ),
          ),
        );
        if (wasStarted) {
          if (!ref.read(isStartProvider) ||
              ref.read(coreStatusProvider) != CoreStatus.connected) {
            await ref.read(setupActionProvider.notifier).updateStatus(true);
          } else {
            await ref
                .read(setupActionProvider.notifier)
                .applyProfileChecked(force: true, silence: true);
          }
        }
        if (previousSmart != null &&
            ref.read(currentProfileIdProvider) == previousSmart.profileId) {
          smartController.activate(previousSmart.policy, previousSmart.target);
        } else {
          smartController.release();
        }
      }

      _invalidateInFlightAudit();
      runtimeNotifier.resetQuarantine();
      setHomeOp =
          !coexistenceMode && beginnerHomeOperationNotifier.value == null;
      if (setHomeOp) {
        beginnerHomeOperationNotifier.value = const BeginnerHomeOperation(
          label: '正在启用深度代理与 AI 护航',
          mode: BeginnerHomeMode.deep,
        );
      }

      final activeTarget = target;
      final activationSucceeded = await ref
          .read(setupActionProvider.notifier)
          .withStatusTransaction(() async {
            _persistAiLane(
              ProxyLane(
                scene: LaneScene.ai,
                enable: true,
                target: activeTarget,
                extraDomains: existingLane?.extraDomains ?? const [],
              ),
            );
            final isStandaloneProfile = isStandaloneBootstrapProfile();
            if (!wasStarted && isStandaloneProfile) {
              ref.read(beginnerHomeProvider.notifier).update(
                (s) => s.copyWith(
                  aiShield: s.aiShield.copyWith(
                    startedStandaloneByAiShield: true,
                  ),
                ),
              );
            }

            bool applied;
            if (coexistenceMode) {
              if (!wasStarted) {
                final detector = ref.read(aiShieldConflictDetectorProvider);
                final currentMixedPort =
                    ref.read(patchClashConfigProvider).mixedPort;
                final mainPortConflict = await detector.inspect(
                  port: currentMixedPort,
                  ownedByMclash: false,
                );
                if (mainPortConflict.hasConflict) {
                  final bypassMixed = await detector.findAvailableBackupPort(
                    preferredStart: 17890,
                  );
                  runtimeNotifier.recordCoexistenceMixedPortRestore(
                    currentMixedPort,
                  );
                  ref
                      .read(transientMixedPortOverrideProvider.notifier)
                      .setOverride(bypassMixed);
                }
                ref
                    .read(patchClashConfigProvider.notifier)
                    .update(
                      (s) => s
                          .copyWith(mode: Mode.rule)
                          .copyWith
                          .tun(enable: false),
                    );
                ref
                    .read(networkSettingProvider.notifier)
                    .update((s) => s.copyWith(systemProxy: false));
                applied = await ref
                    .read(setupActionProvider.notifier)
                    .updateStatus(true, isInit: !ref.read(initProvider));
              } else {
                applied = await ref
                    .read(setupActionProvider.notifier)
                    .applyProfileChecked(force: true, silence: true);
              }
            } else {
              // 标准安全路径：点开 AI 护航直接联动进入「深度代理（虚拟网卡 TUN）」！
              // 若此前已开启日常代理（systemProxy=true），保持系统代理不断线直至 TUN 虚拟网卡确权就绪后再切换。
              final homeCtrl = ref.read(beginnerHomeControllerProvider);
              BeginnerProxyTarget? deepTarget;
              if (!isStandaloneProfile) {
                final subFallback = _pickDefaultAiCandidate();
                deepTarget =
                    homeCtrl.targetFor(BeginnerHomeMode.deep) ??
                    homeCtrl.targetFor(BeginnerHomeMode.daily) ??
                    (subFallback != null
                        ? BeginnerProxyTarget(
                            groupName: subFallback.groupName,
                            proxyName: subFallback.proxyName,
                            type: BeginnerProxyTargetType.autoCountry,
                            countryCode: subFallback.countryCode,
                          )
                        : null);
                if (deepTarget != null) {
                  homeCtrl.saveTarget(BeginnerHomeMode.deep, deepTarget);
                  ref
                      .read(profilesActionProvider.notifier)
                      .updateCurrentSelectedMap(
                        deepTarget.groupName,
                        deepTarget.proxyName,
                      );
                  smartController.markManualSelect();
                }
              }
              final deferSystemProxyDisable =
                  wasStarted && previousSystemProxy && !tunAlreadyActive;
              if (!deferSystemProxyDisable) {
                ref
                    .read(networkSettingProvider.notifier)
                    .update((s) => s.copyWith(systemProxy: false));
              }
              ref
                  .read(patchClashConfigProvider.notifier)
                  .update(
                    (s) => s
                        .copyWith(mode: Mode.rule)
                        .copyWith
                        .tun(enable: true),
                  );
              ref.read(beginnerHomeProvider.notifier).update(
                (s) => s.copyWith(preferredMode: BeginnerHomeMode.deep.name),
              );

              if (!wasStarted || !tunAlreadyActive) {
                applied = await ref
                    .read(setupActionProvider.notifier)
                    .updateStatus(true, isInit: !ref.read(initProvider));
              } else {
                if (previousMode != Mode.rule) {
                  await ref
                      .read(setupActionProvider.notifier)
                      .changeMode(Mode.rule);
                }
                applied = await ref
                    .read(setupActionProvider.notifier)
                    .applyProfileChecked(force: true, silence: true);
              }

              final tunReady =
                  applied &&
                  ref.read(patchClashConfigProvider).tun.enable &&
                  ref.read(realTunEnableProvider);
              if (_disposed || !tunReady) {
                final setupErr = ref
                    .read(setupActionProvider.notifier)
                    .lastSetupError;
                await rollbackAiTunActivation();
                globalState.showNotifier(
                  (setupErr != null && setupErr.isNotEmpty)
                      ? '订阅配置加载未通过，AI 护航已安全取消：$setupErr'
                      : '虚拟网卡（深度代理 TUN）未能完成授权或启动，AI 护航已安全取消以避免泄漏',
                );
                return false;
              }
              if (deferSystemProxyDisable) {
                ref
                    .read(networkSettingProvider.notifier)
                    .update((s) => s.copyWith(systemProxy: false));
              }
              if (deepTarget == null && !isStandaloneProfile) {
                final postLoadCandidate = _pickDefaultAiCandidate();
                if (postLoadCandidate != null) {
                  deepTarget = BeginnerProxyTarget(
                    groupName: postLoadCandidate.groupName,
                    proxyName: postLoadCandidate.proxyName,
                    type: BeginnerProxyTargetType.autoCountry,
                    countryCode: postLoadCandidate.countryCode,
                  );
                  homeCtrl.saveTarget(BeginnerHomeMode.deep, deepTarget);
                  ref
                      .read(profilesActionProvider.notifier)
                      .updateCurrentSelectedMap(
                        deepTarget.groupName,
                        deepTarget.proxyName,
                      );
                  unawaited(
                    ref.read(proxiesActionProvider.notifier).changeProxy(
                      groupName: deepTarget.groupName,
                      proxyName: deepTarget.proxyName,
                    ),
                  );
                }
              }
              if (deepTarget != null) {
                smartController.activate(SmartProxyPolicy.deep, deepTarget);
              }
            }
            if (_disposed || !applied) {
              await rollbackAiTunActivation();
              globalState.showNotifier('AI 护航配置未能生效，请检查本地端口或订阅状态');
              return false;
            }
            return true;
          });
      if (!activationSucceeded) return false;

      if (shieldCfg.dedicatedIngressEnabled) {
        runtimeNotifier.recordActivePort(shieldCfg.dedicatedPort);
      }
      runtimeNotifier.pushEvent(
        severity: 'ok',
        title: coexistenceMode
            ? '已开启仅专口并存模式 · :${shieldCfg.dedicatedPort}'
            : 'AI 护航已开启 · 已自动启动深度代理 (TUN)',
        detail: '锁定节点：${target.proxyName}',
      );
      ref.read(checkIpNumProvider.notifier).add();
      globalState.showNotifier(
        coexistenceMode
            ? '已开启仅专口并存模式 · :${shieldCfg.dedicatedPort}（未启用虚拟网卡）'
            : (tunAlreadyActive && wasStarted
                  ? 'AI 护航已开启 · 深度代理 (TUN) 与专口 :${shieldCfg.dedicatedPort} 协同守护中'
                  : 'AI 护航已开启 · 已自动切换至深度代理 (TUN) 全机防漏保护'),
      );

      unawaited(refreshHostStatus());
      if (shieldCfg.autoVerifyPurityOnSwitch) {
        unawaited(runAuditAndEnforceGate());
      }
      return true;
    } finally {
      if (setHomeOp) {
        beginnerHomeOperationNotifier.value = null;
      }
      if (lockHeld) {
        _shieldTransitionInFlight = false;
        if (!_disposed) runtimeNotifier.setBusy(false);
      }
    }
  }

  Future<void> disableAiShield() async {
    final runtimeNotifier = ref.read(aiShieldRuntimeProvider.notifier);
    final runtimeSnap = ref.read(aiShieldRuntimeProvider);
    if (_shieldTransitionInFlight || runtimeSnap.isBusy) return;
    final existingLane = _currentAiLane();
    if (existingLane == null || !existingLane.enable) return;
    _invalidateInFlightAudit();
    _shieldTransitionInFlight = true;
    runtimeNotifier.setBusy(true);
    try {
      _persistAiLane(existingLane.copyWith(enable: false));
      if (ref.read(aiShieldConfigProvider).emergencyKillSwitch) {
        ref.read(beginnerHomeProvider.notifier).update(
          (s) => s.copyWith(
            aiShield: s.aiShield.copyWith(
              emergencyKillSwitch: false,
              killSwitchReason: null,
            ),
          ),
        );
      }
      // 还原并存模式下临时避让的端口
      final restoreMixed = runtimeSnap.restoredMixedPortOnStop;
      ref.read(transientMixedPortOverrideProvider.notifier).setOverride(null);
      ref.read(transientAiPortOverrideProvider.notifier).setOverride(null);
      if (restoreMixed != null) {
        runtimeNotifier.recordCoexistenceMixedPortRestore(null);
        if (ref.read(patchClashConfigProvider).mixedPort != restoreMixed) {
          ref
              .read(patchClashConfigProvider.notifier)
              .update((s) => s.copyWith(mixedPort: restoreMixed));
        }
      }

      final currentProfile = ref.read(currentProfileProvider);
      final shieldAfterDisable = ref.read(aiShieldConfigProvider);
      final standaloneOnly =
          isStandaloneBootstrapProfile(currentProfile) &&
          (shieldAfterDisable.startedStandaloneByAiShield ||
              !ref.read(networkSettingProvider).systemProxy);
      if (standaloneOnly && ref.read(isStartProvider)) {
        await ref.read(setupActionProvider.notifier).withStatusTransaction(() async {
          ref.read(beginnerHomeProvider.notifier).update(
            (s) => s.copyWith(
              preferredMode: BeginnerHomeMode.daily.name,
              aiShield: s.aiShield.copyWith(
                startedStandaloneByAiShield: false,
              ),
            ),
          );
          ref
              .read(patchClashConfigProvider.notifier)
              .update((s) => s.copyWith.tun(enable: false));
          ref
              .read(networkSettingProvider.notifier)
              .update((s) => s.copyWith(systemProxy: true));
          await ref.read(setupActionProvider.notifier).updateStatus(false);
        });
      } else {
        if (shieldAfterDisable.startedStandaloneByAiShield) {
          ref.read(beginnerHomeProvider.notifier).update(
            (s) => s.copyWith(
              aiShield: s.aiShield.copyWith(
                startedStandaloneByAiShield: false,
              ),
            ),
          );
        }
        await ref
            .read(setupActionProvider.notifier)
            .applyProfile(force: true, silence: true);
      }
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
      _shieldTransitionInFlight = false;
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
    _invalidateInFlightAudit();
    runtimeNotifier.resetQuarantine();
    final wasKillSwitchActive =
        ref.read(aiShieldConfigProvider).emergencyKillSwitch;
    if (wasKillSwitchActive) {
      ref.read(beginnerHomeProvider.notifier).update(
        (s) => s.copyWith(
          aiShield: s.aiShield.copyWith(
            emergencyKillSwitch: false,
            killSwitchReason: null,
          ),
        ),
      );
    }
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
        unawaited(
          runAuditAndEnforceGate(
            suppressSandboxAutoCutoff: wasKillSwitchActive,
          ),
        );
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
    int? resolvedPortOverride;
    if (laneEnabled &&
        next.dedicatedIngressEnabled &&
        (!previous.dedicatedIngressEnabled ||
            next.dedicatedPort != previous.dedicatedPort)) {
      final res = await _ensurePortReadyOrResolve(
        port: next.dedicatedPort,
        context: context,
      );
      if (!res.cleared) return false;
      resolvedPortOverride = ref.read(aiShieldConfigProvider).dedicatedPort;
    }

    late AiShieldConfig resolvedNext;
    ref.read(beginnerHomeProvider.notifier).update((state) {
      final cur = state.aiShield;
      var candidate = transform(cur);
      if (resolvedPortOverride != null) {
        candidate = candidate.copyWith(dedicatedPort: resolvedPortOverride);
      }
      // 当用户主动关闭「自动断网保护」总开关时，同步解除非手动触发的泄露自动断网锁死状态。
      if (!candidate.strictFailClosed &&
          cur.strictFailClosed &&
          candidate.emergencyKillSwitch &&
          !(candidate.killSwitchReason?.startsWith('手动') ?? false)) {
        candidate = candidate.copyWith(
          emergencyKillSwitch: false,
          killSwitchReason: null,
        );
      }
      resolvedNext = candidate;
      return state.copyWith(aiShield: candidate);
    });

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
  Future<AiShieldAuditReport?> runAuditAndEnforceGate({
    bool suppressSandboxAutoCutoff = false,
  }) async {
    final runtime = ref.read(aiShieldRuntimeProvider);
    if (runtime.isAuditing && _inFlightAuditGeneration == _auditGeneration) {
      return runtime.latestReport;
    }
    final myGen = ++_auditGeneration;
    _inFlightAuditGeneration = myGen;
    final capturedProfileId = ref.read(currentProfileIdProvider);
    final capturedPinned = _currentAiLane()?.target?.proxyName;
    bool isStale() =>
        _disposed ||
        !ref.mounted ||
        myGen != _auditGeneration ||
        capturedProfileId != ref.read(currentProfileIdProvider) ||
        capturedPinned != _currentAiLane()?.target?.proxyName;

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
      stepLabel: '步骤 1/4 · 正在采样本机硬件网卡、系统环境与安全围栏探针…',
    );
    try {
      final bridge = ref.read(aiHostProtectionBridgeProvider);
      if (bridge.isSidecarAvailable) {
        final everydayPort = _effectiveEverydayMixedPort();
        final results = await Future.wait([
          bridge.queryStatus(port: cfg.dedicatedPort, everydayPort: everydayPort),
          bridge.auditSandbox(port: cfg.dedicatedPort, everydayPort: everydayPort),
        ]);
        final snap = results[0] as AiHostProtectionSnapshot?;
        var sb = results[1] as AiSandboxAuditSnapshot?;
        // 若命令行 Seatbelt 沙盒处于开启态但历史 .sb 规则过期或探针异常，先自动重同步一次自愈，避免误拉闸。
        if (!isStale() &&
            sb != null &&
            sb.sandboxEnabled &&
            (!sb.sandboxInstalled || sb.failCount > 0)) {
          await bridge.syncSandbox(
            port: cfg.dedicatedPort,
            everydayPort: everydayPort,
          );
          if (!isStale()) {
            sb = await bridge.auditSandbox(
              port: cfg.dedicatedPort,
              everydayPort: everydayPort,
            );
          }
        }
        if (!isStale()) {
          if (snap != null) runtimeNotifier.recordHostSnapshot(snap);
          if (sb != null) runtimeNotifier.recordSandboxAudit(sb);
        }
      }

      if (isStale()) return null;
      runtimeNotifier.setAuditStep(
        0.52,
        '步骤 2/4 · 正在并发探测 6 大核心 AI 域名同出口与匿名线路属性…',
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
      if (isStale()) return null;

      runtimeNotifier.setAuditStep(
        0.90,
        '步骤 3/4 · 正在汇总 100 权重本机环境归因与备线洁净度门禁…',
      );
      runtimeNotifier.recordAuditReport(report);
      sampleLiveTelemetryTick();

      final pinnedName = _currentAiLane()?.target?.proxyName;
      final latestCfg = ref.read(aiShieldConfigProvider);
      final hostTakeoverActive =
          ref.read(realTunEnableProvider) ||
          ref.read(networkSettingProvider).systemProxy;
      final directModeLeak =
          hostTakeoverActive &&
          ref.read(patchClashConfigProvider).mode == Mode.direct;
      final currentSandboxAudit = ref.read(aiShieldRuntimeProvider).sandboxAudit;
      var autoLeakReason = latestCfg.strictFailClosed
          ? detectAutoLeakCutoffReason(
              report: report,
              sandboxAudit: suppressSandboxAutoCutoff
                  ? null
                  : currentSandboxAudit,
              tunDirectLeak: directModeLeak,
            )
          : null;

      // 连续 2 次确认防抖（防外部探针偶发超时/抖动误拉闸）：
      // 除 Mode.direct 全机直连确定性泄漏外，凡由外部探针触发的拉闸信号必须等待 3s 后用新连接二次复核；
      // 仅当连续两次均检出真实受限区/泄漏风险时才触发断网保护，单次网络毛刺自动吸收不断流！
      if (autoLeakReason != null &&
          !directModeLeak &&
          !latestCfg.emergencyKillSwitch &&
          (_currentAiLane()?.enable ?? false)) {
        final retryDelay = Platform.environment.containsKey('FLUTTER_TEST')
            ? Duration.zero
            : const Duration(seconds: 3);
        if (retryDelay > Duration.zero) {
          await Future<void>.delayed(retryDelay);
        }
        if (isStale()) return null;
        final confirmReport = await ref
            .read(aiShieldAuditServiceProvider)
            .runAudit(
              port: cfg.dedicatedPort,
              currentGroupExit: currentExit,
              dedicatedIngressEnabled: cfg.dedicatedIngressEnabled,
              allowAnonymousPurityCheck: cfg.allowAnonymousPurityCheck,
              isNonRuleMode: ref.read(patchClashConfigProvider).mode != Mode.rule,
            );
        if (isStale()) return null;
        final confirmedReason = detectAutoLeakCutoffReason(
          report: confirmReport,
          sandboxAudit: suppressSandboxAutoCutoff ? null : currentSandboxAudit,
          tunDirectLeak: false,
        );
        if (confirmedReason == null) {
          runtimeNotifier.recordAuditReport(confirmReport);
          sampleLiveTelemetryTick();
          runtimeNotifier.pushEvent(
            severity: 'warn',
            title: '吸收单次外部探针瞬时抖动（二次复核正常）',
            detail: '首次探测出现波动，3 秒二次复核确认出口合规安全，保持 AI 长连接不断流。',
          );
          autoLeakReason = null;
        } else {
          runtimeNotifier.recordAuditReport(confirmReport);
          autoLeakReason = confirmedReason;
        }
      }

      if (suppressSandboxAutoCutoff &&
          autoLeakReason == null &&
          latestCfg.strictFailClosed &&
          currentSandboxAudit != null &&
          currentSandboxAudit.sandboxEnabled &&
          currentSandboxAudit.failCount > 0) {
        runtimeNotifier.pushEvent(
          severity: 'warn',
          title: '已恢复 AI 联网 · 命令行沙盒待检查',
          detail: '专口与出口 IP 核验正常，已抑制沙盒探针重复拉闸；可在「应用与启动」页重同步或关闭命令行沙盒。',
        );
      }

      if (autoLeakReason != null &&
          !latestCfg.emergencyKillSwitch &&
          (_currentAiLane()?.enable ?? false)) {
        await engageEmergencyKillSwitch(autoReason: autoLeakReason);
      } else {
        final okCountries = report.domainChecks
            .where((c) => c.supportedRegion == true)
            .map((c) => c.country?.trim().toUpperCase())
            .whereType<String>()
            .where((c) => c.isNotEmpty)
            .toSet();
        if (okCountries.length > 1) {
          runtimeNotifier.pushEvent(
            severity: 'warn',
            title: '机场多地区海外分流（${okCountries.join("/")}）· 连接保持畅通',
            detail: '当前订阅在服务端将不同 AI 平台分流至多个合规海外地区（无国内泄露），Codex / Claude 正常可用；如需单 IP 满分可粘贴独立家宽。',
          );
        }
        final pinnedIsCustom =
            pinnedName != null &&
            latestCfg.customProxies.any((c) => c.name.trim() == pinnedName);
        final pinnedGrade = pinnedName == null
            ? AiNodeLineGrade.standard
            : classifyAiNodeLineGrade(
                pinnedName,
                isCustom: pinnedIsCustom,
                purity: ref.read(aiShieldRuntimeProvider).purityByProxy[pinnedName],
              );
        final degradedToDatacenterFromResidential =
            pinnedGrade == AiNodeLineGrade.residential &&
            report.purity.datacenterFlag == true;
        if (latestCfg.allowSameCountryFailover &&
            report.channelStatus != AiShieldChannelStatus.circuitBroken &&
            currentExit != null &&
            currentExit != 'REJECT' &&
            pinnedName != null &&
            currentExit != pinnedName &&
            (!report.isFailoverEligible ||
                degradedToDatacenterFromResidential)) {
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
      }
      return report;
    } catch (_) {
      if (!_disposed && ref.mounted && _inFlightAuditGeneration == myGen) {
        runtimeNotifier.setAuditing(false);
      }
      return null;
    } finally {
      if (_inFlightAuditGeneration == myGen) {
        _inFlightAuditGeneration = null;
      }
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
    final everydayPort = _effectiveEverydayMixedPort();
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

  /// 外科手术式只切断 AI 相关活跃连接（保留微信、SSH、普通浏览器下载等日常连接 100% 不断流）；
  /// 当测试桩或极端环境下无法枚举连接明细时，Fail-Closed 安全回退 `_core.closeConnections()`。
  Future<int> _closeAiConnectionsSelectively() async {
    final routeGroup =
        ref.read(activeLaneRoutesProvider)[LaneScene.ai] ??
        kAiShieldBaseGroupName;
    final extraDomains = _currentAiLane()?.extraDomains ?? const <String>[];
    String bareDomain(String d) => d
        .trim()
        .toLowerCase()
        .replaceFirst(RegExp(r'^(?:\+\.|\*\.|\.)+'), '')
        .replaceFirst(RegExp(r'\.+$'), '');
    final aiSuffixes = <String>{
      ...kAiShieldCoreAgentDomains.map(bareDomain),
      ...kAiShieldBrowserAuthDomains.map(bareDomain),
      ...kAiShieldBootstrapDomains.map(bareDomain),
      ...extraDomains.map(bareDomain),
    }..remove('');
    const aiProcessTokens = <String>[
      'claude',
      'codex',
      'chatgpt',
      'antigravity',
      'language_server',
      'agy',
      'cursor',
      'windsurf',
      'gemini',
    ];
    final dedicatedPortStr = '${ref.read(aiShieldConfigProvider).dedicatedPort}';

    try {
      final conns = await _core.getConnections();
      final targets = conns.where((c) {
        if (c.chains.any(
          (ch) =>
              ch == routeGroup ||
              ch.startsWith(kAiShieldBaseGroupName) ||
              ch.startsWith(kAiShieldRelayBaseGroupName),
        )) {
          return true;
        }
        if (c.metadata.specialRules == kAiShieldSubRuleName ||
            c.metadata.specialProxy.startsWith(kAiShieldBaseGroupName) ||
            c.metadata.destinationPort == dedicatedPortStr &&
                c.metadata.destinationIP == '127.0.0.1' ||
            c.rulePayload.startsWith('mclash-AI-')) {
          return true;
        }
        final host = c.metadata.host.trim().toLowerCase();
        if (host.isNotEmpty &&
            aiSuffixes.any((s) => host == s || host.endsWith('.$s'))) {
          return true;
        }
        final proc = c.metadata.process.trim().toLowerCase();
        if (proc.isNotEmpty && aiProcessTokens.any(proc.contains)) {
          return true;
        }
        return false;
      }).toList();
      if (targets.isNotEmpty) {
        await Future.wait(targets.map((c) => _core.closeConnection(c.id)));
      }
      return targets.length;
    } catch (_) {
      await _core.closeConnections();
      return -1;
    }
  }

  Future<void> _persistKillSwitchAuditEvent({
    required String severity,
    required String title,
    required String detail,
  }) async {
    if (Platform.environment.containsKey('FLUTTER_TEST')) return;
    try {
      final homeDir = await appPath.homeDirPath;
      final dir = Directory(p.join(homeDir, 'ai-shield-host'));
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      final file = File(p.join(dir.path, 'killswitch-history.jsonl'));
      final entry = jsonEncode(<String, Object?>{
        'at': DateTime.now().toIso8601String(),
        'severity': severity,
        'title': title,
        'detail': detail,
        'pinnedNode': _currentAiLane()?.target?.proxyName,
        'mode': ref.read(patchClashConfigProvider).mode.name,
      });
      List<String> existing = const <String>[];
      if (await file.exists()) {
        try {
          existing = (await file.readAsLines())
              .where((l) => l.trim().isNotEmpty)
              .toList();
        } catch (_) {}
      }
      final nextLines = <String>[
        if (existing.length >= 99)
          ...existing.sublist(existing.length - 99)
        else
          ...existing,
        entry,
      ];
      await file.writeAsString(
        '${nextLines.join('\n')}\n',
        mode: FileMode.writeOnly,
        flush: true,
      );
    } catch (_) {}
  }

  /// 一键紧急断网（手动拉闸或检测到 IP / DNS 泄露时自动拉闸）：
  /// 保持 `:27890` 与全部 AI 域名规则挂载并硬锁定为 `REJECT`，将 AI 域名 DNS 锁死为 `rcode://refused`，
  /// 同时精准切断当前所有活跃 AI 连接，确保受护 AI 软件 0 数据包、0 DNS 查询外泄，日常微信/SSH/网页不受影响。
  Future<bool> engageEmergencyKillSwitch({
    String? autoReason,
    BuildContext? context,
  }) async {
    _invalidateInFlightAudit();
    final runtimeNotifier = ref.read(aiShieldRuntimeProvider.notifier);
    final reason = (autoReason != null && autoReason.trim().isNotEmpty)
        ? autoReason.trim()
        : '手动开启一键断网锁死';
    final isManual = autoReason == null || autoReason.trim().isEmpty;

    final existing = _currentAiLane();
    if (existing == null || !existing.enable) {
      _persistAiLane(
        ProxyLane(
          scene: LaneScene.ai,
          enable: true,
          target: existing?.target,
          extraDomains: existing?.extraDomains ?? const [],
        ),
      );
    }

    ref.read(beginnerHomeProvider.notifier).update(
      (s) => s.copyWith(
        aiShield: s.aiShield.copyWith(
          emergencyKillSwitch: true,
          killSwitchReason: reason,
        ),
      ),
    );
    unawaited(preferences.saveConfig(ref.read(configProvider)));

    var closedCount = 0;
    if (ref.read(isStartProvider)) {
      runtimeNotifier.setBusy(true);
      try {
        await ref.read(setupActionProvider.notifier).withStatusTransaction(() async {
          if (ref.read(patchClashConfigProvider).mode != Mode.rule) {
            ref
                .read(patchClashConfigProvider.notifier)
                .update((s) => s.copyWith(mode: Mode.rule));
          }
          await ref
              .read(setupActionProvider.notifier)
              .applyProfileChecked(force: true, silence: true);
        });
        try {
          closedCount = await _closeAiConnectionsSelectively();
        } catch (e) {
          commonPrint.log(
            '[AI-Shield] closeAiConnections after emergency kill-switch warning: $e',
            logLevel: LogLevel.warning,
          );
        }
      } finally {
        if (!_disposed) runtimeNotifier.setBusy(false);
      }
    } else if (ref.read(patchClashConfigProvider).mode != Mode.rule) {
      ref
          .read(patchClashConfigProvider.notifier)
          .update((s) => s.copyWith(mode: Mode.rule));
    }

    final eventTitle = isManual ? '已开启紧急断网锁死' : '检测到泄露风险 · 已自动断网保护';
    final closedHint = closedCount >= 0 ? '已精准清理 $closedCount 条 AI 连接，日常微信/网页不受影响' : '活跃连接已切断';
    final eventDetail = '$reason（AI 流量与 DNS 已锁死为 REJECT，$closedHint）';
    runtimeNotifier.pushEvent(
      severity: 'bad',
      title: eventTitle,
      detail: eventDetail,
    );
    unawaited(
      _persistKillSwitchAuditEvent(
        severity: 'bad',
        title: eventTitle,
        detail: eventDetail,
      ),
    );
    globalState.showNotifier(
      isManual
          ? '已开启 AI 紧急断网保护：AI 流量与 DNS 已 100% 锁死（日常上网不受影响）'
          : '自动断网保护已触发：$reason',
    );
    sampleLiveTelemetryTick();
    return true;
  }

  /// 解除紧急断网锁死并恢复 AI 专属护航通道。
  Future<bool> disengageEmergencyKillSwitch({BuildContext? context}) async {
    _invalidateInFlightAudit();
    final runtimeNotifier = ref.read(aiShieldRuntimeProvider.notifier);
    final prevCfg = ref.read(aiShieldConfigProvider);
    if (!prevCfg.emergencyKillSwitch) return true;

    ref.read(beginnerHomeProvider.notifier).update(
      (s) => s.copyWith(
        aiShield: s.aiShield.copyWith(
          emergencyKillSwitch: false,
          killSwitchReason: null,
        ),
      ),
    );

    final lane = _currentAiLane();
    if (lane?.enable == true && ref.read(isStartProvider)) {
      runtimeNotifier.setBusy(true);
      try {
        final applied = await ref
            .read(setupActionProvider.notifier)
            .applyProfileChecked(force: true, silence: true);
        if (_disposed || !applied) return false;
      } finally {
        if (!_disposed) runtimeNotifier.setBusy(false);
      }
      if (ref.read(aiShieldConfigProvider).autoVerifyPurityOnSwitch) {
        unawaited(runAuditAndEnforceGate(suppressSandboxAutoCutoff: true));
      }
    } else if (lane == null || !lane.enable) {
      await enableAiShield(context: context);
      return true;
    }

    runtimeNotifier.pushEvent(
      severity: 'ok',
      title: '已解除紧急断网锁死',
      detail: 'AI 专属通道已恢复正常连接，正在复核出口状态。',
    );
    unawaited(preferences.saveConfig(ref.read(configProvider)));
    unawaited(
      _persistKillSwitchAuditEvent(
        severity: 'ok',
        title: '已解除紧急断网锁死',
        detail: '手动或换节点解除紧急断网锁死，恢复 AI 护航连接。',
      ),
    );
    globalState.showNotifier('已解除紧急断网，AI 护航已恢复连接');
    sampleLiveTelemetryTick();
    return true;
  }

  /// 刷新主机状态并压入实时示波器采样点。
  Future<AiHostProtectionSnapshot?> refreshHostStatus({
    bool recordOscilloscopeSample = true,
  }) async {
    if (_inFlightHostRefresh != null) {
      return _inFlightHostRefresh;
    }
    final fut = _performRefreshHostStatus(
      recordOscilloscopeSample: recordOscilloscopeSample,
    );
    _inFlightHostRefresh = fut;
    try {
      return await fut;
    } finally {
      if (identical(_inFlightHostRefresh, fut)) {
        _inFlightHostRefresh = null;
      }
    }
  }

  Future<AiHostProtectionSnapshot?> _performRefreshHostStatus({
    required bool recordOscilloscopeSample,
  }) async {
    if (_disposed || !ref.mounted) return null;
    final bridge = ref.read(aiHostProtectionBridgeProvider);
    final runtimeNotifier = ref.read(aiShieldRuntimeProvider.notifier);
    final port = ref.read(aiShieldConfigProvider).dedicatedPort;
    final everydayPort = _effectiveEverydayMixedPort();
    final snap = await bridge.queryStatus(port: port, everydayPort: everydayPort);
    if (_disposed || !ref.mounted) return snap;
    if (snap != null) {
      runtimeNotifier.recordHostSnapshot(snap);
    }
    final latestCfg = ref.read(aiShieldConfigProvider);
    final hostTakeoverActive =
        ref.read(realTunEnableProvider) ||
        ref.read(networkSettingProvider).systemProxy;
    if (latestCfg.strictFailClosed &&
        !latestCfg.emergencyKillSwitch &&
        (_currentAiLane()?.enable ?? false) &&
        ref.read(isStartProvider) &&
        hostTakeoverActive &&
        ref.read(patchClashConfigProvider).mode == Mode.direct) {
      await engageEmergencyKillSwitch(
        autoReason: '检测到全局切入直连模式，已自动暂停 AI 联网防止真实 IP 与 DNS 泄露',
      );
      if (_disposed || !ref.mounted) return snap;
    }
    if (recordOscilloscopeSample) {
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
      final everydayPort = _effectiveEverydayMixedPort();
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

  /// 统一复用首次特权核心授权执行系统级主机操作（时区锁定/切换、网卡 IPv6 开关）：
  /// 若特权 Helper 已驻留（如开启深度代理 TUN 时已输过一次密码），全程 0 弹窗瞬时完成；
  /// 若尚未授权，仅触发一次标准核心授权并升级驻留，后续所有 TUN / 时区 / IPv6 操作永久免二次密码。
  Future<String> _runPrivilegedHostRpc(
    Future<String> Function() rpcCall,
  ) async {
    var err = await rpcCall();
    if (err != 'ERR_NOT_PRIVILEGED') {
      return err;
    }
    coreController.preparePrivilegedAttempt();
    final authCode = await system.authorizeCore();
    if (authCode == AuthorizeCode.error) {
      return '未授予系统管理员权限，操作已取消';
    }
    final restarted = await ref
        .read(coreActionProvider.notifier)
        .restartAfterAuthorization();
    if (!restarted) {
      return coreController.lastPrivilegedStartError ?? '特权服务启动未就绪，请稍后重试';
    }
    err = await rpcCall();
    return err;
  }

  /// 一键关闭系统「自动设置时区」并可选切换目标时区（美西/美东/日本/新加坡/韩国/英国/恢复国内）。
  Future<AiHostActionOutcome> setHostTimeZone(
    String timeZone, {
    bool disableAuto = true,
  }) async {
    final runtimeNotifier = ref.read(aiShieldRuntimeProvider.notifier);
    runtimeNotifier.setHostBusy(true);
    try {
      final trimmedTz = timeZone.trim();
      final err = await _runPrivilegedHostRpc(
        () => coreController.setSystemTimeZone(
          timeZone: trimmedTz,
          disableAuto: disableAuto,
        ),
      );
      await refreshHostStatus();
      final ok = err.isEmpty;
      final title = ok
          ? (trimmedTz.isEmpty
                ? '已关闭系统自动时区并锁定当前时区'
                : '已切换系统时区至 $trimmedTz${disableAuto ? '（自动时区已关闭）' : ''}')
          : '修改系统时区未完成';
      final detail = ok
          ? '已通过 Mclash 特权核心原子更新系统时区状态，防止 Wi-Fi 定位自动切回国内时区。'
          : err;
      runtimeNotifier.pushEvent(
        severity: ok ? 'ok' : 'warn',
        title: title,
        detail: detail,
      );
      globalState.showNotifier(ok ? title : '$title：$err');
      return AiHostActionOutcome(ok: ok, title: title, detail: detail);
    } finally {
      if (!_disposed) runtimeNotifier.setHostBusy(false);
    }
  }

  /// 生成跨平台、零密钥泄露的本机环境异常诊断与一键修复提示词，供用户的任意 AI Agent（Claude / Codex / Antigravity / Cursor）直接执行。
  Future<void> copyAgentRepairPrompt() async {
    final summary = ref.read(aiShieldLiveSummaryProvider);
    final host = ref.read(aiShieldRuntimeProvider).hostSnapshot;
    final everydayPort = _effectiveEverydayMixedPort();
    final homeDir = await appPath.homeDirPath;
    final osName = Platform.operatingSystem;
    final issues = <String>[];

    if (Platform.isMacOS &&
        host != null &&
        (!host.sandboxInstalled || !host.wrapperPathActive)) {
      issues.add(
        '- Seatbelt 包装器目录 `${host.wrappersDirPath.isNotEmpty ? host.wrappersDirPath : "$homeDir/ai-shield-host/bin"}` 尚未在交互式终端 `\$PATH` 置顶生效',
      );
    }
    if (host != null && host.shellClobberCount > 0) {
      issues.add(
        '- 终端配置文件（${host.shellClobberFiles.join(', ')}）存在写死旧代理端口的环境变量，可能覆盖 AI 专口或撞到已关闭端口',
      );
    }
    if (host != null && host.autoTimeZoneActive == true) {
      issues.add(
        '- 系统「自动设置时区」仍处于开启状态（当前时区 `${host.timeZoneId}`），Wi-Fi 定位可能随时切回国内时区',
      );
    }
    if (host != null &&
        summary.exitCountry != 'CN' &&
        !isCompliantOverseasTimeZone(host.timeZoneId)) {
      issues.add(
        '- 当前系统时区 `${host.timeZoneId}` 与 AI 护航出口国家 `${summary.exitCountry ?? "US"}` 不一致（建议同步为 `${recommendedTimeZoneForCountry(summary.exitCountry)}`）',
      );
    }
    if (host != null && host.ipv6EnabledCount > 0) {
      issues.add(
        '- 检测到 ${host.ipv6EnabledCount} 块物理网卡开启公网 IPv6（Mclash TUN 已拦截海外 IPv6，如需彻底关闭可在 Mclash 内点「一键关闭本机 IPv6」）',
      );
    }
    if (issues.isEmpty) {
      issues.add('- 当前未检测到高危冲突，请做一次只读巡检确认终端 `\$PATH`、代理端口与时区状态一致。');
    }

    final prompt = StringBuffer()
      ..writeln('请帮我检查并修复本机 Mclash「AI 护航」运行环境（严禁配置会阻断国内直连/微信/本地服务的全局 PF 锁死防火墙，严禁把系统 DNS 硬编码改成 1.1.1.1）：')
      ..writeln()
      ..writeln('### 本机实时状态摘要')
      ..writeln('- 操作系统：`$osName`')
      ..writeln('- Mclash 数据目录：`$homeDir`')
      ..writeln('- AI 护航独立专口：`127.0.0.1:${summary.dedicatedPort}`（当前出口国家：`${summary.exitCountry ?? "未锁定"}`）')
      ..writeln('- Mclash 日常混合端口：`127.0.0.1:$everydayPort`')
      ..writeln('- 当前系统时区：`${host?.timeZoneId ?? "未知"}`（自动时区：`${host?.autoTimeZoneActive == null ? "未知" : (host!.autoTimeZoneActive! ? "开启" : "已关闭")}`）')
      ..writeln()
      ..writeln('### 待核查与修复项')
      ..writeln(issues.join('\n'))
      ..writeln()
      ..writeln('### 修复要求（安全红线）')
      ..writeln(
        Platform.isMacOS
            ? '1. 确保交互式 Shell（`~/.zshrc` / `~/.zprofile`）将 `"$homeDir/ai-shield-host/bin"` 置于 `\$PATH` 最前面，使 `which claude codex agy` 命中 Seatbelt 包装器。\n'
              '2. 检查 `~/.zshrc` 中的 `HTTP_PROXY` / `HTTPS_PROXY`：若指向已停用的旧端口（如旧 Clash 的 `:7890` 而当前日常端口为 `:$everydayPort`），请清理或改为条件保留写法 `export HTTP_PROXY="\${HTTP_PROXY:-http://127.0.0.1:$everydayPort}"`，并保留 `NO_PROXY="localhost,127.0.0.1,::1,.local,10.0.0.0/8,172.16.0.0/12,192.168.0.0/16"`。\n'
              '3. 检查是否有国内日常软件（如微信、Stype/openless）意外继承了 `HTTP_PROXY=http://127.0.0.1:${summary.dedicatedPort}` 或 `launchctl getenv HTTP_PROXY`，若有请清理 `launchctl unsetenv HTTP_PROXY HTTPS_PROXY ALL_PROXY` 并正常重启该国内软件，确保国内流量走 Mclash TUN 原生直连。\n'
              '4. 修改任何配置文件前请先创建 `.bak` 备份，完成后验证 `claude --version` 与国内网页/微信连通性均正常。'
            : '1. 检查 PowerShell `\$PROFILE` 与用户环境变量 `HKCU\\Environment` 中的 `HTTP_PROXY` / `HTTPS_PROXY`：避免硬编码指向已停用的旧端口，如需设置日常端口请使用 `if (-not \$env:HTTP_PROXY) { \$env:HTTP_PROXY = "http://127.0.0.1:$everydayPort" }`。\n'
              '2. 确保国内日常软件未被注入 `:${summary.dedicatedPort}` AI 专口代理变量，保持国内流量走 Mclash 规则直连。\n'
              '3. 修改任何配置文件前请先创建 `.bak` 备份。',
      );

    await Clipboard.setData(ClipboardData(text: prompt.toString()));
    globalState.showNotifier('已复制「AI Agent 诊断与修复指令」，可直接粘贴给你的 Agent 执行');
  }

  Future<AiHostActionOutcome> disableHostIpv6() async {
    final bridge = ref.read(aiHostProtectionBridgeProvider);
    final runtimeNotifier = ref.read(aiShieldRuntimeProvider.notifier);
    runtimeNotifier.setHostBusy(true);
    try {
      // 优先走已获一次授权的 Mclash 特权核心 RPC（免二次弹密码框，同时支持 macOS 与 Windows）
      if (coreController.isCompleted) {
        final err = await _runPrivilegedHostRpc(
          () => coreController.setHardwareIpv6(disable: true),
        );
        if (err.isEmpty) {
          await refreshHostStatus();
          const title = '已关闭活跃物理网卡 IPv6';
          const detail = '已复用 Mclash 系统授权在所有活跃物理网卡关闭 IPv6，无需重复输入密码。';
          runtimeNotifier.pushEvent(
            severity: 'ok',
            title: title,
            detail: detail,
          );
          globalState.showNotifier(title);
          return const AiHostActionOutcome(
            ok: true,
            title: title,
            detail: detail,
          );
        }
      }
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
    final trimmed = url.trim();
    if (!trimmed.startsWith('https://') && !trimmed.startsWith('http://')) {
      return;
    }
    if (Platform.isMacOS) {
      try {
        await Process.run('/usr/bin/open', [trimmed]);
        return;
      } catch (_) {}
    }
    globalState.openUrl(trimmed);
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

  void _persistAiLane(ProxyLane lane, {int? profileIdOverride}) {
    final key =
        (profileIdOverride ?? ref.read(currentProfileIdProvider))?.toString();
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

  Future<bool> _ensureBootstrapProfileExists() async {
    if (ref.read(currentProfileProvider) != null) return true;
    final runtimeNotifier = ref.read(aiShieldRuntimeProvider.notifier);
    runtimeNotifier.beginExplicitProfileSwitch();
    int? createdId;
    try {
      const minimalYaml = '''
mixed-port: 7890
allow-lan: false
mode: rule
log-level: info
dns:
  enable: true
  ipv6: false
  enhanced-mode: fake-ip
  fake-ip-range: 198.18.0.1/16
  default-nameserver:
    - 223.5.5.5
    - 119.29.29.29
  nameserver:
    - https://doh.pub/dns-query
    - https://dns.alidns.com/dns-query
  proxy-server-nameserver:
    - https://doh.pub/dns-query
    - https://dns.alidns.com/dns-query
proxies: []
proxy-groups:
  - name: PROXY
    type: select
    proxies:
      - DIRECT
rules:
  - MATCH,DIRECT
''';
      final profile = await Profile.normal(
        label: 'AI 独立代理底座',
      ).saveFile(Uint8List.fromList(utf8.encode(minimalYaml)));
      createdId = profile.id;
      ref.read(profilesProvider.notifier).put(profile);
      ref.read(beginnerHomeProvider.notifier).update(
        (s) => s.copyWith(
          aiShield: s.aiShield.copyWith(
            standaloneBootstrapProfileId: profile.id,
          ),
        ),
      );
      ref.read(currentProfileIdProvider.notifier).value = profile.id;
      return true;
    } catch (_) {
      globalState.showNotifier('创建本地代理底座失败，请检查目录写入权限');
      return false;
    } finally {
      runtimeNotifier.endExplicitProfileSwitch(handledProfileId: createdId);
    }
  }

  /// 当用户删除了最后一份机场订阅但仍持有启用的独立 AI 代理时，平滑退回独立底座而不断开 :27890。
  Future<void> preserveCustomAiOnEmptyProfiles(ProxyLane prevAiLane) async {
    final ok = await _ensureBootstrapProfileExists();
    if (!ok) return;
    _persistAiLane(prevAiLane);
    if (ref.read(isStartProvider)) {
      await ref
          .read(setupActionProvider.notifier)
          .applyProfileChecked(force: true, silence: true);
    }
  }

  SmartProxyCandidate? _pickBestCandidateFromList(
    List<SmartProxyCandidate> candidates, {
    String? preferredCountry,
  }) {
    final compliant = candidates
        .where((c) => isAiSupportedRegion(c.countryCode) == true)
        .toList();
    if (compliant.isEmpty) return null;

    final prefCode = preferredCountry?.trim().toUpperCase();
    compliant.sort((a, b) {
      int scoreOf(SmartProxyCandidate c) {
        var score = 0;
        final code = c.countryCode.toUpperCase();
        if (prefCode != null && prefCode.isNotEmpty && code == prefCode) {
          score += 40;
        }
        if (code == 'US') score += 25;
        final grade = classifyAiNodeLineGrade(c.proxyName);
        if (grade == AiNodeLineGrade.residential) {
          score += 45;
        } else if (grade == AiNodeLineGrade.nativeIsp) {
          score += 18;
        }
        return score;
      }

      final cmp = scoreOf(b).compareTo(scoreOf(a));
      return cmp != 0 ? cmp : a.proxyName.compareTo(b.proxyName);
    });
    return compliant.first;
  }

  /// 添加或更新独立家宽/单节点代理，并一键顶替当前 AI 护航出口（自动清熔断、测延迟、失败原子回滚防毒化）。
  Future<({
    bool ok,
    int? delayMs,
    String message,
    AiCustomProxyEntry? entry,
    bool relayHopFailed,
  })> upsertAndActivateCustomProxy(
    AiCustomProxyEntry entry, {
    BuildContext? context,
    String? replaceEntryId,
  }) async {
    final callerNav = (context != null && context.mounted)
        ? Navigator.maybeOf(context)
        : null;
    if (ref.read(currentProfileProvider) == null) {
      final ok = await _ensureBootstrapProfileExists();
      if (!ok) {
        return (
          ok: false,
          delayMs: null,
          message: '未能初始化本地代理配置底座',
          entry: null,
          relayHopFailed: false,
        );
      }
    }

    final runtimeNotifier = ref.read(aiShieldRuntimeProvider.notifier);
    _invalidateInFlightAudit();
    runtimeNotifier.resetQuarantine();

    // 快照更新前的 customProxies 与 aiLane，一旦内核拒绝该节点配置立即原子回滚，绝不毒化全局配置！
    final snapshotAiShield = ref.read(aiShieldConfigProvider);
    final snapshotCustomProxies = List<AiCustomProxyEntry>.from(
      snapshotAiShield.customProxies,
    );
    final snapshotAiLane = _currentAiLane();

    Future<void> rollbackPoisonedConfig() async {
      ref.read(beginnerHomeProvider.notifier).update(
        (s) => s.copyWith(
          aiShield: snapshotAiShield.copyWith(
            customProxies: snapshotCustomProxies,
          ),
        ),
      );
      if (snapshotAiLane != null) {
        _persistAiLane(snapshotAiLane);
      } else {
        final key = ref.read(currentProfileIdProvider)?.toString();
        if (key != null) {
          ref.read(beginnerHomeProvider.notifier).update((s) {
            final map = Map<String, BeginnerProfilePreset>.from(s.profiles);
            final preset = map[key];
            if (preset != null) {
              map[key] = preset.copyWith(
                lanes: preset.lanes
                    .where((l) => l.scene != LaneScene.ai)
                    .toList(),
              );
            }
            return s.copyWith(profiles: map);
          });
        }
      }
      if (ref.read(isStartProvider)) {
        await ref
            .read(setupActionProvider.notifier)
            .applyProfileChecked(force: true, silence: true);
      }
    }

    ref.read(beginnerHomeProvider.notifier).update((state) {
      final existing = List<AiCustomProxyEntry>.from(
        state.aiShield.customProxies,
      );
      existing.removeWhere(
        (e) =>
            e.id == entry.id ||
            (replaceEntryId != null && e.id == replaceEntryId) ||
            e.name == entry.name,
      );
      final updatedList = <AiCustomProxyEntry>[entry, ...existing];
      return state.copyWith(
        aiShield: state.aiShield.copyWith(
          customProxies: updatedList,
          emergencyKillSwitch: false,
          killSwitchReason: null,
        ),
      );
    });

    final prevExtra = snapshotAiLane?.extraDomains ?? const <String>[];
    final target = BeginnerProxyTarget(
      groupName: kAiShieldBaseGroupName,
      proxyName: entry.name,
      type: BeginnerProxyTargetType.manual,
      countryCode: entry.countryCode,
    );

    final wasStarted = ref.read(isStartProvider);
    final wasEnabled = snapshotAiLane?.enable == true;
    if (!wasStarted || !wasEnabled) {
      _persistAiLane(
        ProxyLane(
          scene: LaneScene.ai,
          enable: false,
          target: target,
          extraDomains: prevExtra,
        ),
      );
      final bool enabledOk;
      if (callerNav != null && callerNav.mounted) {
        enabledOk = await enableAiShield(context: callerNav.context);
      } else {
        enabledOk = await enableAiShield();
      }
      if (!enabledOk) {
        await rollbackPoisonedConfig();
        return (
          ok: false,
          delayMs: null,
          message: '代理配置未能启动生效（已自动恢复原配置），请检查参数或端口占用后重试',
          entry: null,
          relayHopFailed: false,
        );
      }
    } else {
      runtimeNotifier.setBusy(true);
      try {
        _persistAiLane(
          ProxyLane(
            scene: LaneScene.ai,
            enable: true,
            target: target,
            extraDomains: prevExtra,
          ),
        );
        final applied = await ref
            .read(setupActionProvider.notifier)
            .applyProfileChecked(force: true, silence: true);
        if (_disposed || !applied) {
          await rollbackPoisonedConfig();
          return (
            ok: false,
            delayMs: null,
            message: '代理参数格式不被内核接受（已安全回滚原状态），请核对加密方式、端口或密码',
            entry: null,
            relayHopFailed: false,
          );
        }
      } finally {
        if (!_disposed) runtimeNotifier.setBusy(false);
      }
    }

    int? delayVal;
    if (!_disposed && ref.read(isStartProvider)) {
      try {
        final d = await _core.getDelay(kAiShieldHealthUrl, entry.name);
        delayVal = d.value;
        ref.read(proxiesActionProvider.notifier).setDelay(d);
      } catch (_) {}
    }

    final relayTag = entry.relayViaDailyProxy ? '（经日常梯子中转）' : '（直连节点）';
    if (delayVal != null && delayVal > 0) {
      runtimeNotifier.pushEvent(
        severity: 'ok',
        title: '已切换独立 AI 代理 $relayTag',
        detail: '${entry.countryCode} · ${entry.name} · 延迟 ${delayVal}ms',
      );
      globalState.showNotifier(
        '已替换 AI 代理：${entry.name}（${delayVal}ms）',
      );
      if (ref.read(aiShieldConfigProvider).autoVerifyPurityOnSwitch) {
        unawaited(
          runAuditAndEnforceGate(
            suppressSandboxAutoCutoff: snapshotAiShield.emergencyKillSwitch,
          ),
        );
      }
      return (
        ok: true,
        delayMs: delayVal,
        message:
            '连通成功（${delayVal}ms），AI 专口 :${ref.read(aiShieldConfigProvider).dedicatedPort} 已无缝切换至新代理',
        entry: entry,
        relayHopFailed: false,
      );
    }

    // 若开启了前置梯子中转但连通超时，额外探测前置中转组 Mclash-AI-Relay 判断是否是旧日常梯子本身已断网！
    var relayHopFailed = false;
    if (!_disposed &&
        entry.relayViaDailyProxy &&
        ref.read(isStartProvider)) {
      try {
        final relayDelay = await _core.getDelay(
          kAiShieldHealthUrl,
          kAiShieldRelayBaseGroupName,
        );
        if ((relayDelay.value ?? -1) <= 0) {
          relayHopFailed = true;
        }
      } catch (_) {
        relayHopFailed = true;
      }
    }

    runtimeNotifier.pushEvent(
      severity: 'warn',
      title: '新代理已写入，但连通探测超时 $relayTag',
      detail: relayHopFailed
          ? '前置日常梯子不可达，导致链式中转超时'
          : '${entry.name} 暂未响应，已保持防漏保护',
    );
    final needRelayHint =
        !entry.relayViaDailyProxy &&
        (entry.protocol == 'socks5' || entry.protocol == 'http');
    final String failMsg;
    if (relayHopFailed) {
      failMsg =
          '前置日常梯子当前不可达，导致链式中转失败！可点右侧「改用本机直连重测」，或先切换一份可用的日常订阅。';
    } else if (needRelayHint) {
      failMsg =
          '直连该家宽超时未响应（国内网络常封锁海外 Socks5/HTTP 直连）。建议点右侧一键开启「日常梯子中转」重测！';
    } else if (entry.relayViaDailyProxy) {
      failMsg =
          '经日常梯子中转连接该节点超时，可点右侧「改用本机直连重测」或核对 IP/端口/账密是否有效。';
    } else {
      failMsg = '节点握手超时，请核对地址、端口与密码是否有效，或切换中转方式重试。';
    }
    return (
      ok: false,
      delayMs: delayVal,
      message: failMsg,
      entry: entry,
      relayHopFailed: relayHopFailed,
    );
  }

  /// 一键切换某条独立代理的「通过日常梯子中转」开关并实时热更新。
  Future<({bool ok, int? delayMs, String message})> toggleCustomProxyRelay(
    String entryId,
    bool relayViaDaily, {
    BuildContext? context,
  }) async {
    AiCustomProxyEntry? targetEntry;
    for (final e in ref.read(aiShieldConfigProvider).customProxies) {
      if (e.id == entryId) {
        targetEntry = e;
        break;
      }
    }
    if (targetEntry == null) {
      return (ok: false, delayMs: null, message: '未找到该独立代理条目');
    }
    final updated = targetEntry.copyWith(relayViaDailyProxy: relayViaDaily);
    final res = await upsertAndActivateCustomProxy(
      updated,
      context: context,
      replaceEntryId: entryId,
    );
    return (ok: res.ok, delayMs: res.delayMs, message: res.message);
  }

  /// 删除一条保存的独立代理；若正被 AI 护航锁定，自动平滑回退至下一可用代理或安全熔断。
  Future<void> removeCustomProxy(String entryId) async {
    final currentCfg = ref.read(aiShieldConfigProvider);
    AiCustomProxyEntry? removed;
    for (final e in currentCfg.customProxies) {
      if (e.id == entryId) {
        removed = e;
        break;
      }
    }
    if (removed == null) return;
    final remaining = currentCfg.customProxies
        .where((e) => e.id != entryId)
        .toList();
    ref.read(beginnerHomeProvider.notifier).update(
      (s) => s.copyWith(
        aiShield: s.aiShield.copyWith(customProxies: remaining),
      ),
    );

    final activeLane = _currentAiLane();
    if (activeLane != null && activeLane.target?.proxyName == removed.name) {
      BeginnerProxyTarget? fallbackTarget;
      if (remaining.isNotEmpty) {
        final nextCustom = remaining.first;
        fallbackTarget = BeginnerProxyTarget(
          groupName: kAiShieldBaseGroupName,
          proxyName: nextCustom.name,
          type: BeginnerProxyTargetType.manual,
          countryCode: nextCustom.countryCode,
        );
      } else {
        final subCand = _pickDefaultAiCandidate();
        if (subCand != null) {
          fallbackTarget = BeginnerProxyTarget(
            groupName: subCand.groupName,
            proxyName: subCand.proxyName,
            type: BeginnerProxyTargetType.autoCountry,
            countryCode: subCand.countryCode,
          );
        }
      }
      _persistAiLane(activeLane.copyWith(target: fallbackTarget));
      if (activeLane.enable && ref.read(isStartProvider)) {
        await ref
            .read(setupActionProvider.notifier)
            .applyProfileChecked(force: true, silence: true);
      }
      globalState.showNotifier(
        fallbackTarget != null
            ? '已移除「${removed.name}」，AI 护航自动切至「${fallbackTarget.proxyName}」'
            : '已移除「${removed.name}」，AI 护航进入防漏熔断待选状态',
      );
    } else {
      globalState.showNotifier('已移除独立代理「${removed.name}」');
    }
  }

  /// 跨订阅一步挑节点并接管 AI 护航（同时激活目标订阅与锁定该节点）。
  Future<bool> selectCrossProfileAiNode({
    required int profileId,
    required SmartProxyCandidate candidate,
    BuildContext? context,
  }) async {
    final callerNav = (context != null && context.mounted)
        ? Navigator.maybeOf(context)
        : null;
    final currentId = ref.read(currentProfileIdProvider);
    if (currentId == profileId) {
      final navCtx = callerNav != null && callerNav.mounted
          ? callerNav.context
          : null;
      await selectAiNode(candidate, context: navCtx);
      return true;
    }
    final targetProfile = ref.read(profilesProvider).getProfile(profileId);
    if (targetProfile == null) {
      globalState.showNotifier('目标订阅不存在');
      return false;
    }

    final runtimeNotifier = ref.read(aiShieldRuntimeProvider.notifier);
    runtimeNotifier.beginExplicitProfileSwitch();
    _invalidateInFlightAudit();
    runtimeNotifier.resetQuarantine();
    final prevExtra = _currentAiLane()?.extraDomains ?? const <String>[];
    final target = BeginnerProxyTarget(
      groupName: candidate.groupName,
      proxyName: candidate.proxyName,
      type: BeginnerProxyTargetType.autoCountry,
      countryCode: candidate.countryCode,
    );

    try {
      _persistAiLane(
        ProxyLane(
          scene: LaneScene.ai,
          enable: true,
          target: target,
          extraDomains: prevExtra,
        ),
        profileIdOverride: profileId,
      );
      ref.read(currentProfileIdProvider.notifier).value = profileId;

      if (!ref.read(isStartProvider)) {
        final navCtx = callerNav != null && callerNav.mounted
            ? callerNav.context
            : null;
        return await enableAiShield(context: navCtx);
      }

      runtimeNotifier.setBusy(true);
      try {
        final applied = await ref
            .read(setupActionProvider.notifier)
            .applyProfileChecked(force: true, silence: true);
        if (_disposed || !applied) return false;
        runtimeNotifier.pushEvent(
          severity: 'ok',
          title: '已跨订阅切换 AI 护航出口',
          detail: '${targetProfile.realLabel} · ${candidate.proxyName}',
        );
        ref.read(checkIpNumProvider.notifier).add();
        globalState.showNotifier(
          '已切至「${targetProfile.realLabel}」并锁定 AI 节点：${candidate.proxyName}',
        );
        if (ref.read(aiShieldConfigProvider).autoVerifyPurityOnSwitch) {
          unawaited(runAuditAndEnforceGate());
        }
        return true;
      } finally {
        if (!_disposed) runtimeNotifier.setBusy(false);
      }
    } finally {
      runtimeNotifier.endExplicitProfileSwitch(handledProfileId: profileId);
    }
  }

  String _friendlySubscriptionError(Object error) {
    final raw = '$error';
    final lower = raw.toLowerCase();
    if (lower.contains('handshake') ||
        lower.contains('certificate') ||
        lower.contains('tls')) {
      return '订阅服务器安全连接握手失败，请检查订阅网址是否正确或网络是否受阻';
    }
    if (lower.contains('socketexception') ||
        lower.contains('timed out') ||
        lower.contains('timeout') ||
        lower.contains('connection refused') ||
        lower.contains('failed host lookup')) {
      return '无法连接该订阅网址（请求超时或域名无法解析），请核对链接是否过期';
    }
    if (lower.contains('401') || lower.contains('403') || lower.contains('404')) {
      return '该订阅链接已失效、过期或口令无权限，请联系服务商获取最新订阅链接';
    }
    if (lower.contains('yaml') || lower.contains('format') || lower.contains('validate')) {
      return '下载到的内容不是有效的 Clash 订阅配置，若这是单条节点请改在「粘贴家宽/单节点」中添加';
    }
    return '未能拉取该订阅，请确认链接有效后重试';
  }

  /// 一键导入新订阅链接并立即顶替旧失效配置接管 AI 护航。
  Future<({
    bool ok,
    String message,
    Profile? profile,
    SmartProxyCandidate? selectedNode,
  })> importSubscriptionAndTakeoverAi(
    String rawUrl, {
    BuildContext? context,
  }) async {
    final callerNav = (context != null && context.mounted)
        ? Navigator.maybeOf(context)
        : null;
    final url = rawUrl.trim();
    if (url.isEmpty ||
        (!url.startsWith('http://') && !url.startsWith('https://'))) {
      return (
        ok: false,
        message: '请输入以 https:// 或 http:// 开头的有效订阅链接',
        profile: null,
        selectedNode: null,
      );
    }

    final runtimeNotifier = ref.read(aiShieldRuntimeProvider.notifier);
    if (_shieldTransitionInFlight || ref.read(aiShieldRuntimeProvider).isBusy) {
      return (
        ok: false,
        message: '正在处理上一项护航任务，请稍候片刻',
        profile: null,
        selectedNode: null,
      );
    }
    _shieldTransitionInFlight = true;
    runtimeNotifier.beginExplicitProfileSwitch();
    runtimeNotifier.setBusy(true);
    int? importedProfileId;
    try {
      final importer = ref.read(aiSubscriptionImporterProvider);
      final rawProfile = await importer(url);
      final optimized = ref.read(profilesProvider).optimizeLabel(rawProfile);
      importedProfileId = optimized.id;
      ref.read(profilesProvider.notifier).put(optimized);

      // 若此前仅靠「AI 独立代理底座」临时支撑，新订阅到位后自动清理临时底座防列表残留。
      final placeholderProfiles = ref
          .read(profilesProvider)
          .where((p) => isStandaloneBootstrapProfile(p) && p.id != optimized.id)
          .toList();
      if (placeholderProfiles.isNotEmpty) {
        for (final p in placeholderProfiles) {
          ref.read(profilesProvider.notifier).del(p.id);
          unawaited(
            ref.read(profilesActionProvider.notifier).clearEffect(p.id),
          );
        }
        ref.read(beginnerHomeProvider.notifier).update(
          (s) => s.copyWith(
            aiShield: s.aiShield.copyWith(
              standaloneBootstrapProfileId: null,
              startedStandaloneByAiShield: false,
            ),
          ),
        );
      }

      final configMap = await _core.getConfig(optimized.id);
      final candidates = buildSmartProxyCandidatesFromConfigMap(
        profileId: optimized.id.toString(),
        configMap: configMap,
        source: optimized.realLabel,
      );
      final prevLane = _currentAiLane();
      final prevCustomName = prevLane?.target?.proxyName.trim() ?? '';
      final keepActiveCustom =
          prevCustomName.isNotEmpty &&
          ref
              .read(aiShieldConfigProvider)
              .customProxies
              .any((c) => c.name == prevCustomName);

      final picked = _pickBestCandidateFromList(
        candidates,
        preferredCountry: prevLane?.target?.countryCode ?? 'US',
      );

      final aiTarget = keepActiveCustom
          ? prevLane!.target
          : (picked != null
                ? BeginnerProxyTarget(
                    groupName: picked.groupName,
                    proxyName: picked.proxyName,
                    type: BeginnerProxyTargetType.autoCountry,
                    countryCode: picked.countryCode,
                  )
                : null);

      _persistAiLane(
        ProxyLane(
          scene: LaneScene.ai,
          enable: true,
          target: aiTarget,
          extraDomains: prevLane?.extraDomains ?? const [],
        ),
        profileIdOverride: optimized.id,
      );
      _invalidateInFlightAudit();
    runtimeNotifier.resetQuarantine();
      ref.read(currentProfileIdProvider.notifier).value = optimized.id;

      final bool applied;
      if (!ref.read(isStartProvider) && aiTarget != null) {
        if (callerNav != null && callerNav.mounted) {
          applied = await enableAiShield(
            context: callerNav.context,
            internalCall: true,
          );
        } else {
          applied = await enableAiShield(internalCall: true);
        }
      } else {
        applied = await ref
            .read(setupActionProvider.notifier)
            .applyProfileChecked(force: true, silence: true);
      }

      if (_disposed || !applied) {
        return (
          ok: false,
          message: '订阅「${optimized.realLabel}」已导入，但内核加载未生效，请检查端口或节点状态',
          profile: optimized,
          selectedNode: picked,
        );
      }

      if (aiTarget == null) {
        runtimeNotifier.pushEvent(
          severity: 'warn',
          title: '新订阅已导入，但未检出美/日/新等合规节点',
          detail: '「${optimized.realLabel}」仅含受限地区或空节点，AI 护航保持熔断防漏',
        );
        return (
          ok: false,
          message:
              '已导入「${optimized.realLabel}」，但其中未检出美/日/新/英等合规地区节点，请改贴独立家宽或更换其他订阅',
          profile: optimized,
          selectedNode: null,
        );
      }

      final activeLabel = aiTarget.proxyName;
      runtimeNotifier.pushEvent(
        severity: 'ok',
        title: '已导入新订阅并无缝接管 AI 护航',
        detail: '${optimized.realLabel} → $activeLabel',
      );
      ref.read(checkIpNumProvider.notifier).add();
      globalState.showNotifier(
        '已导入「${optimized.realLabel}」并自动接管 AI 出口：$activeLabel',
      );
      if (ref.read(aiShieldConfigProvider).autoVerifyPurityOnSwitch &&
          ref.read(isStartProvider)) {
        unawaited(runAuditAndEnforceGate());
      }
      return (
        ok: true,
        message: '已激活「${optimized.realLabel}」，AI 专口已切换至「$activeLabel」',
        profile: optimized,
        selectedNode: picked,
      );
    } catch (e) {
      return (
        ok: false,
        message: _friendlySubscriptionError(e),
        profile: null,
        selectedNode: null,
      );
    } finally {
      _shieldTransitionInFlight = false;
      if (!_disposed) runtimeNotifier.setBusy(false);
      runtimeNotifier.endExplicitProfileSwitch(
        handledProfileId: importedProfileId,
      );
    }
  }

  /// 当用户在订阅页切换主配置或刷新订阅后，自动校验并将 AI 护航平滑迁移到有效合规节点。
  Future<void> resolveHandoverForProfile(
    int profileId, {
    required ProxyLane prevLane,
    bool silentIfValid = false,
  }) async {
    if (_disposed || ref.read(currentProfileIdProvider) != profileId) return;
    final cfg = ref.read(aiShieldConfigProvider);
    final prevProxyName = prevLane.target?.proxyName.trim() ?? '';

    // 1) 若原锁定节点是全局独立家宽/单节点，跨订阅直接保留（由 liveSummary 实时核验前置中转健康度）。
    if (prevProxyName.isNotEmpty &&
        cfg.customProxies.any((c) => c.name == prevProxyName)) {
      if (!silentIfValid) {
        ref.read(aiShieldRuntimeProvider.notifier).pushEvent(
          severity: 'ok',
          title: '切换订阅后独立 AI 代理继续保持绑定',
          detail: '当前独立代理：$prevProxyName',
        );
      }
      return;
    }

    // 2) 检查新订阅配置中是否已包含同名节点，或自动挑选最优合规海外节点交接。
    try {
      final profile = ref.read(profilesProvider).getProfile(profileId);
      final configMap = await _core.getConfig(profileId);
      if (_disposed || ref.read(currentProfileIdProvider) != profileId) return;

      final candidates = buildSmartProxyCandidatesFromConfigMap(
        profileId: profileId.toString(),
        configMap: configMap,
        source: profile?.realLabel,
      );
      final hasProxyProviders =
          (configMap['proxy-providers'] as Map?)?.isNotEmpty == true;
      // 若是纯 proxy-providers 远程节点池配置，静态 candidates 为空时不误抹除已绑定的合法节点名！
      if (candidates.isEmpty && hasProxyProviders && prevProxyName.isNotEmpty) {
        return;
      }

      final exactSame = candidates
          .where(
            (c) =>
                c.proxyName == prevProxyName &&
                isAiSupportedRegion(c.countryCode) != false,
          )
          .firstOrNull;
      if (exactSame != null) {
        if (!silentIfValid) {
          ref.read(aiShieldRuntimeProvider.notifier).pushEvent(
            severity: 'ok',
            title: 'AI 护航已同步至当前订阅',
            detail: '匹配同名合规节点：${exactSame.proxyName}',
          );
        }
        return;
      }

      final picked = _pickBestCandidateFromList(
        candidates,
        preferredCountry: prevLane.target?.countryCode ?? 'US',
      );
      final nextTarget = picked != null
          ? BeginnerProxyTarget(
              groupName: picked.groupName,
              proxyName: picked.proxyName,
              type: BeginnerProxyTargetType.autoCountry,
              countryCode: picked.countryCode,
            )
          : null;

      _persistAiLane(
        ProxyLane(
          scene: LaneScene.ai,
          enable: true,
          target: nextTarget,
          extraDomains: prevLane.extraDomains,
        ),
        profileIdOverride: profileId,
      );
      ref.read(aiShieldRuntimeProvider.notifier).resetQuarantine();

      if (ref.read(isStartProvider)) {
        await ref
            .read(setupActionProvider.notifier)
            .applyProfileChecked(force: true, silence: true);
      }
      if (_disposed || ref.read(currentProfileIdProvider) != profileId) return;

      if (picked != null) {
        ref.read(aiShieldRuntimeProvider.notifier).pushEvent(
          severity: 'ok',
          title: '切换订阅后已自动交接 AI 护航出口',
          detail: '${profile?.realLabel ?? ''} → ${picked.proxyName}',
        );
        globalState.showNotifier(
          'AI 护航已自动交接至新订阅节点：${picked.proxyName}',
        );
        if (cfg.autoVerifyPurityOnSwitch && ref.read(isStartProvider)) {
          unawaited(runAuditAndEnforceGate());
        }
      } else {
        ref.read(aiShieldRuntimeProvider.notifier).pushEvent(
          severity: 'warn',
          title: '当前订阅无合规海外节点，AI 护航保持熔断防漏',
          detail: '请点「更换 AI 代理」粘贴独立家宽或切换其它订阅',
        );
        globalState.showNotifier(
          '当前订阅无美/日/新等合规节点，AI 护航已熔断防漏，请更换可用代理',
        );
      }
    } catch (_) {}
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
        // 切换空闲备用专口（如 :27891）仅规避本地端口占用，绝不代表放弃启用 Mclash TUN 虚拟网卡！
        return (cleared: true, coexistenceMode: false);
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

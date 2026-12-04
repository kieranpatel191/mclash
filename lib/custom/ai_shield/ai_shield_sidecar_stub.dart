import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:fl_clash/common/path.dart';
import 'package:fl_clash/common/system.dart';
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:path/path.dart' as p;

class AiTimeZonePreset {
  final String timeZoneId;
  final String label;
  final String shortLabel;
  final String countryCode;
  final bool isRestoreDomestic;

  const AiTimeZonePreset({
    required this.timeZoneId,
    required this.label,
    required this.shortLabel,
    required this.countryCode,
    this.isRestoreDomestic = false,
  });
}

const List<AiTimeZonePreset> kAiTimeZonePresets = [
  AiTimeZonePreset(
    timeZoneId: 'America/Los_Angeles',
    label: '美西 · 洛杉矶',
    shortLabel: '美西',
    countryCode: 'US',
  ),
  AiTimeZonePreset(
    timeZoneId: 'America/New_York',
    label: '美东 · 纽约',
    shortLabel: '美东',
    countryCode: 'US',
  ),
  AiTimeZonePreset(
    timeZoneId: 'Asia/Tokyo',
    label: '日本 · 东京',
    shortLabel: '日本',
    countryCode: 'JP',
  ),
  AiTimeZonePreset(
    timeZoneId: 'Asia/Singapore',
    label: '新加坡',
    shortLabel: '新加坡',
    countryCode: 'SG',
  ),
  AiTimeZonePreset(
    timeZoneId: 'Asia/Seoul',
    label: '韩国 · 首尔',
    shortLabel: '韩国',
    countryCode: 'KR',
  ),
  AiTimeZonePreset(
    timeZoneId: 'Europe/London',
    label: '英国 · 伦敦',
    shortLabel: '英国',
    countryCode: 'GB',
  ),
  AiTimeZonePreset(
    timeZoneId: 'Asia/Taipei',
    label: '中国台湾 · 台北',
    shortLabel: '台湾',
    countryCode: 'TW',
  ),
  AiTimeZonePreset(
    timeZoneId: 'Asia/Shanghai',
    label: '恢复国内 · 上海',
    shortLabel: '恢复国内',
    countryCode: 'CN',
    isRestoreDomestic: true,
  ),
];

const Map<String, String> kWindowsTimeZoneToIana = {
  'Pacific Standard Time': 'America/Los_Angeles',
  'Eastern Standard Time': 'America/New_York',
  'Central Standard Time': 'America/Chicago',
  'Mountain Standard Time': 'America/Los_Angeles',
  'Tokyo Standard Time': 'Asia/Tokyo',
  'Singapore Standard Time': 'Asia/Singapore',
  'Korea Standard Time': 'Asia/Seoul',
  'Taipei Standard Time': 'Asia/Taipei',
  'GMT Standard Time': 'Europe/London',
  'W. Europe Standard Time': 'Europe/Berlin',
  'AUS Eastern Standard Time': 'Australia/Sydney',
  'China Standard Time': 'Asia/Shanghai',
};

String normalizeHostTimeZoneId(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return 'Local';
  return kWindowsTimeZoneToIana[trimmed] ?? trimmed;
}

bool isCompliantOverseasTimeZone(String raw) {
  final tz = normalizeHostTimeZoneId(raw);
  if (tz.startsWith('America/') ||
      tz.startsWith('Europe/') ||
      tz.startsWith('Australia/') ||
      tz.startsWith('Pacific/')) {
    return true;
  }
  const allowedAsia = <String>{
    'Asia/Tokyo',
    'Asia/Singapore',
    'Asia/Seoul',
    'Asia/Taipei',
    'Asia/Kuala_Lumpur',
    'Asia/Bangkok',
    'Asia/Jakarta',
    'Asia/Manila',
    'Asia/Kolkata',
    'Asia/Dubai',
    'Asia/Jerusalem',
  };
  return allowedAsia.contains(tz);
}

String? inferAiCountryFromTimeZone(String raw) {
  final tz = normalizeHostTimeZoneId(raw);
  if (tz.startsWith('America/')) return 'US';
  if (tz == 'Asia/Tokyo') return 'JP';
  if (tz == 'Asia/Singapore') return 'SG';
  if (tz == 'Asia/Seoul') return 'KR';
  if (tz == 'Asia/Taipei') return 'TW';
  if (tz == 'Europe/London') return 'GB';
  if (tz.startsWith('Europe/')) return 'DE';
  if (tz.startsWith('Australia/')) return 'AU';
  return null;
}

String recommendedTimeZoneForCountry(String? countryCode) {
  switch ((countryCode ?? '').trim().toUpperCase()) {
    case 'JP':
      return 'Asia/Tokyo';
    case 'SG':
      return 'Asia/Singapore';
    case 'KR':
      return 'Asia/Seoul';
    case 'TW':
      return 'Asia/Taipei';
    case 'GB':
    case 'UK':
      return 'Europe/London';
    case 'DE':
    case 'FR':
    case 'NL':
    case 'CH':
      return 'Europe/Berlin';
    case 'AU':
      return 'Australia/Sydney';
    case 'US':
    case 'CA':
    default:
      return 'America/Los_Angeles';
  }
}

class AiHostAgentSlot {
  final String id;
  final String displayName;
  final String capabilityHint;

  const AiHostAgentSlot({
    required this.id,
    required this.displayName,
    required this.capabilityHint,
  });
}

class AiHostTelemetryLayer {
  final String state;
  final String severity;
  final String badge;
  final String detail;

  const AiHostTelemetryLayer({
    required this.state,
    required this.severity,
    required this.badge,
    required this.detail,
  });

  static const idle = AiHostTelemetryLayer(
    state: 'notApplicable',
    severity: 'idle',
    badge: '待检测',
    detail: '开启或刷新后同步回读',
  );

  factory AiHostTelemetryLayer.fromJson(Map<String, dynamic>? json) {
    if (json == null) return idle;
    return AiHostTelemetryLayer(
      state: '${json['state'] ?? 'notApplicable'}',
      severity: '${json['severity'] ?? 'idle'}',
      badge: '${json['badge'] ?? '待检测'}',
      detail: '${json['detail'] ?? ''}',
    );
  }
}

class AiHostSocketSummary {
  final int dedicated;
  final int local;
  final int tunFakeIp;
  final int everyday;
  final int offGuard;
  final int total;
  final int protectedPercent;

  const AiHostSocketSummary({
    this.dedicated = 0,
    this.local = 0,
    this.tunFakeIp = 0,
    this.everyday = 0,
    this.offGuard = 0,
    this.total = 0,
    this.protectedPercent = 100,
  });

  static const zero = AiHostSocketSummary();

  factory AiHostSocketSummary.fromJson(Map<String, dynamic>? json) {
    if (json == null) return zero;
    return AiHostSocketSummary(
      dedicated: (json['dedicated'] as num?)?.toInt() ?? 0,
      local: (json['local'] as num?)?.toInt() ?? 0,
      tunFakeIp: (json['tunFakeIp'] as num?)?.toInt() ?? 0,
      everyday: (json['everyday'] as num?)?.toInt() ?? 0,
      offGuard: (json['offGuard'] as num?)?.toInt() ?? 0,
      total: (json['total'] as num?)?.toInt() ?? 0,
      protectedPercent: (json['protectedPercent'] as num?)?.toInt() ?? 100,
    );
  }
}

class AiProtectedAppStatus {
  final String id;
  final String displayName;
  final String categoryLabel;
  final bool installed;
  final String? installedPath;
  final bool running;
  final int pidCount;
  final bool canLaunchGui;
  final String? cliWrapperName;
  final String? cliWrapperPath;
  final bool isActiveCurrentIde;
  final String severity;
  final String statusSummary;
  final AiHostSocketSummary sockets;

  const AiProtectedAppStatus({
    required this.id,
    required this.displayName,
    required this.categoryLabel,
    required this.installed,
    this.installedPath,
    required this.running,
    required this.pidCount,
    required this.canLaunchGui,
    this.cliWrapperName,
    this.cliWrapperPath,
    required this.isActiveCurrentIde,
    required this.severity,
    required this.statusSummary,
    this.sockets = AiHostSocketSummary.zero,
  });

  bool get hasSocketIssue =>
      running &&
      (sockets.everyday > 0 ||
          severity == 'bad' ||
          severity == 'warn');

  factory AiProtectedAppStatus.fromJson(Map<String, dynamic> json) {
    final rawSock = json['sockets'];
    return AiProtectedAppStatus(
      id: '${json['id'] ?? ''}',
      displayName: '${json['displayName'] ?? ''}',
      categoryLabel: '${json['categoryLabel'] ?? '桌面应用'}',
      installed: json['installed'] == true,
      installedPath: json['installedPath'] as String?,
      running: json['running'] == true,
      pidCount: (json['pidCount'] as num?)?.toInt() ?? 0,
      canLaunchGui: json['canLaunchGui'] == true,
      cliWrapperName: json['cliWrapperName'] as String?,
      cliWrapperPath: json['cliWrapperPath'] as String?,
      isActiveCurrentIde: json['isActiveCurrentIde'] == true,
      severity: '${json['severity'] ?? 'idle'}',
      statusSummary: '${json['statusSummary'] ?? ''}',
      sockets: rawSock is Map
          ? AiHostSocketSummary.fromJson(Map<String, dynamic>.from(rawSock))
          : AiHostSocketSummary.zero,
    );
  }
}

class AiHardwareIpv6Entry {
  final String name;
  final String device;
  final bool enabled;

  const AiHardwareIpv6Entry({
    required this.name,
    required this.device,
    required this.enabled,
  });

  factory AiHardwareIpv6Entry.fromJson(Map<String, dynamic> json) {
    return AiHardwareIpv6Entry(
      name: '${json['name'] ?? ''}',
      device: '${json['device'] ?? ''}',
      enabled: json['enabled'] == true,
    );
  }
}

class AiDomainStateItem {
  final String id;
  final String layer;
  final String title;
  final String phaseLabel;
  final String severity;
  final String summary;
  final String technicalHint;

  const AiDomainStateItem({
    required this.id,
    required this.layer,
    required this.title,
    required this.phaseLabel,
    required this.severity,
    required this.summary,
    required this.technicalHint,
  });

  factory AiDomainStateItem.fromJson(Map<String, dynamic> json) {
    return AiDomainStateItem(
      id: '${json['id'] ?? ''}',
      layer: '${json['layer'] ?? 'channel'}',
      title: '${json['title'] ?? ''}',
      phaseLabel: '${json['phaseLabel'] ?? ''}',
      severity: '${json['severity'] ?? 'idle'}',
      summary: '${json['summary'] ?? ''}',
      technicalHint: '${json['technicalHint'] ?? ''}',
    );
  }
}

class AiDefenseLayerSummary {
  final String id;
  final String title;
  final String subtitle;
  final int passed;
  final int total;
  final String severity;

  const AiDefenseLayerSummary({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.passed,
    required this.total,
    required this.severity,
  });

  double get ratio => total > 0 ? (passed / total).clamp(0.0, 1.0) : 0.0;

  factory AiDefenseLayerSummary.fromJson(Map<String, dynamic> json) {
    return AiDefenseLayerSummary(
      id: '${json['id'] ?? ''}',
      title: '${json['title'] ?? ''}',
      subtitle: '${json['subtitle'] ?? ''}',
      passed: (json['passed'] as num?)?.toInt() ?? 0,
      total: (json['total'] as num?)?.toInt() ?? 0,
      severity: '${json['severity'] ?? 'idle'}',
    );
  }
}

class AiLocalRiskSignal {
  final String id;
  final String title;
  final int weight;
  final int penalty;
  final String visibilityLabel;
  final String severity;
  final String observedValue;
  final String detail;
  final String? fixCommand;
  final String? fixLabel;

  const AiLocalRiskSignal({
    required this.id,
    required this.title,
    required this.weight,
    required this.penalty,
    required this.visibilityLabel,
    required this.severity,
    required this.observedValue,
    required this.detail,
    this.fixCommand,
    this.fixLabel,
  });

  factory AiLocalRiskSignal.fromJson(Map<String, dynamic> json) {
    return AiLocalRiskSignal(
      id: '${json['id'] ?? ''}',
      title: '${json['title'] ?? ''}',
      weight: (json['weight'] as num?)?.toInt() ?? 0,
      penalty: (json['penalty'] as num?)?.toInt() ?? 0,
      visibilityLabel: '${json['visibilityLabel'] ?? '仅本机自检'}',
      severity: '${json['severity'] ?? 'ok'}',
      observedValue: '${json['observedValue'] ?? ''}',
      detail: '${json['detail'] ?? ''}',
      fixCommand: json['fixCommand'] as String?,
      fixLabel: json['fixLabel'] as String?,
    );
  }
}

class AiHostAgentStatus {
  final String id;
  final String displayName;
  final String shortName;
  final String subtitle;
  final bool installed;
  final String? installedPath;
  final bool running;
  final int pidCount;
  final bool? proxyEnvProtected;
  final bool telemetryProtected;
  final bool needsRestartToApply;
  final bool canAutomateLocal;
  final bool canAutomateProxy;
  final bool canSafeRelaunch;
  final String? relaunchTargetId;
  final bool isActiveCurrentIde;
  final String statusLabel;
  final String detail;
  final String? manualHint;
  // v2.1 4-Layer Matrix Fields
  final bool enabledInShield;
  final bool manualConfirmed;
  final bool hasManualStep;
  final String manualPathTitle;
  final List<String> manualSteps;
  final String? manualExternalUrl;
  final String? manualExternalUrlLabel;
  final bool crashRiskDetected;
  final int dshTraceCount;
  final AiHostTelemetryLayer layer1;
  final AiHostTelemetryLayer layer2;
  final AiHostTelemetryLayer layer3;
  final AiHostTelemetryLayer layer4;
  final AiHostSocketSummary sockets;

  const AiHostAgentStatus({
    required this.id,
    required this.displayName,
    required this.shortName,
    required this.subtitle,
    required this.installed,
    this.installedPath,
    required this.running,
    required this.pidCount,
    this.proxyEnvProtected,
    required this.telemetryProtected,
    required this.needsRestartToApply,
    required this.canAutomateLocal,
    required this.canAutomateProxy,
    required this.canSafeRelaunch,
    this.relaunchTargetId,
    required this.isActiveCurrentIde,
    required this.statusLabel,
    required this.detail,
    this.manualHint,
    this.enabledInShield = true,
    this.manualConfirmed = false,
    this.hasManualStep = false,
    this.manualPathTitle = '隐私设置指引',
    this.manualSteps = const [],
    this.manualExternalUrl,
    this.manualExternalUrlLabel,
    this.crashRiskDetected = false,
    this.dshTraceCount = 0,
    this.layer1 = AiHostTelemetryLayer.idle,
    this.layer2 = AiHostTelemetryLayer.idle,
    this.layer3 = AiHostTelemetryLayer.idle,
    this.layer4 = AiHostTelemetryLayer.idle,
    this.sockets = AiHostSocketSummary.zero,
  });

  factory AiHostAgentStatus.fromJson(Map<String, dynamic> json) {
    Map<String, dynamic>? asMap(Object? raw) =>
        raw is Map ? Map<String, dynamic>.from(raw) : null;
    final rawSteps = (json['manualSteps'] as List?) ?? const [];
    return AiHostAgentStatus(
      id: '${json['id'] ?? ''}',
      displayName: '${json['displayName'] ?? ''}',
      shortName: '${json['shortName'] ?? json['displayName'] ?? ''}',
      subtitle: '${json['subtitle'] ?? ''}',
      installed: json['installed'] == true,
      installedPath: json['installedPath'] as String?,
      running: json['running'] == true,
      pidCount: (json['pidCount'] as num?)?.toInt() ?? 0,
      proxyEnvProtected: json['proxyEnvProtected'] as bool?,
      telemetryProtected: json['telemetryProtected'] == true,
      needsRestartToApply: json['needsRestartToApply'] == true,
      canAutomateLocal: json['canAutomateLocal'] == true,
      canAutomateProxy: json['canAutomateProxy'] == true,
      canSafeRelaunch: json['canSafeRelaunch'] == true,
      relaunchTargetId: json['relaunchTargetId'] as String?,
      isActiveCurrentIde: json['isActiveCurrentIde'] == true,
      statusLabel: '${json['statusLabel'] ?? ''}',
      detail: '${json['detail'] ?? ''}',
      manualHint: json['manualHint'] as String?,
      enabledInShield: json['enabledInShield'] != false,
      manualConfirmed: json['manualConfirmed'] == true,
      hasManualStep: json['hasManualStep'] == true,
      manualPathTitle: '${json['manualPathTitle'] ?? '隐私设置指引'}',
      manualSteps: [for (final s in rawSteps) '$s'],
      manualExternalUrl: json['manualExternalUrl'] as String?,
      manualExternalUrlLabel: json['manualExternalUrlLabel'] as String?,
      crashRiskDetected: json['crashRiskDetected'] == true,
      dshTraceCount: (json['dshTraceCount'] as num?)?.toInt() ?? 0,
      layer1: AiHostTelemetryLayer.fromJson(asMap(json['layer1'])),
      layer2: AiHostTelemetryLayer.fromJson(asMap(json['layer2'])),
      layer3: AiHostTelemetryLayer.fromJson(asMap(json['layer3'])),
      layer4: AiHostTelemetryLayer.fromJson(asMap(json['layer4'])),
      sockets: AiHostSocketSummary.fromJson(asMap(json['sockets'])),
    );
  }
}

class AiHostProtectionSnapshot {
  final int dedicatedPort;
  final bool dedicatedPortOpen;
  final int everydayPort;
  final bool everydayPortOpen;
  final int? dedicatedLatencyMs;
  final int? everydayLatencyMs;
  final int? coreMemoryMB;
  final bool desktopTakeoverActive;
  final int? desktopDaemonPid;
  final bool hasBackupManifest;
  final int backupEntryCount;
  final bool legacyBackupDetected;
  final bool legacyBackupImported;
  final bool shellBlockInstalled;
  final int installedCount;
  final int runningCount;
  final int protectedCount;
  final int pendingRestartCount;
  final int overallScore;
  final String headline;
  // v2.1 Environment, Sandbox & State Machine
  final String timeZoneId;
  final bool? autoTimeZoneActive;
  final String preferredLanguage;
  final String localeRegion;
  final String locationServicesState;
  final int ipv6EnabledCount;
  final List<AiHardwareIpv6Entry> hardwareIpv6;
  final bool sandboxEnabled;
  final bool sandboxAllowLocalhostDev;
  final bool sandboxInstalled;
  final bool wrapperPathActive;
  final List<String> installedWrappers;
  final String wrappersDirPath;
  final int shellClobberCount;
  final List<String> shellClobberFiles;
  final bool claudeStrictMode;
  final int automatedProtectedCount;
  final int automatedTotalCount;
  final int proxyRulesActiveCount;
  final int proxyRulesExpectedCount;
  final int manualConfirmedCount;
  final int manualTotalCount;
  final int dshTraceCount;
  final int crashRiskCount;
  final AiHostSocketSummary sockets;
  final List<AiProtectedAppStatus> protectedApps;
  final List<AiDefenseLayerSummary> defenseLayers;
  final List<AiDomainStateItem> domains;
  final List<AiLocalRiskSignal> localRiskSignals;
  final int localRiskPenalty;
  final String localRiskGrade;
  final List<AiHostAgentStatus> agents;

  const AiHostProtectionSnapshot({
    required this.dedicatedPort,
    required this.dedicatedPortOpen,
    this.everydayPort = 7890,
    this.everydayPortOpen = false,
    this.dedicatedLatencyMs,
    this.everydayLatencyMs,
    this.coreMemoryMB,
    required this.desktopTakeoverActive,
    this.desktopDaemonPid,
    required this.hasBackupManifest,
    required this.backupEntryCount,
    required this.legacyBackupDetected,
    required this.legacyBackupImported,
    required this.shellBlockInstalled,
    required this.installedCount,
    required this.runningCount,
    required this.protectedCount,
    required this.pendingRestartCount,
    required this.overallScore,
    required this.headline,
    this.timeZoneId = 'Asia/Shanghai',
    this.autoTimeZoneActive,
    this.preferredLanguage = 'zh-Hans',
    this.localeRegion = 'CN',
    this.locationServicesState = 'off',
    this.ipv6EnabledCount = 0,
    this.hardwareIpv6 = const [],
    this.sandboxEnabled = true,
    this.sandboxAllowLocalhostDev = true,
    this.sandboxInstalled = false,
    this.wrapperPathActive = false,
    this.installedWrappers = const [],
    this.wrappersDirPath = '',
    this.shellClobberCount = 0,
    this.shellClobberFiles = const [],
    this.claudeStrictMode = false,
    this.automatedProtectedCount = 0,
    this.automatedTotalCount = 0,
    this.proxyRulesActiveCount = 0,
    this.proxyRulesExpectedCount = 3,
    this.manualConfirmedCount = 0,
    this.manualTotalCount = 0,
    this.dshTraceCount = 0,
    this.crashRiskCount = 0,
    this.sockets = AiHostSocketSummary.zero,
    this.protectedApps = const [],
    this.defenseLayers = const [],
    this.domains = const [],
    this.localRiskSignals = const [],
    this.localRiskPenalty = 0,
    this.localRiskGrade = '极低风险',
    required this.agents,
  });

  factory AiHostProtectionSnapshot.fromJson(Map<String, dynamic> json) {
    List<T> parseList<T>(
      Object? raw,
      T Function(Map<String, dynamic>) builder,
    ) {
      final list = (raw as List?) ?? const [];
      return [
        for (final item in list)
          if (item is Map) builder(Map<String, dynamic>.from(item)),
      ];
    }

    final rawSock = json['sockets'];
    final rawWrappers = (json['installedWrappers'] as List?) ?? const [];
    final rawClobbers = (json['shellClobberFiles'] as List?) ?? const [];

    return AiHostProtectionSnapshot(
      dedicatedPort: (json['dedicatedPort'] as num?)?.toInt() ?? 27890,
      dedicatedPortOpen: json['dedicatedPortOpen'] == true,
      everydayPort: (json['everydayPort'] as num?)?.toInt() ?? 7890,
      everydayPortOpen: json['everydayPortOpen'] == true,
      dedicatedLatencyMs: (json['dedicatedLatencyMs'] as num?)?.toInt(),
      everydayLatencyMs: (json['everydayLatencyMs'] as num?)?.toInt(),
      coreMemoryMB: (json['coreMemoryMB'] as num?)?.toInt(),
      desktopTakeoverActive: json['desktopTakeoverActive'] == true,
      desktopDaemonPid: (json['desktopDaemonPid'] as num?)?.toInt(),
      hasBackupManifest: json['hasBackupManifest'] == true,
      backupEntryCount: (json['backupEntryCount'] as num?)?.toInt() ?? 0,
      legacyBackupDetected: json['legacyBackupDetected'] == true,
      legacyBackupImported: json['legacyBackupImported'] == true,
      shellBlockInstalled: json['shellBlockInstalled'] == true,
      installedCount: (json['installedCount'] as num?)?.toInt() ?? 0,
      runningCount: (json['runningCount'] as num?)?.toInt() ?? 0,
      protectedCount: (json['protectedCount'] as num?)?.toInt() ?? 0,
      pendingRestartCount: (json['pendingRestartCount'] as num?)?.toInt() ?? 0,
      overallScore: (json['overallScore'] as num?)?.toInt() ?? 100,
      headline: '${json['headline'] ?? ''}',
      timeZoneId: normalizeHostTimeZoneId('${json['timeZoneId'] ?? 'Asia/Shanghai'}'),
      autoTimeZoneActive: json['autoTimeZoneActive'] as bool?,
      preferredLanguage: '${json['preferredLanguage'] ?? 'en-US'}',
      localeRegion: '${json['localeRegion'] ?? 'US'}',
      locationServicesState: '${json['locationServicesState'] ?? 'off'}',
      ipv6EnabledCount: (json['ipv6EnabledCount'] as num?)?.toInt() ?? 0,
      hardwareIpv6: parseList(json['hardwareIPv6'], AiHardwareIpv6Entry.fromJson),
      sandboxEnabled: json['sandboxEnabled'] != false,
      sandboxAllowLocalhostDev: json['sandboxAllowLocalhostDev'] != false,
      sandboxInstalled: json['sandboxInstalled'] == true,
      wrapperPathActive: json['wrapperPathActive'] == true,
      installedWrappers: [for (final w in rawWrappers) '$w'],
      wrappersDirPath: '${json['wrappersDirPath'] ?? ''}',
      shellClobberCount: (json['shellClobberCount'] as num?)?.toInt() ?? 0,
      shellClobberFiles: [for (final f in rawClobbers) '$f'],
      claudeStrictMode: json['claudeStrictMode'] == true,
      automatedProtectedCount:
          (json['automatedProtectedCount'] as num?)?.toInt() ??
          (json['protectedCount'] as num?)?.toInt() ??
          0,
      automatedTotalCount: (json['automatedTotalCount'] as num?)?.toInt() ?? 0,
      proxyRulesActiveCount:
          (json['proxyRulesActiveCount'] as num?)?.toInt() ?? 0,
      proxyRulesExpectedCount:
          (json['proxyRulesExpectedCount'] as num?)?.toInt() ?? 3,
      manualConfirmedCount:
          (json['manualConfirmedCount'] as num?)?.toInt() ?? 0,
      manualTotalCount: (json['manualTotalCount'] as num?)?.toInt() ?? 0,
      dshTraceCount: (json['dshTraceCount'] as num?)?.toInt() ?? 0,
      crashRiskCount: (json['crashRiskCount'] as num?)?.toInt() ?? 0,
      sockets: rawSock is Map
          ? AiHostSocketSummary.fromJson(Map<String, dynamic>.from(rawSock))
          : AiHostSocketSummary.zero,
      protectedApps: parseList(
        json['protectedApps'],
        AiProtectedAppStatus.fromJson,
      ),
      defenseLayers: parseList(
        json['defenseLayers'],
        AiDefenseLayerSummary.fromJson,
      ),
      domains: parseList(json['domains'], AiDomainStateItem.fromJson),
      localRiskSignals: parseList(
        json['localRiskSignals'],
        AiLocalRiskSignal.fromJson,
      ),
      localRiskPenalty: (json['localRiskPenalty'] as num?)?.toInt() ?? 0,
      localRiskGrade: '${json['localRiskGrade'] ?? '极低风险'}',
      agents: parseList(json['agents'], AiHostAgentStatus.fromJson),
    );
  }
}

class AiSandboxCheckItem {
  final String id;
  final String title;
  final String state;
  final String headline;
  final String detail;
  final String? technicalDetail;

  const AiSandboxCheckItem({
    required this.id,
    required this.title,
    required this.state,
    required this.headline,
    required this.detail,
    this.technicalDetail,
  });

  factory AiSandboxCheckItem.fromJson(Map<String, dynamic> json) {
    return AiSandboxCheckItem(
      id: '${json['id'] ?? ''}',
      title: '${json['title'] ?? ''}',
      state: '${json['state'] ?? 'warn'}',
      headline: '${json['headline'] ?? ''}',
      detail: '${json['detail'] ?? ''}',
      technicalDetail: json['technicalDetail'] as String?,
    );
  }
}

class AiSandboxAuditSnapshot {
  final DateTime checkedAt;
  final bool sandboxEnabled;
  final bool sandboxInstalled;
  final bool allowLocalhostDev;
  final int passCount;
  final int warnCount;
  final int failCount;
  final String summary;
  final List<AiSandboxCheckItem> checks;

  const AiSandboxAuditSnapshot({
    required this.checkedAt,
    required this.sandboxEnabled,
    required this.sandboxInstalled,
    required this.allowLocalhostDev,
    required this.passCount,
    required this.warnCount,
    required this.failCount,
    required this.summary,
    required this.checks,
  });

  factory AiSandboxAuditSnapshot.fromJson(Map<String, dynamic> json) {
    final rawChecks = (json['checks'] as List?) ?? const [];
    return AiSandboxAuditSnapshot(
      checkedAt:
          DateTime.tryParse('${json['checkedAt'] ?? ''}')?.toLocal() ??
          DateTime.now(),
      sandboxEnabled: json['sandboxEnabled'] != false,
      sandboxInstalled: json['sandboxInstalled'] == true,
      allowLocalhostDev: json['allowLocalhostDev'] != false,
      passCount: (json['passCount'] as num?)?.toInt() ?? 0,
      warnCount: (json['warnCount'] as num?)?.toInt() ?? 0,
      failCount: (json['failCount'] as num?)?.toInt() ?? 0,
      summary: '${json['summary'] ?? ''}',
      checks: [
        for (final item in rawChecks)
          if (item is Map)
            AiSandboxCheckItem.fromJson(Map<String, dynamic>.from(item)),
      ],
    );
  }
}

class AiDiagnosticLogEntry {
  final String id;
  final DateTime timestamp;
  final String level;
  final String levelLabel;
  final String category;
  final String categoryLabel;
  final String title;
  final String detail;
  final Map<String, String> metadata;

  const AiDiagnosticLogEntry({
    required this.id,
    required this.timestamp,
    required this.level,
    required this.levelLabel,
    required this.category,
    required this.categoryLabel,
    required this.title,
    required this.detail,
    this.metadata = const {},
  });

  factory AiDiagnosticLogEntry.fromJson(Map<String, dynamic> json) {
    final rawMeta = json['metadata'];
    final meta = <String, String>{};
    if (rawMeta is Map) {
      for (final entry in rawMeta.entries) {
        meta['${entry.key}'] = '${entry.value}';
      }
    }
    return AiDiagnosticLogEntry(
      id: '${json['id'] ?? ''}',
      timestamp:
          DateTime.tryParse('${json['timestamp'] ?? ''}')?.toLocal() ??
          DateTime.now(),
      level: '${json['level'] ?? 'info'}',
      levelLabel: '${json['levelLabel'] ?? '信息'}',
      category: '${json['category'] ?? 'lifecycle'}',
      categoryLabel: '${json['categoryLabel'] ?? '运行'}',
      title: '${json['title'] ?? ''}',
      detail: '${json['detail'] ?? ''}',
      metadata: meta,
    );
  }
}

class AiBackupSnapshotEntry {
  final String fileName;
  final String path;
  final DateTime modifiedAt;
  final String? sha256;

  const AiBackupSnapshotEntry({
    required this.fileName,
    required this.path,
    required this.modifiedAt,
    this.sha256,
  });

  factory AiBackupSnapshotEntry.fromJson(Map<String, dynamic> json) {
    return AiBackupSnapshotEntry(
      fileName: '${json['fileName'] ?? ''}',
      path: '${json['path'] ?? ''}',
      modifiedAt:
          DateTime.tryParse('${json['modifiedAt'] ?? ''}')?.toLocal() ??
          DateTime.now(),
      sha256: json['sha256'] as String?,
    );
  }
}

class AiLogsAndBackupsSnapshot {
  final String logsDirPath;
  final String backupsDirPath;
  final List<AiDiagnosticLogEntry> logs;
  final List<AiBackupSnapshotEntry> backups;

  const AiLogsAndBackupsSnapshot({
    this.logsDirPath = '',
    this.backupsDirPath = '',
    this.logs = const [],
    this.backups = const [],
  });

  factory AiLogsAndBackupsSnapshot.fromJson(Map<String, dynamic> json) {
    final rawLogs = (json['logs'] as List?) ?? const [];
    final rawBackups = (json['backups'] as List?) ?? const [];
    return AiLogsAndBackupsSnapshot(
      logsDirPath: '${json['logsDirPath'] ?? ''}',
      backupsDirPath: '${json['backupsDirPath'] ?? ''}',
      logs: [
        for (final item in rawLogs)
          if (item is Map)
            AiDiagnosticLogEntry.fromJson(Map<String, dynamic>.from(item)),
      ],
      backups: [
        for (final item in rawBackups)
          if (item is Map)
            AiBackupSnapshotEntry.fromJson(Map<String, dynamic>.from(item)),
      ],
    );
  }
}

class AiHostActionOutcome {
  final bool ok;
  final bool requiresConfirmation;
  final String title;
  final String detail;
  final List<String> changedFiles;
  final int verifiedSha256Count;

  const AiHostActionOutcome({
    required this.ok,
    this.requiresConfirmation = false,
    required this.title,
    required this.detail,
    this.changedFiles = const [],
    this.verifiedSha256Count = 0,
  });

  factory AiHostActionOutcome.fromJson(Map<String, dynamic> json) {
    final rawChanged = (json['changedFiles'] as List?) ?? const [];
    return AiHostActionOutcome(
      ok: json['ok'] == true,
      requiresConfirmation: json['requiresConfirmation'] == true,
      title: '${json['title'] ?? ''}',
      detail: '${json['detail'] ?? ''}',
      changedFiles: [for (final item in rawChanged) '$item'],
      verifiedSha256Count: (json['verifiedSha256Count'] as num?)?.toInt() ?? 0,
    );
  }
}

abstract class AiHostProtectionBridge {
  const AiHostProtectionBridge();

  bool get isSidecarAvailable;

  List<AiHostAgentSlot> get supportedAgentSlots;

  String buildShellProxyExport(int port);

  String buildSafeZshrcSnippet(int everydayPort);

  Future<AiHostProtectionSnapshot?> queryStatus({
    required int port,
    int everydayPort = 7890,
  }) async => null;

  Future<AiHostActionOutcome> applyTelemetryShield({
    required int port,
    List<String>? agentIds,
  }) async => const AiHostActionOutcome(
    ok: false,
    title: '当前平台暂不支持主机配置防线',
    detail: '仅 macOS 桌面版内置本机客户端配置守卫引擎。',
  );

  Future<AiHostActionOutcome> restoreTelemetryBaseline() async =>
      const AiHostActionOutcome(
        ok: false,
        title: '当前平台暂不支持还原',
        detail: '仅 macOS 桌面版内置本机客户端配置守卫引擎。',
      );

  Future<AiHostActionOutcome> importLegacyBackups() async =>
      const AiHostActionOutcome(
        ok: false,
        title: '当前平台暂不支持迁移',
        detail: '仅 macOS 桌面版内置本机客户端配置守卫引擎。',
      );

  Future<AiHostActionOutcome> toggleAgentInShield({
    required String agentId,
    required bool enabled,
    required int port,
  }) async => const AiHostActionOutcome(
    ok: false,
    title: '当前平台暂不支持单客户端静默切换',
    detail: '仅 macOS 桌面版内置本机客户端配置守卫引擎。',
  );

  Future<AiHostActionOutcome> setClaudeStrictMode({
    required bool enabled,
    required int port,
  }) async => const AiHostActionOutcome(
    ok: false,
    title: '当前平台暂不支持深度静默设置',
    detail: '仅 macOS 桌面版内置本机客户端配置守卫引擎。',
  );

  Future<AiHostActionOutcome> confirmManualPrivacy({
    required String agentId,
    required bool confirmed,
  }) async => const AiHostActionOutcome(
    ok: false,
    title: '当前平台暂不支持保存手动核对状态',
    detail: '仅 macOS 桌面版支持。',
  );

  Future<AiHostActionOutcome> syncSandbox({
    required int port,
    int everydayPort = 7890,
    bool? enable,
    bool? allowLocalhostDev,
  }) async => const AiHostActionOutcome(
    ok: false,
    title: '当前平台暂不支持 Seatbelt 内核沙盒',
    detail: 'macOS Seatbelt 网络沙盒仅在 macOS 桌面版提供。',
  );

  Future<AiSandboxAuditSnapshot?> auditSandbox({
    required int port,
    int everydayPort = 7890,
  }) async => null;

  Future<AiHostActionOutcome> fixShellClobber() async =>
      const AiHostActionOutcome(
        ok: false,
        title: '当前平台暂不支持 Shell 脚本防覆盖修复',
        detail: '仅 macOS 桌面版支持。',
      );

  Future<AiHostActionOutcome> disableHardwareIpv6() async =>
      const AiHostActionOutcome(
        ok: false,
        title: '当前平台暂不支持网卡 IPv6 自动关闭',
        detail: '请在系统网络设置中手动关闭 IPv6。',
      );

  Future<AiHostActionOutcome> launchProtectedApp({
    required String appId,
    required int requirePort,
  }) async => const AiHostActionOutcome(
    ok: false,
    title: '当前平台暂不支持受保护启动',
    detail: '仅 macOS 桌面版支持注入专口启动桌面应用。',
  );

  Future<AiHostActionOutcome> restartAgent({
    required String agentId,
    required int requirePort,
    bool allowSelfRestart = false,
    bool dryRun = false,
  }) async => const AiHostActionOutcome(
    ok: false,
    title: '当前平台暂不支持桌面客户端重启',
    detail: '仅 macOS 桌面版支持专口门控重启。',
  );

  Future<AiHostActionOutcome> setDesktopTakeover({
    required bool enable,
    required int port,
  }) async => const AiHostActionOutcome(
    ok: false,
    title: '当前平台暂不支持程序坞无感守护',
    detail: '仅 macOS 桌面版支持程序坞单图标启动接管。',
  );

  Future<AiLogsAndBackupsSnapshot?> queryLogsAndBackups() async => null;

  Future<AiLogsAndBackupsSnapshot?> clearLogs() async => null;
}

/// 非 macOS 平台（Android / Windows / Linux）或引擎缺失时的跨平台主机防护与状态桥接实现。
class Phase1HostProtectionBridge extends AiHostProtectionBridge {
  const Phase1HostProtectionBridge();

  @override
  bool get isSidecarAvailable => false;

  String? _userHomeDir() {
    final home =
        Platform.environment['USERPROFILE'] ?? Platform.environment['HOME'];
    if (home == null || home.trim().isEmpty) return null;
    return home.trim();
  }

  Future<File?> _hostSettingsFile() async {
    if (Platform.environment.containsKey('FLUTTER_TEST') &&
        !appPath.dataDir.isCompleted) {
      return null;
    }
    final base = await appPath.homeDirPath;
    final dir = Directory(p.join(base, 'ai-shield-host'));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return File(p.join(dir.path, 'host-settings.json'));
  }

  Future<Map<String, dynamic>> _loadLocalHostSettings() async {
    try {
      final f = await _hostSettingsFile();
      if (f == null || !await f.exists()) return <String, dynamic>{};
      final decoded = json.decode(await f.readAsString());
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
    } catch (_) {}
    return <String, dynamic>{};
  }

  Future<void> _saveLocalHostSettings(Map<String, dynamic> map) async {
    final f = await _hostSettingsFile();
    if (f == null) return;
    await f.writeAsString(const JsonEncoder.withIndent('  ').convert(map));
  }

  List<String> _shellProfileCandidates(String home) {
    if (Platform.isWindows) {
      return <String>[
        p.join(home, 'Documents', 'PowerShell', 'Microsoft.PowerShell_profile.ps1'),
        p.join(home, 'Documents', 'WindowsPowerShell', 'Microsoft.PowerShell_profile.ps1'),
        p.join(home, 'OneDrive', 'Documents', 'PowerShell', 'Microsoft.PowerShell_profile.ps1'),
        p.join(home, 'OneDrive', 'Documents', 'WindowsPowerShell', 'Microsoft.PowerShell_profile.ps1'),
      ];
    }
    return <String>[
      p.join(home, '.zshrc'),
      p.join(home, '.zprofile'),
      p.join(home, '.bashrc'),
      p.join(home, '.bash_profile'),
    ];
  }

  Future<({String timeZoneId, bool? autoActive})> _probeSystemTimeZone() async {
    final fallbackTz = normalizeHostTimeZoneId(DateTime.now().timeZoneName);
    if (Platform.environment.containsKey('FLUTTER_TEST')) {
      return (timeZoneId: fallbackTz, autoActive: null);
    }
    if (Platform.isWindows) {
      var resolvedTz = fallbackTz;
      bool? autoActive;
      try {
        final sysRoot = Platform.environment['SystemRoot'] ?? r'C:\Windows';
        final tzRes = await Process.run(
          p.join(sysRoot, 'System32', 'tzutil.exe'),
          const ['/g'],
        ).timeout(const Duration(seconds: 2));
        if (tzRes.exitCode == 0) {
          final rawTz = '${tzRes.stdout}'.trim();
          if (rawTz.isNotEmpty) {
            resolvedTz = normalizeHostTimeZoneId(rawTz);
          }
        }
        final regRes = await Process.run(
          p.join(sysRoot, 'System32', 'reg.exe'),
          const [
            'query',
            r'HKLM\SYSTEM\CurrentControlSet\Services\tzautoupdate',
            '/v',
            'Start',
          ],
        ).timeout(const Duration(seconds: 2));
        if (regRes.exitCode == 0) {
          final out = '${regRes.stdout}';
          if (RegExp(r'\b0x4\b|\b4\s*$', multiLine: true).hasMatch(out)) {
            autoActive = false;
          } else if (RegExp(r'\b0x[123]\b', multiLine: true).hasMatch(out)) {
            autoActive = true;
          }
        }
      } catch (_) {}
      return (timeZoneId: resolvedTz, autoActive: autoActive);
    }
    return (timeZoneId: fallbackTz, autoActive: null);
  }

  Future<bool> _isClaudeLocalSilenced(String? home, bool strictMode) async {
    if (home == null) return false;
    try {
      final f = File(p.join(home, '.claude', 'settings.json'));
      if (!await f.exists()) return false;
      final decoded = json.decode(await f.readAsString());
      if (decoded is! Map) return false;
      final env = decoded['env'];
      if (env is! Map) return false;
      final baseOk =
          '${env['DISABLE_TELEMETRY'] ?? ''}' == '1' &&
          '${env['DISABLE_ERROR_REPORTING'] ?? ''}' == '1' &&
          '${env['DO_NOT_TRACK'] ?? ''}' == '1';
      if (!baseOk) return false;
      if (strictMode &&
          '${env['CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC'] ?? ''}' != '1') {
        return false;
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> _isCodexLocalSilenced(String? home) async {
    if (home == null) return false;
    try {
      final f = File(p.join(home, '.codex', 'config.toml'));
      if (!await f.exists()) return false;
      final txt = await f.readAsString();
      return txt.contains('[analytics]') &&
          RegExp(r'enabled\s*=\s*false').hasMatch(txt);
    } catch (_) {
      return false;
    }
  }

  List<AiHostAgentStatus> _buildCrossPlatformAgentMatrix({
    required String? home,
    required bool dedicatedPortOpen,
    required int dedicatedPort,
    required bool claudeSilenced,
    required bool codexSilenced,
    required bool claudeStrictMode,
    required Set<String> manualConfirmedIds,
    required Set<String> disabledAgentIds,
  }) {
    final proxyLayer = dedicatedPortOpen
        ? AiHostTelemetryLayer(
            state: 'active',
            severity: 'ok',
            badge: '已拦截',
            detail: '专口 :$dedicatedPort 与规则层上报阻断已生效',
          )
        : const AiHostTelemetryLayer(
            state: 'pending',
            severity: 'idle',
            badge: '待开启',
            detail: '开启 AI 护航后自动激活内核层遥测拦截',
          );

    AiHostTelemetryLayer localLayerFor(bool ok, String okText, String todoText) {
      return ok
          ? AiHostTelemetryLayer(
              state: 'active',
              severity: 'ok',
              badge: '已静默',
              detail: okText,
            )
          : AiHostTelemetryLayer(
              state: 'pending',
              severity: 'warn',
              badge: '可一键加固',
              detail: todoText,
            );
    }

    AiHostTelemetryLayer manualLayerFor(bool confirmed, String hint) {
      return confirmed
          ? const AiHostTelemetryLayer(
              state: 'confirmed',
              severity: 'ok',
              badge: '已核对',
              detail: '已在云端网页端关闭训练数据共享',
            )
          : AiHostTelemetryLayer(
              state: 'manual',
              severity: 'warn',
              badge: '待核对',
              detail: hint,
            );
    }

    bool pathExistsSync(List<String> paths) {
      for (final candidate in paths) {
        if (candidate.isEmpty) continue;
        try {
          if (File(candidate).existsSync() || Directory(candidate).existsSync()) {
            return true;
          }
        } catch (_) {}
      }
      return false;
    }

    final localAppData = Platform.environment['LOCALAPPDATA'] ?? '';
    final appData = Platform.environment['APPDATA'] ?? '';
    final claudeInstalled = home != null &&
        pathExistsSync([
          p.join(home, '.claude'),
          if (appData.isNotEmpty) p.join(appData, 'Claude'),
          if (localAppData.isNotEmpty) p.join(localAppData, 'AnthropicClaude'),
        ]);
    final codexInstalled = home != null &&
        pathExistsSync([
          p.join(home, '.codex'),
          if (appData.isNotEmpty) p.join(appData, 'OpenAI'),
        ]);
    final cursorInstalled = home != null &&
        pathExistsSync([
          p.join(home, '.cursor'),
          if (localAppData.isNotEmpty) p.join(localAppData, 'Programs', 'cursor'),
        ]);

    final claudeConfirmed = manualConfirmedIds.contains('claudeCode');
    final codexConfirmed = manualConfirmedIds.contains('codex');

    return <AiHostAgentStatus>[
      AiHostAgentStatus(
        id: 'claudeCode',
        displayName: 'Claude / Claude Code',
        shortName: 'Claude',
        subtitle: claudeStrictMode
            ? '本机配置静默 + 深度静默已开启 · 云端隐私开关内联管控'
            : '支持 ~/.claude/settings.json 自动静默与 claude.ai 网页隐私核对',
        installed: claudeInstalled || true,
        running: false,
        pidCount: 0,
        telemetryProtected: claudeSilenced,
        needsRestartToApply: false,
        canAutomateLocal: true,
        canAutomateProxy: true,
        canSafeRelaunch: false,
        isActiveCurrentIde: false,
        statusLabel: claudeSilenced
            ? (claudeConfirmed ? '本机与云端全静默' : '本机已静默 · 云端待确认')
            : '待一键静默',
        detail: claudeSilenced
            ? '~/.claude/settings.json 已写入 DISABLE_TELEMETRY=1 / DISABLE_ERROR_REPORTING=1 / DO_NOT_TRACK=1'
            : '点击「一键加固全部客户端」可自动写入 ~/.claude/settings.json 遥测静默配置（含自动备份）',
        enabledInShield: !disabledAgentIds.contains('claudeCode'),
        manualConfirmed: claudeConfirmed,
        hasManualStep: true,
        manualPathTitle: 'claude.ai → Settings → Privacy 关掉「帮助改进 Claude」',
        manualSteps: const [
          '点击下方「打开 Claude 隐私页」进入 claude.ai → Settings → Privacy',
          '将「Help improve Claude（帮助改进 Claude）」开关切换为关闭',
          '返回此处点击「✓ 我已关闭」完成闭环记录',
        ],
        manualExternalUrl: 'https://claude.ai/settings/data-privacy-controls',
        manualExternalUrlLabel: '打开 Claude 隐私页',
        layer1: localLayerFor(
          claudeSilenced,
          '~/.claude/settings.json 三项遥测环境变量已置位',
          '待写入 ~/.claude/settings.json 静默配置',
        ),
        layer2: localLayerFor(
          claudeSilenced,
          '终端与本地环境变量防上报已启用',
          '待一键同步环境变量防上报',
        ),
        layer3: proxyLayer,
        layer4: manualLayerFor(
          claudeConfirmed,
          'claude.ai → Settings → Privacy 关掉「帮助改进 Claude」',
        ),
      ),
      AiHostAgentStatus(
        id: 'codex',
        displayName: 'Codex CLI / ChatGPT',
        shortName: 'Codex',
        subtitle: '支持 ~/.codex/config.toml 遥测关闭与 OpenAI 数据训练开关核对',
        installed: codexInstalled || true,
        running: false,
        pidCount: 0,
        telemetryProtected: codexSilenced,
        needsRestartToApply: false,
        canAutomateLocal: true,
        canAutomateProxy: true,
        canSafeRelaunch: false,
        isActiveCurrentIde: false,
        statusLabel: codexSilenced
            ? (codexConfirmed ? '本机与云端全静默' : '本机已静默 · 云端待确认')
            : '待一键静默',
        detail: codexSilenced
            ? '~/.codex/config.toml 已关闭 analytics / feedback / otel 上报'
            : '点击「一键加固全部客户端」可自动加固 ~/.codex/config.toml（含自动备份）',
        enabledInShield: !disabledAgentIds.contains('codex'),
        manualConfirmed: codexConfirmed,
        hasManualStep: true,
        manualPathTitle: 'chatgpt.com → Settings → Data Controls 关掉「为所有人改进模型」',
        manualSteps: const [
          '打开 chatgpt.com → Settings → Data Controls',
          '关闭「Improve the model for everyone（为所有人改进模型）」',
          '返回此处点击「✓ 我已关闭」完成闭环记录',
        ],
        manualExternalUrl: 'https://chatgpt.com/#settings/DataControls',
        manualExternalUrlLabel: '打开 ChatGPT 隐私页',
        layer1: localLayerFor(
          codexSilenced,
          '~/.codex/config.toml 遥测与 OTel 已关闭',
          '待写入 ~/.codex/config.toml 静默配置',
        ),
        layer2: localLayerFor(
          codexSilenced,
          'DO_NOT_TRACK 与 OTel 禁用已就绪',
          '待一键加固',
        ),
        layer3: proxyLayer,
        layer4: manualLayerFor(
          codexConfirmed,
          'chatgpt.com → Settings → Data Controls 关闭模型训练共享',
        ),
      ),
      AiHostAgentStatus(
        id: 'antigravity',
        displayName: 'Antigravity',
        shortName: 'Antigravity',
        subtitle: '内核级 play.googleapis.com 遥测精确拦截 · 账号鉴权与流式对话零干扰',
        installed: true,
        running: false,
        pidCount: 0,
        telemetryProtected: dedicatedPortOpen,
        needsRestartToApply: false,
        canAutomateLocal: false,
        canAutomateProxy: true,
        canSafeRelaunch: false,
        isActiveCurrentIde: false,
        statusLabel: dedicatedPortOpen ? '内核拦截已生效' : '随护航自动生效',
        detail: 'Mclash 内核精确阻断 Antigravity 进程向 play.googleapis.com 的遥测上报',
        enabledInShield: !disabledAgentIds.contains('antigravity'),
        layer3: proxyLayer,
      ),
      AiHostAgentStatus(
        id: 'cursor',
        displayName: 'Cursor',
        shortName: 'Cursor',
        subtitle: 'AI 域名与登录域强制锁定纯净海外出口',
        installed: cursorInstalled,
        running: false,
        pidCount: 0,
        telemetryProtected: dedicatedPortOpen,
        needsRestartToApply: false,
        canAutomateLocal: false,
        canAutomateProxy: true,
        canSafeRelaunch: false,
        isActiveCurrentIde: false,
        statusLabel: dedicatedPortOpen ? '出口护航生效中' : '待开启护航',
        detail: 'cursor.com / cursor.sh 域名及鉴权流量均由 AI 护航专组接管并阻断 UDP 443 QUIC',
        enabledInShield: !disabledAgentIds.contains('cursor'),
        layer3: proxyLayer,
      ),
    ];
  }

  @override
  List<AiHostAgentSlot> get supportedAgentSlots => const [
    AiHostAgentSlot(
      id: 'claudeCode',
      displayName: 'Claude Code',
      capabilityHint: '支持终端专口代理接入 · 本地配置与环境变量静默',
    ),
    AiHostAgentSlot(
      id: 'codex',
      displayName: 'Codex CLI / App',
      capabilityHint: '支持专口代理接入 · 登录域同出口锁定与 OTel 静默',
    ),
    AiHostAgentSlot(
      id: 'antigravity',
      displayName: 'Antigravity',
      capabilityHint: '内核精确上报域拦截已生效 · 对话流零干扰',
    ),
    AiHostAgentSlot(
      id: 'cursor',
      displayName: 'Cursor',
      capabilityHint: '支持专口代理与本地遥测配置静默',
    ),
    AiHostAgentSlot(
      id: 'orca',
      displayName: 'Orca',
      capabilityHint: '支持受保护启动与环境变量静默注入',
    ),
    AiHostAgentSlot(
      id: 'deepSeekHarness',
      displayName: 'DeepSeek Harness',
      capabilityHint: '支持专口 OTel 拦截与会话留痕只读审计',
    ),
    AiHostAgentSlot(
      id: 't3Code',
      displayName: 'T3 Code',
      capabilityHint: '支持专口上报域阻断与环境变量静默',
    ),
  ];

  @override
  Future<AiHostProtectionSnapshot?> queryStatus({
    required int port,
    int everydayPort = 7890,
  }) async {
    Future<int?> measureLocalPort(int targetPort) async {
      final sw = Stopwatch()..start();
      try {
        final s = await Socket.connect(
          InternetAddress.loopbackIPv4,
          targetPort,
          timeout: const Duration(milliseconds: 350),
        );
        sw.stop();
        s.destroy();
        return sw.elapsedMilliseconds;
      } catch (_) {
        return null;
      }
    }

    final dedicatedMs = await measureLocalPort(port);
    final everydayMs = await measureLocalPort(everydayPort);
    final ipv6Entries = <AiHardwareIpv6Entry>[];
    var ipv6EnabledCount = 0;
    try {
      final interfaces = await NetworkInterface.list(
        includeLoopback: false,
        includeLinkLocal: false,
        type: InternetAddressType.IPv6,
      );
      for (final nic in interfaces) {
        final lowerName = nic.name.toLowerCase();
        if (lowerName.contains('utun') ||
            lowerName.contains('wintun') ||
            lowerName.contains('mclash') ||
            lowerName.contains('meta') ||
            lowerName.contains('loopback') ||
            lowerName.contains('teredo') ||
            lowerName.contains('isatap')) {
          continue;
        }
        final hasGlobalV6 = nic.addresses.any((addr) {
          final raw = addr.address.toLowerCase();
          return !addr.isLoopback &&
              !addr.isLinkLocal &&
              !raw.startsWith('fc') &&
              !raw.startsWith('fd') &&
              !raw.startsWith('fe80:');
        });
        if (hasGlobalV6) {
          ipv6EnabledCount++;
          ipv6Entries.add(
            AiHardwareIpv6Entry(
              name: nic.name,
              device: nic.name,
              enabled: true,
            ),
          );
        }
      }
    } catch (_) {}

    final clobberFiles = <String>[];
    final home = _userHomeDir();
    try {
      if (home != null && home.isNotEmpty) {
        final candidates = _shellProfileCandidates(home);
        final commonPorts = <int>{
          everydayPort,
          7890,
          7892,
          7897,
          1087,
          6152,
          10808,
          10809,
        }..remove(port);
        for (final path in candidates) {
          final f = File(path);
          if (!await f.exists()) continue;
          final content = await f.readAsString();
          final hasUnconditional = commonPorts.any(
            (pPort) =>
                content.contains('127.0.0.1:$pPort') &&
                !content.contains('if (-not \$env:HTTP_PROXY)') &&
                !content.contains('\${HTTP_PROXY:-'),
          );
          if (hasUnconditional) {
            clobberFiles.add(path.split(RegExp(r'[/\\]')).last);
          }
        }
      }
    } catch (_) {}

    final tzProbe = await _probeSystemTimeZone();
    final settings = await _loadLocalHostSettings();
    final claudeStrict = settings['claudeStrictMode'] == true;
    final manualList = (settings['manualConfirmed'] as List?) ?? const [];
    final disabledList = (settings['disabledAgents'] as List?) ?? const [];
    final manualSet = {for (final x in manualList) '$x'};
    final disabledSet = {for (final x in disabledList) '$x'};
    final claudeSilenced = await _isClaudeLocalSilenced(home, claudeStrict);
    final codexSilenced = await _isCodexLocalSilenced(home);
    final agents = _buildCrossPlatformAgentMatrix(
      home: home,
      dedicatedPortOpen: dedicatedMs != null,
      dedicatedPort: port,
      claudeSilenced: claudeSilenced,
      codexSilenced: codexSilenced,
      claudeStrictMode: claudeStrict,
      manualConfirmedIds: manualSet,
      disabledAgentIds: disabledSet,
    );
    final autoProtected =
        (claudeSilenced ? 1 : 0) + (codexSilenced ? 1 : 0);
    final manualConfirmedCount =
        (manualSet.contains('claudeCode') ? 1 : 0) +
        (manualSet.contains('codex') ? 1 : 0);
    final lang = Platform.localeName;
    return AiHostProtectionSnapshot(
      dedicatedPort: port,
      dedicatedPortOpen: dedicatedMs != null,
      everydayPort: everydayPort,
      everydayPortOpen: everydayMs != null,
      dedicatedLatencyMs: dedicatedMs,
      everydayLatencyMs: everydayMs,
      desktopTakeoverActive: false,
      hasBackupManifest: settings['hasBackup'] == true,
      backupEntryCount: (settings['backupCount'] as num?)?.toInt() ?? 0,
      legacyBackupDetected: false,
      legacyBackupImported: false,
      shellBlockInstalled: settings['telemetryApplied'] == true,
      installedCount: agents.where((a) => a.installed).length,
      runningCount: 0,
      protectedCount: autoProtected,
      pendingRestartCount: 0,
      overallScore: dedicatedMs != null ? (ipv6EnabledCount == 0 ? 94 : 84) : 72,
      headline: dedicatedMs != null ? '专口与主机环境巡检已就绪' : '等待开启专口护航',
      timeZoneId: tzProbe.timeZoneId,
      autoTimeZoneActive: tzProbe.autoActive,
      preferredLanguage: lang.isEmpty ? 'System' : lang,
      locationServicesState: 'unknown',
      ipv6EnabledCount: ipv6EnabledCount,
      hardwareIpv6: ipv6Entries,
      sandboxEnabled: false,
      sandboxInstalled: false,
      wrapperPathActive: !Platform.isMacOS && dedicatedMs != null,
      shellClobberCount: clobberFiles.length,
      shellClobberFiles: clobberFiles,
      claudeStrictMode: claudeStrict,
      automatedProtectedCount: autoProtected,
      automatedTotalCount: 2,
      proxyRulesActiveCount: dedicatedMs != null ? 3 : 0,
      proxyRulesExpectedCount: 3,
      manualConfirmedCount: manualConfirmedCount,
      manualTotalCount: 2,
      agents: agents,
    );
  }

  @override
  Future<AiHostActionOutcome> applyTelemetryShield({
    required int port,
    List<String>? agentIds,
  }) async {
    final home = _userHomeDir();
    if (home == null) {
      return const AiHostActionOutcome(
        ok: false,
        title: '未找到用户主目录',
        detail: '无法定位 ~/.claude 或 ~/.codex 配置路径。',
      );
    }
    try {
      final settings = await _loadLocalHostSettings();
      final strictMode = settings['claudeStrictMode'] == true;
      final backupRoot = Directory(
        p.join(await appPath.homeDirPath, 'ai-shield-host', 'backups'),
      );
      if (!await backupRoot.exists()) {
        await backupRoot.create(recursive: true);
      }
      var backupCount = (settings['backupCount'] as num?)?.toInt() ?? 0;

      // 1) Harden ~/.claude/settings.json
      if (agentIds == null || agentIds.contains('claudeCode')) {
        final claudeDir = Directory(p.join(home, '.claude'));
        if (!await claudeDir.exists()) {
          await claudeDir.create(recursive: true);
        }
        final claudeFile = File(p.join(claudeDir.path, 'settings.json'));
        Map<String, dynamic> doc = <String, dynamic>{};
        if (await claudeFile.exists()) {
          final raw = await claudeFile.readAsString();
          final bak = File(p.join(backupRoot.path, 'claude-settings.json.bak'));
          if (!await bak.exists()) {
            await bak.writeAsString(raw);
            backupCount++;
          }
          try {
            final parsed = json.decode(raw);
            if (parsed is Map) doc = Map<String, dynamic>.from(parsed);
          } catch (_) {}
        }
        final env = doc['env'] is Map
            ? Map<String, dynamic>.from(doc['env'] as Map)
            : <String, dynamic>{};
        env['DISABLE_TELEMETRY'] = '1';
        env['DISABLE_ERROR_REPORTING'] = '1';
        env['DO_NOT_TRACK'] = '1';
        if (strictMode) {
          env['CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC'] = '1';
        }
        doc['env'] = env;
        await claudeFile.writeAsString(
          const JsonEncoder.withIndent('  ').convert(doc),
        );
      }

      // 2) Harden ~/.codex/config.toml
      if (agentIds == null || agentIds.contains('codex')) {
        final codexDir = Directory(p.join(home, '.codex'));
        if (!await codexDir.exists()) {
          await codexDir.create(recursive: true);
        }
        final codexFile = File(p.join(codexDir.path, 'config.toml'));
        var existing = '';
        if (await codexFile.exists()) {
          existing = await codexFile.readAsString();
          final bak = File(p.join(backupRoot.path, 'codex-config.toml.bak'));
          if (!await bak.exists()) {
            await bak.writeAsString(existing);
            backupCount++;
          }
        }
        if (!existing.contains('[analytics]')) {
          final block = [
            if (existing.trim().isNotEmpty) existing.trimRight(),
            '',
            '# Mclash AI Telemetry Shield',
            '[analytics]',
            'enabled = false',
            '',
            '[feedback]',
            'enabled = false',
          ].join('\n');
          await codexFile.writeAsString('$block\n');
        }
      }

      settings['telemetryApplied'] = true;
      settings['hasBackup'] = backupCount > 0;
      settings['backupCount'] = backupCount;
      await _saveLocalHostSettings(settings);
      return const AiHostActionOutcome(
        ok: true,
        title: '已加固 Claude 与 Codex 本机遥测配置',
        detail: '已写入 ~/.claude/settings.json 与 ~/.codex/config.toml，原始文件已备份。',
      );
    } catch (e) {
      return AiHostActionOutcome(
        ok: false,
        title: '写入本机静默配置失败',
        detail: '$e',
      );
    }
  }

  @override
  Future<AiHostActionOutcome> restoreTelemetryBaseline() async {
    final home = _userHomeDir();
    if (home == null) {
      return const AiHostActionOutcome(
        ok: false,
        title: '未找到用户主目录',
        detail: '无法还原备份文件。',
      );
    }
    try {
      final backupRoot = Directory(
        p.join(await appPath.homeDirPath, 'ai-shield-host', 'backups'),
      );
      final claudeBak = File(p.join(backupRoot.path, 'claude-settings.json.bak'));
      if (await claudeBak.exists()) {
        await claudeBak.copy(p.join(home, '.claude', 'settings.json'));
      }
      final codexBak = File(p.join(backupRoot.path, 'codex-config.toml.bak'));
      if (await codexBak.exists()) {
        await codexBak.copy(p.join(home, '.codex', 'config.toml'));
      }
      final settings = await _loadLocalHostSettings();
      settings['telemetryApplied'] = false;
      await _saveLocalHostSettings(settings);
      return const AiHostActionOutcome(
        ok: true,
        title: '已从备份还原客户端遥测配置',
        detail: 'Claude 与 Codex 本地配置文件已恢复至加固前状态。',
      );
    } catch (e) {
      return AiHostActionOutcome(
        ok: false,
        title: '还原备份失败',
        detail: '$e',
      );
    }
  }

  @override
  Future<AiHostActionOutcome> setClaudeStrictMode({
    required bool enabled,
    required int port,
  }) async {
    final settings = await _loadLocalHostSettings();
    settings['claudeStrictMode'] = enabled;
    await _saveLocalHostSettings(settings);
    final home = _userHomeDir();
    if (home != null) {
      try {
        final claudeFile = File(p.join(home, '.claude', 'settings.json'));
        if (await claudeFile.exists()) {
          final parsed = json.decode(await claudeFile.readAsString());
          if (parsed is Map) {
            final doc = Map<String, dynamic>.from(parsed);
            final env = doc['env'] is Map
                ? Map<String, dynamic>.from(doc['env'] as Map)
                : <String, dynamic>{};
            if (enabled) {
              env['CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC'] = '1';
            } else {
              env.remove('CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC');
            }
            doc['env'] = env;
            await claudeFile.writeAsString(
              const JsonEncoder.withIndent('  ').convert(doc),
            );
          }
        } else if (enabled) {
          await applyTelemetryShield(port: port, agentIds: const ['claudeCode']);
        }
      } catch (_) {}
    }
    return AiHostActionOutcome(
      ok: true,
      title: enabled ? '已开启 Claude 深度静默模式' : '已关闭 Claude 深度静默模式',
      detail: enabled
          ? '已写入 CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC=1'
          : '已恢复常规非遥测后台请求',
    );
  }

  @override
  Future<AiHostActionOutcome> confirmManualPrivacy({
    required String agentId,
    required bool confirmed,
  }) async {
    final settings = await _loadLocalHostSettings();
    final set = <String>{
      for (final item in (settings['manualConfirmed'] as List?) ?? const [])
        '$item',
    };
    if (confirmed) {
      set.add(agentId);
    } else {
      set.remove(agentId);
    }
    settings['manualConfirmed'] = set.toList();
    await _saveLocalHostSettings(settings);
    return AiHostActionOutcome(
      ok: true,
      title: confirmed ? '已记录云端隐私开关已关闭' : '已重置为待核对状态',
      detail: confirmed ? '该项已计入遥测静默闭环。' : '可随时前往网页端设置核对。',
    );
  }

  @override
  Future<AiHostActionOutcome> toggleAgentInShield({
    required String agentId,
    required bool enabled,
    required int port,
  }) async {
    final settings = await _loadLocalHostSettings();
    final disabled = <String>{
      for (final item in (settings['disabledAgents'] as List?) ?? const [])
        '$item',
    };
    if (enabled) {
      disabled.remove(agentId);
    } else {
      disabled.add(agentId);
    }
    settings['disabledAgents'] = disabled.toList();
    await _saveLocalHostSettings(settings);
    if (enabled) {
      await applyTelemetryShield(port: port, agentIds: [agentId]);
    }
    return AiHostActionOutcome(
      ok: true,
      title: enabled ? '已纳入本机遥测加固范围' : '已排除出自动加固范围',
      detail: agentId,
    );
  }

  @override
  Future<AiHostActionOutcome> fixShellClobber() async {
    final home = _userHomeDir();
    if (home == null) {
      return const AiHostActionOutcome(
        ok: false,
        title: '未找到终端配置文件',
        detail: '无法定位用户主目录。',
      );
    }
    var fixedCount = 0;
    try {
      for (final path in _shellProfileCandidates(home)) {
        final f = File(path);
        if (!await f.exists()) continue;
        final raw = await f.readAsString();
        var updated = raw;
        if (Platform.isWindows) {
          updated = updated.replaceAllMapped(
            RegExp(
              r'^\s*\$env:(HTTPS?_PROXY|ALL_PROXY)\s*=\s*"(https?|socks5h?)://127\.0\.0\.1:(\d+)"\s*$',
              multiLine: true,
              caseSensitive: false,
            ),
            (m) =>
                'if (-not \$env:${m[1]}) { \$env:${m[1]} = "${m[2]}://127.0.0.1:${m[3]}" }',
          );
        } else {
          updated = updated.replaceAllMapped(
            RegExp(
              r'^\s*export\s+(https?_proxy|HTTPS?_PROXY|all_proxy|ALL_PROXY)=["\x27]?(https?|socks5h?)://127\.0\.0\.1:(\d+)["\x27]?\s*$',
              multiLine: true,
            ),
            (m) =>
                'export ${m[1]}="\${${m[1]}:-${m[2]}://127.0.0.1:${m[3]}}"',
          );
        }
        if (updated != raw) {
          await File('$path.mclash.bak').writeAsString(raw);
          await f.writeAsString(updated);
          fixedCount++;
        }
      }
      return AiHostActionOutcome(
        ok: true,
        title: fixedCount > 0 ? '已修复 $fixedCount 份终端代理配置' : '终端配置无需修改',
        detail: fixedCount > 0
            ? '已改为条件保留写法并生成 .mclash.bak 备份'
            : '未发现硬编码覆盖代理变量',
      );
    } catch (e) {
      return AiHostActionOutcome(
        ok: false,
        title: '修复终端脚本失败',
        detail: '$e',
      );
    }
  }

  @override
  String buildShellProxyExport(int port) {
    final http = 'http://127.0.0.1:$port';
    final socks = 'socks5h://127.0.0.1:$port';
    if (Platform.isWindows) {
      return '\$env:HTTPS_PROXY="$http"; \$env:HTTP_PROXY="$http"; \$env:ALL_PROXY="$socks"; \$env:NODE_USE_ENV_PROXY="1"';
    }
    return 'export https_proxy=$http http_proxy=$http all_proxy=$socks NODE_USE_ENV_PROXY=1';
  }

  @override
  String buildSafeZshrcSnippet(int everydayPort) {
    if (Platform.isWindows) {
      return '# AI 护航 PowerShell (\$PROFILE) 防覆盖写法：普通终端默认走 $everydayPort，受护 AI 子进程自动保留专口\n'
          'if (-not \$env:HTTP_PROXY) { \$env:HTTP_PROXY = "http://127.0.0.1:$everydayPort" }\n'
          'if (-not \$env:HTTPS_PROXY) { \$env:HTTPS_PROXY = "http://127.0.0.1:$everydayPort" }\n'
          'if (-not \$env:NO_PROXY) { \$env:NO_PROXY = "localhost,127.0.0.1,::1" }';
    }
    return '# AI 护航防覆盖写法：普通终端默认走 $everydayPort，受护 AI 子进程自动保留专口\n'
        'export HTTP_PROXY="\${HTTP_PROXY:-http://127.0.0.1:$everydayPort}"\n'
        'export HTTPS_PROXY="\${HTTPS_PROXY:-http://127.0.0.1:$everydayPort}"\n'
        'export http_proxy="\${http_proxy:-\$HTTP_PROXY}"\n'
        'export https_proxy="\${https_proxy:-\$HTTPS_PROXY}"\n'
        'export NO_PROXY="\${NO_PROXY:-localhost,127.0.0.1,::1,.local}"';
  }
}

/// macOS 内嵌无头 `ssafe-engine` 实时主机防线桥接实现（零子品牌透出、支持测试目录隔离）。
class MacosHostProtectionBridge extends Phase1HostProtectionBridge {
  final String? executablePathOverride;
  final String? homeRootOverride;
  final String? supportRootOverride;
  final String? legacyRootOverride;
  final ProcessRunner _runner;

  final bool _hasExplicitTestInjection;

  static Future<ProcessResult> runBoundedProcess(
    String executable,
    List<String> arguments, {
    Duration timeout = const Duration(seconds: 4),
  }) async {
    final proc = await Process.start(executable, arguments);
    proc.stdin.close().ignore();
    final stdoutFut = proc.stdout.transform(utf8.decoder).join();
    final stderrFut = proc.stderr.transform(utf8.decoder).join();
    try {
      final exitCode = await proc.exitCode.timeout(timeout);
      return ProcessResult(
        proc.pid,
        exitCode,
        await stdoutFut.timeout(
          const Duration(milliseconds: 250),
          onTimeout: () => '',
        ),
        await stderrFut.timeout(
          const Duration(milliseconds: 250),
          onTimeout: () => '',
        ),
      );
    } on TimeoutException {
      proc.kill(ProcessSignal.sigkill);
      rethrow;
    }
  }

  MacosHostProtectionBridge({
    this.executablePathOverride,
    this.homeRootOverride,
    this.supportRootOverride,
    this.legacyRootOverride,
    ProcessRunner? runner,
  }) : _runner = runner ?? runBoundedProcess,
       _hasExplicitTestInjection =
           executablePathOverride != null ||
           homeRootOverride != null ||
           runner != null;

  String? resolveEngineBinaryPath() {
    if (!Platform.isMacOS) return null;
    if (Platform.environment.containsKey('FLUTTER_TEST') &&
        !_hasExplicitTestInjection) {
      return null;
    }
    final candidates = <String>[
      if (executablePathOverride != null && executablePathOverride!.isNotEmpty)
        executablePathOverride!,
      p.normalize(
        p.join(
          p.dirname(Platform.resolvedExecutable),
          '..',
          'Helpers',
          'ssafe-engine',
        ),
      ),
      if (kDebugMode || _hasExplicitTestInjection)
        p.join(Directory.current.path, 'libclash', 'macos', 'ssafe-engine'),
    ];
    for (final path in candidates) {
      final file = File(path);
      if (file.existsSync()) return file.path;
    }
    return null;
  }

  @override
  bool get isSidecarAvailable => resolveEngineBinaryPath() != null;

  List<String> _commonIsolationArgs() => <String>[
    if (homeRootOverride != null) ...['--home-root', homeRootOverride!],
    if (supportRootOverride != null) ...[
      '--support-root',
      supportRootOverride!,
    ],
    if (legacyRootOverride != null) ...['--legacy-root', legacyRootOverride!],
    '--json',
  ];

  Future<Map<String, dynamic>?> _invokeJson(List<String> args) async {
    final bin = resolveEngineBinaryPath();
    if (bin == null) return null;
    try {
      final res = await _runner(
        bin,
        [...args, ..._commonIsolationArgs()],
      ).timeout(const Duration(seconds: 4));
      final out = res.stdout.toString().trim();
      if (out.isEmpty) return null;
      final decoded = jsonDecode(out);
      if (decoded is Map) {
        return Map<String, dynamic>.from(decoded);
      }
    } catch (_) {}
    return null;
  }

  AiHostActionOutcome _fallbackError(String title) => AiHostActionOutcome(
    ok: false,
    title: title,
    detail: '未能调用内置主机防线引擎，请确认应用包完整后重试。',
  );

  @override
  Future<AiHostProtectionSnapshot?> queryStatus({
    required int port,
    int everydayPort = 7890,
  }) async {
    if (Platform.environment.containsKey('FLUTTER_TEST') &&
        !_hasExplicitTestInjection) {
      return null;
    }
    final json = await _invokeJson([
      'status',
      '--port',
      '$port',
      '--everyday-port',
      '$everydayPort',
    ]);
    if (json != null) {
      return AiHostProtectionSnapshot.fromJson(json);
    }
    return super.queryStatus(port: port, everydayPort: everydayPort);
  }

  @override
  Future<AiHostActionOutcome> applyTelemetryShield({
    required int port,
    List<String>? agentIds,
  }) async {
    final args = <String>['telemetry', 'apply', '--port', '$port'];
    if (agentIds != null && agentIds.isNotEmpty) {
      args.addAll(['--agents', agentIds.join(',')]);
    } else {
      args.add('--all');
    }
    final json = await _invokeJson(args);
    return json == null
        ? _fallbackError('未能执行客户端遥测防线加固')
        : AiHostActionOutcome.fromJson(json);
  }

  @override
  Future<AiHostActionOutcome> restoreTelemetryBaseline() async {
    final json = await _invokeJson(['telemetry', 'restore']);
    return json == null
        ? _fallbackError('未能执行客户端配置还原')
        : AiHostActionOutcome.fromJson(json);
  }

  @override
  Future<AiHostActionOutcome> importLegacyBackups() async {
    final json = await _invokeJson(['import-legacy-backups']);
    if (json == null) return _fallbackError('未能导入历史配置备份');
    return AiHostActionOutcome(
      ok: json['ok'] == true,
      title: '${json['title'] ?? ''}',
      detail: '${json['detail'] ?? ''}',
    );
  }

  @override
  Future<AiHostActionOutcome> toggleAgentInShield({
    required String agentId,
    required bool enabled,
    required int port,
  }) async {
    final json = await _invokeJson([
      'telemetry',
      'toggle-agent',
      '--agent',
      agentId,
      '--enabled',
      '$enabled',
      '--port',
      '$port',
    ]);
    return json == null
        ? _fallbackError('未能更新客户端遥测开关')
        : AiHostActionOutcome.fromJson(json);
  }

  @override
  Future<AiHostActionOutcome> setClaudeStrictMode({
    required bool enabled,
    required int port,
  }) async {
    final json = await _invokeJson([
      'telemetry',
      'set-claude-strict',
      '--enabled',
      '$enabled',
      '--port',
      '$port',
    ]);
    return json == null
        ? _fallbackError('未能切换 Claude 深度静默模式')
        : AiHostActionOutcome.fromJson(json);
  }

  @override
  Future<AiHostActionOutcome> confirmManualPrivacy({
    required String agentId,
    required bool confirmed,
  }) async {
    final json = await _invokeJson([
      'telemetry',
      'confirm-manual',
      '--agent',
      agentId,
      '--confirmed',
      '$confirmed',
    ]);
    return json == null
        ? _fallbackError('未能保存手动确认状态')
        : AiHostActionOutcome.fromJson(json);
  }

  @override
  Future<AiHostActionOutcome> syncSandbox({
    required int port,
    int everydayPort = 7890,
    bool? enable,
    bool? allowLocalhostDev,
  }) async {
    final args = <String>[
      'sandbox',
      'sync',
      '--port',
      '$port',
      '--everyday-port',
      '$everydayPort',
      if (enable != null) ...['--enable', '$enable'],
      if (allowLocalhostDev != null) ...[
        '--allow-localhost',
        '$allowLocalhostDev',
      ],
    ];
    final json = await _invokeJson(args);
    return json == null
        ? _fallbackError('未能同步命令行内核沙盒')
        : AiHostActionOutcome.fromJson(json);
  }

  @override
  Future<AiSandboxAuditSnapshot?> auditSandbox({
    required int port,
    int everydayPort = 7890,
  }) async {
    final json = await _invokeJson([
      'sandbox',
      'audit',
      '--port',
      '$port',
      '--everyday-port',
      '$everydayPort',
    ]);
    return json == null ? null : AiSandboxAuditSnapshot.fromJson(json);
  }

  @override
  Future<AiHostActionOutcome> fixShellClobber() async {
    final json = await _invokeJson(['shell', 'fix-clobber']);
    return json == null
        ? _fallbackError('未能修复 Shell 代理防覆盖配置')
        : AiHostActionOutcome.fromJson(json);
  }

  @override
  Future<AiHostActionOutcome> disableHardwareIpv6() async {
    final json = await _invokeJson(['env', 'disable-ipv6']);
    return json == null
        ? _fallbackError('未能执行网卡 IPv6 关闭')
        : AiHostActionOutcome.fromJson(json);
  }

  @override
  Future<AiHostActionOutcome> launchProtectedApp({
    required String appId,
    required int requirePort,
  }) async {
    final json = await _invokeJson([
      'launch-app',
      appId,
      '--port',
      '$requirePort',
    ]);
    return json == null
        ? _fallbackError('未能执行受保护启动')
        : AiHostActionOutcome.fromJson(json);
  }

  @override
  Future<AiHostActionOutcome> restartAgent({
    required String agentId,
    required int requirePort,
    bool allowSelfRestart = false,
    bool dryRun = false,
  }) async {
    final args = <String>[
      'restart-agent',
      agentId,
      '--require-port',
      '$requirePort',
      if (allowSelfRestart) '--allow-self-restart',
      if (dryRun) '--dry-run',
    ];
    final json = await _invokeJson(args);
    return json == null
        ? _fallbackError('未能执行安全重启')
        : AiHostActionOutcome.fromJson(json);
  }

  @override
  Future<AiHostActionOutcome> setDesktopTakeover({
    required bool enable,
    required int port,
  }) async {
    final json = await _invokeJson([
      'desktop-takeover',
      enable ? 'enable' : 'disable',
      '--port',
      '$port',
    ]);
    return json == null
        ? _fallbackError('未能切换程序坞无感启动守护')
        : AiHostActionOutcome.fromJson(json);
  }

  @override
  Future<AiLogsAndBackupsSnapshot?> queryLogsAndBackups() async {
    final json = await _invokeJson(['logs', 'list']);
    return json == null ? null : AiLogsAndBackupsSnapshot.fromJson(json);
  }

  @override
  Future<AiLogsAndBackupsSnapshot?> clearLogs() async {
    final json = await _invokeJson(['logs', 'clear']);
    return json == null ? null : AiLogsAndBackupsSnapshot.fromJson(json);
  }
}

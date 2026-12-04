import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/common/macos_core_helper.dart';
import 'package:fl_clash/core/controller.dart';
import 'package:fl_clash/custom/ai_shield/ai_shield_conflict.dart';
import 'package:fl_clash/custom/ai_shield/ai_shield_models.dart';
import 'package:fl_clash/custom/ai_shield/ai_shield_provider.dart';
import 'package:fl_clash/custom/ai_shield/widgets/ai_proxy_replace_sheet.dart';
import 'package:fl_clash/custom/beginner_home.dart';
import 'package:fl_clash/custom/core_startup_guard.dart';
import 'package:fl_clash/custom/host_proxy_radar.dart';
import 'package:fl_clash/custom/morewater_theme.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

enum DiagnosticLogFilter {
  all('全部事件'),
  problems('仅异常与告警'),
  aiShield('AI 护航'),
  tunAndPrivilege('TUN 与特权'),
  smartProxy('智能容灾');

  final String label;
  const DiagnosticLogFilter(this.label);
}

class ServiceStatusSnapshot {
  final DateTime generatedAt;
  final String appVersion;
  final String osSummary;
  final String hostArch;
  final String cpuBrand;
  final CoreStatus coreStatus;
  final bool isStart;
  final bool realTunEnable;
  final bool configTunEnable;
  final String tunStack;
  final String tunDnsMode;
  final bool systemProxy;
  final String routingMode;
  final int mixedPort;
  final String activeCorePath;
  final bool isPrivilegedActive;
  final String? lastPrivilegedError;
  final String bundledAppArchs;
  final String bundledCoreArchs;
  final String helperStatusSummary;
  final String utunInterfaces;
  final String dynamicDnsSummary;
  final String? startupFailureDetail;
  final bool tunBypassIntranet;
  final bool strictRoute;
  final String? externalTunConflict;
  final String aiShieldSummaryLine;
  final HostProxyRadarReport? radarReport;

  const ServiceStatusSnapshot({
    required this.generatedAt,
    required this.appVersion,
    required this.osSummary,
    required this.hostArch,
    required this.cpuBrand,
    required this.coreStatus,
    required this.isStart,
    required this.realTunEnable,
    required this.configTunEnable,
    required this.tunStack,
    required this.tunDnsMode,
    required this.systemProxy,
    required this.routingMode,
    required this.mixedPort,
    required this.activeCorePath,
    required this.isPrivilegedActive,
    required this.lastPrivilegedError,
    required this.bundledAppArchs,
    required this.bundledCoreArchs,
    required this.helperStatusSummary,
    required this.utunInterfaces,
    required this.dynamicDnsSummary,
    required this.startupFailureDetail,
    this.tunBypassIntranet = true,
    this.strictRoute = true,
    this.externalTunConflict,
    this.aiShieldSummaryLine = '',
    this.radarReport,
  });

  String buildDiagnosticReport(List<ServiceLogEntry> entries) {
    final buf = StringBuffer();
    buf.writeln('==========================================================');
    buf.writeln('Mclash 服务运行状态与问题诊断日志 (已自动脱敏)');
    buf.writeln('==========================================================');
    buf.writeln('导出时间: ${generatedAt.toIso8601String()}');
    buf.writeln('软件版本: $appVersion');
    buf.writeln('系统环境: $osSummary');
    buf.writeln('主机架构: $hostArch');
    if (cpuBrand.isNotEmpty) {
      buf.writeln('处理器型: $cpuBrand');
    }
    buf.writeln('');
    buf.writeln('--- [1] 内核与特权守护状态 ---');
    buf.writeln('内核连接状态: ${coreStatus.name}');
    buf.writeln('代理总开关  : ${isStart ? "开启" : "关闭"}');
    buf.writeln(
      '当前内核路径: ${activeCorePath.isEmpty ? "(未运行)" : ServiceLogBuffer.redactSensitiveText(activeCorePath)}',
    );
    final privLabel = Platform.isWindows ? 'SYSTEM/TUN就绪' : 'root/TUN就绪';
    final tunAdapterTitle = Platform.isWindows ? '活跃TUN网卡 ' : '活跃utun网卡';
    buf.writeln('特权Helper态: ${isPrivilegedActive ? "已激活 ($privLabel)" : "标准普通权限"}');
    if (bundledAppArchs.isNotEmpty) {
      buf.writeln('主程序架构  : $bundledAppArchs');
    }
    if (bundledCoreArchs.isNotEmpty) {
      buf.writeln('包内内核架构: $bundledCoreArchs');
    }
    if (helperStatusSummary.isNotEmpty) {
      buf.writeln(
        'Helper核验  : ${ServiceLogBuffer.redactSensitiveText(helperStatusSummary)}',
      );
    }
    if (lastPrivilegedError != null && lastPrivilegedError!.isNotEmpty) {
      buf.writeln(
        '最近提权异常: ${ServiceLogBuffer.redactSensitiveText(lastPrivilegedError!)}',
      );
    }
    if (startupFailureDetail != null && startupFailureDetail!.isNotEmpty) {
      buf.writeln(
        '最近启动报错: ${ServiceLogBuffer.redactSensitiveText(startupFailureDetail!)}',
      );
    }
    buf.writeln('');
    buf.writeln('--- [2] 深度代理 (TUN) 与网络接管快照 ---');
    buf.writeln('TUN 实际生效: $realTunEnable (配置期望: $configTunEnable)');
    buf.writeln(
      'TUN 协议栈  : $tunStack | DNS模式: $tunDnsMode | 严格防漏(strict-route): $strictRoute',
    );
    buf.writeln('内网/VPN绕过: ${tunBypassIntranet ? "已开启 (保护内网与异地组网)" : "关闭"}');
    buf.writeln('系统代理开关: $systemProxy | 分流模式: $routingMode | 混合端口: $mixedPort');
    if (utunInterfaces.isNotEmpty) {
      buf.writeln(
        '$tunAdapterTitle: ${ServiceLogBuffer.redactSensitiveText(utunInterfaces)}',
      );
    }
    if (externalTunConflict != null && externalTunConflict!.isNotEmpty) {
      buf.writeln(
        '外部TUN冲突 : ${ServiceLogBuffer.redactSensitiveText(externalTunConflict!)}',
      );
    }
    if (dynamicDnsSummary.isNotEmpty) {
      buf.writeln('动态DNS注册 : $dynamicDnsSummary');
    }
    if (aiShieldSummaryLine.isNotEmpty) {
      buf.writeln('');
      buf.writeln('--- [3] AI 护航与独立家宽链路快照 ---');
      buf.writeln(ServiceLogBuffer.redactSensitiveText(aiShieldSummaryLine));
    }
    if (radarReport != null) {
      buf.writeln('');
      buf.writeln('--- [4] 本机代理环境与端口冲突雷达快照 ---');
      buf.writeln(
        ServiceLogBuffer.redactSensitiveText(
          radarReport!.formatForDiagnosticLog(),
        ),
      );
    }
    buf.writeln('');
    buf.writeln('--- [5] 服务与内核事件时间线 (共 ${entries.length} 条) ---');
    if (entries.isEmpty) {
      buf.writeln('(暂无日志记录)');
    } else {
      for (final entry in entries) {
        buf.writeln(entry.formatLine(redact: true));
      }
    }
    buf.writeln('==========================================================');
    return buf.toString();
  }
}

class ServiceDiagnostics {
  static Future<String> _runShortCmd(
    String exe,
    List<String> args,
  ) async {
    try {
      final res = await Process.run(exe, args).timeout(
        const Duration(seconds: 2),
      );
      if (res.exitCode == 0) {
        return res.stdout.toString().trim();
      }
      final err = res.stderr.toString().trim();
      return err.isEmpty ? 'exit=${res.exitCode}' : 'exit=${res.exitCode} ($err)';
    } catch (e) {
      return 'err=$e';
    }
  }

  static String _formatAiSummary(AiShieldLiveSummary ai, AiShieldConfig cfg) {
    if (!ai.enabled) {
      return '状态: 未开启 | 已存独立代理数: ${cfg.customProxies.length}';
    }
    final customInfo = ai.activeCustomProxy != null
        ? '独立代理(${ai.activeCustomProxy!.protocol}, 前置梯子中转=${ai.activeCustomProxy!.relayViaDailyProxy})'
        : '订阅节点';
    return '状态: ${ai.status.name} | 专口: 127.0.0.1:${ai.dedicatedPort} | '
        '模式: $customInfo | 地区: ${ai.exitCountry ?? "未知"} | '
        '跳板断联: ${ai.relayChainDead} | 已存独立代理数: ${cfg.customProxies.length}';
  }

  static Future<ServiceStatusSnapshot> collectSnapshot(
    WidgetRef ref, {
    HostProxyEnvironmentScanner? radarScanner,
  }) async {
    final homeProps = ref.read(beginnerHomeProvider);
    final aiSummary = ref.read(aiShieldLiveSummaryProvider);
    final aiRuntime = ref.read(aiShieldRuntimeProvider);
    final mixedOverride = ref.read(transientMixedPortOverrideProvider);
    final patchCfg = ref.read(patchClashConfigProvider);
    final netProps = ref.read(networkSettingProvider);
    final isStart = ref.read(isStartProvider);
    final realTun = ref.read(realTunEnableProvider);
    final scanner = radarScanner ?? HostProxyEnvironmentScanner();
    final radarReport = await scanner.scan(
      mclashRunning: isStart,
      mclashSystemProxyExpected: netProps.systemProxy && !realTun,
      mclashTunActive: realTun,
      aiShieldEnabled: aiSummary.enabled,
      configuredMixedPort: patchCfg.mixedPort,
      effectiveMixedPort: mixedOverride ?? patchCfg.mixedPort,
      configuredAiPort: homeProps.aiShield.dedicatedPort,
      activeAiPort: aiRuntime.activeDedicatedPort,
    );
    return _collectWithState(
      coreStatus: ref.read(coreStatusProvider),
      isStart: isStart,
      realTun: realTun,
      patchConfig: patchCfg,
      mixedPortOverride: mixedOverride,
      netProps: netProps,
      startupFailure: ref.read(coreStartupFailureProvider),
      tunBypassIntranet: homeProps.tunBypassIntranet,
      aiShieldSummaryLine: _formatAiSummary(aiSummary, homeProps.aiShield),
      radarReport: radarReport,
    );
  }

  static Future<ServiceStatusSnapshot> collectSnapshotFromGlobal() async {
    final c = globalState.container;
    final homeProps = c.read(beginnerHomeProvider);
    final aiSummary = c.read(aiShieldLiveSummaryProvider);
    final aiRuntime = c.read(aiShieldRuntimeProvider);
    final mixedOverride = c.read(transientMixedPortOverrideProvider);
    final patchCfg = c.read(patchClashConfigProvider);
    final netProps = c.read(networkSettingProvider);
    final isStart = c.read(isStartProvider);
    final realTun = c.read(realTunEnableProvider);
    final radarReport = await HostProxyEnvironmentScanner().scan(
      mclashRunning: isStart,
      mclashSystemProxyExpected: netProps.systemProxy && !realTun,
      mclashTunActive: realTun,
      aiShieldEnabled: aiSummary.enabled,
      configuredMixedPort: patchCfg.mixedPort,
      effectiveMixedPort: mixedOverride ?? patchCfg.mixedPort,
      configuredAiPort: homeProps.aiShield.dedicatedPort,
      activeAiPort: aiRuntime.activeDedicatedPort,
    );
    return _collectWithState(
      coreStatus: c.read(coreStatusProvider),
      isStart: isStart,
      realTun: realTun,
      patchConfig: patchCfg,
      mixedPortOverride: mixedOverride,
      netProps: netProps,
      startupFailure: c.read(coreStartupFailureProvider),
      tunBypassIntranet: homeProps.tunBypassIntranet,
      aiShieldSummaryLine: _formatAiSummary(aiSummary, homeProps.aiShield),
      radarReport: radarReport,
    );
  }

  static Future<ServiceStatusSnapshot> _collectWithState({
    required CoreStatus coreStatus,
    required bool isStart,
    required bool realTun,
    required PatchClashConfig patchConfig,
    int? mixedPortOverride,
    required NetworkProps netProps,
    required CoreStartupFailure? startupFailure,
    required bool tunBypassIntranet,
    required String aiShieldSummaryLine,
    HostProxyRadarReport? radarReport,
  }) async {
    final now = DateTime.now();
    String appVersion = 'unknown';
    try {
      final pkg = globalState.packageInfo;
      appVersion = '${pkg.version}+${pkg.buildNumber}';
    } catch (_) {}

    final osSummary =
        '${Platform.operatingSystem} (${Platform.operatingSystemVersion})';
    String hostArch = '';
    String cpuBrand = '';
    String bundledAppArchs = '';
    String bundledCoreArchs = '';
    String helperStatusSummary = '';
    String utunInterfaces = '';
    String dynamicDnsSummary = '';
    final inFlutterTest = Platform.environment.containsKey('FLUTTER_TEST');

    if (Platform.isWindows && !inFlutterTest) {
      final pa =
          (Platform.environment['PROCESSOR_ARCHITEW6432'] ??
                  Platform.environment['PROCESSOR_ARCHITECTURE'] ??
                  'AMD64')
              .trim();
      final procArch =
          (Platform.environment['PROCESSOR_ARCHITECTURE'] ?? 'AMD64').trim();
      hostArch = pa.toUpperCase() == 'ARM64' ? 'arm64' : 'x86_64';
      final binArch = procArch.toUpperCase() == 'ARM64' ? 'arm64' : 'x86_64';
      cpuBrand = (Platform.environment['PROCESSOR_IDENTIFIER'] ?? '').trim();
      bundledAppArchs = binArch;
      bundledCoreArchs = binArch;
      final svcStateCode = windows?.queryServiceCurrentState(appHelperService);
      final pingOk = svcStateCode == 4 ? await request.pingHelper() : false;
      if (svcStateCode == null) {
        helperStatusSummary = '未安装 ($appHelperService 尚未注册，首次开启深度代理时按需安装)';
      } else {
        final stateLabel = switch (svcStateCode) {
          1 => 'STOPPED(1)',
          2 => 'START_PENDING(2)',
          3 => 'STOP_PENDING(3)',
          4 => 'RUNNING(4)',
          _ => 'STATE($svcStateCode)',
        };
        helperStatusSummary =
            '$appHelperService ($stateLabel, port=$helperPort, tokenMatch=$pingOk)';
      }
      final activeAdapters = <String>[];
      try {
        final interfaces = await NetworkInterface.list(
          includeLoopback: false,
          includeLinkLocal: true,
        );
        for (final nic in interfaces) {
          final lower = nic.name.toLowerCase();
          if (lower.contains('mclash') ||
              lower.contains('wintun') ||
              lower.contains('meta') ||
              lower.contains('tun')) {
            activeAdapters.add(nic.name);
          }
        }
      } catch (_) {}
      utunInterfaces = activeAdapters.isEmpty ? '无' : activeAdapters.join(', ');
      dynamicDnsSummary = realTun ? 'Wintun 虚拟网卡隧道解析活跃 (WFP 防漏启用)' : '默认系统解析器';
    } else if (!Platform.isAndroid && !inFlutterTest) {
      hostArch = await _runShortCmd('/usr/bin/uname', ['-m']);
    }
    if (Platform.isMacOS && !inFlutterTest) {
      cpuBrand = await _runShortCmd('/usr/sbin/sysctl', [
        '-n',
        'machdep.cpu.brand_string',
      ]);
      bundledAppArchs = await _runShortCmd('/usr/bin/lipo', [
        '-archs',
        Platform.resolvedExecutable,
      ]);
      final bundledCore = appPath.corePath;
      bundledCoreArchs = await _runShortCmd('/usr/bin/lipo', [
        '-archs',
        bundledCore,
      ]);

      const helperPath = MacosCoreHelper.installedPath;
      final helperType = await FileSystemEntity.type(
        helperPath,
        followLinks: false,
      );
      if (helperType == FileSystemEntityType.notFound) {
        helperStatusSummary = '未安装 ($helperPath 不存在，首次开启深度代理时安装)';
      } else {
        final statInfo = await _runShortCmd('/usr/bin/stat', [
          '-f',
          '%Su:%Sg mode=%Mp%Lp size=%z',
          helperPath,
        ]);
        final helperArchs = await _runShortCmd('/usr/bin/lipo', [
          '-archs',
          helperPath,
        ]);
        final cmpRes = await Process.run('/usr/bin/cmp', [
          '-s',
          bundledCore,
          helperPath,
        ]);
        final isReady = await MacosCoreHelper(bundledPath: bundledCore).isReady();
        helperStatusSummary =
            'exists ($statInfo, arch=$helperArchs, matchBundled=${cmpRes.exitCode == 0}, ready=$isReady)';
      }

      final ifaces = await _runShortCmd('/sbin/ifconfig', ['-l']);
      final utuns = ifaces
          .split(RegExp(r'\s+'))
          .where((s) => s.startsWith('utun'))
          .toList();
      utunInterfaces = utuns.isEmpty ? '无' : utuns.join(', ');

      try {
        final scutilRes = await Process.run('/usr/sbin/scutil', ['--dns'])
            .timeout(const Duration(seconds: 2));
        if (scutilRes.exitCode == 0) {
          final text = scutilRes.stdout.toString();
          final hasSingTun =
              text.contains('198.18.') ||
              text.contains('172.19.') ||
              text.contains('utun');
          dynamicDnsSummary = hasSingTun ? '检测到隧道解析器活跃' : '默认系统解析器';
        }
      } catch (_) {}
    }

    final externalTunConflict =
        await AiShieldConflictDetector.detectExternalTunConflict(
          mclashTunActive: realTun,
        );
    String activeCorePath = '';
    bool isPrivilegedActive = false;
    String? lastPrivilegedError;
    if (!inFlutterTest) {
      try {
        final core = coreController;
        activeCorePath = core.activeCoreExecutablePath ?? '';
        isPrivilegedActive = core.isPrivilegedHelperActive;
        lastPrivilegedError = core.lastPrivilegedStartError;
      } catch (_) {}
    }

    return ServiceStatusSnapshot(
      generatedAt: now,
      appVersion: appVersion,
      osSummary: osSummary,
      hostArch: hostArch,
      cpuBrand: cpuBrand,
      coreStatus: coreStatus,
      isStart: isStart,
      realTunEnable: realTun,
      configTunEnable: patchConfig.tun.enable,
      tunStack: patchConfig.tun.stack.name,
      tunDnsMode: Platform.isMacOS
          ? (netProps.autoSetSystemDns ? 'native (SCDynamicStore)' : 'disabled')
          : Platform.isWindows
          ? 'system + WFP strict-route'
          : 'tun hijack + strict-route',
      systemProxy: netProps.systemProxy,
      routingMode: patchConfig.mode.name,
      mixedPort: mixedPortOverride ?? patchConfig.mixedPort,
      activeCorePath: activeCorePath,
      isPrivilegedActive: isPrivilegedActive,
      lastPrivilegedError: lastPrivilegedError,
      bundledAppArchs: bundledAppArchs,
      bundledCoreArchs: bundledCoreArchs,
      helperStatusSummary: helperStatusSummary,
      utunInterfaces: utunInterfaces,
      dynamicDnsSummary: dynamicDnsSummary,
      startupFailureDetail: startupFailure?.rawError,
      tunBypassIntranet: tunBypassIntranet,
      strictRoute: patchConfig.tun.strictRoute,
      externalTunConflict:
          externalTunConflict ?? radarReport?.externalTunAdapter,
      aiShieldSummaryLine: aiShieldSummaryLine,
      radarReport: radarReport,
    );
  }

  static String buildSuggestedFileName(ServiceStatusSnapshot snapshot) {
    String two(int n) => n.toString().padLeft(2, '0');
    final dt = snapshot.generatedAt;
    final ts =
        '${dt.year}${two(dt.month)}${two(dt.day)}-${two(dt.hour)}${two(dt.minute)}${two(dt.second)}';
    final arch = snapshot.hostArch.isEmpty ? Platform.operatingSystem : snapshot.hostArch;
    final cleanVer = snapshot.appVersion.replaceAll(RegExp(r'[^0-9A-Za-z._+-]'), '');
    return 'mclash-diag-$cleanVer-$arch-$ts.log';
  }

  static Future<String?> exportDiagnosticFile() async {
    final snapshot = await collectSnapshotFromGlobal();
    final report = snapshot.buildDiagnosticReport(serviceLogBuffer.entries);
    final fileName = buildSuggestedFileName(snapshot);
    final bytes = Uint8List.fromList(utf8.encode(report));
    final savedPath = await picker.saveFile(fileName, bytes);
    if (savedPath != null && savedPath.isNotEmpty) {
      commonPrint.log('已导出诊断日志: $savedPath');
      globalState.showNotifier('诊断日志已导出：$savedPath');
    }
    return savedPath;
  }

  static Future<void> copyDiagnosticReport() async {
    final snapshot = await collectSnapshotFromGlobal();
    final report = snapshot.buildDiagnosticReport(serviceLogBuffer.entries);
    await Clipboard.setData(ClipboardData(text: report));
    globalState.showNotifier('完整诊断报告已复制，可直接粘贴发送给技术支持');
  }
}

Future<void> showServiceDiagnosticsSheet(
  BuildContext context, {
  int initialTab = 0,
}) async {
  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withValues(alpha: 0.72),
    isScrollControlled: true,
    builder: (sheetCtx) => _ServiceDiagnosticsModalShell(
      initialTab: initialTab,
    ),
  );
}

class _ServiceDiagnosticsModalShell extends StatelessWidget {
  final int initialTab;

  const _ServiceDiagnosticsModalShell({required this.initialTab});

  @override
  Widget build(BuildContext context) {
    final theme = MorewaterTheme.of(context);
    final viewInsets = MediaQuery.viewInsetsOf(context);
    final screenH = MediaQuery.sizeOf(context).height;
    final compactHeight = screenH < 660;

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          16,
          compactHeight ? 8 : 18,
          16,
          (compactHeight ? 8 : 16) + viewInsets.bottom,
        ),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 780, maxHeight: 656),
            child: Container(
              decoration: BoxDecoration(
                gradient: theme.isDark
                    ? const LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Color(0xFF0B202B),
                          Color(0xFF06141C),
                          Color(0xFF040C12),
                        ],
                        stops: [0.0, 0.56, 1.0],
                      )
                    : null,
                color: theme.isDark ? null : theme.backgroundAlt,
                borderRadius: BorderRadius.circular(24),
                border: Border.all(
                  color: theme.glow.withValues(alpha: 0.28),
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(
                      alpha: theme.isDark ? 0.74 : 0.16,
                    ),
                    blurRadius: 48,
                    offset: const Offset(0, 18),
                  ),
                ],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(23),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: EdgeInsets.fromLTRB(
                        20,
                        compactHeight ? 14 : 18,
                        16,
                        12,
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 34,
                            height: 34,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: theme.glow.withValues(alpha: 0.10),
                              border: Border.all(
                                color: theme.glow.withValues(alpha: 0.30),
                              ),
                            ),
                            child: MorewaterShieldGlyph(
                              size: 18,
                              color: theme.glow,
                              active: true,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  '代理连接诊断 · 端口冲突检测',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: theme.ink,
                                    fontSize: 16,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: -0.2,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  '本地到出口全链路状态检测 · 本机其他代理软件与端口冲突一键避让',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: theme.muted,
                                    fontSize: 11.5,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 12),
                          _MorewaterCloseOrb(
                            onTap: () => Navigator.of(context).pop(),
                          ),
                        ],
                      ),
                    ),
                    Divider(
                      height: 1,
                      thickness: 1,
                      color: theme.line.withValues(alpha: 0.55),
                    ),
                    Expanded(
                      child: ServiceDiagnosticsBody(
                        initialTab: initialTab,
                        embeddedInModal: true,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _MorewaterCloseOrb extends StatefulWidget {
  final VoidCallback onTap;

  const _MorewaterCloseOrb({required this.onTap});

  @override
  State<_MorewaterCloseOrb> createState() => _MorewaterCloseOrbState();
}

class _MorewaterCloseOrbState extends State<_MorewaterCloseOrb> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final theme = MorewaterTheme.of(context);
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          width: 30,
          height: 30,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: _hovered
                ? (theme.isDark ? const Color(0xFF0E2936) : theme.panelActive)
                : (theme.isDark ? const Color(0xFF06131B) : theme.panelDeep),
            border: Border.all(
              color: _hovered ? theme.glow.withValues(alpha: 0.42) : theme.line,
            ),
          ),
          child: Icon(
            Icons.close_rounded,
            size: 16,
            color: _hovered ? theme.ink : theme.soft,
          ),
        ),
      ),
    );
  }
}

class ServiceDiagnosticsBody extends ConsumerStatefulWidget {
  final int initialTab;
  final HostProxyEnvironmentScanner? radarScannerOverride;
  final bool embeddedInModal;

  const ServiceDiagnosticsBody({
    super.key,
    this.initialTab = 0,
    this.radarScannerOverride,
    this.embeddedInModal = false,
  });

  @override
  ConsumerState<ServiceDiagnosticsBody> createState() =>
      _ServiceDiagnosticsBodyState();
}

class _ServiceDiagnosticsBodyState
    extends ConsumerState<ServiceDiagnosticsBody> {
  late int _activePane = widget.initialTab;
  DiagnosticLogFilter _filter = DiagnosticLogFilter.all;
  ServiceStatusSnapshot? _snapshot;
  bool _loadingSnapshot = true;
  bool _exporting = false;
  final List<GlobalKey> _hopKeys = List.generate(5, (_) => GlobalKey());

  @override
  void initState() {
    super.initState();
    serviceLogBuffer.addListener(_onLogsChanged);
    _refreshSnapshot();
  }

  @override
  void dispose() {
    serviceLogBuffer.removeListener(_onLogsChanged);
    super.dispose();
  }

  void _onLogsChanged() {
    if (mounted) {
      setState(() {});
    }
  }

  Future<void> _refreshSnapshot() async {
    setState(() {
      _loadingSnapshot = true;
    });
    final snap = await ServiceDiagnostics.collectSnapshot(
      ref,
      radarScanner: widget.radarScannerOverride,
    );
    if (!mounted) return;
    setState(() {
      _snapshot = snap;
      _loadingSnapshot = false;
    });
  }

  List<ServiceLogEntry> _filteredEntries() {
    final all = serviceLogBuffer.entries.reversed.toList();
    return switch (_filter) {
      DiagnosticLogFilter.all => all,
      DiagnosticLogFilter.problems => all.where((e) => e.isProblem).toList(),
      DiagnosticLogFilter.aiShield => all
          .where((e) => e.source == ServiceLogSource.aiShield)
          .toList(),
      DiagnosticLogFilter.tunAndPrivilege => all
          .where(
            (e) =>
                e.source == ServiceLogSource.tun ||
                e.source == ServiceLogSource.privilege ||
                e.source == ServiceLogSource.ipc,
          )
          .toList(),
      DiagnosticLogFilter.smartProxy => all
          .where((e) => e.source == ServiceLogSource.smartProxy)
          .toList(),
    };
  }

  void _scrollToHop(int index, {required bool hasPortConflict}) {
    if (index == 1 && hasPortConflict) {
      setState(() => _activePane = 1);
      return;
    }
    final ctx = _hopKeys[index].currentContext;
    if (ctx != null) {
      Scrollable.ensureVisible(
        ctx,
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOutCubic,
      );
    }
  }

  Future<void> _autoResolveAllRadarConflicts({
    required HostProxyRadarReport radar,
    required bool isStart,
  }) async {
    bool touchedCore = false;
    if (radar.mainPortConflict != null) {
      final newPort = radar.suggestedFreeMixedPort;
      ref.read(transientMixedPortOverrideProvider.notifier).setOverride(null);
      ref
          .read(patchClashConfigProvider.notifier)
          .update((s) => s.copyWith(mixedPort: newPort));
      touchedCore = true;
    }
    if (radar.aiPortConflict != null) {
      final newAiPort = radar.suggestedFreeAiPort;
      ref.read(transientAiPortOverrideProvider.notifier).setOverride(null);
      ref
          .read(beginnerHomeProvider.notifier)
          .update(
            (s) => s.copyWith(
              aiShield: s.aiShield.copyWith(dedicatedPort: newAiPort),
            ),
          );
      ref.read(aiShieldRuntimeProvider.notifier).recordConflict(null);
      touchedCore = true;
    }
    if (radar.systemProxy.pointsToDeadLocalPort) {
      await proxy?.stopProxy();
      ref
          .read(networkSettingProvider.notifier)
          .update((s) => s.copyWith(systemProxy: false));
    }
    if (touchedCore && isStart) {
      await ref
          .read(setupActionProvider.notifier)
          .applyProfile(force: true, silence: true);
    }
    globalState.showNotifier('已自动避让冲突端口并修复代理环境');
    await _refreshSnapshot();
  }

  @override
  Widget build(BuildContext context) {
    final theme = MorewaterTheme.of(context);
    final coreStatus = ref.watch(coreStatusProvider);
    final realTun = ref.watch(realTunEnableProvider);
    final isStart = ref.watch(isStartProvider);
    final netProps = ref.watch(networkSettingProvider);
    final patchCfg = ref.watch(patchClashConfigProvider);
    final homeProps = ref.watch(beginnerHomeProvider);
    final currentProfile = ref.watch(currentProfileProvider);
    final aiSummary = ref.watch(aiShieldLiveSummaryProvider);
    final aiRuntime = ref.watch(aiShieldRuntimeProvider);
    final entries = _filteredEntries();
    final snap = _snapshot;

    final radar = snap?.radarReport;
    final radarIssueCount = radar?.actionableIssueCount ?? 0;

    final hop1 = _buildHop1Data(
      context: context,
      coreStatus: coreStatus,
      currentProfile: currentProfile,
      customProxyCount: homeProps.aiShield.customProxies.length,
      snap: snap,
    );
    final hop2 = _buildHop2Data(
      context: context,
      isStart: isStart,
      realTun: realTun,
      netProps: netProps,
      patchCfg: patchCfg,
      currentProfile: currentProfile,
      snap: snap,
    );
    final hop3 = _buildHop3Data(
      isStart: isStart,
      realTun: realTun,
      tunBypassIntranet: homeProps.tunBypassIntranet,
    );
    final hop4 = _buildHop4Data(
      context: context,
      aiSummary: aiSummary,
      aiRuntime: aiRuntime,
    );
    final hop5 = _buildHop5Data(
      context: context,
      aiSummary: aiSummary,
    );

    final buoyStates = <_HopState>[
      hop1.state,
      radarIssueCount > 0 && hop2.state == _HopState.ok
          ? _HopState.warn
          : hop2.state,
      hop3.state,
      hop4.state,
      hop5.state,
    ];

    final topToolbar = Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          _MorewaterSegmentedTabs(
            activeIndex: _activePane,
            labels: [
              '代理链路',
              radarIssueCount > 0 ? '端口检测 ($radarIssueCount项冲突)' : '端口检测',
              serviceLogBuffer.problemCount > 0
                  ? '事件日志 (${serviceLogBuffer.problemCount})'
                  : '事件日志',
            ],
            warnIndices: {
              if (radarIssueCount > 0) 1,
              if (serviceLogBuffer.problemCount > 0) 2,
            },
            onChanged: (next) => setState(() => _activePane = next),
          ),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              MorewaterStateCapsule(
                key: const ValueKey('diag-rescan-radar-btn'),
                label: _loadingSnapshot ? '正在检测…' : '重新检测',
                tone: _loadingSnapshot
                    ? MorewaterCapsuleTone.active
                    : MorewaterCapsuleTone.idle,
                busy: _loadingSnapshot,
                showIndicator: true,
                onTap: _loadingSnapshot ? null : _refreshSnapshot,
              ),
              MorewaterMicroPill(
                key: const ValueKey('diag-copy-report-btn'),
                label: '复制报告',
                onTap: () async {
                  await ServiceDiagnostics.copyDiagnosticReport();
                },
              ),
              MorewaterMicroPill(
                key: const ValueKey('diag-export-file-btn'),
                label: _exporting ? '导出中…' : '导出 .log',
                onTap: _exporting
                    ? null
                    : () async {
                        setState(() => _exporting = true);
                        try {
                          await ServiceDiagnostics.exportDiagnosticFile();
                        } finally {
                          if (mounted) setState(() => _exporting = false);
                        }
                      },
              ),
            ],
          ),
        ],
      ),
    );

    Widget wrapSurface(Widget child) {
      if (widget.embeddedInModal) return child;
      return MorewaterSurface(child: child);
    }

    if (_activePane == 0) {
      final hops = [hop1, hop2, hop3, hop4, hop5];
      return wrapSurface(
        ListView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
          children: [
            topToolbar,
            _HydroSonarWaterStage(
              states: buoyStates,
              onSelectBuoy: (idx) => _scrollToHop(
                idx,
                hasPortConflict:
                    (radar?.mainPortConflict != null ||
                    radar?.aiPortConflict != null),
              ),
            ),
            const SizedBox(height: 10),
            if (radar != null &&
                (radar.actionableIssueCount > 0 ||
                    radar.detectedClients.isNotEmpty ||
                    radar.externalActivePorts.isNotEmpty)) ...[
              _buildRadarQuickBanner(
                theme: theme,
                radar: radar,
                isStart: isStart,
              ),
              const SizedBox(height: 10),
            ],
            _MorewaterLedgerPanel(
              children: [
                for (int i = 0; i < hops.length; i++) ...[
                  if (i > 0)
                    Divider(
                      height: 1,
                      thickness: 1,
                      color: theme.line.withValues(alpha: 0.55),
                    ),
                  KeyedSubtree(
                    key: _hopKeys[i],
                    child: _MorewaterLedgerRow(data: hops[i]),
                  ),
                ],
              ],
            ),
          ],
        ),
      );
    }

    if (_activePane == 1) {
      final radarRows = _buildHostProxyRadarRows(
        theme: theme,
        radar: radar,
        isStart: isStart,
        netProps: netProps,
      );
      return wrapSurface(
        ListView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
          children: [
            topToolbar,
            if (radar == null)
              Padding(
                padding: const EdgeInsets.all(28),
                child: Center(
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: theme.glow,
                  ),
                ),
              )
            else
              _MorewaterLedgerPanel(
                children: [
                  for (int i = 0; i < radarRows.length; i++) ...[
                    if (i > 0)
                      Divider(
                        height: 1,
                        thickness: 1,
                        color: theme.line.withValues(alpha: 0.55),
                      ),
                    _MorewaterLedgerRow(data: radarRows[i]),
                  ],
                ],
              ),
          ],
        ),
      );
    }

    return wrapSurface(
      LayoutBuilder(
        builder: (context, constraints) {
          final compactHeight = constraints.maxHeight < 520;
          final filterHeader = Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              topToolbar,
              Wrap(
                spacing: 8,
                runSpacing: 6,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final f in DiagnosticLogFilter.values)
                        MorewaterStateCapsule(
                          label: f == DiagnosticLogFilter.problems
                              ? '${f.label} (${serviceLogBuffer.problemCount})'
                              : f.label,
                          tone: _filter == f
                              ? MorewaterCapsuleTone.active
                              : (f == DiagnosticLogFilter.problems &&
                                        serviceLogBuffer.problemCount > 0
                                    ? MorewaterCapsuleTone.warn
                                    : MorewaterCapsuleTone.idle),
                          showIndicator: _filter == f,
                          onTap: () => setState(() => _filter = f),
                        ),
                    ],
                  ),
                  if (serviceLogBuffer.length > 0)
                    MorewaterMicroPill(
                      label: '清空记录',
                      onTap: () {
                        serviceLogBuffer.clear();
                        setState(() {});
                      },
                    ),
                ],
              ),
              const SizedBox(height: 10),
            ],
          );

          Widget buildLogBox({required bool shrinkWrap}) {
            final sand = theme.isDark ? const Color(0xFFE6CFA0) : theme.sand;
            return Container(
              constraints: shrinkWrap
                  ? const BoxConstraints(minHeight: 160)
                  : null,
              decoration: BoxDecoration(
                color: theme.isDark
                    ? const Color(0xFF050F16).withValues(alpha: 0.88)
                    : theme.panelDeep,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: theme.line),
              ),
              child: entries.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.all(24),
                      child: Center(
                        child: Text(
                          _filter == DiagnosticLogFilter.problems
                              ? '当前没有错误或告警记录，代理链路运行正常'
                              : '当前筛选下暂无事件日志',
                          style: TextStyle(
                            color: theme.muted,
                            fontSize: 12.5,
                          ),
                        ),
                      ),
                    )
                  : ListView.separated(
                      shrinkWrap: shrinkWrap,
                      physics: shrinkWrap
                          ? const NeverScrollableScrollPhysics()
                          : null,
                      padding: const EdgeInsets.all(12),
                      itemCount: entries.length,
                      separatorBuilder: (_, _) => Divider(
                        height: 12,
                        color: theme.line.withValues(alpha: 0.45),
                      ),
                      itemBuilder: (context, index) {
                        final entry = entries[index];
                        final color = switch (entry.level) {
                          LogLevel.error => const Color(0xFFFF8E80),
                          LogLevel.warning => sand,
                          _ => theme.soft,
                        };
                        final humanTip = entry.plainDiagnosis;
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (humanTip != null)
                              Container(
                                margin: const EdgeInsets.only(bottom: 5),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 9,
                                  vertical: 5,
                                ),
                                decoration: BoxDecoration(
                                  color: color.withValues(alpha: 0.11),
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(
                                    color: color.withValues(alpha: 0.28),
                                  ),
                                ),
                                child: Text(
                                  humanTip,
                                  style: TextStyle(
                                    color: theme.ink,
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w600,
                                    height: 1.38,
                                  ),
                                ),
                              ),
                            SelectableText(
                              entry.formatLine(redact: true),
                              style: TextStyle(
                                color: color,
                                fontSize: 11.5,
                                fontFeatures: const [
                                  ui.FontFeature.tabularFigures(),
                                ],
                                height: 1.42,
                              ),
                            ),
                          ],
                        );
                      },
                    ),
            );
          }

          if (compactHeight) {
            return ListView(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 18),
              children: [filterHeader, buildLogBox(shrinkWrap: true)],
            );
          }
          return Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                filterHeader,
                Expanded(child: buildLogBox(shrinkWrap: false)),
              ],
            ),
          );
        },
      ),
    );
  }

  _LedgerRowData _buildHop1Data({
    required BuildContext context,
    required CoreStatus coreStatus,
    required Profile? currentProfile,
    required int customProxyCount,
    required ServiceStatusSnapshot? snap,
  }) {
    final coreOk = coreStatus == CoreStatus.connected;
    final hasAnyLine = currentProfile != null || customProxyCount > 0;
    final severity = !coreOk
        ? _HopState.bad
        : (hasAnyLine ? _HopState.ok : _HopState.warn);
    bool privActive = false;
    if (!Platform.environment.containsKey('FLUTTER_TEST')) {
      try {
        privActive = coreController.isPrivilegedHelperActive;
      } catch (_) {}
    }
    final String statusBadge = !coreOk
        ? '内核未连接'
        : (hasAnyLine
              ? (privActive ? '运行正常 · 特权就绪' : '运行正常 · 标准内核')
              : '待导入线路');
    final String summary = !coreOk
        ? (snap?.startupFailureDetail?.isNotEmpty == true
              ? '代理内核未成功启动：${ServiceLogBuffer.redactSensitiveText(snap!.startupFailureDetail!)}'
              : '代理内核当前处于断开或重连状态，点击右侧或下方「一键重启内核」即可恢复。')
        : (hasAnyLine
              ? '当前订阅：${currentProfile?.label ?? "未选订阅"} · 已保存独立家宽/代理 $customProxyCount 条'
              : '尚未添加机场订阅或独立家宽 IP。您可以导入机场订阅，或直接粘贴单条家宽 IP 开启 AI 护航。');

    return _LedgerRowData(
      stepLabel: '1 · 代理内核与订阅线路',
      badge: statusBadge,
      state: severity,
      summary: summary,
      actions: [
        if (!coreOk)
          MorewaterPrimaryCta(
            label: '一键重启内核',
            icon: Icons.refresh_rounded,
            height: 34,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            onTap: () {
              ref.read(coreActionProvider.notifier).restartCore();
              unawaited(_refreshSnapshot());
            },
          ),
        if (!hasAnyLine) ...[
          MorewaterPrimaryCta(
            label: '去导入机场订阅',
            height: 34,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            onTap: () {
              Navigator.of(context).pop();
              ref.read(currentPageLabelProvider.notifier).toProfiles();
            },
          ),
          MorewaterStateCapsule(
            label: '直接填入家宽 IP',
            tone: MorewaterCapsuleTone.idle,
            showIndicator: false,
            onTap: () {
              final rootCtx =
                  globalState.navigatorKey.currentContext ?? context;
              Navigator.of(context).pop();
              unawaited(showAiProxyReplaceSheet(rootCtx, ref));
            },
          ),
        ],
      ],
    );
  }

  _LedgerRowData _buildHop2Data({
    required BuildContext context,
    required bool isStart,
    required bool realTun,
    required NetworkProps netProps,
    required PatchClashConfig patchCfg,
    required Profile? currentProfile,
    required ServiceStatusSnapshot? snap,
  }) {
    final externalConflict = snap?.externalTunConflict;
    final hasExternalTun =
        externalConflict != null && externalConflict.isNotEmpty;
    final standaloneAiOnly =
        currentProfile?.label == 'AI 独立代理底座' &&
        !netProps.systemProxy &&
        !realTun;
    final noTakeoverWhileStarted =
        isStart && !netProps.systemProxy && !realTun && !standaloneAiOnly;
    final nonRuleMode = isStart && patchCfg.mode != Mode.rule;

    _HopState state = _HopState.ok;
    String badge = '运行正常';
    String summary = '';

    if (hasExternalTun) {
      state = _HopState.warn;
      badge = '检测到其他虚拟网卡';
      summary =
          '发现本机另有虚拟网卡 ($externalConflict) 正在接管路由。已为您智能隐藏双 TUN 风险入口——保持「日常代理」或「AI 护航并存模式」即可两款梯子同时稳跑。';
    } else if (!isStart) {
      state = _HopState.idle;
      badge = '未开启总开关';
      summary = '当前主连接已关闭。普通网页与聊天推荐开启「日常代理」（免密码），终端与全应用接管可开启「深度代理 (TUN)」。';
    } else if (noTakeoverWhileStarted) {
      state = _HopState.warn;
      badge = '未接管系统流量';
      summary = '内核已运行，但「系统代理」与「深度虚拟网卡 (TUN)」均处于关闭状态，浏览器流量未进入代理。点下方按钮一键恢复接管。';
    } else if (nonRuleMode) {
      state = _HopState.warn;
      badge = patchCfg.mode == Mode.global ? '全局模式 (国内不直连)' : '全直连模式 (外网不走代理)';
      summary = patchCfg.mode == Mode.global
          ? '当前处于「全局代理 (GLOBAL)」，国内网站与网银也会绕道海外节点；日常使用建议一键切回智能分流。'
          : '当前处于「全直连 (DIRECT)」，常规外网流量不会经过海外节点；建议切回智能分流。';
    } else if (realTun) {
      state = _HopState.ok;
      badge = '深度代理 (TUN) 已接管';
      summary =
          '虚拟网卡 (${snap?.utunInterfaces ?? "utun/Wintun"}) 正在接管全机流量 · DNS 防污染与双栈严格防漏 (strict-route) 已激活。';
    } else if (standaloneAiOnly) {
      state = _HopState.ok;
      badge = '纯 AI 专口独立运行';
      summary = '当前以无机场订阅的「AI 独立代理底座」运行，仅接管 AI 专口流量，不改动系统全局网络。';
    } else {
      state = _HopState.ok;
      badge = '日常代理 (系统代理) 已接管';
      final effectiveMixedPort =
          ref.watch(transientMixedPortOverrideProvider) ?? patchCfg.mixedPort;
      summary = '已接管浏览器与主流桌面应用（端口 :$effectiveMixedPort），国内微信与网银自动直连。';
    }

    return _LedgerRowData(
      stepLabel: '2 · 系统代理与虚拟网卡 (TUN)',
      badge: badge,
      state: state,
      summary: summary,
      actions: [
        if (!isStart && currentProfile != null) ...[
          MorewaterPrimaryCta(
            label: '一键开启日常代理',
            icon: Icons.bolt_rounded,
            height: 34,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            onTap: () async {
              Navigator.of(context).pop();
              await ref
                  .read(beginnerHomeControllerProvider)
                  .applyMode(context, BeginnerHomeMode.daily);
            },
          ),
          if (!hasExternalTun)
            MorewaterStateCapsule(
              label: '开启深度代理 (TUN)',
              tone: MorewaterCapsuleTone.idle,
              showIndicator: false,
              onTap: () async {
                Navigator.of(context).pop();
                await ref
                    .read(beginnerHomeControllerProvider)
                    .applyMode(context, BeginnerHomeMode.deep);
              },
            ),
        ],
        if (noTakeoverWhileStarted || (hasExternalTun && realTun))
          MorewaterPrimaryCta(
            label: '一键恢复日常代理接管',
            height: 34,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            onTap: () async {
              ref
                  .read(patchClashConfigProvider.notifier)
                  .update((s) => s.copyWith.tun(enable: false));
              ref
                  .read(networkSettingProvider.notifier)
                  .update((s) => s.copyWith(systemProxy: true));
              ref
                  .read(beginnerHomeProvider.notifier)
                  .update((s) => s.copyWith(preferredMode: 'daily'));
              await ref
                  .read(setupActionProvider.notifier)
                  .applyProfile(force: true, silence: true);
              await _refreshSnapshot();
            },
          ),
        if (nonRuleMode)
          MorewaterStateCapsule(
            label: '恢复国内外智能分流',
            tone: MorewaterCapsuleTone.active,
            onTap: () async {
              await ref
                  .read(setupActionProvider.notifier)
                  .changeMode(Mode.rule);
              await _refreshSnapshot();
            },
          ),
      ],
    );
  }

  _LedgerRowData _buildHop3Data({
    required bool isStart,
    required bool realTun,
    required bool tunBypassIntranet,
  }) {
    return _LedgerRowData(
      stepLabel: '3 · 局域网与开发工具直连保护',
      badge: null,
      state: tunBypassIntranet ? _HopState.ok : _HopState.warn,
      summary: tunBypassIntranet
          ? '深度代理下自动豁免局域网 (192.168/10/172.16)、Tailscale (100.64.0.0/10) 与本地容器域名 (*.local / *.orb.local)，连着公司 VPN、NAS 或 Docker 也不会断联。'
          : '当前已关闭内网绕过：所有私有网段流量也会进入 Mclash 虚拟网卡（仅适合需要用 Clash 规则转发远端内网 IP 的极客场景）。',
      trailingControl: MorewaterStateCapsule(
        key: const ValueKey('diag-tun-bypass-intranet-switch'),
        label: tunBypassIntranet ? '已保护内网与 VPN' : '未豁免内网',
        tone: tunBypassIntranet
            ? MorewaterCapsuleTone.aqua
            : MorewaterCapsuleTone.warn,
        onTap: () async {
          final next = !tunBypassIntranet;
          ref
              .read(beginnerHomeProvider.notifier)
              .update((s) => s.copyWith(tunBypassIntranet: next));
          if (isStart && realTun) {
            await ref
                .read(setupActionProvider.notifier)
                .applyProfile(force: true, silence: true);
          }
          await _refreshSnapshot();
        },
      ),
    );
  }

  _LedgerRowData _buildHop4Data({
    required BuildContext context,
    required AiShieldLiveSummary aiSummary,
    required AiShieldRuntimeState aiRuntime,
  }) {
    if (!aiSummary.enabled) {
      return _LedgerRowData(
        stepLabel: '4 · AI 独立专口与前置中转',
        badge: '按需未开启',
        state: _HopState.idle,
        summary:
            '开启后将在本地建立独立防漏专口 (127.0.0.1:${aiSummary.dedicatedPort})，把 Claude / ChatGPT / Cursor / Antigravity 与日常刷网页流量彻底隔离。',
        actions: [
          MorewaterStateCapsule(
            label: '一键开启 AI 护航',
            tone: MorewaterCapsuleTone.active,
            onTap: () async {
              final ok = await ref
                  .read(aiShieldControllerProvider)
                  .enableAiShield();
              if (!ok && context.mounted) {
                final rootCtx =
                    globalState.navigatorKey.currentContext ?? context;
                Navigator.of(context).pop();
                unawaited(showAiProxyReplaceSheet(rootCtx, ref));
              } else {
                await _refreshSnapshot();
              }
            },
          ),
        ],
      );
    }

    if (aiSummary.status == AiShieldChannelStatus.portConflict) {
      final conflict = aiRuntime.lastConflict;
      final backupPort = conflict?.suggestedBackupPort ?? 27891;
      return _LedgerRowData(
        stepLabel: '4 · AI 独立专口与前置中转',
        badge: '专口 :${aiSummary.dedicatedPort} 被占用',
        state: _HopState.bad,
        summary:
            '检测到本地端口 :${aiSummary.dedicatedPort} 已被「${conflict?.ownerLabel ?? "其他进程"}」占用。点下方按钮可一键自动切换到空闲端口 :$backupPort 并存运行。',
        actions: [
          MorewaterPrimaryCta(
            label: '一键切到空闲端口 :$backupPort',
            height: 34,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            onTap: () async {
              ref
                  .read(beginnerHomeProvider.notifier)
                  .update(
                    (s) => s.copyWith(
                      aiShield: s.aiShield.copyWith(dedicatedPort: backupPort),
                    ),
                  );
              ref.read(aiShieldRuntimeProvider.notifier).recordConflict(null);
              await ref.read(aiShieldControllerProvider).enableAiShield();
              await _refreshSnapshot();
            },
          ),
        ],
      );
    }

    if (aiSummary.relayChainDead && aiSummary.activeCustomProxy != null) {
      final custom = aiSummary.activeCustomProxy!;
      return _LedgerRowData(
        stepLabel: '4 · AI 独立专口与前置中转',
        badge: '前置日常代理节点不通',
        state: _HopState.bad,
        summary:
            '您的独立家宽「${custom.name}」配置了经由日常梯子前置中转，但当前订阅里的日常节点全部不可用。请先换一条能通的日常节点，或一键改用本机直连重测。',
        actions: [
          MorewaterPrimaryCta(
            label: '改用本机直连重测',
            height: 34,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            onTap: () async {
              await ref
                  .read(aiShieldControllerProvider)
                  .toggleCustomProxyRelay(custom.id, false);
              await _refreshSnapshot();
            },
          ),
          MorewaterStateCapsule(
            label: '去首页换日常节点',
            tone: MorewaterCapsuleTone.idle,
            showIndicator: false,
            onTap: () {
              Navigator.of(context).pop();
              ref.read(currentPageLabelProvider.notifier).toPage(PageLabel.home);
            },
          ),
        ],
      );
    }

    final custom = aiSummary.activeCustomProxy;
    final relayDesc = custom == null
        ? '订阅节点直出'
        : (custom.relayViaDailyProxy ? '两跳中转（日常梯子 → 独立家宽）' : '独立代理本机直连');
    return _LedgerRowData(
      stepLabel: '4 · AI 独立专口与前置中转',
      badge: '专口 :${aiSummary.dedicatedPort} 正常',
      state: _HopState.ok,
      summary:
          '本地专口 127.0.0.1:${aiSummary.dedicatedPort} 监听就绪 · 链路拓扑：$relayDesc（QUIC UDP 443 防漏与遥测静默已生效）。',
    );
  }

  _LedgerRowData _buildHop5Data({
    required BuildContext context,
    required AiShieldLiveSummary aiSummary,
  }) {
    if (!aiSummary.enabled) {
      return const _LedgerRowData(
        stepLabel: '5 · AI 出口地区与断网保护',
        badge: '未开启',
        state: _HopState.idle,
        summary:
            '开启 AI 护航后，系统将自动核验出口地区合规性（拦截香港/大陆/俄等受限区）并在旧 IP 失效时自动拉闸防漏。',
      );
    }

    final isBroken = aiSummary.status == AiShieldChannelStatus.circuitBroken;
    final purity = aiSummary.purity;
    if (aiSummary.emergencyKillSwitch) {
      return _LedgerRowData(
        stepLabel: '5 · AI 出口地区与断网保护',
        badge: '防封断网保护中 (可一键恢复)',
        state: _HopState.warn,
        summary: aiSummary.isManualKillSwitch
            ? '当前处于手动断网测试保护状态，原代理「${aiSummary.pinnedNode ?? "已配置代理"}」并未失效。点击下方按钮即可 1 秒恢复 AI 正常联网！'
            : '已触发自动防漏断网保护（${aiSummary.killSwitchReason ?? "检测到异常波动"}），真实本机 IP 0 暴露。可一键恢复或更换新代理。',
        actions: [
          MorewaterPrimaryCta(
            label: '1 秒恢复 AI 联网',
            height: 34,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            onTap: () {
              unawaited(
                ref
                    .read(aiShieldControllerProvider)
                    .disengageEmergencyKillSwitch(context: context),
              );
            },
          ),
        ],
      );
    }
    if (isBroken) {
      return _LedgerRowData(
        stepLabel: '5 · AI 出口地区与断网保护',
        badge: '防漏熔断保护中 (待换新代理)',
        state: _HopState.bad,
        summary:
            '原锁定节点「${aiSummary.pinnedNode ?? "未绑定"}」当前不可用或落入受限地区。防漏闸门已自动阻断 AI 流量以防暴露真实本机 IP——点下方按钮粘贴新的家宽 IP 或挑选新节点即可立即恢复！',
        actions: [
          MorewaterPrimaryCta(
            label: '立即换新家宽 / 换节点',
            height: 34,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            onTap: () {
              final rootCtx =
                  globalState.navigatorKey.currentContext ?? context;
              Navigator.of(context).pop();
              unawaited(showAiProxyReplaceSheet(rootCtx, ref));
            },
          ),
        ],
      );
    }

    final purityText = purity != null
        ? '纯净度评级 ${purity.tier.label} (${purity.score ?? "-"}分 · ${purity.lineTypeLabel})'
        : '尚未执行深度纯净度体检';
    return _LedgerRowData(
      stepLabel: '5 · AI 出口地区与断网保护',
      badge: '守护中 · ${aiSummary.exitCountry ?? "合规地区"}',
      state: _HopState.ok,
      summary:
          '当前出口：${aiSummary.activeExitNode ?? aiSummary.pinnedNode ?? "自动"} · 延迟 ${aiSummary.exitDelay != null && aiSummary.exitDelay! > 0 ? "${aiSummary.exitDelay}ms" : "就绪"} · $purityText',
      actions: [
        MorewaterStateCapsule(
          label: '更换家宽 / 节点',
          tone: MorewaterCapsuleTone.active,
          showIndicator: false,
          onTap: () {
            final rootCtx = globalState.navigatorKey.currentContext ?? context;
            Navigator.of(context).pop();
            unawaited(showAiProxyReplaceSheet(rootCtx, ref));
          },
        ),
        MorewaterMicroPill(
          label: aiSummary.isAuditing ? '正在体检…' : '重测出口纯净度',
          onTap: aiSummary.isAuditing
              ? null
              : () async {
                  await ref
                      .read(aiShieldControllerProvider)
                      .runAuditAndEnforceGate();
                  await _refreshSnapshot();
                },
        ),
      ],
    );
  }

  Widget _buildRadarQuickBanner({
    required MorewaterTheme theme,
    required HostProxyRadarReport radar,
    required bool isStart,
  }) {
    final issues = radar.actionableIssueCount;
    final canAutoFix =
        radar.mainPortConflict != null ||
        radar.aiPortConflict != null ||
        radar.systemProxy.pointsToDeadLocalPort;
    final sand = theme.isDark ? const Color(0xFFE6CFA0) : theme.sand;
    final accent = issues > 0 ? sand : theme.aqua;

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 11, 14, 11),
      decoration: BoxDecoration(
        color: issues > 0
            ? (theme.isDark
                  ? const Color(0xFF171C1B).withValues(alpha: 0.92)
                  : sand.withValues(alpha: 0.12))
            : (theme.isDark
                  ? const Color(0xFF071B22).withValues(alpha: 0.85)
                  : theme.panelDeep),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: accent.withValues(alpha: issues > 0 ? 0.48 : 0.28),
        ),
      ),
      child: Wrap(
        spacing: 10,
        runSpacing: 8,
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: accent,
                    shape: BoxShape.circle,
                    boxShadow: [
                      BoxShadow(
                        color: accent.withValues(alpha: 0.65),
                        blurRadius: 6,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 9),
                Flexible(
                  child: Text(
                    radar.headlineSummary,
                    style: TextStyle(
                      color: theme.ink,
                      fontSize: 12.2,
                      fontWeight: FontWeight.w600,
                      height: 1.35,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (issues > 0 && canAutoFix)
                MorewaterPrimaryCta(
                  label: '一键自动避让',
                  height: 32,
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  onTap: () => _autoResolveAllRadarConflicts(
                    radar: radar,
                    isStart: isStart,
                  ),
                ),
              MorewaterMicroPill(
                key: const ValueKey('diag-open-radar-tab-btn'),
                label: issues > 0 ? '查看冲突端口 ›' : '查看本机活跃端口 ›',
                accentColor: accent,
                onTap: () => setState(() => _activePane = 1),
              ),
            ],
          ),
        ],
      ),
    );
  }

  List<_LedgerRowData> _buildHostProxyRadarRows({
    required MorewaterTheme theme,
    required HostProxyRadarReport? radar,
    required bool isStart,
    required NetworkProps netProps,
  }) {
    if (radar == null) return const [];

    final mainConflict = radar.mainPortConflict;
    final aiConflict = radar.aiPortConflict;
    final portConflictSummary = StringBuffer();
    if (mainConflict != null) {
      portConflictSummary.writeln(
        '主端口冲突：Mclash 配置的 :${mainConflict.port} 已被「${mainConflict.ownerLabel}」占用！若不避让会导致端口绑定失败或流量串入其他梯子。',
      );
    }
    if (aiConflict != null) {
      portConflictSummary.writeln(
        'AI 专口冲突：AI 护航端口 :${aiConflict.port} 已被「${aiConflict.ownerLabel}」占用！',
      );
    }
    if (mainConflict == null && aiConflict == null) {
      final overrideNote =
          radar.effectiveMixedPort != radar.configuredMixedPort
          ? '（已智能临时避让至 :${radar.effectiveMixedPort}）'
          : '';
      portConflictSummary.write(
        '主混合端口 :${radar.effectiveMixedPort}$overrideNote 与 AI 护航专口 :${radar.configuredAiPort} 均无外部冲突。',
      );
    }

    final activePortWidgets = radar.activePorts.map((p) {
      final tone = p.hasConflictWithMclash
          ? MorewaterCapsuleTone.warn
          : (p.ownedByMclash
                ? MorewaterCapsuleTone.aqua
                : MorewaterCapsuleTone.idle);
      return MorewaterStateCapsule(
        label: ':${p.port} · ${p.ownerLabel}',
        tone: tone,
        onTap: () async {
          await Clipboard.setData(
            ClipboardData(text: '127.0.0.1:${p.port}'),
          );
          globalState.showNotifier('已复制本地端口地址 127.0.0.1:${p.port}');
        },
      );
    }).toList();

    final clientSummary = radar.detectedClients.isEmpty
        ? '未检测到 Clash Verge / ClashX / Surge / v2rayN / Sing-box 等其他代理软件在后台运行，单梯子环境非常纯净。'
        : '检测到后台正在运行：${radar.detectedClients.map((c) => "${c.name}（${c.categoryLabel}）").join("、")}。\n'
              'Mclash 支持与外部梯子安全并存（自动避让冲突端口；仅需避免两款软件同时开启 TUN 虚拟网卡）。';

    final sysProxy = radar.systemProxy;
    final sysProxyState = sysProxy.pointsToDeadLocalPort
        ? _HopState.bad
        : (sysProxy.hijackedFromMclash ? _HopState.warn : _HopState.ok);

    final shellEnv = radar.shellEnv;
    final shellState = shellEnv.pointsToDeadLocalPort
        ? _HopState.bad
        : (shellEnv.missingLoopbackNoProxy ? _HopState.warn : _HopState.ok);
    final usableCmdPort = radar.effectiveMixedPort;

    return [
      _LedgerRowData(
        stepLabel: '检测 1 · 端口冲突检测与本机活跃代理端口',
        badge: (mainConflict != null || aiConflict != null)
            ? '存在端口冲突'
            : '活跃 ${radar.activePorts.length} 个端口',
        state: (mainConflict != null || aiConflict != null)
            ? _HopState.bad
            : _HopState.ok,
        summary: portConflictSummary.toString().trim(),
        extraContent: activePortWidgets.isEmpty
            ? null
            : Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: activePortWidgets,
                ),
              ),
        actions: [
          if (mainConflict != null)
            MorewaterPrimaryCta(
              key: const ValueKey('radar-fix-mixed-port-btn'),
              label: '一键改用空闲主端口 :${radar.suggestedFreeMixedPort}',
              height: 34,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              onTap: () async {
                final newPort = radar.suggestedFreeMixedPort;
                ref
                    .read(transientMixedPortOverrideProvider.notifier)
                    .setOverride(null);
                ref
                    .read(patchClashConfigProvider.notifier)
                    .update((s) => s.copyWith(mixedPort: newPort));
                if (isStart) {
                  await ref
                      .read(setupActionProvider.notifier)
                      .applyProfile(force: true, silence: true);
                }
                globalState.showNotifier('已将 Mclash 主端口切换至空闲端口 :$newPort');
                await _refreshSnapshot();
              },
            ),
          if (aiConflict != null)
            MorewaterStateCapsule(
              key: const ValueKey('radar-fix-ai-port-btn'),
              label: '一键改用空闲 AI 专口 :${radar.suggestedFreeAiPort}',
              tone: MorewaterCapsuleTone.active,
              onTap: () async {
                final newAiPort = radar.suggestedFreeAiPort;
                ref
                    .read(transientAiPortOverrideProvider.notifier)
                    .setOverride(null);
                ref
                    .read(beginnerHomeProvider.notifier)
                    .update(
                      (s) => s.copyWith(
                        aiShield: s.aiShield.copyWith(dedicatedPort: newAiPort),
                      ),
                    );
                ref.read(aiShieldRuntimeProvider.notifier).recordConflict(null);
                if (isStart) {
                  await ref
                      .read(setupActionProvider.notifier)
                      .applyProfile(force: true, silence: true);
                }
                globalState.showNotifier('已将 AI 护航专口切换至空闲端口 :$newAiPort');
                await _refreshSnapshot();
              },
            ),
        ],
      ),
      _LedgerRowData(
        stepLabel: '检测 2 · 本机其他代理 / VPN 软件识别',
        badge: radar.detectedClients.isEmpty
            ? '无其他代理软件'
            : '发现 ${radar.detectedClients.length} 款软件',
        state: radar.externalTunAdapter != null ? _HopState.warn : _HopState.ok,
        summary: radar.externalTunAdapter != null
            ? '$clientSummary\n检测到外部虚拟网卡 (${radar.externalTunAdapter}) 正在接管路由，建议 Mclash 使用「日常代理」或「AI 护航并存模式」。'
            : clientSummary,
      ),
      _LedgerRowData(
        stepLabel: '检测 3 · 系统代理设置与残留断网检测',
        badge: sysProxy.summaryLabel,
        state: sysProxyState,
        summary: radar.residualStaticDns.isNotEmpty
            ? '${sysProxy.detailExplanation}\n另检测到 Wi-Fi 静态残留虚拟 DNS (${radar.residualStaticDns.join(", ")})，若未开梯子时网页无法解析，建议在系统网络设置清空静态 DNS。'
            : sysProxy.detailExplanation,
        actions: [
          if (sysProxy.pointsToDeadLocalPort)
            MorewaterPrimaryCta(
              key: const ValueKey('radar-clear-dead-sysproxy-btn'),
              label: '一键清除残留系统代理（恢复上网）',
              height: 34,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              onTap: () async {
                await proxy?.stopProxy();
                ref
                    .read(networkSettingProvider.notifier)
                    .update((s) => s.copyWith(systemProxy: false));
                globalState.showNotifier('已清除残留死端口系统代理，浏览器可恢复正常联网');
                await _refreshSnapshot();
              },
            ),
          if (sysProxy.hijackedFromMclash && isStart)
            MorewaterStateCapsule(
              key: const ValueKey('radar-reclaim-sysproxy-btn'),
              label: '重新切回 Mclash (:${radar.effectiveMixedPort})',
              tone: MorewaterCapsuleTone.active,
              onTap: () async {
                await proxy?.startProxy(
                  radar.effectiveMixedPort,
                  netProps.bypassDomain,
                );
                ref
                    .read(networkSettingProvider.notifier)
                    .update((s) => s.copyWith(systemProxy: true));
                globalState.showNotifier(
                  '已将系统代理重新指向 Mclash (:${radar.effectiveMixedPort})',
                );
                await _refreshSnapshot();
              },
            ),
        ],
      ),
      _LedgerRowData(
        stepLabel: '检测 4 · 终端命令行代理环境变量 (~/.zshrc) 检测',
        badge: shellEnv.summaryLabel,
        state: shellState,
        summary: shellEnv.detailExplanation,
        actions: [
          MorewaterStateCapsule(
            key: const ValueKey('radar-copy-terminal-export-btn'),
            label: '复制终端代理命令 (:$usableCmdPort)',
            tone: MorewaterCapsuleTone.idle,
            showIndicator: false,
            onTap: () async {
              final cmd =
                  'export https_proxy=http://127.0.0.1:$usableCmdPort '
                  'http_proxy=http://127.0.0.1:$usableCmdPort '
                  'all_proxy=socks5://127.0.0.1:$usableCmdPort '
                  'no_proxy=localhost,127.0.0.1,::1';
              await Clipboard.setData(ClipboardData(text: cmd));
              globalState.showNotifier('已复制终端代理启用命令（含本地回环豁免）');
            },
          ),
          if (shellEnv.pointsToDeadLocalPort || shellEnv.sourceLabel != null)
            MorewaterMicroPill(
              key: const ValueKey('radar-copy-terminal-unset-btn'),
              label: '复制清除命令 (unset)',
              onTap: () async {
                const unsetCmd =
                    'unset http_proxy https_proxy all_proxy HTTP_PROXY HTTPS_PROXY ALL_PROXY';
                await Clipboard.setData(const ClipboardData(text: unsetCmd));
                globalState.showNotifier('已复制清除当前终端窗口代理命令');
              },
            ),
        ],
      ),
    ];
  }
}

enum _HopState { ok, warn, bad, idle }

class _MorewaterSegmentedTabs extends StatelessWidget {
  final int activeIndex;
  final List<String> labels;
  final Set<int> warnIndices;
  final ValueChanged<int> onChanged;

  const _MorewaterSegmentedTabs({
    required this.activeIndex,
    required this.labels,
    required this.warnIndices,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final theme = MorewaterTheme.of(context);
    final sand = theme.isDark ? const Color(0xFFE6CFA0) : theme.sand;

    return Container(
      padding: const EdgeInsets.all(3),
      decoration: ShapeDecoration(
        color: theme.isDark ? const Color(0xFF040D13) : theme.panelDeep,
        shape: StadiumBorder(side: BorderSide(color: theme.line)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (int i = 0; i < labels.length; i++)
            _MorewaterSegmentItem(
              label: labels[i],
              selected: activeIndex == i,
              hasWarnDot: warnIndices.contains(i),
              sandColor: sand,
              onTap: () => onChanged(i),
            ),
        ],
      ),
    );
  }
}

class _MorewaterSegmentItem extends StatefulWidget {
  final String label;
  final bool selected;
  final bool hasWarnDot;
  final Color sandColor;
  final VoidCallback onTap;

  const _MorewaterSegmentItem({
    required this.label,
    required this.selected,
    required this.hasWarnDot,
    required this.sandColor,
    required this.onTap,
  });

  @override
  State<_MorewaterSegmentItem> createState() => _MorewaterSegmentItemState();
}

class _MorewaterSegmentItemState extends State<_MorewaterSegmentItem> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final theme = MorewaterTheme.of(context);
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 170),
          curve: Curves.easeOutCubic,
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 6),
          decoration: ShapeDecoration(
            color: widget.selected
                ? (theme.isDark ? const Color(0xFF0D2935) : theme.panelActive)
                : (_hovered
                      ? theme.glow.withValues(alpha: 0.06)
                      : Colors.transparent),
            shape: StadiumBorder(
              side: BorderSide(
                color: widget.selected
                    ? theme.glow.withValues(alpha: 0.52)
                    : Colors.transparent,
              ),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (widget.hasWarnDot) ...[
                Container(
                  width: 6.5,
                  height: 6.5,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: widget.sandColor,
                    boxShadow: [
                      BoxShadow(
                        color: widget.sandColor.withValues(alpha: 0.7),
                        blurRadius: 5,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 6),
              ],
              Text(
                widget.label,
                style: TextStyle(
                  color: widget.selected
                      ? theme.glow
                      : (_hovered ? theme.ink : theme.soft),
                  fontSize: 12,
                  fontWeight: widget.selected
                      ? FontWeight.w700
                      : FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 顶部 5 浮标深海水脉声呐画布（带双谐波暗流与冲突浮标同心暖沙声呐波纹）。
class _HydroSonarWaterStage extends StatefulWidget {
  final List<_HopState> states;
  final ValueChanged<int> onSelectBuoy;

  const _HydroSonarWaterStage({
    required this.states,
    required this.onSelectBuoy,
  });

  @override
  State<_HydroSonarWaterStage> createState() => _HydroSonarWaterStageState();
}

class _HydroSonarWaterStageState extends State<_HydroSonarWaterStage>
    with SingleTickerProviderStateMixin {
  static const List<String> _buoyTitles = [
    '1 · 代理内核',
    '2 · 代理模式',
    '3 · 局域网直连',
    '4 · AI 专口',
    '5 · 出口保护',
  ];

  late final AnimationController _ctrl;
  int? _hoveredIndex;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 3600),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncAnimation();
  }

  void _syncAnimation() {
    final inTest = Platform.environment.containsKey('FLUTTER_TEST');
    final disableAnim = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (!inTest && !disableAnim) {
      if (!_ctrl.isAnimating) {
        _ctrl.repeat();
      }
    } else if (_ctrl.isAnimating) {
      _ctrl.stop();
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  String _shortStateWord(_HopState s) => switch (s) {
    _HopState.ok => '正常',
    _HopState.warn => '待处理',
    _HopState.bad => '异常',
    _HopState.idle => '未开启',
  };

  @override
  Widget build(BuildContext context) {
    final theme = MorewaterTheme.of(context);
    final sand = theme.isDark ? const Color(0xFFE6CFA0) : theme.sand;

    return Container(
      height: 92,
      decoration: BoxDecoration(
        gradient: theme.isDark
            ? const LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color(0xFF05131B), Color(0xFF08202B)],
              )
            : null,
        color: theme.isDark ? null : theme.panelDeep,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: theme.glow.withValues(alpha: 0.22)),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(17),
        child: Stack(
          fit: StackFit.expand,
          children: [
            RepaintBoundary(
              child: AnimatedBuilder(
                animation: _ctrl,
                builder: (context, _) => CustomPaint(
                  painter: _HydroSonarPainter(
                    phase: _ctrl.value,
                    states: widget.states,
                    glow: theme.glow,
                    aqua: theme.aqua,
                    sand: sand,
                    muted: theme.muted,
                  ),
                ),
              ),
            ),
            Row(
              children: [
                for (int i = 0; i < 5; i++)
                  Expanded(
                    child: MouseRegion(
                      cursor: SystemMouseCursors.click,
                      onEnter: (_) => setState(() => _hoveredIndex = i),
                      onExit: (_) => setState(() => _hoveredIndex = null),
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => widget.onSelectBuoy(i),
                        child: Padding(
                          padding: const EdgeInsets.only(top: 44, bottom: 8),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              Text(
                                _buoyTitles[i],
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: _hoveredIndex == i
                                      ? theme.ink
                                      : theme.soft,
                                  fontSize: 11.2,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                _shortStateWord(widget.states[i]),
                                maxLines: 1,
                                style: TextStyle(
                                  color: switch (widget.states[i]) {
                                    _HopState.ok => theme.aqua,
                                    _HopState.warn || _HopState.bad => sand,
                                    _HopState.idle => theme.muted,
                                  },
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _HydroSonarPainter extends CustomPainter {
  final double phase;
  final List<_HopState> states;
  final Color glow;
  final Color aqua;
  final Color sand;
  final Color muted;

  const _HydroSonarPainter({
    required this.phase,
    required this.states,
    required this.glow,
    required this.aqua,
    required this.sand,
    required this.muted,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty || states.length < 5) return;
    final w = size.width;
    final h = size.height;
    const buoyY = 28.0;

    // 1) 底层双谐波水脉暗流
    final wavePath = Path();
    final fillPath = Path()..moveTo(0, h);
    for (double x = 0; x <= w; x += 6) {
      final norm = x / w;
      final y =
          h * 0.62 +
          math.sin((norm * 2.2 + phase) * math.pi * 2) * 4.5 +
          math.cos((norm * 4.1 - phase * 2) * math.pi * 2) * 2.2;
      if (x == 0) {
        wavePath.moveTo(x, y);
      } else {
        wavePath.lineTo(x, y);
      }
      fillPath.lineTo(x, y);
    }
    fillPath
      ..lineTo(w, h)
      ..close();

    canvas.drawPath(
      fillPath,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(0, h * 0.45),
          Offset(0, h),
          [glow.withValues(alpha: 0.13), glow.withValues(alpha: 0.02)],
        ),
    );
    canvas.drawPath(
      wavePath,
      Paint()
        ..color = glow.withValues(alpha: 0.32)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2,
    );

    // 2) 五跳水脉主干连线 + 流光水珠
    final x0 = w * 0.10;
    final x4 = w * 0.90;
    canvas.drawLine(
      Offset(x0, buoyY),
      Offset(x4, buoyY),
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(x0, buoyY),
          Offset(x4, buoyY),
          [
            aqua.withValues(alpha: 0.45),
            glow.withValues(alpha: 0.52),
            aqua.withValues(alpha: 0.36),
          ],
          const [0.0, 0.5, 1.0],
        )
        ..strokeWidth = 1.6,
    );

    final pearlX = x0 + (x4 - x0) * phase;
    canvas.drawCircle(
      Offset(pearlX, buoyY),
      2.6,
      Paint()
        ..color = glow.withValues(alpha: 0.9)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3),
    );

    // 3) 五颗浮标与异常浮标同心声呐波纹
    for (int i = 0; i < 5; i++) {
      final cx = w * ((i + 0.5) / 5.0);
      final st = states[i];
      final color = switch (st) {
        _HopState.ok => aqua,
        _HopState.warn || _HopState.bad => sand,
        _HopState.idle => muted,
      };

      if (st == _HopState.warn || st == _HopState.bad) {
        for (int r = 0; r < 2; r++) {
          final t = (phase + r * 0.5) % 1.0;
          final radius = 7.0 + t * 17.0;
          canvas.drawCircle(
            Offset(cx, buoyY),
            radius,
            Paint()
              ..color = sand.withValues(alpha: (1.0 - t) * 0.52)
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.3,
          );
        }
      }

      canvas.drawCircle(
        Offset(cx, buoyY),
        6.5,
        Paint()..color = const Color(0xFF041017),
      );
      canvas.drawCircle(
        Offset(cx, buoyY),
        6.5,
        Paint()
          ..color = color.withValues(alpha: st == _HopState.idle ? 0.55 : 0.92)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6,
      );
      if (st != _HopState.idle) {
        canvas.drawCircle(
          Offset(cx, buoyY),
          3.1,
          Paint()..color = color,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _HydroSonarPainter oldDelegate) {
    return oldDelegate.phase != phase || oldDelegate.states != states;
  }
}

class _MorewaterLedgerPanel extends StatelessWidget {
  final List<Widget> children;

  const _MorewaterLedgerPanel({required this.children});

  @override
  Widget build(BuildContext context) {
    final theme = MorewaterTheme.of(context);
    return Container(
      decoration: BoxDecoration(
        color: theme.isDark
            ? const Color(0xFF06141C).withValues(alpha: 0.78)
            : theme.panel,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: theme.line),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(17),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children,
        ),
      ),
    );
  }
}

class _LedgerRowData {
  final String stepLabel;
  final String? badge;
  final _HopState state;
  final String summary;
  final Widget? extraContent;
  final List<Widget> actions;
  final Widget? trailingControl;

  const _LedgerRowData({
    required this.stepLabel,
    required this.badge,
    required this.state,
    required this.summary,
    this.extraContent,
    this.actions = const [],
    this.trailingControl,
  });
}

class _MorewaterLedgerRow extends StatelessWidget {
  final _LedgerRowData data;

  const _MorewaterLedgerRow({required this.data});

  @override
  Widget build(BuildContext context) {
    final theme = MorewaterTheme.of(context);
    final sand = theme.isDark ? const Color(0xFFE6CFA0) : theme.sand;
    final (Color dotColor, MorewaterCapsuleTone badgeTone) =
        switch (data.state) {
          _HopState.ok => (theme.aqua, MorewaterCapsuleTone.aqua),
          _HopState.warn || _HopState.bad => (sand, MorewaterCapsuleTone.warn),
          _HopState.idle => (theme.muted, MorewaterCapsuleTone.idle),
        };

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 13, 16, 13),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 7.5,
                height: 7.5,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: data.state == _HopState.idle
                      ? Colors.transparent
                      : dotColor,
                  border: Border.all(color: dotColor, width: 1.4),
                  boxShadow: [
                    if (data.state != _HopState.idle)
                      BoxShadow(
                        color: dotColor.withValues(alpha: 0.55),
                        blurRadius: 5,
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  data.stepLabel,
                  style: TextStyle(
                    color: theme.ink,
                    fontWeight: FontWeight.w700,
                    fontSize: 13.2,
                    letterSpacing: -0.1,
                  ),
                ),
              ),
              if (data.badge != null)
                MorewaterStateCapsule(
                  label: data.badge!,
                  tone: badgeTone,
                  showIndicator: false,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                ),
              if (data.trailingControl != null) ...[
                const SizedBox(width: 8),
                data.trailingControl!,
              ],
            ],
          ),
          const SizedBox(height: 6),
          Padding(
            padding: const EdgeInsets.only(left: 16.5),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  data.summary,
                  style: TextStyle(
                    color: theme.soft,
                    fontSize: 12,
                    height: 1.44,
                  ),
                ),
                ?data.extraContent,
                if (data.actions.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: data.actions,
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

import 'dart:convert';
import 'dart:io';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/common/macos_core_helper.dart';
import 'package:fl_clash/core/controller.dart';
import 'package:fl_clash/custom/core_startup_guard.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

enum DiagnosticLogFilter {
  all('全部事件'),
  problems('仅异常与告警'),
  tunAndPrivilege('TUN 与特权');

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
    buf.writeln('TUN 协议栈  : $tunStack | DNS模式: $tunDnsMode');
    buf.writeln('系统代理开关: $systemProxy | 分流模式: $routingMode | 混合端口: $mixedPort');
    if (utunInterfaces.isNotEmpty) {
      buf.writeln(
        '$tunAdapterTitle: ${ServiceLogBuffer.redactSensitiveText(utunInterfaces)}',
      );
    }
    if (dynamicDnsSummary.isNotEmpty) {
      buf.writeln('动态DNS注册 : $dynamicDnsSummary');
    }
    buf.writeln('');
    buf.writeln('--- [3] 服务与内核事件时间线 (共 ${entries.length} 条) ---');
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

  static Future<ServiceStatusSnapshot> collectSnapshot(WidgetRef ref) async {
    return _collectWithState(
      coreStatus: ref.read(coreStatusProvider),
      isStart: ref.read(isStartProvider),
      realTun: ref.read(realTunEnableProvider),
      patchConfig: ref.read(patchClashConfigProvider),
      netProps: ref.read(networkSettingProvider),
      startupFailure: ref.read(coreStartupFailureProvider),
    );
  }

  static Future<ServiceStatusSnapshot> collectSnapshotFromGlobal() async {
    final c = globalState.container;
    return _collectWithState(
      coreStatus: c.read(coreStatusProvider),
      isStart: c.read(isStartProvider),
      realTun: c.read(realTunEnableProvider),
      patchConfig: c.read(patchClashConfigProvider),
      netProps: c.read(networkSettingProvider),
      startupFailure: c.read(coreStartupFailureProvider),
    );
  }

  static Future<ServiceStatusSnapshot> _collectWithState({
    required CoreStatus coreStatus,
    required bool isStart,
    required bool realTun,
    required PatchClashConfig patchConfig,
    required NetworkProps netProps,
    required CoreStartupFailure? startupFailure,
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

    if (Platform.isWindows) {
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
      dynamicDnsSummary = realTun ? 'Wintun 虚拟网卡隧道解析活跃' : '默认系统解析器';
    } else if (!Platform.isAndroid) {
      hostArch = await _runShortCmd('/usr/bin/uname', ['-m']);
    }
    if (Platform.isMacOS) {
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

    final core = coreController;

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
          : 'system',
      systemProxy: netProps.systemProxy,
      routingMode: patchConfig.mode.name,
      mixedPort: patchConfig.mixedPort,
      activeCorePath: core.activeCoreExecutablePath ?? '',
      isPrivilegedActive: core.isPrivilegedHelperActive,
      lastPrivilegedError: core.lastPrivilegedStartError,
      bundledAppArchs: bundledAppArchs,
      bundledCoreArchs: bundledCoreArchs,
      helperStatusSummary: helperStatusSummary,
      utunInterfaces: utunInterfaces,
      dynamicDnsSummary: dynamicDnsSummary,
      startupFailureDetail: startupFailure?.rawError,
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
    globalState.showNotifier('完整诊断报告已复制，可直接粘贴发送给开发者');
  }
}

Future<void> showServiceDiagnosticsSheet(BuildContext context) async {
  await showSheet(
    context: context,
    props: const SheetProps(isScrollControlled: true, maxWidth: 760),
    builder: (_) => const AdaptiveSheetScaffold(
      title: '服务运行状态与问题日志',
      body: ServiceDiagnosticsBody(),
    ),
  );
}

class ServiceDiagnosticsBody extends ConsumerStatefulWidget {
  const ServiceDiagnosticsBody({super.key});

  @override
  ConsumerState<ServiceDiagnosticsBody> createState() =>
      _ServiceDiagnosticsBodyState();
}

class _ServiceDiagnosticsBodyState
    extends ConsumerState<ServiceDiagnosticsBody> {
  DiagnosticLogFilter _filter = DiagnosticLogFilter.all;
  ServiceStatusSnapshot? _snapshot;
  bool _loadingSnapshot = true;
  bool _exporting = false;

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
    final snap = await ServiceDiagnostics.collectSnapshot(ref);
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
      DiagnosticLogFilter.tunAndPrivilege => all
          .where(
            (e) =>
                e.source == ServiceLogSource.tun ||
                e.source == ServiceLogSource.privilege ||
                e.source == ServiceLogSource.ipc,
          )
          .toList(),
    };
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final coreStatus = ref.watch(coreStatusProvider);
    final realTun = ref.watch(realTunEnableProvider);
    final isStart = ref.watch(isStartProvider);
    final netProps = ref.watch(networkSettingProvider);
    final entries = _filteredEntries();
    final snap = _snapshot;

    final defaultTunName = Platform.isWindows ? 'Wintun' : 'utun';
    return LayoutBuilder(
      builder: (context, constraints) {
        final compactHeight = constraints.maxHeight < 520;
        final headerControls = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  '遇到连接或深度代理异常时，一键导出或复制报告发给技术支持即可直接定位（自动隐藏订阅链接与节点密码）。',
                  style: textTheme.bodySmall?.copyWith(
                    color: cs.onSurfaceVariant,
                  ),
                ),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FilledButton.icon(
                      key: const ValueKey('diag-export-file-btn'),
                      onPressed: _exporting
                          ? null
                          : () async {
                              setState(() => _exporting = true);
                              try {
                                await ServiceDiagnostics.exportDiagnosticFile();
                              } finally {
                                if (mounted) setState(() => _exporting = false);
                              }
                            },
                      icon: const Icon(Icons.download_rounded, size: 16),
                      label: Text(_exporting ? '正在导出…' : '导出问题日志 (.log)'),
                    ),
                    FilledButton.tonalIcon(
                      key: const ValueKey('diag-copy-report-btn'),
                      onPressed: () async {
                        await ServiceDiagnostics.copyDiagnosticReport();
                      },
                      icon: const Icon(Icons.content_copy_rounded, size: 15),
                      label: const Text('复制诊断报告'),
                    ),
                    IconButton(
                      tooltip: '刷新服务状态',
                      onPressed: _loadingSnapshot ? null : _refreshSnapshot,
                      icon: const Icon(Icons.refresh_rounded, size: 18),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: cs.surfaceContainerHighest.withValues(alpha: 0.42),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: cs.outlineVariant.withValues(alpha: 0.45),
                ),
              ),
              child: Wrap(
                spacing: 16,
                runSpacing: 10,
                children: [
                  _StatusMetricChip(
                    label: '代理内核',
                    value: coreStatus == CoreStatus.connected
                        ? (coreController.isPrivilegedHelperActive
                              ? '运行中 (特权Helper)'
                              : '运行中 (标准内核)')
                        : (coreStatus == CoreStatus.connecting
                              ? '连接中…'
                              : '未就绪'),
                    healthy: coreStatus == CoreStatus.connected,
                  ),
                  _StatusMetricChip(
                    label: '深度代理 (TUN)',
                    value: realTun
                        ? '已接管 (${snap?.utunInterfaces ?? defaultTunName})'
                        : '未开启',
                    healthy: realTun || !isStart,
                  ),
                  _StatusMetricChip(
                    label: '系统代理',
                    value: isStart && netProps.systemProxy ? '已开启' : '未开启',
                    healthy: true,
                  ),
                  _StatusMetricChip(
                    label: '设备与内核架构',
                    value: snap == null
                        ? '检测中…'
                        : '${snap.hostArch} | core:${snap.bundledCoreArchs}',
                    healthy: true,
                  ),
                ],
              ),
            ),
            if (snap != null &&
                (snap.lastPrivilegedError?.isNotEmpty == true ||
                    snap.startupFailureDetail?.isNotEmpty == true)) ...[
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: cs.errorContainer.withValues(alpha: 0.45),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  ServiceLogBuffer.redactSensitiveText(
                    snap.startupFailureDetail ?? snap.lastPrivilegedError ?? '',
                  ),
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.labelSmall?.copyWith(
                    color: cs.onErrorContainer,
                    fontFamily: 'monospace',
                  ),
                ),
              ),
            ],
            const SizedBox(height: 12),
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
                      ChoiceChip(
                        label: Text(
                          f == DiagnosticLogFilter.problems
                              ? '${f.label} (${serviceLogBuffer.problemCount})'
                              : f.label,
                        ),
                        selected: _filter == f,
                        onSelected: (_) => setState(() => _filter = f),
                        visualDensity: VisualDensity.compact,
                      ),
                  ],
                ),
                TextButton.icon(
                  onPressed: serviceLogBuffer.length == 0
                      ? null
                      : () {
                          serviceLogBuffer.clear();
                          setState(() {});
                        },
                  icon: const Icon(Icons.delete_sweep_outlined, size: 16),
                  label: const Text('清空记录'),
                ),
              ],
            ),
            const SizedBox(height: 8),
          ],
        );

        Widget buildLogBox({required bool shrinkWrap}) {
          return Container(
            constraints: shrinkWrap
                ? const BoxConstraints(minHeight: 160)
                : null,
            decoration: BoxDecoration(
              color: cs.surfaceContainerLow,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: cs.outlineVariant.withValues(alpha: 0.4),
              ),
            ),
            child: entries.isEmpty
                ? Padding(
                    padding: const EdgeInsets.all(20),
                    child: Center(
                      child: Text(
                        _filter == DiagnosticLogFilter.problems
                            ? '当前没有错误或告警记录，服务运行平稳'
                            : '暂无事件日志',
                        style: textTheme.bodySmall?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ),
                  )
                : ListView.separated(
                    shrinkWrap: shrinkWrap,
                    physics: shrinkWrap
                        ? const NeverScrollableScrollPhysics()
                        : null,
                    padding: const EdgeInsets.all(10),
                    itemCount: entries.length,
                    separatorBuilder: (_, _) => Divider(
                      height: 8,
                      color: cs.outlineVariant.withValues(alpha: 0.22),
                    ),
                    itemBuilder: (context, index) {
                      final entry = entries[index];
                      final color = switch (entry.level) {
                        LogLevel.error => cs.error,
                        LogLevel.warning => Colors.amber.shade600,
                        _ => cs.onSurfaceVariant,
                      };
                      return SelectableText(
                        entry.formatLine(redact: true),
                        style: textTheme.labelSmall?.copyWith(
                          color: color,
                          fontFamily: 'monospace',
                          height: 1.4,
                        ),
                      );
                    },
                  ),
          );
        }

        if (compactHeight) {
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
            children: [headerControls, buildLogBox(shrinkWrap: true)],
          );
        }
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              headerControls,
              Expanded(child: buildLogBox(shrinkWrap: false)),
            ],
          ),
        );
      },
    );
  }
}

class _StatusMetricChip extends StatelessWidget {
  final String label;
  final String value;
  final bool healthy;

  const _StatusMetricChip({
    required this.label,
    required this.value,
    required this.healthy,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final dotColor = healthy ? const Color(0xFF39C992) : cs.error;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 7,
          height: 7,
          decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle),
        ),
        const SizedBox(width: 6),
        Text(
          '$label: ',
          style: textTheme.labelSmall?.copyWith(color: cs.onSurfaceVariant),
        ),
        Flexible(
          child: Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: textTheme.labelSmall?.copyWith(
              color: cs.onSurface,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    );
  }
}

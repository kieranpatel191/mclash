import 'dart:io';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/custom/service_diagnostics.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/mclash_release.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

class CoreStartupFailure {
  final String rawError;
  final String hostArch;
  final List<String> coreArchs;

  const CoreStartupFailure({
    required this.rawError,
    required this.hostArch,
    required this.coreArchs,
  });

  factory CoreStartupFailure.diagnose({
    required String rawError,
    required String hostArch,
    required List<String> coreArchs,
  }) {
    return CoreStartupFailure(
      rawError: rawError.trim(),
      hostArch: hostArch.trim().toLowerCase(),
      coreArchs: coreArchs.map((e) => e.trim().toLowerCase()).toList(),
    );
  }

  bool get isCpuArchMismatch {
    final lower = rawError.toLowerCase();
    if (lower.contains('bad cpu type') ||
        lower.contains('exec format error') ||
        lower.contains('os error 193') ||
        lower.contains('os error 216') ||
        lower.contains('not a valid win32 application')) {
      return true;
    }
    if (hostArch.isEmpty || coreArchs.isEmpty) {
      return false;
    }
    if (hostArch == 'x86_64' || hostArch == 'amd64') {
      return !coreArchs.contains('x86_64') && !coreArchs.contains('amd64');
    }
    if (hostArch == 'arm64' || hostArch == 'aarch64') {
      return !coreArchs.contains('arm64') && !coreArchs.contains('aarch64');
    }
    return false;
  }

  String get title {
    if (isCpuArchMismatch) {
      final archLabel = (hostArch == 'x86_64' || hostArch == 'amd64')
          ? 'Intel (x86_64)'
          : hostArch;
      return '代理内核架构不匹配（当前设备为 $archLabel）';
    }
    return '代理内核未能正常启动';
  }

  String get userMessage {
    if (isCpuArchMismatch) {
      final coreLabel = coreArchs.isEmpty ? '不兼容架构' : coreArchs.join('/');
      if (Platform.isWindows) {
        return '当前安装的内核架构 ($coreLabel) 与本机 Windows 系统（$hostArch）不兼容，因此节点列表无法加载。请前往官网下载对应的 Windows 64 位安装包覆盖安装，已有订阅会自动保留。';
      }
      if (hostArch == 'x86_64' || hostArch == 'amd64') {
        return '当前安装的内核仅支持 $coreLabel，无法在 Intel (x86_64) Mac 上启动，因此节点列表无法加载。请前往官网下载 Intel 芯片版覆盖安装，已有订阅会自动保留。';
      }
      return '当前安装的内核仅支持 $coreLabel，与本机芯片（$hostArch）不匹配。请前往官网下载对应芯片版本覆盖安装。';
    }
    return '代理内核进程未能就绪，节点列表与系统代理暂时无法工作。请点击「重试启动内核」，若仍失败可前往官网下载最新安装包。';
  }
}

class CoreStartupGuardNotifier extends Notifier<CoreStartupFailure?> {
  @override
  CoreStartupFailure? build() => null;

  Future<CoreStartupFailure> recordStartupFailure(
    String rawError, {
    String? hostArchOverride,
    List<String>? coreArchsOverride,
  }) async {
    String hostArch = hostArchOverride ?? '';
    List<String> coreArchs = coreArchsOverride ?? const [];

    if (hostArch.isEmpty && Platform.isWindows) {
      final pa =
          (Platform.environment['PROCESSOR_ARCHITECTURE'] ?? '').trim().toLowerCase();
      hostArch = pa == 'arm64' ? 'arm64' : 'x86_64';
    } else if (hostArch.isEmpty && system.isDesktop && !Platform.isWindows) {
      try {
        final res = await Process.run('uname', ['-m']);
        if (res.exitCode == 0) {
          hostArch = (res.stdout as String).trim();
        }
      } catch (_) {}
    }

    if (coreArchsOverride == null && Platform.isMacOS) {
      try {
        final execPath = await system.getCoreExecutablePath();
        final res = await Process.run('/usr/bin/lipo', ['-archs', execPath]);
        if (res.exitCode == 0) {
          coreArchs = (res.stdout as String)
              .trim()
              .split(RegExp(r'\s+'))
              .where((s) => s.isNotEmpty)
              .toList();
        }
      } catch (_) {}
    }

    final failure = CoreStartupFailure.diagnose(
      rawError: rawError,
      hostArch: hostArch,
      coreArchs: coreArchs,
    );
    commonPrint.log(
      '[CoreStartupGuard] ${failure.title} | host=${failure.hostArch} '
      'core=${failure.coreArchs.join(",")} | detail=${failure.rawError}',
      logLevel: LogLevel.error,
    );
    state = failure;
    return failure;
  }

  void clear() {
    if (state != null) {
      state = null;
    }
  }
}

final coreStartupFailureProvider =
    NotifierProvider<CoreStartupGuardNotifier, CoreStartupFailure?>(
      CoreStartupGuardNotifier.new,
    );

class CoreStartupErrorBanner extends ConsumerWidget {
  final EdgeInsetsGeometry? margin;

  const CoreStartupErrorBanner({super.key, this.margin});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final coreStatus = ref.watch(coreStatusProvider);
    final failure = ref.watch(coreStartupFailureProvider);
    if (coreStatus == CoreStatus.connected || failure == null) {
      return const SizedBox.shrink();
    }

    final isConnecting = coreStatus == CoreStatus.connecting;
    final colorScheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bgColor = isDark
        ? const Color(0xFF231617)
        : colorScheme.errorContainer.withValues(alpha: 0.55);
    final borderColor = isDark
        ? const Color(0xFFE07A68).withValues(alpha: 0.65)
        : colorScheme.error.withValues(alpha: 0.45);
    final titleColor = isDark ? const Color(0xFFFFD8D1) : colorScheme.onErrorContainer;
    final bodyColor = isDark
        ? const Color(0xFFE9C3BC)
        : colorScheme.onErrorContainer.withValues(alpha: 0.88);

    return Container(
      key: const ValueKey('core-startup-error-banner'),
      margin: margin ?? const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Icon(
                Icons.warning_amber_rounded,
                size: 19,
                color: isDark ? const Color(0xFFF28B78) : colorScheme.error,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  failure.title,
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    color: titleColor,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            failure.userMessage,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: bodyColor,
              height: 1.45,
            ),
          ),
          if (failure.rawError.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              failure.rawError,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: bodyColor.withValues(alpha: 0.72),
                fontFamily: 'monospace',
              ),
            ),
          ],
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.tonalIcon(
                key: const ValueKey('core-startup-retry-btn'),
                onPressed: isConnecting
                    ? null
                    : () {
                        ref.read(coreActionProvider.notifier).restartCore();
                      },
                icon: Icon(
                  isConnecting ? Icons.sync : Icons.refresh_rounded,
                  size: 16,
                ),
                label: Text(isConnecting ? '正在重试…' : '重试启动内核'),
              ),
              OutlinedButton.icon(
                key: const ValueKey('core-startup-export-log-btn'),
                onPressed: () {
                  showServiceDiagnosticsSheet(context);
                },
                icon: const Icon(Icons.receipt_long_outlined, size: 15),
                label: const Text('导出问题日志'),
              ),
              OutlinedButton.icon(
                key: const ValueKey('core-startup-download-btn'),
                onPressed: () {
                  launchUrl(MclashRelease.website);
                },
                icon: const Icon(Icons.open_in_new_rounded, size: 15),
                label: Text(
                  failure.isCpuArchMismatch ? '前往官网下载对应芯片版' : '前往官网获取最新版',
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

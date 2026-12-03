import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/custom/ai_shield/ai_shield_provider.dart';
import 'package:fl_clash/custom/core_startup_guard.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/action.dart';
import 'package:fl_clash/providers/app.dart';
import 'package:fl_clash/providers/config.dart';
import 'package:fl_clash/providers/state.dart';
import 'package:fl_clash/state.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class CoreManager extends ConsumerStatefulWidget {
  final Widget child;

  const CoreManager({super.key, required this.child});

  @override
  ConsumerState<CoreManager> createState() => _CoreContainerState();
}

class _CoreContainerState extends ConsumerState<CoreManager>
    with CoreEventListener {
  final List<DateTime> _recentAutoHealAttempts = <DateTime>[];
  bool _autoHealing = false;
  @override
  Widget build(BuildContext context) {
    return widget.child;
  }

  @override
  void initState() {
    super.initState();
    coreEventManager.addListener(this);
    ref.listenManual(currentProfileIdProvider, (prev, next) {
      if (prev != next) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          if (ref
              .read(aiShieldRuntimeProvider.notifier)
              .consumeSetupHandledForProfile(next)) {
            return;
          }
          ref.read(setupActionProvider.notifier).fullSetup();
        });
      }
    });
    ref.listenManual(updateParamsProvider, (prev, next) {
      if (prev != next) {
        ref.read(setupActionProvider.notifier).updateConfigDebounce();
      }
    });
    ref.listenManual(appSettingProvider.select((state) => state.openLogs), (
      prev,
      next,
    ) {
      if (next) {
        coreController.startLog();
      } else {
        coreController.stopLog();
      }
    }, fireImmediately: true);
  }

  @override
  Future<void> dispose() async {
    coreEventManager.removeListener(this);
    super.dispose();
  }

  @override
  Future<void> onDelay(Delay delay) async {
    super.onDelay(delay);
    final proxiesAction = ref.read(proxiesActionProvider.notifier);
    proxiesAction.setDelay(delay);
    debouncer.call(FunctionTag.updateDelay, () async {
      proxiesAction.updateGroupsDebounce();
    }, duration: const Duration(milliseconds: 5000));
  }

  @override
  void onLog(Log log) {
    serviceLogBuffer.record(log.payload, level: log.logLevel);
    if (ref.read(appSettingProvider).openLogs) {
      ref.read(logsProvider.notifier).add(log);
      if (log.logLevel == LogLevel.error) {
        globalState.showNotifier(log.payload);
      }
    }
    super.onLog(log);
  }

  @override
  void onRequest(TrackerInfo trackerInfo) async {
    ref.read(requestsProvider.notifier).addRequest(trackerInfo);
    super.onRequest(trackerInfo);
  }

  @override
  Future<void> onLoaded(String providerName) async {
    final ref = globalState.container;
    ref
        .read(providersProvider.notifier)
        .setProvider(await coreController.getExternalProvider(providerName));
    debouncer.call(FunctionTag.loadedProvider, () async {
      ref.read(proxiesActionProvider.notifier).updateGroupsDebounce();
    }, duration: const Duration(milliseconds: 5000));
    super.onLoaded(providerName);
  }

  @override
  Future<void> onCrash(String message) async {
    if (ref.read(coreStatusProvider) != CoreStatus.connected) {
      return;
    }
    final setupNotifier = ref.read(setupActionProvider.notifier);
    final hadRunIntent =
        ref.read(isStartProvider) || setupNotifier.hasRunIntent;
    commonPrint.log(
      '[CORE-CRASH] 内核连接中断 ($message, hadRunIntent=$hadRunIntent)',
      logLevel: LogLevel.error,
    );
    ref.read(coreStatusProvider.notifier).value = CoreStatus.disconnected;
    setupNotifier.clearRuntime();
    final postClearGen = setupNotifier.runGeneration;
    await coreController.shutdown(false);
    super.onCrash(message);

    if (!mounted) return;
    if (hadRunIntent && !_autoHealing) {
      _autoHealing = true;
      try {
        while (mounted && setupNotifier.hasRunIntent) {
          final now = DateTime.now();
          _recentAutoHealAttempts.removeWhere(
            (t) => now.difference(t) > const Duration(minutes: 5),
          );
          if (_recentAutoHealAttempts.length >= 2) {
            break;
          }
          _recentAutoHealAttempts.add(now);
          final attemptIndex = _recentAutoHealAttempts.length;
          commonPrint.log(
            '[SELF-HEAL] 正在执行有界内核自动自愈恢复 (第 $attemptIndex/2 次)…',
            logLevel: LogLevel.warning,
          );
          final backoffMs = attemptIndex == 1 ? 1200 : 2800;
          await Future<void>.delayed(Duration(milliseconds: backoffMs));
          // Abort auto-heal only if user explicitly cancelled run intent.
          if (!mounted || !setupNotifier.hasRunIntent) {
            return;
          }
          if (attemptIndex == 1 &&
              setupNotifier.runGeneration != postClearGen &&
              ref.read(isStartProvider)) {
            return;
          }
          final recovered = await ref
              .read(coreActionProvider.notifier)
              .restartCore(true);
          if (recovered && ref.read(isStartProvider)) {
            commonPrint.log('[SELF-HEAL] 内核与代理服务已自动恢复在线');
            return;
          }
        }
      } finally {
        _autoHealing = false;
      }
    }

    await ref
        .read(coreStartupFailureProvider.notifier)
        .recordStartupFailure('Core runtime crashed: $message');
    if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed &&
        mounted) {
      context.showNotifier('代理内核意外中断，可点击重试或导出问题日志');
    }
  }
}

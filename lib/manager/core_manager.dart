import 'dart:async';
import 'dart:io';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/custom/ai_shield/ai_shield_compiler.dart';
import 'package:fl_clash/custom/ai_shield/ai_shield_provider.dart';
import 'package:fl_clash/custom/ai_shield/windows_wfp_guard.dart';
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
  Timer? _runtimeWatchdogTimer;
  @override
  Widget build(BuildContext context) {
    return widget.child;
  }

  @override
  void initState() {
    super.initState();
    coreEventManager.addListener(this);
    if (!Platform.environment.containsKey('FLUTTER_TEST')) {
      _runtimeWatchdogTimer = Timer.periodic(
        const Duration(seconds: 45),
        (_) {
          if (!mounted || _autoHealing) return;
          unawaited(
            ref
                .read(coreActionProvider.notifier)
                .ensureRuntimeHealthy(reason: 'periodic-45s'),
          );
        },
      );
    }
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
    ref.listenManual(
      isStartProvider,
      (_, _) => _reconcileWindowsWfpGuard(),
    );
    ref.listenManual(
      realTunEnableProvider,
      (_, _) => _reconcileWindowsWfpGuard(),
    );
    ref.listenManual(
      inPrivilegeEscalationProvider,
      (_, _) => _reconcileWindowsWfpGuard(),
    );
    ref.listenManual(
      patchClashConfigProvider.select((state) => state.tun.enable),
      (_, _) => _reconcileWindowsWfpGuard(),
    );
    ref.listenManual(
      aiShieldLiveSummaryProvider.select((state) => state.enabled),
      (_, _) => _reconcileWindowsWfpGuard(),
    );
    ref.listenManual(
      aiShieldConfigProvider.select((state) => state.strictFailClosed),
      (_, _) => _reconcileWindowsWfpGuard(),
      fireImmediately: true,
    );
  }

  void _reconcileWindowsWfpGuard({bool force = false}) {
    if (!mounted || !system.isWindows) return;
    final setupNotifier = ref.read(setupActionProvider.notifier);
    final aiEnabled = ref.read(aiShieldLiveSummaryProvider).enabled;
    final strictFailClosed = ref.read(aiShieldConfigProvider).strictFailClosed;
    final directive = computeWindowsWfpGuardDirective(
      isWindows: system.isWindows,
      isStart: ref.read(isStartProvider),
      hasRunIntent: setupNotifier.hasRunIntent,
      inPrivilegeEscalation: ref.read(inPrivilegeEscalationProvider),
      realTunEnable: ref.read(realTunEnableProvider),
      configTunEnable: ref.read(patchClashConfigProvider).tun.enable,
      aiShieldEnabled: aiEnabled,
      strictFailClosed: strictFailClosed,
    );
    WindowsWfpFailClosedController.instance.reconcile(
      directive,
      force: force,
    );
  }

  Future<void> _awaitWindowsPrivilegedHelperReady(
    SetupAction setupNotifier,
  ) async {
    if (!system.isWindows) return;
    final wantsPrivilegedTun =
        ref.read(patchClashConfigProvider).tun.enable ||
        ref.read(beginnerHomeProvider).preferredMode == 'deep';
    if (!wantsPrivilegedTun) return;
    if (await system.checkIsAdmin()) return;

    // Wait silently for Windows SCM FailureActions (1.5s) or unprivileged
    // StartService wakeup so crash recovery never pops UAC or downgrades TUN.
    if (windows != null) {
      final woke = await windows!.tryWakeInstalledService(
        maxWait: const Duration(milliseconds: 6200),
      );
      if (woke) return;
    } else {
      final deadline = DateTime.now().add(const Duration(milliseconds: 6200));
      while (mounted &&
          setupNotifier.hasRunIntent &&
          DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 500));
        if (await system.checkIsAdmin()) {
          return;
        }
      }
    }
  }

  @override
  Future<void> dispose() async {
    _runtimeWatchdogTimer?.cancel();
    _runtimeWatchdogTimer = null;
    coreEventManager.removeListener(this);
    super.dispose();
  }

  @override
  Future<void> onDelay(Delay delay) async {
    super.onDelay(delay);
    final val = delay.value ?? 0;
    if (val > 0) {
      NetworkConnectivityGuard.instance.markPositiveProbe(delay.name);
    } else if (val < 0) {
      final aiSummary = ref.read(aiShieldLiveSummaryProvider);
      final isProtectedAiNode =
          aiSummary.enabled &&
          (delay.name == aiSummary.pinnedNode ||
              delay.name == aiSummary.activeExitNode);
      final prevHealth = ref.read(
        delayProvider(proxyName: delay.name, testUrl: kAiShieldHealthUrl),
      );
      final prevGeneral = ref.read(
        delayProvider(proxyName: delay.name, testUrl: null),
      );
      final hadHealthyDelay =
          (prevHealth != null && prevHealth > 0) ||
          (prevGeneral != null && prevGeneral > 0);
      if (!NetworkConnectivityGuard.instance.shouldAcceptNegativeDelay(
        proxyName: delay.name,
        url: delay.url,
        isProtectedAiNode: isProtectedAiNode,
        hadHealthyDelay: hadHealthyDelay,
      )) {
        return;
      }
    }
    final proxiesAction = ref.read(proxiesActionProvider.notifier);
    proxiesAction.setDelay(delay);
    debouncer.call(FunctionTag.updateDelay, () async {
      proxiesAction.updateGroupsDebounce();
    }, duration: const Duration(milliseconds: 5000));
  }

  @override
  void onLog(Log log) {
    final recorded = serviceLogBuffer.record(log.payload, level: log.logLevel);
    if (!recorded) {
      return;
    }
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
          if (_recentAutoHealAttempts.length >= 6) {
            break;
          }
          _recentAutoHealAttempts.add(now);
          final attemptIndex = _recentAutoHealAttempts.length;
          commonPrint.log(
            '[SELF-HEAL] 正在执行有界内核自动自愈恢复 (第 $attemptIndex/6 次)…',
            logLevel: LogLevel.warning,
          );
          final backoffMs = switch (attemptIndex) {
            1 => 1200,
            2 => 2500,
            3 => 5000,
            4 => 10000,
            5 => 20000,
            _ => 35000,
          };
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
          coreController.preparePrivilegedAttempt();
          await _awaitWindowsPrivilegedHelperReady(setupNotifier);
          if (!mounted || !setupNotifier.hasRunIntent) {
            return;
          }
          final recovered = await setupNotifier.runPreservingIntent(
            () => ref.read(coreActionProvider.notifier).restartCore(true),
          );
          if (recovered && ref.read(isStartProvider)) {
            _reconcileWindowsWfpGuard(force: true);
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

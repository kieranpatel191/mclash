import 'dart:async';
import 'dart:io';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/custom/ai_shield/ai_shield_conflict.dart';
import 'package:fl_clash/custom/ai_shield/ai_shield_models.dart';
import 'package:fl_clash/custom/ai_shield/ai_shield_provider.dart';
import 'package:fl_clash/custom/ai_shield/windows_wfp_guard.dart';
import 'package:fl_clash/custom/app_updater.dart';
import 'package:fl_clash/custom/core_startup_guard.dart';
import 'package:fl_clash/custom/host_proxy_radar.dart';
import 'package:fl_clash/custom/smart_proxy/smart_proxy.dart';
import 'package:fl_clash/database/database.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/models/mclash_release.dart';
import 'package:fl_clash/plugins/app.dart';
import 'package:fl_clash/plugins/service.dart';
import 'package:fl_clash/providers/lane_routes.dart';
import 'package:fl_clash/providers/global_route.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show mapEquals, visibleForTesting;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:url_launcher/url_launcher.dart';

part 'generated/action.g.dart';

@Riverpod(keepAlive: true)
class CommonAction extends _$CommonAction {
  int _backgroundTrafficTick = 0;

  @override
  void build() {}

  void updateStart() {
    ref
        .read(setupActionProvider.notifier)
        .updateStatus(!ref.read(isStartProvider));
  }

  void updateSpeedStatistics() {
    ref
        .read(appSettingProvider.notifier)
        .update((state) => state.copyWith(showTrayTitle: !state.showTrayTitle));
  }

  void updateMode() {
    final mode = ref.read(patchClashConfigProvider).mode;
    final index = Mode.values.indexWhere((item) => item == mode);
    if (index == -1) return;
    final nextIndex = index + 1 > Mode.values.length - 1 ? 0 : index + 1;
    // 复用 changeMode：切到 global 时会联动选组并触发 IP 重新检测，
    // 避免“模式切了但选组没切”的状态不一致。
    ref.read(setupActionProvider.notifier).changeMode(Mode.values[nextIndex]);
  }

  void updateRunTime() {
    final startTime = ref.read(setupActionProvider.notifier).startTime;
    if (startTime != null) {
      if (!Platform.environment.containsKey('FLUTTER_TEST') &&
          system.isDesktop &&
          !(window?.isCurrentlyVisible ?? true) &&
          ref.read(runTimeProvider) != null) {
        return;
      }
      final startTimeStamp = startTime.millisecondsSinceEpoch;
      final nowTimeStamp = DateTime.now().millisecondsSinceEpoch;
      ref.read(runTimeProvider.notifier).value = nowTimeStamp - startTimeStamp;
    } else {
      ref.read(runTimeProvider.notifier).value = null;
    }
  }

  Future<void> updateTraffic() async {
    final isHiddenDesktop =
        !Platform.environment.containsKey('FLUTTER_TEST') &&
        system.isDesktop &&
        !(window?.isCurrentlyVisible ?? true);
    if (isHiddenDesktop) {
      if (!ref.read(appSettingProvider).showTrayTitle) {
        return;
      }
      _backgroundTrafficTick++;
      if (_backgroundTrafficTick.isOdd) {
        return;
      }
    }
    final onlyStatisticsProxy = ref.read(
      appSettingProvider.select((state) => state.onlyStatisticsProxy),
    );
    final traffic = await coreController.getTraffic(onlyStatisticsProxy);
    ref.read(trafficsProvider.notifier).addTraffic(traffic);
    if (!isHiddenDesktop) {
      ref.read(totalTrafficProvider.notifier).value = await coreController
          .getTotalTraffic(onlyStatisticsProxy);
    }
  }

  Future<void> autoCheckUpdate() async {
    if (!ref.read(appSettingProvider).autoCheckUpdate) return;
    try {
      final res = await ref
          .read(appUpdateProvider.notifier)
          .checkForUpdate(silent: true);
      await checkUpdateResultHandle(data: res);
    } catch (_) {
      commonPrint.log('Mclash update check failed', logLevel: LogLevel.warning);
    }
  }

  Future<void> checkUpdateResultHandle({
    MclashRelease? data,
    bool isUser = false,
  }) async {
    if (data != null) {
      final tagName = data.version;
      final submits = data.notes
          .split('\n')
          .where((line) => line.trim().isNotEmpty);
      final context = globalState.navigatorKey.currentContext;
      if (context == null || !context.mounted) return;
      final textTheme = context.textTheme;
      final canInApp = ref.read(appUpdateProvider).canDirectDownload;
      final res = await globalState.showMessage(
        title: currentAppLocalizations.discoverNewVersion,
        message: TextSpan(
          text: '$tagName \n',
          style: textTheme.headlineSmall,
          children: [
            TextSpan(text: '\n', style: textTheme.bodyMedium),
            for (final submit in submits)
              TextSpan(text: '- $submit \n', style: textTheme.bodyMedium),
          ],
        ),
        confirmText: canInApp ? '一键下载并校验更新' : currentAppLocalizations.goDownload,
        cancelText: isUser ? null : currentAppLocalizations.noLongerRemind,
      );
      if (res == true) {
        final latestCtx = globalState.navigatorKey.currentContext;
        if (canInApp && latestCtx != null && latestCtx.mounted) {
          unawaited(
            ref.read(appUpdateProvider.notifier).downloadAndInstall(
              autoLaunch: true,
            ),
          );
          await showAppUpdateSheet(latestCtx, triggerCheckIfIdle: false);
        } else {
          launchUrl(MclashRelease.website);
        }
      } else if (!isUser && res == false) {
        ref
            .read(appSettingProvider.notifier)
            .update((state) => state.copyWith(autoCheckUpdate: false));
      }
    } else if (isUser) {
      globalState.showMessage(
        title: currentAppLocalizations.checkUpdate,
        message: TextSpan(text: currentAppLocalizations.checkUpdateError),
      );
    }
  }
}

@Riverpod(keepAlive: true)
class SetupAction extends _$SetupAction {
  final CoreController? _injectedCore;
  final System? _systemOverride;
  CoreController get _core => _injectedCore ?? coreController;
  System get _system => _systemOverride ?? system;
  SetupAction({CoreController? core, System? systemOverride})
    : _injectedCore = core,
      _systemOverride = systemOverride;

  Timer? _updateTimer;
  DateTime? startTime;
  int _setupGeneration = 0;
  Future<void> _setupWriteTail = Future.value();
  Future<bool>? _pendingSetup;
  int _activeStatusUpdates = 0;
  Completer<void>? _statusUpdateIdle;
  int? _pendingSetupGeneration;
  int? _pendingSetupProfile;
  bool _pendingSetupForce = false;
  bool _needsAdminRestart = false;
  bool _inPrivilegeEscalation = false;
  bool _desiredStart = false;
  bool _appliedTunEnable = false;
  Mode? _appliedOutboundMode;
  Mode? _stagingAiOutboundMode;
  bool _appliedAiDedicatedIngress = false;
  String? _lastSetupError;
  int _runGeneration = 0;
  int _modeGeneration = 0;
  int _preserveRunIntentDepth = 0;
  Future<void> _listenerTail = Future.value();

  String? get lastSetupError => _lastSetupError;
  bool get isPreservingRunIntent => _preserveRunIntentDepth > 0;
  bool get hasActiveStatusTransaction =>
      _activeStatusUpdates > 0 || _pendingSetup != null;

  Future<T> runPreservingIntent<T>(Future<T> Function() action) async {
    _preserveRunIntentDepth++;
    try {
      return await action();
    } finally {
      _preserveRunIntentDepth--;
    }
  }

  void setRunIntent(bool start) {
    _desiredStart = start;
    _runGeneration++;
  }

  @visibleForTesting
  void recordAppliedTunForTest(bool value) {
    _appliedTunEnable = value;
  }

  bool get isStart => startTime != null && startTime!.isBeforeNow;

  @override
  void build() {
    ref.listen(currentProfileIdProvider, (_, _) => _setupGeneration++);
    ref.listen(beginnerHomeProvider, (_, _) => _setupGeneration++);
    ref.listen(
      aiShieldRuntimeProvider.select(
        (s) => (s.quarantinedProxies.length, s.purityByProxy.length),
      ),
      (_, _) => _setupGeneration++,
    );
    ref.listen(patchClashConfigProvider, (_, _) => _setupGeneration++);
    ref.listen(selectedMapProvider, (_, _) => _setupGeneration++);
    ref.listen(
      networkSettingProvider.select(
        (state) => (
          state.routeMode,
          state.appendSystemDns,
          state.autoSetSystemDns,
        ),
      ),
      (_, _) => _setupGeneration++,
    );
  }

  SetupParams get _setupParams {
    final selectedMap = ref.read(selectedMapProvider);
    final testUrl = ref.read(
      appSettingProvider.select((state) => state.testUrl),
    );
    return SetupParams(selectedMap: selectedMap, testUrl: testUrl);
  }

  void fullSetup() {
    if (!ref.read(initProvider)) return;
    ref.read(delayDataSourceProvider.notifier).value = {};
    applyProfile(force: true);
    ref.read(logsProvider.notifier).value = FixedList(500);
    ref.read(requestsProvider.notifier).value = FixedList(500);
  }

  Future<bool> _setListener(bool start, int generation) {
    final result = _listenerTail.then((_) async {
      if (generation != _runGeneration || start != _desiredStart) return false;
      return start ? _core.startListener() : _core.stopListener();
    });
    _listenerTail = result.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    return result;
  }

  Future<bool> _handleStart() async {
    final generation = _runGeneration;
    if (!ref.read(suspendProvider)) {
      final started = await _setListener(true, generation);
      if (generation != _runGeneration || !_desiredStart) return false;
      if (!started) {
        clearRuntime();
        return false;
      }
    }
    if (generation != _runGeneration || !_desiredStart) return false;
    startTime ??= DateTime.now();
    ref.read(realTunEnableProvider.notifier).value = _appliedTunEnable;
    //The local status must be updated when performing the run task
    ref.read(commonActionProvider.notifier).updateRunTime();
    ref.read(commonActionProvider.notifier).updateTraffic();
    _updateTimer?.cancel();
    ref.onDispose(() {
      _updateTimer?.cancel();
      _updateTimer = null;
    });
    _updateTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!ref.mounted) {
        timer.cancel();
        return;
      }
      ref.read(commonActionProvider.notifier).updateRunTime();
      ref.read(commonActionProvider.notifier).updateTraffic();
    });
    return true;
  }

  Future _updateStartTime() async {
    startTime = await service?.getRunTime();
  }

  bool get hasRunIntent => _desiredStart;

  int get runGeneration => _runGeneration;

  Future<void> handleSuspendChanged(bool suspended) async {
    if (!_desiredStart) return;
    final generation = _runGeneration;
    if (suspended) {
      ref.read(realTunEnableProvider.notifier).value = false;
      await _setListener(false, generation);
      return;
    }
    final started = await _setListener(true, generation);
    if (generation != _runGeneration || !_desiredStart) return;
    if (!started) {
      commonPrint.log(
        '[TUN] 网络环境恢复后监听器重启未就绪，自动触发完整配置重装恢复',
        logLevel: LogLevel.warning,
      );
      await updateStatus(true, isInit: true);
      return;
    }
    ref.read(realTunEnableProvider.notifier).value = _appliedTunEnable;
  }

  Future handleStop() async {
    _desiredStart = false;
    clearRuntime();
    await WindowsWfpFailClosedController.instance.disarmOnExit();
    await _setListener(false, _runGeneration);
  }

  void clearRuntime() {
    _runGeneration++;
    cancelPendingSetup();
    startTime = null;
    _appliedTunEnable = false;
    _appliedOutboundMode = null;
    _appliedAiDedicatedIngress = false;
    globalState.lastConfigMd5 = null;
    _updateTimer?.cancel();
    _updateTimer = null;
    ref.read(runTimeProvider.notifier).value = null;
    ref.read(realTunEnableProvider.notifier).value = false;
    ref.read(activeLaneRoutesProvider.notifier).replace(const {});
  }

  void cancelPendingSetup() {
    _setupGeneration++;
  }

  bool get hasPendingSetup => _pendingSetup != null;

  Future<void> initStatus() async {
    if (!globalState.needInitStatus) {
      commonPrint.log('init status cancel');
      return;
    }
    commonPrint.log('init status');
    if (system.isAndroid) {
      await _updateStartTime();
    }
    final status = isStart == true
        ? true
        : ref.read(appSettingProvider).autoRun;
    if (status == true) {
      await updateStatus(true, isInit: true);
      // 开机自启 / 自动连接恢复时，若当前处于新手首页且保存了对应档位节点，自动恢复 SmartProxy 后台巡检。
      if (ref.read(isStartProvider) &&
          ref.read(currentPageLabelProvider) == PageLabel.home) {
        final pid = ref.read(currentProfileIdProvider);
        if (pid != null) {
          final homeProps = ref.read(beginnerHomeProvider);
          final preset = homeProps.profiles['$pid'];
          final isDeep = ref.read(realTunEnableProvider);
          final target = isDeep ? preset?.deep : preset?.daily;
          if (target != null) {
            ref
                .read(smartProxyProbeControllerProvider)
                .activate(
                  isDeep ? SmartProxyPolicy.deep : SmartProxyPolicy.daily,
                  target,
                );
          }
        }
      }
    } else {
      await applyProfile(force: true);
    }
  }

  Future<T> withStatusTransaction<T>(Future<T> Function() action) async {
    _activeStatusUpdates++;
    _statusUpdateIdle ??= Completer<void>();
    try {
      return await action();
    } finally {
      _activeStatusUpdates--;
      if (_activeStatusUpdates == 0) {
        _statusUpdateIdle?.complete();
        _statusUpdateIdle = null;
      }
    }
  }

  bool isStandaloneAiBootstrapProfile([Profile? profile]) {
    final target = profile ?? ref.read(currentProfileProvider);
    if (target == null) return false;
    final bootstrapId =
        ref.read(beginnerHomeProvider).aiShield.standaloneBootstrapProfileId;
    return (bootstrapId != null && target.id == bootstrapId) ||
        target.label == 'AI 独立代理底座';
  }

  Future<bool> setTunEnabledAtomically(
    bool enable, {
    bool promptOnAiShield = true,
  }) async {
    if (_inPrivilegeEscalation) return false;
    if (!enable &&
        promptOnAiShield &&
        ref.read(aiShieldLiveSummaryProvider).enabled) {
      final confirmed = await globalState.showMessage(
        title: '关闭虚拟网卡将降低 AI 护航防漏等级',
        message: const TextSpan(
          text:
              'AI 护航依赖虚拟网卡（深度代理 TUN）全机拦截 Claude、Cursor 与命令行工具以杜绝真实 IP 泄露。\n\n确定仍要关闭虚拟网卡吗？',
        ),
        confirmText: '仍关闭虚拟网卡',
        cancelText: '保持开启（推荐）',
      );
      if (confirmed != true) return false;
    }

    if (!isStart) {
      ref
          .read(patchClashConfigProvider.notifier)
          .update((state) => state.copyWith.tun(enable: enable));
      ref
          .read(beginnerHomeProvider.notifier)
          .update(
            (state) => state.copyWith(preferredMode: enable ? 'deep' : 'daily'),
          );
      if (enable) {
        ref
            .read(networkSettingProvider.notifier)
            .update((state) => state.copyWith(systemProxy: false));
      }
      return true;
    }

    return withStatusTransaction(() async {
      final prevSysProxy = ref.read(networkSettingProvider).systemProxy;
      final prevTun = ref.read(patchClashConfigProvider).tun.enable;
      final prevPreferred = ref.read(beginnerHomeProvider).preferredMode;
      if (enable) {
        ref
            .read(patchClashConfigProvider.notifier)
            .update((state) => state.copyWith.tun(enable: true));
        final applied = await applyProfileChecked(force: true, silence: true);
        final tunReady =
            applied &&
            ref.read(patchClashConfigProvider).tun.enable &&
            ref.read(realTunEnableProvider);
        if (!tunReady) {
          final fallbackTun = prevTun && ref.read(realTunEnableProvider);
          ref
              .read(patchClashConfigProvider.notifier)
              .update((state) => state.copyWith.tun(enable: fallbackTun));
          ref
              .read(networkSettingProvider.notifier)
              .update((state) => state.copyWith(systemProxy: prevSysProxy));
          ref
              .read(beginnerHomeProvider.notifier)
              .update((state) => state.copyWith(preferredMode: prevPreferred));
          return false;
        }
        ref
            .read(networkSettingProvider.notifier)
            .update((state) => state.copyWith(systemProxy: false));
        ref
            .read(beginnerHomeProvider.notifier)
            .update((state) => state.copyWith(preferredMode: 'deep'));
        final pid = ref.read(currentProfileIdProvider);
        if (pid != null && !isStandaloneAiBootstrapProfile()) {
          final preset = ref.read(beginnerHomeProvider).profiles['$pid'];
          final target = preset?.deep ?? preset?.daily;
          if (target != null) {
            ref
                .read(smartProxyProbeControllerProvider)
                .activate(SmartProxyPolicy.deep, target);
          }
        }
        return true;
      } else {
        ref
            .read(patchClashConfigProvider.notifier)
            .update((state) => state.copyWith.tun(enable: false));
        ref
            .read(beginnerHomeProvider.notifier)
            .update((state) => state.copyWith(preferredMode: 'daily'));
        if (!prevSysProxy &&
            ref.read(patchClashConfigProvider).mode == Mode.rule &&
            !isStandaloneAiBootstrapProfile()) {
          ref
              .read(networkSettingProvider.notifier)
              .update((state) => state.copyWith(systemProxy: true));
        }
        await applyProfileChecked(force: true, silence: true);
        final pid = ref.read(currentProfileIdProvider);
        if (pid != null && !isStandaloneAiBootstrapProfile()) {
          final target = ref.read(beginnerHomeProvider).profiles['$pid']?.daily;
          if (target != null) {
            ref
                .read(smartProxyProbeControllerProvider)
                .activate(SmartProxyPolicy.daily, target);
          }
        }
        return !ref.read(realTunEnableProvider);
      }
    });
  }

  Future<bool> updateStatus(bool isStart, {bool isInit = false}) async {
    return withStatusTransaction(
      () => _performUpdateStatus(isStart, isInit: isInit),
    );
  }

  Future<bool> _performUpdateStatus(bool isStart, {bool isInit = false}) async {
    final wasStarted = this.isStart;
    final keepIntentOnFailure = wasStarted || isPreservingRunIntent;
    setRunIntent(isStart);
    if (isStart) {
      if (!isInit) {
        final res = await ref
            .read(coreActionProvider.notifier)
            .tryStartCore(true);
        if (res != null) {
          if (!res && !keepIntentOnFailure) _desiredStart = false;
          return res;
        }
        if (!ref.read(initProvider)) {
          if (!keepIntentOnFailure) _desiredStart = false;
          return false;
        }
      } else {
        globalState.needInitStatus = false;
      }
      // 防止托盘 / 快捷键 / 自启动在曾点击「关闭代理」后进入「系统代理与 TUN 双关」的空转假连接态：
      // 只要当前是规则分流模式且非纯独立 AI 底座并存态，自动按 preferredMode 恢复接管。
      final curPatch = ref.read(patchClashConfigProvider);
      final curNet = ref.read(networkSettingProvider);
      if (curPatch.mode == Mode.rule &&
          !curNet.systemProxy &&
          !curPatch.tun.enable &&
          !isStandaloneAiBootstrapProfile()) {
        final preferDeep =
            ref.read(beginnerHomeProvider).preferredMode == 'deep';
        if (preferDeep) {
          ref
              .read(patchClashConfigProvider.notifier)
              .update((s) => s.copyWith.tun(enable: true));
        } else {
          ref
              .read(networkSettingProvider.notifier)
              .update((s) => s.copyWith(systemProxy: true));
        }
      }
      // 启动前自动检测主混合端口（:7890）、AI 专口（:27890）以及外部虚拟网卡（198.18.0.x）：
      // 若本机已运行 Clash Verge 等其他代理客户端，自动避让冲突端口并优雅降级至无冲突并存模式，
      // 杜绝双虚拟网卡抢路由断网或监听器 bind 冲突导致启动失败。
      if (!wasStarted &&
          !isPreservingRunIntent &&
          !Platform.environment.containsKey('FLUTTER_TEST')) {
        await reconcileStartupHostConflicts();
      }
      final applied = await applyProfileChecked(force: true, silence: !isInit);
      if (!applied || !_desiredStart) {
        if (!applied && !keepIntentOnFailure) _desiredStart = false;
        return false;
      }
      // If an inner privilege-escalation restart inside applyProfileChecked already
      // completed _handleStart(), avoid tearing down/recreating listeners twice.
      if (this.isStart &&
          _appliedTunEnable == ref.read(patchClashConfigProvider).tun.enable) {
        return true;
      }
      final started = await _handleStart();
      if (!started && !keepIntentOnFailure) _desiredStart = false;
      return started;
    } else {
      await handleStop();
      ref.read(transientMixedPortOverrideProvider.notifier).setOverride(null);
      ref.read(transientAiPortOverrideProvider.notifier).setOverride(null);
      _core.resetTraffic();
      ref.read(trafficsProvider.notifier).clear();
      ref.read(totalTrafficProvider.notifier).value = const Traffic();
      ref.read(runTimeProvider.notifier).value = null;
      ref.read(checkIpNumProvider.notifier).add();
      return true;
    }
  }

  @visibleForTesting
  Future<void> reconcileStartupHostConflicts({
    AiShieldConflictDetector? detector,
    Future<String?> Function({required bool mclashTunActive})?
        externalTunDetector,
    Future<int> Function({required Set<int> exclude})? cleanMixedPortFinder,
  }) async {
    final conflictDetector = detector ?? AiShieldConflictDetector();
    var hasExternalMainConflict = false;
    final homeProps = ref.read(beginnerHomeProvider);
    final configuredAiPort = homeProps.aiShield.dedicatedPort;

    if (ref.read(transientMixedPortOverrideProvider) == null) {
      final configuredMixed = ref.read(patchClashConfigProvider).mixedPort;
      final mainConflict = await conflictDetector.inspect(
        port: configuredMixed,
        ownedByMclash: _core.isPrivilegedHelperActive && isStart,
      );
      if (mainConflict.hasConflict) {
        hasExternalMainConflict = true;
        final findCleanMixed =
            cleanMixedPortFinder ??
            HostProxyEnvironmentScanner().findCleanMixedPort;
        final freeMixed = await findCleanMixed(
          exclude: {configuredMixed, configuredAiPort},
        );
        ref
            .read(transientMixedPortOverrideProvider.notifier)
            .setOverride(freeMixed);
        commonPrint.log(
          '[APP] 检测到主端口 :$configuredMixed 已被「${mainConflict.ownerLabel}」占用，已自动避让至空闲端口 :$freeMixed 启动',
          logLevel: LogLevel.warning,
        );
        globalState.showNotifier(
          '端口 :$configuredMixed 已被${mainConflict.ownerLabel}占用，已自动避让至 :$freeMixed 启动',
        );
      }
    }

    final pid = ref.read(currentProfileIdProvider);
    final aiLaneActive =
        pid != null &&
        (homeProps.profiles['$pid']?.lanes.any(
              (l) => l.scene == LaneScene.ai && l.enable,
            ) ??
            false);
    if (aiLaneActive &&
        homeProps.aiShield.dedicatedIngressEnabled &&
        ref.read(transientAiPortOverrideProvider) == null) {
      final aiConflict = await conflictDetector.inspect(
        port: configuredAiPort,
        ownedByMclash: _core.isPrivilegedHelperActive && isStart,
      );
      if (aiConflict.hasConflict) {
        final freeAiPort = aiConflict.suggestedBackupPort;
        ref
            .read(transientAiPortOverrideProvider.notifier)
            .setOverride(freeAiPort);
        ref.read(aiShieldRuntimeProvider.notifier).recordActivePort(freeAiPort);
        commonPrint.log(
          '[AI-SHIELD] 检测到 AI 专口 :$configuredAiPort 已被「${aiConflict.ownerLabel}」占用，已自动避让至空闲专口 :$freeAiPort 启动',
          logLevel: LogLevel.warning,
        );
        globalState.showNotifier(
          'AI 专口 :$configuredAiPort 已被${aiConflict.ownerLabel}占用，已自动避让至 :$freeAiPort 启动',
        );
      }
    }

    if (ref.read(patchClashConfigProvider).tun.enable &&
        !ref.read(realTunEnableProvider)) {
      final detectTun =
          externalTunDetector ??
          AiShieldConflictDetector.detectExternalTunConflict;
      final externalTun = await detectTun(mclashTunActive: false);
      if (externalTun != null) {
        // 仅在本次运行会话降级 tun.enable，保留 preferredMode='deep'，以便关闭外部软件后自动恢复深度代理。
        ref
            .read(patchClashConfigProvider.notifier)
            .update((s) => s.copyWith.tun(enable: false));
        if (!hasExternalMainConflict &&
            ref.read(patchClashConfigProvider).mode == Mode.rule &&
            !isStandaloneAiBootstrapProfile()) {
          ref
              .read(networkSettingProvider.notifier)
              .update((s) => s.copyWith(systemProxy: true));
        }
        commonPrint.log(
          '[TUN] 启动前检测到外部活动虚拟网卡 ($externalTun)，本次自动降级为无冲突并存模式运行（保留 preferredMode=${homeProps.preferredMode}）',
          logLevel: LogLevel.warning,
        );
        globalState.showNotifier(
          '检测到其他代理虚拟网卡（$externalTun）运行中，本次已自动以并存模式启动；关闭对方 TUN 后重开即可恢复深度代理',
        );
      }
    }
  }

  Future<void> updateConfigDebounce() async {
    debouncer.call(FunctionTag.updateConfig, () async {
      await globalState.safeRun(() async {
        // TUN authorization, full setup, and listener startup share one awaited
        // lifecycle so debounce does not observe a half-started realTunEnable=false
        // state and trigger a duplicate profile reload.
        while (_statusUpdateIdle != null || _pendingSetup != null) {
          if (_statusUpdateIdle != null) await _statusUpdateIdle!.future;
          if (_pendingSetup != null) await _pendingSetup;
        }
        final previousWrite = _setupWriteTail;
        final writeComplete = Completer<void>();
        _setupWriteTail = writeComplete.future;
        var needsSetup = false;
        try {
          await previousWrite;
          final updateParams = ref.read(updateParamsProvider);
          final realTunEnable = ref.read(realTunEnableProvider);
          final aiRuleModeChanged =
              _appliedAiDedicatedIngress &&
              _appliedOutboundMode != null &&
              ((updateParams.mode == Mode.rule) !=
                  (_appliedOutboundMode == Mode.rule));
          needsSetup =
              updateParams.tun.enable != realTunEnable || aiRuleModeChanged;
          if (!needsSetup) {
            final message = await _core.updateConfig(
              updateParams.copyWith.tun(enable: realTunEnable),
            );
            if (message.isNotEmpty) throw message;
          }
        } finally {
          writeComplete.complete();
        }
        if (needsSetup) {
          final applied = await applyProfileChecked(force: true, silence: true);
          // 托盘或仪表盘直接切换 TUN 失败时，自动把开关状态回退为 false，杜绝界面显示已开而实际未生效。
          if (isStart &&
              ref.read(patchClashConfigProvider).tun.enable &&
              (!applied || !ref.read(realTunEnableProvider))) {
            ref
                .read(patchClashConfigProvider.notifier)
                .update((s) => s.copyWith.tun(enable: false));
          }
        }
      });
    });
  }

  void tryCheckIp() {
    final isTimeout = ref.read(
      networkDetectionProvider.select(
        (state) => state.ipInfo == null && state.isLoading == false,
      ),
    );
    if (!isTimeout) return;
    ref.read(checkIpNumProvider.notifier).add();
  }

  void applyProfileDebounce({bool silence = false, bool force = false}) {
    debouncer.call(FunctionTag.applyProfile, (silence, force) {
      applyProfile(silence: silence, force: force);
    }, args: [silence, force]);
  }

  Future<List<Group>> _readModeGroups() => _core.getProxiesGroups(
    sortType: ProxiesSortType.none,
    delayMap: const {},
    selectedMap: const {},
    defaultTestUrl: ref.read(appSettingProvider).testUrl,
  );

  Future<String> _writeMode(Mode mode, {bool? tunEnable}) => _core.updateConfig(
    ref
        .read(updateParamsProvider)
        .copyWith(mode: mode)
        .copyWith
        .tun(enable: tunEnable ?? ref.read(realTunEnableProvider)),
  );

  Future<({String? target, String? previous, List<Group> groups})?>
  _planGlobalRoute(
    Profile profile,
    PatchClashConfig config,
    bool Function() isCurrent,
  ) async {
    final groups = await _readModeGroups();
    if (!isCurrent()) return null;
    final global = groups.getGroup(GroupName.GLOBAL.name);
    if (global == null || global.all.isEmpty) throw StateError('全局出口尚未加载');
    if (global.type != GroupType.Selector) {
      if (global.type.isComputedSelected &&
          (global.realNow.isEmpty || global.realNow == 'COMPATIBLE')) {
        throw StateError('全局策略尚无可用节点');
      }
      return (target: null, previous: null, groups: groups);
    }
    final previous = global.now;
    final preset = ref.read(beginnerHomeProvider).profiles['${profile.id}'];
    final target = chooseGlobalRoute(
      profile: profile,
      groups: groups,
      preferredGroups: [
        config.tun.enable ? preset?.deep?.groupName : preset?.daily?.groupName,
      ],
    );
    return (target: target, previous: previous, groups: groups);
  }

  Future<List<Group>?> _applyGlobalRoute(
    String target,
    Profile profile,
    bool Function() isCurrent,
  ) async {
    final error = await _core.changeProxy(
      ChangeProxyParams(groupName: GroupName.GLOBAL.name, proxyName: target),
    );
    if (!isCurrent()) return null;
    if (error.isNotEmpty) throw StateError(error);
    final confirmed = await _readModeGroups();
    if (!isCurrent()) return null;
    if (confirmed.getGroup(GroupName.GLOBAL.name)?.now != target) {
      throw StateError('全局出口未确认，已保留原模式');
    }
    chooseGlobalRoute(
      profile: profile.copyWith(
        selectedMap: {...profile.selectedMap, GroupName.GLOBAL.name: target},
      ),
      groups: confirmed,
    );
    return confirmed;
  }

  void _commitMode(Mode mode) {
    ref
        .read(patchClashConfigProvider.notifier)
        .update((state) => state.copyWith(mode: mode));
    if (mode == Mode.global) {
      ref
          .read(proxiesActionProvider.notifier)
          .updateCurrentGroupName(GroupName.GLOBAL.name);
    }
    ref.read(checkIpNumProvider.notifier).add();
  }

  Future<bool> _saveGlobalRoute(String target) async {
    final profile = ref.read(currentProfileProvider);
    if (profile == null) return false;
    return ref
        .read(profilesProvider.notifier)
        .putChecked(
          profile.copyWith(
            currentGroupName: GroupName.GLOBAL.name,
            selectedMap: {
              ...profile.selectedMap,
              GroupName.GLOBAL.name: target,
            },
          ),
        );
  }

  Future<void> _finishRoutingChange() async {
    final confirmed = ref.read(appSettingProvider).closeConnections
        ? await _core.closeConnections()
        : await _core.resetConnections();
    if (!confirmed) throw StateError('内核未确认连接更新');
  }

  Future<bool> changeMode(Mode mode) async {
    final generation = ++_modeGeneration;
    final profileId = ref.read(currentProfileIdProvider);
    final runGeneration = _runGeneration;
    if (_pendingSetup != null) await _pendingSetup;
    if (generation != _modeGeneration ||
        profileId != ref.read(currentProfileIdProvider) ||
        runGeneration != _runGeneration) {
      return false;
    }
    var previousConfig = ref.read(patchClashConfigProvider);
    var previousSelections = Map<String, String>.of(
      ref.read(selectedMapProvider),
    );
    bool isOwned() =>
        generation == _modeGeneration &&
        profileId == ref.read(currentProfileIdProvider) &&
        runGeneration == _runGeneration;
    bool isCurrent() =>
        isOwned() &&
        previousConfig == ref.read(patchClashConfigProvider) &&
        mapEquals(previousSelections, ref.read(selectedMapProvider));
    if (!ref.read(initProvider)) {
      if (mode == Mode.global) {
        globalState.showNotifier('请等待配置加载完成后再选择全局模式');
        return false;
      }
      _commitMode(mode);
      return true;
    }
    String? previousGlobal;
    String? target;
    var changedGlobal = false;
    var wroteMode = false;
    var committed = false;
    var needsAiListenerReload = false;
    var savedGlobal = false;
    String? originalSavedGlobal;
    String? originalGroupName;
    List<Group>? confirmed;

    // Fail-Closed pre-staging: when leaving Mode.rule with AI Shield dedicated
    // ingress sub-rules active, recompile and apply the hard-locked 'proxy:'
    // listener BEFORE acquiring _setupWriteTail or switching Mihomo's global
    // tunnel mode so :27890 can never leak or deadlock against _setupConfig.
    if (isOwned()) {
      final preMode = ref.read(patchClashConfigProvider).mode;
      if (preMode == Mode.rule && mode != Mode.rule && profileId != null) {
        final homeProps = ref.read(beginnerHomeProvider);
        final aiEnabled =
            homeProps.profiles['$profileId']?.lanes.any(
              (l) => l.scene == LaneScene.ai && l.enable,
            ) ==
            true;
        if (aiEnabled &&
            homeProps.aiShield.dedicatedIngressEnabled &&
            homeProps.aiShield.blockAgentTelemetryDomains) {
          _stagingAiOutboundMode = mode;
          try {
            final staged = await applyProfileChecked(
              force: true,
              silence: true,
            );
            if (!staged || !isCurrent()) return false;
          } finally {
            _stagingAiOutboundMode = null;
          }
        }
      }
    }

    // Mode changes and profile reloads must not write to different runtimes at once.
    final previousWrite = _setupWriteTail;
    final writeComplete = Completer<void>();
    _setupWriteTail = writeComplete.future;

    try {
      await previousWrite;
      if (!isOwned()) return false;
      previousConfig = ref.read(patchClashConfigProvider);
      previousSelections = Map<String, String>.of(
        ref.read(selectedMapProvider),
      );
      originalSavedGlobal = previousSelections[GroupName.GLOBAL.name];
      originalGroupName = ref.read(currentProfileProvider)?.currentGroupName;
      if (mode == Mode.global) {
        final profile = ref.read(currentProfileProvider);
        if (profile == null) throw StateError('请先选择有效配置');
        final selection = await _planGlobalRoute(
          profile,
          previousConfig,
          isCurrent,
        );
        if (selection == null) return false;
        previousGlobal = selection.previous;
        target = selection.target;
        changedGlobal = target != null;
        confirmed = target == null
            ? selection.groups
            : await _applyGlobalRoute(target, profile, isCurrent);
        if (confirmed == null) return false;
      }
      wroteMode = true;
      final message = await _writeMode(mode);
      if (!isCurrent()) return false;
      if (message.isNotEmpty) throw StateError(message);
      if (target != null && confirmed != null) {
        final saved = await _saveGlobalRoute(target);
        if (!saved) throw StateError('保存全局出口时配置已改变');
        savedGlobal = true;
        previousSelections = {
          ...previousSelections,
          GroupName.GLOBAL.name: target,
        };
        if (!isCurrent()) return false;
      }
      if (confirmed != null) {
        ref.read(groupsProvider.notifier).value = confirmed;
      }
      if (previousConfig.mode != mode ||
          (changedGlobal && previousGlobal != target)) {
        await _finishRoutingChange();
        if (!isCurrent()) return false;
      }
      _commitMode(mode);
      committed = true;
      if (previousConfig.mode != Mode.rule &&
          mode == Mode.rule &&
          profileId != null) {
        final homeProps = ref.read(beginnerHomeProvider);
        final aiEnabled =
            homeProps.profiles['$profileId']?.lanes.any(
              (l) => l.scene == LaneScene.ai && l.enable,
            ) ==
            true;
        needsAiListenerReload =
            aiEnabled &&
            homeProps.aiShield.dedicatedIngressEnabled &&
            homeProps.aiShield.blockAgentTelemetryDomains;
      }
      if (!needsAiListenerReload) {
        _appliedOutboundMode = mode;
      }
    } catch (error) {
      if (isCurrent()) globalState.showNotifier('无法切换代理模式：$error');
      return false;
    } finally {
      bool sameRuntime() =>
          profileId == ref.read(currentProfileIdProvider) &&
          runGeneration == _runGeneration;
      bool ownsGlobal() =>
          sameRuntime() &&
          ref.read(selectedMapProvider)[GroupName.GLOBAL.name] ==
              previousSelections[GroupName.GLOBAL.name];
      final restoreErrors = <String>[];
      Future<void> restoreStep(Future<void> Function() action) async {
        try {
          await action();
        } catch (error) {
          restoreErrors.add(error.toString());
        }
      }

      try {
        if (!committed) {
          if (wroteMode && runGeneration == _runGeneration) {
            await restoreStep(() async {
              final error = await _writeMode(
                ref.read(patchClashConfigProvider).mode,
              );
              if (error.isNotEmpty) throw StateError('原模式恢复未确认：$error');
            });
          }
          if (changedGlobal && previousGlobal != null && ownsGlobal()) {
            await restoreStep(() async {
              final error = await _core.changeProxy(
                ChangeProxyParams(
                  groupName: GroupName.GLOBAL.name,
                  proxyName: previousGlobal!,
                ),
              );
              if (error.isNotEmpty) throw StateError('原全局出口恢复未确认：$error');
              final restored = await _readModeGroups();
              if (ownsGlobal() &&
                  restored.getGroup(GroupName.GLOBAL.name)?.now !=
                      previousGlobal) {
                throw StateError('原全局出口恢复未确认');
              }
            });
          }
          if (savedGlobal && originalSavedGlobal != target) {
            await restoreStep(() async {
              final profile = ref.read(profilesProvider).getProfile(profileId);
              if (profile == null ||
                  profile.selectedMap[GroupName.GLOBAL.name] != target) {
                return;
              }
              final restored = Map<String, String>.of(profile.selectedMap);
              if (originalSavedGlobal == null) {
                restored.remove(GroupName.GLOBAL.name);
              } else {
                restored[GroupName.GLOBAL.name] = originalSavedGlobal;
              }
              final next = profile.copyWith(
                selectedMap: restored,
                currentGroupName:
                    profile.currentGroupName == GroupName.GLOBAL.name
                    ? originalGroupName
                    : profile.currentGroupName,
              );
              if (!await ref.read(profilesProvider.notifier).putChecked(next)) {
                throw StateError('全局出口保存状态恢复未确认');
              }
            });
          }
        }
        if (restoreErrors.isNotEmpty) {
          globalState.showNotifier('代理状态恢复未确认：${restoreErrors.join('；')}');
        }
      } finally {
        writeComplete.complete();
      }
    }
    if (needsAiListenerReload &&
        profileId == ref.read(currentProfileIdProvider) &&
        runGeneration == _runGeneration) {
      await applyProfileChecked(force: true, silence: true);
    }
    return committed;
  }

  void autoApplyProfile() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      applyProfile();
    });
  }

  Future<void> applyProfile({
    bool silence = false,
    bool force = false,
    VoidCallback? preloadInvoke,
  }) async {
    await applyProfileChecked(
      silence: silence,
      force: force,
      preloadInvoke: preloadInvoke,
    );
  }

  Future<bool> applyProfileChecked({
    bool silence = false,
    bool force = false,
    VoidCallback? preloadInvoke,
  }) async {
    final profileId = ref.read(currentProfileIdProvider);
    ref.read(selectedMapProvider);
    if (preloadInvoke == null &&
        _pendingSetup != null &&
        (!force || _pendingSetupForce) &&
        _pendingSetupGeneration == _setupGeneration &&
        _pendingSetupProfile == profileId) {
      return _pendingSetup!;
    }
    final pending = _setupConfig(
      force: force,
      silence: silence,
      preloadInvoke: preloadInvoke,
      onUpdated: () async {
        await ref.read(proxiesActionProvider.notifier).updateGroups();
        await ref.read(providersProvider.notifier).syncProviders();
      },
    );
    _pendingSetup = pending;
    _pendingSetupForce = force;
    _pendingSetupGeneration = _setupGeneration;
    _pendingSetupProfile = profileId;
    try {
      return await pending;
    } finally {
      if (identical(_pendingSetup, pending)) {
        _pendingSetup = null;
        _pendingSetupForce = false;
      }
    }
  }

  Future<PreparedProfile> getProfile({
    required SetupState setupState,
    required PatchClashConfig patchConfig,
  }) async {
    final profileId = setupState.profileId;
    if (profileId == null) return const PreparedProfile('', '');
    final defaultUA = globalState.packageInfo.ua;
    final networkVM3 = ref.read(
      networkSettingProvider.select(
        (state) => VM3(
          state.appendSystemDns,
          state.routeMode,
          state.autoSetSystemDns,
        ),
      ),
    );
    final overrideDns = ref.read(overrideDnsProvider);
    final appendSystemDns = networkVM3.a;
    final routeMode = networkVM3.b;
    final autoSetSystemDns = networkVM3.c;
    final configMap = await _core.getConfig(profileId);
    String? scriptContent;
    final List<Rule> addedRules = [];
    final List<ProxyGroup> proxyGroups = [];
    final List<Rule> rules = [];
    if (setupState.overwriteType == OverwriteType.script) {
      scriptContent = await setupState.script?.content;
    } else if (setupState.overwriteType == OverwriteType.standard) {
      addedRules.addAll(setupState.addedRules);
    } else {
      proxyGroups.addAll(setupState.proxyGroups);
      rules.addAll(setupState.rules);
    }
    final mixedPortOverride = ref.read(transientMixedPortOverrideProvider);
    final aiPortOverride = ref.read(transientAiPortOverrideProvider);
    final beginnerHome = ref.read(beginnerHomeProvider);
    final effectiveAiShield = aiPortOverride != null
        ? beginnerHome.aiShield.copyWith(dedicatedPort: aiPortOverride)
        : beginnerHome.aiShield;
    final realPatchConfig = patchConfig.copyWith(
      mode: _stagingAiOutboundMode ?? patchConfig.mode,
      mixedPort: mixedPortOverride ?? patchConfig.mixedPort,
      tun: patchConfig.tun.getRealTun(
        routeMode,
        bypassDesktopIntranet: beginnerHome.tunBypassIntranet,
      ),
    );
    Map<String, dynamic> rawConfig = configMap;
    if (scriptContent?.isNotEmpty == true) {
      rawConfig = await handleEvaluate(scriptContent!, rawConfig);
    }
    final directory = await appPath.profilesPath;
    // 场景专线（AI 护航等）：取当前 profile 的 lanes 与 AI 护航参数，由 task.dart 编译注入。
    final preset = beginnerHome.profiles[profileId.toString()];
    final lanes = preset?.lanes ?? const <ProxyLane>[];
    final modeTarget = realPatchConfig.tun.enable
        ? (preset?.deep ?? preset?.daily)
        : (preset?.daily ?? preset?.deep);
    final selectedMap = ref.read(selectedMapProvider);
    String? preferredRelay = modeTarget?.proxyName;
    if (preferredRelay != null && selectedMap.containsKey(preferredRelay)) {
      preferredRelay = selectedMap[preferredRelay];
    } else if (preferredRelay == null && selectedMap.isNotEmpty) {
      for (final entry in selectedMap.entries) {
        if (entry.key != 'GLOBAL' &&
            !entry.key.startsWith('Mclash-AI-') &&
            entry.value != 'DIRECT' &&
            entry.value != 'REJECT') {
          preferredRelay = entry.value;
          break;
        }
      }
    }
    final aiBackups = ref.read(aiShieldVerifiedBackupsProvider(profileId));
    final res = makeRealProfileTask(
      MakeRealProfileState(
        rules: rules,
        proxyGroups: proxyGroups,
        profilesPath: directory,
        profileId: profileId,
        rawConfig: rawConfig,
        realPatchConfig: realPatchConfig,
        overrideDns: overrideDns,
        appendSystemDns: appendSystemDns,
        addedRules: addedRules,
        defaultUA: defaultUA,
        lanes: lanes,
        aiShield: effectiveAiShield,
        aiShieldVerifiedBackupProxies: aiBackups,
        preferredRelayProxy: preferredRelay,
        defaultTunDnsMode: system.isMacOS
            ? (autoSetSystemDns ? 'native' : 'disabled')
            : null,
      ),
    );
    return res;
  }

  Future<String> getProfileWithId(int profileId) async {
    try {
      final setupState = await ref.read(setupStateProvider(profileId).future);
      final patchClashConfig = ref.read(patchClashConfigProvider);
      final res = await getProfile(
        setupState: setupState,
        patchConfig: patchClashConfig,
      );
      return res.a;
    } catch (e) {
      globalState.showNotifier(e.toString());
    }
    return '';
  }

  Future<({bool allowed, bool tunEnable, bool? restarted})> _requestAdmin(
    bool enableTun, {
    bool Function()? isCurrent,
  }) async {
    final realTunEnable = ref.read(realTunEnableProvider);
    if (enableTun != realTunEnable && realTunEnable == false) {
      if (_inPrivilegeEscalation) {
        // 特权提权重启期间，restartAfterAuthorization() 内层的 _setupConfig 会先于
        // realTunEnableProvider 置位而再次进入此处：若特权核心已就绪且完成授权，直接放行写配置并起虚拟网卡；
        // 仅在特权核心启动失败回退到普通包内核心时阻断，防止无限递归重启死循环。
        if (!_core.needsPrivilegedRestartForTun &&
            await _system.checkIsAdmin()) {
          return (allowed: true, tunEnable: enableTun, restarted: null);
        }
        ref
            .read(patchClashConfigProvider.notifier)
            .update((state) => state.copyWith.tun(enable: false));
        return (allowed: false, tunEnable: false, restarted: false);
      }
      _core.preparePrivilegedAttempt();
      final neededPrivilegedRestart = _core.needsPrivilegedRestartForTun;
      final code = await _system.authorizeCore();
      if (code == AuthorizeCode.success ||
          (code == AuthorizeCode.none && neededPrivilegedRestart)) {
        _needsAdminRestart = true;
      }
      final stillWantsTun =
          (_desiredStart || isStart) &&
          ref.read(patchClashConfigProvider).tun.enable;
      if (isCurrent != null && !isCurrent() && !stillWantsTun) {
        _needsAdminRestart = false;
        return (allowed: false, tunEnable: false, restarted: null);
      }
      switch (code) {
        case AuthorizeCode.success:
        case AuthorizeCode.none:
          if (_needsAdminRestart) {
            _needsAdminRestart = false;
            final wasRunningDaily = isStart;
            _inPrivilegeEscalation = true;
            ref
                .read(inPrivilegeEscalationProvider.notifier)
                .setEscalating(true);
            try {
              final applied = await ref
                  .read(coreActionProvider.notifier)
                  .restartAfterAuthorization();
              final mustHaveActiveTun = wasRunningDaily || _desiredStart;
              final tunReady =
                  applied &&
                  !_core.needsPrivilegedRestartForTun &&
                  (!mustHaveActiveTun || ref.read(realTunEnableProvider));
              if (!tunReady) {
                final detail = _core.lastPrivilegedStartError;
                commonPrint.log(
                  '[TUN] 深度代理特权切换或虚拟网卡启动未生效 (applied=$applied, needsPriv=${_core.needsPrivilegedRestartForTun}, realTun=${ref.read(realTunEnableProvider)}), 已自动回滚日常连接: $detail',
                  logLevel: LogLevel.error,
                );
                globalState.showNotifier(
                  '深度代理未能就绪（已自动恢复日常连接），可点击顶部状态栏打开「代理连接诊断」导出日志',
                );
                ref
                    .read(patchClashConfigProvider.notifier)
                    .update((state) => state.copyWith.tun(enable: false));
                if (wasRunningDaily) {
                  await updateStatus(true, isInit: true);
                } else {
                  await applyProfileChecked(force: true, silence: true);
                }
                return (allowed: false, tunEnable: false, restarted: false);
              }
              return (allowed: false, tunEnable: enableTun, restarted: applied);
            } finally {
              _inPrivilegeEscalation = false;
              ref
                  .read(inPrivilegeEscalationProvider.notifier)
                  .setEscalating(false);
            }
          }
          break;
        case AuthorizeCode.error:
          enableTun = false;
          // 提权被取消/失败：显式提示，并把开关回滚为关闭，避免界面显示
          // “已开启”而实际未提权、流量不走隧道(用户无感知的间歇性不通)。
          globalState.showNotifier(currentAppLocalizations.tunAuthorizeFailed);
          ref
              .read(patchClashConfigProvider.notifier)
              .update((state) => state.copyWith.tun(enable: false));
          return (allowed: false, tunEnable: false, restarted: null);
      }
    }
    return (allowed: true, tunEnable: enableTun, restarted: null);
  }

  Future<bool> _setupConfig({
    bool force = false,
    bool silence = false,
    VoidCallback? preloadInvoke,
    FutureOr Function()? onUpdated,
  }) async {
    var generation = ++_setupGeneration;
    final profileId = ref.read(currentProfileIdProvider);
    bool isCurrent() =>
        generation == _setupGeneration &&
        profileId == ref.read(currentProfileIdProvider);
    var profile = ref.read(currentProfileProvider);
    final nextProfile = await profile?.checkAndUpdateAndCopy();
    if (!isCurrent()) return false;
    if (nextProfile != null) {
      profile = nextProfile;
      ref.read(profilesProvider.notifier).put(nextProfile);
    }
    commonPrint.log('setup ===> ${profile?.id}');
    final patchConfig = ref.read(patchClashConfigProvider);
    final selectedMap = Map<String, String>.of(ref.read(selectedMapProvider));
    final beginnerConfig = ref.read(beginnerHomeProvider);
    // 冷启动未开启代理(_desiredStart=false 且 isStart=false)时绝不提前弹出系统管理员密码框，
    // 保证订阅节点组 100% 静默加载；待用户真正点击启动时再按需提权开启虚拟网卡。
    final wantTunNow = patchConfig.tun.enable && (_desiredStart || isStart);
    final res = await _requestAdmin(
      wantTunNow,
      isCurrent: isCurrent,
    );
    if (res.restarted != null) {
      final currentSelected = Map<String, String>.of(
        ref.read(selectedMapProvider),
      );
      final priorSelected = Map<String, String>.of(selectedMap);
      if (patchConfig.mode == Mode.global) {
        currentSelected.remove(GroupName.GLOBAL.name);
        priorSelected.remove(GroupName.GLOBAL.name);
      }
      return res.restarted! &&
          profileId == ref.read(currentProfileIdProvider) &&
          patchConfig == ref.read(patchClashConfigProvider) &&
          beginnerConfig == ref.read(beginnerHomeProvider) &&
          mapEquals(priorSelected, currentSelected);
    }
    if (!res.allowed || !isCurrent()) return false;
    _lastSetupError = null;
    final realPatchConfig = patchConfig.copyWith.tun(enable: res.tunEnable);
    final setupState = await ref.read(setupStateProvider(profile?.id).future);
    if (!isCurrent()) return false;
    if (system.isAndroid) {
      globalState.lastVpnState = ref.read(vpnStateProvider);
      final sharedState = ref.read(sharedStateProvider);
      preferences.saveShareState(sharedState);
    }
    final vm2 = await getProfile(
      setupState: setupState,
      patchConfig: realPatchConfig,
    );
    final yamlString = vm2.a;
    final yamlMd5 = vm2.b;
    if (!isCurrent()) return false;
    if (yamlMd5 == globalState.lastConfigMd5 &&
        !force &&
        realPatchConfig.mode != Mode.global) {
      _appliedTunEnable = res.tunEnable;
      ref.read(realTunEnableProvider.notifier).value = res.tunEnable && isStart;
      return true;
    }
    final previousWrite = _setupWriteTail;
    final writeComplete = Completer<void>();
    _setupWriteTail = writeComplete.future;
    try {
      await previousWrite;
      if (!isCurrent()) return false;
      final applied = await globalState.loadingRun<bool>(
        () async {
          final configFilePath = await appPath.configFilePath;
          if (!isCurrent()) return false;
          await File(configFilePath).safeWriteAsString(yamlString);
          if (!isCurrent()) return false;
          final message = await _core.setupConfig(
            setupState: setupState,
            params: _setupParams,
            preloadInvoke: preloadInvoke,
          );
          if (message.isNotEmpty && !message.endsWith('is empty')) {
            _lastSetupError = message;
            commonPrint.log(
              '[SETUP] 核心配置加载失败 (${profile?.label ?? profile?.id}): $message',
              logLevel: LogLevel.error,
            );
            throw message;
          }
          if (!isCurrent()) return false;
          if (realPatchConfig.mode == Mode.global) {
            try {
              if (profile == null) throw StateError('请先选择有效配置');
              final selection = await _planGlobalRoute(
                profile,
                realPatchConfig,
                isCurrent,
              );
              if (selection == null) return false;
              final target = selection.target;
              final confirmed = target == null
                  ? selection.groups
                  : await _applyGlobalRoute(target, profile, isCurrent);
              if (confirmed == null) return false;
              final error = await _writeMode(
                Mode.global,
                tunEnable: res.tunEnable,
              );
              if (!isCurrent()) {
                await _writeMode(
                  ref.read(patchClashConfigProvider).mode,
                  tunEnable: res.tunEnable,
                );
                return false;
              }
              if (error.isNotEmpty) throw StateError(error);
              if (target != null && !await _saveGlobalRoute(target)) {
                throw StateError('保存全局出口时配置已改变');
              }
              final expectedSelections = Map<String, String>.of(selectedMap);
              if (target != null) {
                expectedSelections[GroupName.GLOBAL.name] = target;
              }
              if (profileId != ref.read(currentProfileIdProvider) ||
                  patchConfig != ref.read(patchClashConfigProvider) ||
                  beginnerConfig != ref.read(beginnerHomeProvider) ||
                  !mapEquals(
                    expectedSelections,
                    ref.read(selectedMapProvider),
                  )) {
                return false;
              }
              generation = _setupGeneration;
              await _finishRoutingChange();
              if (!isCurrent()) return false;
              ref.read(groupsProvider.notifier).value = confirmed;
            } catch (error) {
              if (isCurrent()) {
                await _writeMode(Mode.rule, tunEnable: res.tunEnable);
                _commitMode(Mode.rule);
              }
              rethrow;
            }
          } else if (realPatchConfig.mode == Mode.direct &&
              _stagingAiOutboundMode == null) {
            final error = await _writeMode(
              Mode.direct,
              tunEnable: res.tunEnable,
            );
            if (!isCurrent()) return false;
            if (error.isNotEmpty) throw StateError(error);
          }
          globalState.lastConfigMd5 = yamlMd5;
          _appliedTunEnable = res.tunEnable;
          _appliedOutboundMode = realPatchConfig.mode;
          _appliedAiDedicatedIngress =
              vm2.laneRoutes.containsKey(LaneScene.ai) &&
              beginnerConfig.aiShield.dedicatedIngressEnabled;
          ref.read(realTunEnableProvider.notifier).value =
              res.tunEnable && isStart;
          ref.read(activeLaneRoutesProvider.notifier).replace(vm2.laneRoutes);
          ref.read(checkIpNumProvider.notifier).add();
          await onUpdated?.call();
          return isCurrent();
        },
        silence: true,
        tag: !silence ? LoadingTag.proxies : null,
      );
      return applied == true;
    } finally {
      writeComplete.complete();
    }
  }
}

@Riverpod(keepAlive: true)
class BackupAction extends _$BackupAction {
  @override
  void build() {}

  Future<String> backup() async {
    final res = await Future.wait([
      database.profilesDao.fileNames().get(),
      database.scriptsDao.fileNames().get(),
    ]);
    final profileFileNames = res[0];
    final scriptFileNames = res[1];
    final configMap = ref.read(configProvider).toJson();
    configMap['version'] = await preferences.getVersion();
    return backupTask(configMap, [...profileFileNames, ...scriptFileNames]);
  }

  Future<void> restore(RestoreOption option) async {
    final restoreDirPath = await appPath.restoreDirPath;
    final restoreDir = Directory(restoreDirPath);
    final restoreStrategy = ref.read(
      appSettingProvider.select((state) => state.restoreStrategy),
    );
    final isOverride = restoreStrategy == RestoreStrategy.override;
    try {
      final migrationData = await restoreTask();
      if (!await restoreDir.exists()) {
        throw currentAppLocalizations.restoreException;
      }
      await database.restore(
        migrationData.profiles,
        migrationData.scripts,
        migrationData.rules,
        migrationData.links,
        migrationData.proxyGroups,
        isOverride: isOverride,
      );
      final configMap = migrationData.configMap;
      if (option == RestoreOption.onlyProfiles || configMap == null) return;
      final config = Config.realFromJson(configMap);
      ref.read(patchClashConfigProvider.notifier).value =
          config.patchClashConfig;
      ref.read(appSettingProvider.notifier).value = config.appSettingProps;
      ref.read(currentProfileIdProvider.notifier).value =
          config.currentProfileId;
      ref.read(davSettingProvider.notifier).value = config.davProps;
      ref.read(themeSettingProvider.notifier).value = config.themeProps;
      ref.read(windowSettingProvider.notifier).value = config.windowProps;
      ref.read(vpnSettingProvider.notifier).value = config.vpnProps;
      ref.read(proxiesStyleSettingProvider.notifier).value =
          config.proxiesStyleProps;
      ref.read(beginnerHomeProvider.notifier).value = config.beginnerHomeProps;
      ref.read(overrideDnsProvider.notifier).value = config.overrideDns;
      ref.read(networkSettingProvider.notifier).value = config.networkProps;
      ref.read(hotKeyActionsProvider.notifier).value = config.hotKeyActions;
      return;
    } finally {
      await restoreDir.safeDelete(recursive: true);
    }
  }
}

@Riverpod(keepAlive: true)
class CoreAction extends _$CoreAction {
  final CoreController? _injectedCore;
  CoreController get _core => _injectedCore ?? coreController;
  Future<bool>? _pendingRestart;
  Future<bool>? _pendingConnection;
  Future<bool>? _pendingHealthCheck;

  CoreAction({CoreController? core}) : _injectedCore = core;

  @override
  void build() {}

  Future<bool> initCore() async {
    final isInit = await _core.isInit;

    final version = ref.read(versionProvider);
    if (!isInit) {
      final res = await _core.init(version);
      commonPrint.log('init result: $res');
      if (!res) {
        ref.read(coreStatusProvider.notifier).value = CoreStatus.disconnected;
        await ref
            .read(coreStartupFailureProvider.notifier)
            .recordStartupFailure('Core initClash RPC returned false');
        return false;
      }
    } else {
      await ref.read(proxiesActionProvider.notifier).updateGroups();
    }
    ref.read(coreStartupFailureProvider.notifier).clear();
    return true;
  }

  Future<bool> connectCore() async {
    ref.read(coreStatusProvider.notifier).value = CoreStatus.connecting;
    final result = await Future.wait([
      _core.preload(),
      Future.delayed(const Duration(milliseconds: 300)),
    ]);
    final String message = result[0];
    if (message.isNotEmpty || !_core.isCompleted) {
      ref.read(coreStatusProvider.notifier).value = CoreStatus.disconnected;
      final failure = await ref
          .read(coreStartupFailureProvider.notifier)
          .recordStartupFailure(
            message.isNotEmpty
                ? message
                : 'Core IPC disconnected immediately after connection',
          );
      globalState.showNotifier(failure.title);
      return false;
    }
    ref.read(coreStartupFailureProvider.notifier).clear();
    ref.read(coreStatusProvider.notifier).value = CoreStatus.connected;
    return true;
  }

  Future<bool> restartCore([bool start = false]) {
    if (start) ref.read(setupActionProvider.notifier).setRunIntent(true);
    return _pendingRestart ??= _restartCore().whenComplete(
      () => _pendingRestart = null,
    );
  }

  Future<bool> _restartCore({bool requirePrivilegedForTun = false}) async {
    final connected = _pendingConnection ??= _replaceCoreProcess().whenComplete(
      () => _pendingConnection = null,
    );
    if (!await connected) return false;
    final setup = ref.read(setupActionProvider.notifier);
    if (requirePrivilegedForTun &&
        ref.read(patchClashConfigProvider).tun.enable &&
        _core.needsPrivilegedRestartForTun) {
      // Privileged helper failed and CoreService fell back to bundled core:
      // roll tun.enable back to false BEFORE re-applying config soDaily core
      // stays alive and we never re-enter _requestAdmin(true) in a loop.
      ref
          .read(patchClashConfigProvider.notifier)
          .update((state) => state.copyWith.tun(enable: false));
      if (setup._desiredStart) {
        await setup.updateStatus(true, isInit: true);
      } else {
        await setup.applyProfileChecked(force: true, silence: true);
      }
      return false;
    }
    if (setup._desiredStart) {
      final started = await setup.updateStatus(true, isInit: true);
      if (!started &&
          requirePrivilegedForTun &&
          ref.read(patchClashConfigProvider).tun.enable) {
        ref
            .read(patchClashConfigProvider.notifier)
            .update((state) => state.copyWith.tun(enable: false));
        await setup.updateStatus(true, isInit: true);
      }
      return started;
    }
    return setup.applyProfileChecked(force: true);
  }

  Future<bool> restartAfterAuthorization() async {
    // Authorization may finish inside the configuration stage of a restart.
    // Wait only for its process stage, never for the outer configuration future.
    if (_pendingConnection != null) await _pendingConnection;
    return _restartCore(requirePrivilegedForTun: true);
  }

  Future<bool> _replaceCoreProcess() async {
    final setup = ref.read(setupActionProvider.notifier);
    // Keep run intent, but invalidate work and listeners belonging to the old core.
    setup.clearRuntime();
    final isDisconnected =
        ref.read(coreStatusProvider) == CoreStatus.disconnected;
    ref.read(coreStatusProvider.notifier).value = CoreStatus.disconnected;
    if (!await _core.shutdown(!isDisconnected)) return false;
    if (!await connectCore() || !await initCore()) return false;
    return true;
  }

  Future<bool?> tryStartCore([bool start = false]) async {
    if (_core.isCompleted) return null;
    return restartCore(start);
  }

  void handleCoreDisconnected() {
    ref.read(coreStatusProvider.notifier).value = CoreStatus.disconnected;
  }

  static Future<bool> _scanTunInterfacesOnce() async {
    final interfaces = await NetworkInterface.list(
      includeLoopback: false,
      includeLinkLocal: false,
    );
    for (final nic in interfaces) {
      final lower = nic.name.toLowerCase();
      if (lower == 'mclash' || lower.contains('mclash')) {
        return true;
      }
      final hasFakeIp = nic.addresses.any(
        (a) =>
            a.type == InternetAddressType.IPv4 &&
            a.address.startsWith('198.18.'),
      );
      if (hasFakeIp) return true;
    }
    return false;
  }

  static Future<bool> _defaultTunInterfaceAlive() async {
    try {
      if (await _scanTunInterfacesOnce()) return true;
      await Future<void>.delayed(const Duration(milliseconds: 400));
      return await _scanTunInterfacesOnce();
    } catch (_) {
      return true;
    }
  }

  static Future<bool> _probeTcpPortOnce(int port) async {
    Socket? sock;
    try {
      sock = await Socket.connect(
        '127.0.0.1',
        port,
        timeout: const Duration(milliseconds: 1800),
      );
      return true;
    } catch (_) {
      return false;
    } finally {
      sock?.destroy();
    }
  }

  static Future<bool> _defaultLocalTcpPortAlive(int port) async {
    if (await _probeTcpPortOnce(port)) return true;
    // 防 macOS 后台 App Nap 事件循环唤醒瞬时抖动误判：间隔 500ms 二次确认仍不通才判定未就绪
    await Future<void>.delayed(const Duration(milliseconds: 500));
    return _probeTcpPortOnce(port);
  }

  /// End-to-end runtime liveness & self-heal reconciler across macOS/Windows
  /// sleep/wake, network transitions, background timers, and silent TUN/IPC drops.
  Future<bool> ensureRuntimeHealthy({
    required String reason,
    bool allowInTest = false,
    Future<bool> Function()? tunInterfaceAliveChecker,
    Future<bool> Function(int port)? localPortAliveChecker,
  }) {
    if (!allowInTest && Platform.environment.containsKey('FLUTTER_TEST')) {
      return Future<bool>.value(true);
    }
    return _pendingHealthCheck ??= _performRuntimeHealthCheck(
      reason: reason,
      tunInterfaceAliveChecker: tunInterfaceAliveChecker,
      localPortAliveChecker: localPortAliveChecker,
    ).whenComplete(() => _pendingHealthCheck = null);
  }

  Future<bool> _performRuntimeHealthCheck({
    required String reason,
    Future<bool> Function()? tunInterfaceAliveChecker,
    Future<bool> Function(int port)? localPortAliveChecker,
  }) async {
    final setup = ref.read(setupActionProvider.notifier);
    if (!setup.hasRunIntent) return true;
    if (ref.read(inPrivilegeEscalationProvider) ||
        ref.read(suspendProvider) ||
        setup.hasActiveStatusTransaction ||
        setup.hasPendingSetup ||
        _pendingRestart != null) {
      return true;
    }

    // 1. Disconnected core or dropped start state despite active run intent
    if (ref.read(coreStatusProvider) != CoreStatus.connected ||
        !ref.read(isStartProvider)) {
      commonPrint.log(
        '[WATCHDOG] 检测到运行意图在线但代理未就绪 ($reason)，正在自动重连恢复…',
        logLevel: LogLevel.warning,
      );
      _core.preparePrivilegedAttempt();
      final ok = await setup.runPreservingIntent(() => restartCore(true));
      if (ok && ref.read(isStartProvider)) {
        _reactivateSmartProxyAfterHeal();
      }
      return ok;
    }

    // 2. Desktop IPC control-plane heartbeat check
    if (system.isDesktop) {
      final ipcAlive = await _core.isInit;
      if (!setup.hasRunIntent) return true;
      if (!ipcAlive) {
        commonPrint.log(
          '[WATCHDOG] 内核 IPC 心跳探活未响应 ($reason)，正在执行热自愈重启…',
          logLevel: LogLevel.warning,
        );
        _core.preparePrivilegedAttempt();
        final ok = await setup.runPreservingIntent(() => restartCore(true));
        if (ok && ref.read(isStartProvider)) {
          _reactivateSmartProxyAfterHeal();
        }
        return ok;
      }
    }

    // 3. Desktop TUN virtual interface attachment check (e.g. utun dropped on sleep/wake)
    if (system.isDesktop &&
        ref.read(realTunEnableProvider) &&
        ref.read(patchClashConfigProvider).tun.enable) {
      final checkTun = tunInterfaceAliveChecker ?? _defaultTunInterfaceAlive;
      if (!await checkTun()) {
        commonPrint.log(
          '[WATCHDOG] 检测到虚拟网卡隧道脱落 ($reason)，正在无感重建 TUN 隧道…',
          logLevel: LogLevel.warning,
        );
        _core.preparePrivilegedAttempt();
        final reapplied = await setup.runPreservingIntent(
          () => setup.applyProfileChecked(force: true, silence: true),
        );
        final restartedListener = reapplied && await _core.startListener();
        if (!restartedListener || !await checkTun()) {
          final ok = await setup.runPreservingIntent(() => restartCore(true));
          if (ok && ref.read(isStartProvider)) {
            _reactivateSmartProxyAfterHeal();
          }
          return ok;
        }
      }
    }

    // 4. AI Shield dedicated local ingress port (:27890) liveness check
    if (system.isDesktop) {
      final aiSummary = ref.read(aiShieldLiveSummaryProvider);
      if (aiSummary.enabled &&
          aiSummary.dedicatedIngressEnabled &&
          !aiSummary.isBusy) {
        final checkPort = localPortAliveChecker ?? _defaultLocalTcpPortAlive;
        if (!await checkPort(aiSummary.dedicatedPort)) {
          commonPrint.log(
            '[WATCHDOG] 检测到 AI 护航专口 :${aiSummary.dedicatedPort} 未就绪 ($reason)，正在自动恢复监听…',
            logLevel: LogLevel.warning,
          );
          final reapplied = await setup.runPreservingIntent(
            () => setup.applyProfileChecked(force: true, silence: true),
          );
          if (reapplied) {
            await _core.startListener();
          }
          if (!await checkPort(aiSummary.dedicatedPort)) {
            final ok = await setup.runPreservingIntent(() => restartCore(true));
            if (ok && ref.read(isStartProvider)) {
              _reactivateSmartProxyAfterHeal();
            }
            return ok;
          }
        }
      }
    }

    return ref.read(isStartProvider) &&
        ref.read(coreStatusProvider) == CoreStatus.connected;
  }

  void _reactivateSmartProxyAfterHeal() {
    final pid = ref.read(currentProfileIdProvider);
    if (pid == null) return;
    final homeProps = ref.read(beginnerHomeProvider);
    final preset = homeProps.profiles['$pid'];
    final isDeep = ref.read(realTunEnableProvider);
    final target = isDeep ? preset?.deep : preset?.daily;
    if (target != null) {
      ref.read(smartProxyProbeControllerProvider).activate(
            isDeep ? SmartProxyPolicy.deep : SmartProxyPolicy.daily,
            target,
          );
    }
  }
}

@Riverpod(keepAlive: true)
class SystemAction extends _$SystemAction {
  @override
  void build() {}

  Future<List<Package>> getPackages() async {
    if (ref.read(isMobileViewProvider)) {
      await Future.delayed(commonDuration);
    }
    if (ref.read(packagesProvider).isEmpty) {
      ref.read(packagesProvider.notifier).value =
          await app?.getPackages() ?? [];
    }
    return ref.read(packagesProvider);
  }

  Future<void> handleExit([bool needSave = false]) async {
    Future.delayed(const Duration(seconds: 3), () {
      system.exit();
    });
    try {
      await Future.wait([
        if (needSave) preferences.saveConfig(ref.read(configProvider)),
        if (system.isWindows)
          WindowsWfpFailClosedController.instance.disarmOnExit(),
        if (macOS != null) macOS!.updateDns(true),
        if (proxy != null) proxy!.stopProxy(),
        if (tray != null) tray!.destroy(),
      ]);
      await window?.close();
      await coreController.destroy();
      commonPrint.log('exit');
    } finally {
      system.exit();
    }
  }

  Future<void> handleBackOrExit() async {
    if (ref.read(backBlockProvider)) return;
    if (ref.read(appSettingProvider).minimizeOnExit) {
      if (system.isDesktop) {
        await preferences.saveConfig(ref.read(configProvider));
      }
      await system.back();
    } else {
      await handleExit();
    }
  }

  Future<void> updateVisible() async {
    final visible = await window?.isVisible;
    if (visible != null && !visible) {
      window?.show();
    } else {
      window?.hide();
    }
  }

  void updateTun() {
    final setupNotifier = ref.read(setupActionProvider.notifier);
    final currentTun = setupNotifier.isStart
        ? ref.read(realTunEnableProvider)
        : ref.read(patchClashConfigProvider).tun.enable;
    unawaited(setupNotifier.setTunEnabledAtomically(!currentTun));
  }

  void updateSystemProxy() {
    ref
        .read(networkSettingProvider.notifier)
        .update((state) => state.copyWith(systemProxy: !state.systemProxy));
  }

  void updateAutoLaunch() {
    ref
        .read(appSettingProvider.notifier)
        .update((state) => state.copyWith(autoLaunch: !state.autoLaunch));
  }

  Future<void> updateTray() async {
    tray?.update(
      trayState: ref.read(trayStateProvider),
      traffic: ref.read(
        trafficsProvider.select(
          (state) => state.list.safeLast(const Traffic()),
        ),
      ),
    );
  }

  Future<void> updateLocalIp() async {
    ref.read(localIpProvider.notifier).value = null;
    await Future.delayed(commonDuration);
    ref.read(localIpProvider.notifier).value = await utils.getLocalIpAddress();
  }
}

@Riverpod(keepAlive: true)
class StoreAction extends _$StoreAction {
  @override
  void build() {}

  Future<void> shakingStore() async {
    final profileIds = ref.read(
      profilesProvider.select((state) => state.map((item) => item.id)),
    );
    final scriptIds = await ref.read(
      scriptsProvider.future.select(
        (state) async => (await state).map((item) => item.id),
      ),
    );
    final pathsToDelete = await shakingProfileTask(VM2(profileIds, scriptIds));
    if (pathsToDelete.isNotEmpty) {
      final deleteFutures = pathsToDelete.map((path) async {
        try {
          final res = await coreController.deleteFile(path);
          if (res.isNotEmpty) throw res;
        } catch (e) {
          rethrow;
        }
      });
      await Future.wait(deleteFutures);
    }
  }

  void savePreferencesDebounce() {
    debouncer.call(FunctionTag.savePreferences, () async {
      await preferences.saveConfig(ref.read(configProvider));
    });
  }

  Future handleClear() async {
    await preferences.clearPreferences();
    commonPrint.log('clear preferences');
    await database.close();
    await File(await appPath.databasePath).safeDelete(recursive: true);
    final homeDir = Directory(await appPath.profilesPath);
    await for (final file in homeDir.list(recursive: true)) {
      await coreController.deleteFile(file.path);
    }
    await preferences.clearPreferences();
    ref.read(systemActionProvider.notifier).handleExit(false);
  }
}

@Riverpod(keepAlive: true)
class ThemeAction extends _$ThemeAction {
  @override
  void build() {}

  void updateBrightness() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(systemBrightnessProvider.notifier).value =
          WidgetsBinding.instance.platformDispatcher.platformBrightness;
    });
  }

  void updateViewSize(Size size) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(viewSizeProvider.notifier).value = size;
    });
  }
}

@Riverpod(keepAlive: true)
class ProxiesAction extends _$ProxiesAction {
  @override
  void build() {}

  void updateGroupsDebounce([Duration? duration]) {
    debouncer.call(FunctionTag.updateGroups, updateGroups, duration: duration);
  }

  void changeProxyDebounce(String groupName, String proxyName) {
    debouncer.call(FunctionTag.changeProxy, (
      String groupName,
      String proxyName,
    ) async {
      await changeProxy(groupName: groupName, proxyName: proxyName);
      updateGroupsDebounce();
    }, args: [groupName, proxyName]);
  }

  Future<void> updateGroups() async {
    try {
      commonPrint.log('updateGroups');
      ref.read(groupsProvider.notifier).value = await retry(
        task: () async {
          final sortType = ref.read(
            proxiesStyleSettingProvider.select((state) => state.sortType),
          );
          final delayMap = ref.read(delayDataSourceProvider);
          final testUrl = ref.read(
            appSettingProvider.select((state) => state.testUrl),
          );
          final selectedMap = ref.read(
            currentProfileProvider.select((state) => state?.selectedMap ?? {}),
          );
          return coreController.getProxiesGroups(
            selectedMap: selectedMap,
            sortType: sortType,
            delayMap: delayMap,
            defaultTestUrl: testUrl,
          );
        },
        retryIf: (res) => res.isEmpty,
      );
    } catch (e) {
      commonPrint.log('updateGroups error: $e');
      ref.read(groupsProvider.notifier).value = [];
    }
  }

  void updateCurrentGroupName(String groupName) {
    final profile = ref.read(currentProfileProvider);
    if (profile == null || profile.currentGroupName == groupName) return;
    ref
        .read(profilesProvider.notifier)
        .put(profile.copyWith(currentGroupName: groupName));
  }

  void updateCurrentUnfoldSet(Set<String> value) {
    final currentProfile = ref.read(currentProfileProvider);
    if (currentProfile == null) return;
    ref
        .read(profilesProvider.notifier)
        .put(currentProfile.copyWith(unfoldSet: value));
  }

  void setDelay(Delay delay) {
    ref.read(delayDataSourceProvider.notifier).setDelay(delay);
  }

  Future<void> changeProxy({
    required String groupName,
    required String proxyName,
  }) async {
    final error = await coreController.changeProxy(
      ChangeProxyParams(groupName: groupName, proxyName: proxyName),
    );
    if (error.isNotEmpty) throw StateError(error);
    if (ref.read(appSettingProvider).closeConnections) {
      await coreController.closeConnections();
    } else {
      await coreController.resetConnections();
    }
    ref.read(checkIpNumProvider.notifier).add();
  }

  Future<String> updateProvider(
    ExternalProvider provider, {
    bool showLoading = false,
  }) async {
    try {
      if (showLoading) {
        ref.read(isUpdatingProvider(provider.updatingKey).notifier).value =
            true;
      }
      final message = await coreController.updateExternalProvider(
        providerName: provider.name,
      );
      if (message.isNotEmpty) return message;
      ref
          .read(providersProvider.notifier)
          .setProvider(await coreController.getExternalProvider(provider.name));
      return '';
    } finally {
      ref.read(isUpdatingProvider(provider.updatingKey).notifier).value = false;
    }
  }
}

@Riverpod(keepAlive: true)
class ProfilesAction extends _$ProfilesAction {
  final Map<int, DateTime> _autoUpdateBackoffUntil = <int, DateTime>{};

  @override
  void build() {
    _autoUpdateBackoffUntil.clear();
  }

  void updateCurrentSelectedMap(String groupName, String proxyName) {
    final currentProfile = ref.read(currentProfileProvider);
    if (currentProfile != null &&
        currentProfile.selectedMap[groupName] != proxyName) {
      final selectedMap = Map<String, String>.from(currentProfile.selectedMap)
        ..[groupName] = proxyName;
      ref
          .read(profilesProvider.notifier)
          .put(currentProfile.copyWith(selectedMap: selectedMap));
    }
  }

  Future<void> deleteProfile(int id) async {
    final prevAiLane = ref
        .read(beginnerHomeProvider)
        .profiles['$id']
        ?.lanes
        .where((l) => l.scene == LaneScene.ai && l.enable)
        .firstOrNull;
    ref.read(profilesProvider.notifier).del(id);
    ref.read(beginnerHomeProvider.notifier).update((s) {
      final map = Map<String, BeginnerProfilePreset>.from(s.profiles)
        ..remove('$id');
      return s.copyWith(profiles: map);
    });
    clearEffect(id);
    final currentProfileId = ref.read(currentProfileIdProvider);
    if (currentProfileId == id) {
      final profiles = ref.read(profilesProvider);
      if (profiles.isNotEmpty) {
        final updateId = profiles.first.id;
        if (prevAiLane != null) {
          ref.read(beginnerHomeProvider.notifier).update((s) {
            final map = Map<String, BeginnerProfilePreset>.from(s.profiles);
            final targetPreset =
                map['$updateId'] ?? const BeginnerProfilePreset();
            if (!targetPreset.lanes.any(
              (l) => l.scene == LaneScene.ai && l.enable,
            )) {
              final lanes = List<ProxyLane>.from(targetPreset.lanes)
                ..removeWhere((l) => l.scene == LaneScene.ai)
                ..add(prevAiLane);
              map['$updateId'] = targetPreset.copyWith(lanes: lanes);
            }
            return s.copyWith(profiles: map);
          });
        }
        ref.read(currentProfileIdProvider.notifier).value = updateId;
      } else if (prevAiLane != null &&
          ref.read(aiShieldConfigProvider).customProxies.isNotEmpty) {
        await ref
            .read(aiShieldControllerProvider)
            .preserveCustomAiOnEmptyProfiles(prevAiLane);
      } else {
        ref.read(currentProfileIdProvider.notifier).value = null;
        ref.read(setupActionProvider.notifier).updateStatus(false);
      }
    }
  }

  Future<void> autoUpdateProfiles() async {
    final now = DateTime.now();
    for (final profile in ref.read(profilesProvider)) {
      if (!profile.autoUpdate) continue;
      final backoffUntil = _autoUpdateBackoffUntil[profile.id];
      if (backoffUntil != null && now.isBefore(backoffUntil)) {
        continue;
      }
      final isNotNeedUpdate = profile.lastUpdateDate
          ?.add(profile.autoUpdateDuration)
          .isBeforeNow;
      if (isNotNeedUpdate == false || profile.type == ProfileType.file) {
        continue;
      }
      try {
        await updateProfile(profile);
        _autoUpdateBackoffUntil.remove(profile.id);
      } catch (e) {
        // 失效/过期旧订阅拉取失败后退避 6 小时，避免每 20 分钟重复请求冲击内核校验与日志
        _autoUpdateBackoffUntil[profile.id] = DateTime.now().add(
          const Duration(hours: 6),
        );
        commonPrint.log(e.toString(), logLevel: LogLevel.warning);
      }
    }
  }

  void putProfile(Profile profile) {
    ref.read(profilesProvider.notifier).put(profile);
    final currentId = ref.read(currentProfileIdProvider);
    if (currentId != null) {
      final currentProfile = ref.read(profilesProvider).getProfile(currentId);
      final isBootstrapPlaceholder = ref
          .read(setupActionProvider.notifier)
          .isStandaloneAiBootstrapProfile(currentProfile);
      final aiSummary = ref.read(aiShieldLiveSummaryProvider);
      if (!isBootstrapPlaceholder &&
          aiSummary.status != AiShieldChannelStatus.circuitBroken) {
        return;
      }
      if (isBootstrapPlaceholder && profile.id != currentId) {
        // 交接旧底座上的独立 AI 护航状态并清理临时空底座
        final prevAiLane = ref
            .read(beginnerHomeProvider)
            .profiles['$currentId']
            ?.lanes
            .where((l) => l.scene == LaneScene.ai && l.enable)
            .firstOrNull;
        ref.read(profilesProvider.notifier).del(currentId);
        unawaited(clearEffect(currentId));
        ref.read(beginnerHomeProvider.notifier).update((s) {
          final map = Map<String, BeginnerProfilePreset>.from(s.profiles)
            ..remove('$currentId');
          if (prevAiLane != null) {
            final preset =
                map['${profile.id}'] ?? const BeginnerProfilePreset();
            final lanes = List<ProxyLane>.from(preset.lanes)
              ..removeWhere((l) => l.scene == LaneScene.ai)
              ..add(prevAiLane);
            map['${profile.id}'] = preset.copyWith(lanes: lanes);
          }
          return s.copyWith(
            profiles: map,
            aiShield: s.aiShield.copyWith(
              standaloneBootstrapProfileId:
                  s.aiShield.standaloneBootstrapProfileId == currentId
                  ? null
                  : s.aiShield.standaloneBootstrapProfileId,
              startedStandaloneByAiShield: false,
            ),
          );
        });
      }
    }
    ref.read(currentProfileIdProvider.notifier).value = profile.id;
  }

  Future<void> updateProfiles() async {
    for (final profile in ref.read(profilesProvider)) {
      if (profile.type == ProfileType.file) continue;
      await updateProfile(profile);
    }
  }

  Future<void> updateProfile(
    Profile profile, {
    bool showLoading = false,
  }) async {
    try {
      if (showLoading) {
        ref.read(isUpdatingProvider(profile.updatingKey).notifier).value = true;
      }
      ref.read(profilesProvider.notifier).put(profile);
      final newProfile = await profile.update();
      _autoUpdateBackoffUntil.remove(profile.id);
      ref.read(profilesProvider.notifier).put(newProfile);
      if (profile.id == ref.read(currentProfileIdProvider)) {
        final activeAiLane = ref
            .read(beginnerHomeProvider)
            .profiles['${profile.id}']
            ?.lanes
            .where((l) => l.scene == LaneScene.ai && l.enable)
            .firstOrNull;
        if (activeAiLane != null &&
            ref.read(aiShieldConfigProvider).autoHandoverOnProfileSwitch) {
          await ref
              .read(aiShieldControllerProvider)
              .resolveHandoverForProfile(
                profile.id,
                prevLane: activeAiLane,
                silentIfValid: true,
              );
        }
        ref
            .read(setupActionProvider.notifier)
            .applyProfileDebounce(silence: true);
      }
    } finally {
      ref.read(isUpdatingProvider(profile.updatingKey).notifier).value = false;
    }
  }

  Future<void> addProfileFormFile() async {
    final platformFile = await globalState.safeRun(picker.pickerFile);
    final bytes = platformFile?.bytes;
    if (bytes == null) return;
    globalState.navigatorKey.currentState?.popUntil((route) => route.isFirst);
    ref.read(currentPageLabelProvider.notifier).toProfiles();
    final profile = await globalState.loadingRun(
      tag: LoadingTag.profiles,
      () async {
        return Profile.normal(label: platformFile?.name).saveFile(bytes);
      },
      title: currentAppLocalizations.addProfile,
    );
    if (profile != null) {
      putProfile(profile);
    }
  }

  Future<void> addProfileFormURL(String url) async {
    if (globalState.navigatorKey.currentState?.canPop() ?? false) {
      globalState.navigatorKey.currentState?.popUntil((route) => route.isFirst);
    }
    ref.read(currentPageLabelProvider.notifier).value = PageLabel.profiles;
    final profile = await globalState.loadingRun(
      tag: LoadingTag.profiles,
      () async {
        return Profile.normal(url: url).update();
      },
      title: currentAppLocalizations.addProfile,
    );
    if (profile != null) {
      putProfile(profile);
    }
  }

  void setProfileAndAutoApply(Profile profile) {
    ref.read(profilesProvider.notifier).put(profile);
    if (profile.id == ref.read(currentProfileIdProvider)) {
      ref.read(setupActionProvider.notifier).applyProfileDebounce();
    }
  }

  Future<void> addProfileFormQrCode() async {
    final url = await globalState.safeRun(picker.pickerConfigQRCode);
    if (url == null) return;
    addProfileFormURL(url);
  }

  void reorder(List<Profile> profiles) {
    ref.read(profilesProvider.notifier).reorder(profiles);
  }

  Future<void> clearEffect(int profileId) async {
    final profilePath = await appPath.getProfilePath(profileId.toString());
    final providersDirPath = await appPath.getProvidersDirPath(
      profileId.toString(),
    );
    final profileFile = File(profilePath);
    final isExists = await profileFile.exists();
    if (isExists) {
      await profileFile.safeDelete(recursive: true);
    }
    await coreController.deleteFile(providersDirPath);
  }
}

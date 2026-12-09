import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/providers/lane_routes.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/dashboard/widgets/traffic_usage.dart'
    as dashboard;
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'ai_shield/ai_shield.dart';
import 'app_updater.dart';
import 'core_startup_guard.dart';
import 'morewater_theme.dart';
import 'service_diagnostics.dart';
import 'smart_proxy/smart_proxy.dart';

part 'beginner_home_cockpit.dart';

enum BeginnerHomeMode { daily, deep }

class BeginnerHomeOperation {
  final String label;
  final BeginnerHomeMode? mode;

  const BeginnerHomeOperation({required this.label, this.mode});
}

final beginnerHomeOperationNotifier = ValueNotifier<BeginnerHomeOperation?>(
  null,
);

final _failoverDelayStoreProvider =
    NotifierProvider<_FailoverDelayStore, Map<String, int?>>(
      _FailoverDelayStore.new,
    );

final _beginnerProfileGroupsProvider = FutureProvider.family<List<Group>, int>((
  ref,
  profileId,
) async {
  final configMap = await coreController.getConfig(profileId);
  return _beginnerGroupsFromConfigMap(configMap);
});

class _FailoverDelayStore extends Notifier<Map<String, int?>> {
  @override
  Map<String, int?> build() => const {};

  void setAll(Map<String, int?> values) {
    state = {...state, ...values};
  }
}

enum _MclashGlyphType {
  mark,
  daily,
  deep,
  custom,
  speed,
  country,
  traffic,
  choose,
  ping,
  diagnose,
  proxies,
  // 场景专线水系 glyph(替代 emoji):AI=水滴+波、流媒体=同心波纹、直连=水流回环。
  laneAi,
  laneStreaming,
  laneDirect,
}

extension _BeginnerHomeModeExt on BeginnerHomeMode {
  String get label => switch (this) {
    BeginnerHomeMode.daily => '日常代理',
    BeginnerHomeMode.deep => '深度代理',
  };

  String get description => switch (this) {
    BeginnerHomeMode.daily => '适合网页、聊天和日常访问，轻量稳定。',
    BeginnerHomeMode.deep => '适合 App 不走代理或需要虚拟网卡接管的场景。',
  };

  _MclashGlyphType get glyph => switch (this) {
    BeginnerHomeMode.daily => _MclashGlyphType.daily,
    BeginnerHomeMode.deep => _MclashGlyphType.deep,
  };

  BeginnerProxyTarget? targetOf(BeginnerProfilePreset preset) => switch (this) {
    BeginnerHomeMode.daily => preset.daily,
    BeginnerHomeMode.deep => preset.deep,
  };
}

final beginnerHomeControllerProvider = Provider(
  (ref) => BeginnerHomeController(ref),
);

class BeginnerHomeController {
  final Ref ref;
  final CoreController? _injectedCore;
  final System? _injectedSystem;
  CoreController get _core => _injectedCore ?? coreController;
  System get _system => _injectedSystem ?? system;
  DateTime? _aiLaneLastSwitchAt;
  int _aiLaneFailCount = 0;
  int _laneGeneration = 0;
  bool _probingAi = false;
  bool _disposed = false;
  bool _autoLaneAllowed = true;

  BeginnerHomeController(
    this.ref, {
    CoreController? core,
    System? systemOverride,
  }) : _injectedCore = core,
       _injectedSystem = systemOverride {
    void invalidate() {
      _laneGeneration++;
      _aiLaneFailCount = 0;
      _aiLaneLastSwitchAt = null;
    }

    ref.listen(currentProfileIdProvider, (_, _) => invalidate());
    ref.listen(beginnerHomeProvider, (_, _) => invalidate());
    ref.listen(isStartProvider, (_, _) => invalidate());
    ref.listen(selectedMapProvider, (_, _) => releaseLaneAutomation());
    ref.listen(
      patchClashConfigProvider.select((s) => (s.mode, s.tun.enable)),
      (_, _) => releaseLaneAutomation(),
    );
    ref.listen(currentPageLabelProvider, (_, page) {
      if (page == PageLabel.dashboard) releaseLaneAutomation();
    });
    ref.onDispose(() => _disposed = true);
  }

  void releaseLaneAutomation() {
    _laneGeneration++;
    _autoLaneAllowed = false;
    _aiLaneFailCount = 0;
  }

  String? get _profileKey => ref.read(currentProfileIdProvider)?.toString();

  BeginnerProfilePreset get _currentPreset {
    final key = _profileKey;
    if (key == null) return const BeginnerProfilePreset();
    return ref.read(beginnerHomeProvider).profiles[key] ??
        const BeginnerProfilePreset();
  }

  BeginnerProxyTarget? targetFor(BeginnerHomeMode mode) {
    return mode.targetOf(_currentPreset);
  }

  void saveTarget(BeginnerHomeMode mode, BeginnerProxyTarget target) {
    final key = _profileKey;
    if (key == null) return;
    ref.read(beginnerHomeProvider.notifier).update((state) {
      final profiles = Map<String, BeginnerProfilePreset>.from(state.profiles);
      final preset = profiles[key] ?? const BeginnerProfilePreset();
      profiles[key] = switch (mode) {
        BeginnerHomeMode.daily => preset.copyWith(daily: target),
        BeginnerHomeMode.deep => preset.copyWith(deep: target),
      };
      return state.copyWith(profiles: profiles);
    });
    if (ref.read(isStartProvider) &&
        ref
            .read(beginnerHomeProvider)
            .aiShield
            .customProxies
            .any((c) => c.relayViaDailyProxy)) {
      ref.read(setupActionProvider.notifier).applyProfileDebounce(silence: true);
    }
  }

  void updateModules(List<BeginnerHomeModule> modules) {
    ref
        .read(beginnerHomeProvider.notifier)
        .update((state) => state.copyWith(modules: modules));
  }

  // ===== 场景专线（AI 专线） =====

  ProxyLane? laneOf(LaneScene scene) {
    for (final lane in _currentPreset.lanes) {
      if (lane.scene == scene) return lane;
    }
    return null;
  }

  Future<bool> _saveLane(
    LaneScene scene,
    ProxyLane? lane, {
    bool verify = false,
  }) async {
    final key = _profileKey;
    if (key == null) return false;
    if (!verify) _autoLaneAllowed = true;
    final previous = _currentPreset;
    ref.read(beginnerHomeProvider.notifier).update((state) {
      final profiles = Map<String, BeginnerProfilePreset>.from(state.profiles);
      final preset = profiles[key] ?? const BeginnerProfilePreset();
      final lanes = List<ProxyLane>.from(preset.lanes)
        ..removeWhere((l) => l.scene == scene);
      if (lane != null) lanes.add(lane);
      profiles[key] = preset.copyWith(lanes: lanes);
      return state.copyWith(profiles: profiles);
    });
    // 专线“结构”变了（增/删/换节点）需整份重载一次让组+规则集生效。
    final generation = _laneGeneration;
    final setup = ref.read(setupActionProvider.notifier);
    if (verify) {
      final applied = await setup.applyProfileChecked(
        force: true,
        silence: true,
      );
      if (_disposed || generation != _laneGeneration || key != _profileKey) {
        return false;
      }
      final actualExit = resolveLaneExit(
        ref.read(activeLaneRoutesProvider)[scene],
        ref.read(groupsProvider),
      );
      if (!applied || actualExit != lane?.target?.proxyName) {
        ref
            .read(beginnerHomeProvider.notifier)
            .update(
              (state) =>
                  state.copyWith(profiles: {...state.profiles, key: previous}),
            );
        final rollbackGeneration = _laneGeneration;
        final restored = await setup.applyProfileChecked(
          force: true,
          silence: true,
        );
        if (!_disposed &&
            rollbackGeneration == _laneGeneration &&
            key == _profileKey &&
            !restored) {
          ref.read(activeLaneRoutesProvider.notifier).replace(const {});
        }
        return false;
      }
    } else {
      await setup.applyProfile(force: true, silence: true);
      if (_disposed || generation != _laneGeneration || key != _profileKey) {
        return false;
      }
    }
    // 重载会瞬断，主动重触发网络检测，避免首页短暂误报“异常”。
    ref.read(checkIpNumProvider.notifier).add();
    return true;
  }

  /// 该国家下的默认候选节点（取第一个；用户可在换节点 sheet 里按延迟挑更快的）。
  SmartProxyCandidate? _bestCandidate(String countryCode) {
    final candidates = ref.read(smartProxyCandidatesProvider(countryCode));
    return candidates.isEmpty ? null : candidates.first;
  }

  BeginnerProxyTarget _laneTargetFrom(SmartProxyCandidate candidate) {
    return BeginnerProxyTarget(
      groupName: candidate.groupName,
      proxyName: candidate.proxyName,
      // 默认锁国家自动护航：节点挂了在同国家自动换（复用智能护航）。
      type: BeginnerProxyTargetType.autoCountry,
      countryCode: candidate.countryCode,
    );
  }

  /// 开启场景专线（通用）——三块统一“一键开”，绝不静默失败。
  /// - toDirect 场景(直连)：无需节点，直接开。
  /// - 节点场景有默认国家(AI)：自动挑该国第一个可用节点 1 步生效。
  /// - 节点场景无默认国家(流媒体)：取全部候选(美国优先)第一个可用节点一键开，
  ///   对齐 AI 体验；“选地区/换节点”降级为开启后的可选操作(见 _LaneNodeLine)。
  /// - 确实无任何可用节点：返回 false，由卡片进入“无可用节点”自解释态(不再弹选择器/不静默)。
  Future<bool> enableLane(LaneScene scene) async {
    if (scene == LaneScene.ai) {
      return ref.read(aiShieldControllerProvider).enableAiShield();
    }
    final info = laneSceneInfoOf(scene);
    if (info.toDirect) {
      await _saveLane(scene, ProxyLane(scene: scene, enable: true));
      globalState.showNotifier('${info.label}已开启');
      return true;
    }
    // 有默认国家先按国家挑；没默认国家(流媒体)或该国无节点则退回全部候选第一个。
    final candidate =
        (info.defaultCountryCode.isNotEmpty
            ? _bestCandidate(info.defaultCountryCode)
            : null) ??
        (laneAllCandidates().isEmpty ? null : laneAllCandidates().first);
    if (candidate == null) return false;
    await _saveLane(
      scene,
      ProxyLane(scene: scene, enable: true, target: _laneTargetFrom(candidate)),
    );
    globalState.showNotifier('${info.label}已开启 · 出口 ${candidate.proxyName}');
    return true;
  }

  /// 全部可选节点（美国优先排序），供 AI 专线“换节点/手动挑”用。
  List<SmartProxyCandidate> laneAllCandidates() {
    final all = ref.read(smartProxyCandidatesProvider(null));
    final sorted = [...all];
    sorted.sort((a, b) {
      int rank(String c) => c == 'US' ? 0 : 1;
      final r = rank(a.countryCode).compareTo(rank(b.countryCode));
      return r != 0 ? r : a.countryCode.compareTo(b.countryCode);
    });
    return sorted;
  }

  /// AI 专线节点的“连接速度”测试：用通用测速 URL 测当前节点延迟（区别于 AI 可用性探测）。
  Future<Delay> probeLaneNodeDelay(LaneScene scene) async {
    final proxyName = laneOf(scene)?.target?.proxyName;
    if (proxyName == null) return const Delay(name: '', url: '', value: -1);
    final testUrl = ref.read(appSettingProvider.select((s) => s.testUrl));
    return _core.getDelay(testUrl, proxyName);
  }

  Future<void> disableLane(LaneScene scene) async {
    if (scene == LaneScene.ai) {
      await ref.read(aiShieldControllerProvider).disableAiShield();
      return;
    }
    final lane = laneOf(scene);
    if (lane == null) return;
    if (scene == LaneScene.ai) {
      ref.read(aiShieldRuntimeProvider.notifier).recordActivePort(null);
      ref.read(aiShieldRuntimeProvider.notifier).recordConflict(null);
    }
    await _saveLane(scene, lane.copyWith(enable: false));
  }

  Future<void> setLaneNode(
    LaneScene scene,
    SmartProxyCandidate candidate, {
    bool notify = true,
  }) async {
    if (scene == LaneScene.ai) {
      ref.read(aiShieldRuntimeProvider.notifier).resetQuarantine();
    }
    final lane = laneOf(scene) ?? ProxyLane(scene: scene);
    await _saveLane(
      scene,
      lane.copyWith(enable: true, target: _laneTargetFrom(candidate)),
    );
    if (notify) {
      globalState.showNotifier(
        '已切换${laneSceneInfoOf(scene).label}节点 · ${candidate.proxyName}',
      );
    }
  }

  /// 探测“该场景能不能用”：用场景自带的可用性 URL 测速（直连/无 URL 场景跳过）。
  Future<Delay> probeLaneReachability(LaneScene scene) async {
    final info = laneSceneInfoOf(scene);
    if (info.availabilityTestUrl.isEmpty) {
      return const Delay(name: '', url: '', value: -1);
    }
    final proxyName = laneOf(scene)?.target?.proxyName;
    if (proxyName == null) {
      return const Delay(name: '', url: '', value: -1);
    }
    return _core.getDelay(info.availabilityTestUrl, proxyName);
  }

  /// AI 专线后台自动保线：探测 AI 可用性（用 AI 域名），连续失败则在“同国家”
  /// 其他候选里自动换，绝不跨国（保 IP 一致性）。同国家无候选则只提醒。
  void resetAiLaneFailureState() {
    _aiLaneFailCount = 0;
  }

  Future<void> probeAiLane() async {
    if (_probingAi || _disposed) return;
    _probingAi = true;
    try {
      await _probeAiLane();
    } finally {
      _probingAi = false;
    }
  }

  Future<void> _probeAiLane() async {
    ref.read(selectedMapProvider);
    if (!ref.read(isStartProvider) || !_autoLaneAllowed) return;
    final generation = _laneGeneration;
    final profileKey = _profileKey;
    bool isCurrent() =>
        !_disposed &&
        generation == _laneGeneration &&
        profileKey == _profileKey &&
        _autoLaneAllowed &&
        ref.read(isStartProvider);
    final lane = laneOf(LaneScene.ai);
    final target = lane?.target;
    if (lane == null || !lane.enable || target == null) {
      _aiLaneFailCount = 0;
      return;
    }
    final isTestEnv = Platform.environment.containsKey('FLUTTER_TEST');
    if (!isTestEnv &&
        NetworkConnectivityGuard.instance.isInNetworkBlindWindow) {
      return;
    }
    final info = laneSceneInfoOf(LaneScene.ai);
    var delay = await _core.getDelay(
      info.availabilityTestUrl,
      target.proxyName,
    );
    if (!isCurrent()) return;
    if ((delay.value ?? -1) <= 0 && !isTestEnv) {
      if (NetworkConnectivityGuard.instance.isInNetworkBlindWindow) {
        return;
      }
      await Future<void>.delayed(const Duration(milliseconds: 2200));
      if (!isCurrent() ||
          NetworkConnectivityGuard.instance.isInNetworkBlindWindow) {
        return;
      }
      delay = await _core.getDelay(
        info.availabilityTestUrl,
        target.proxyName,
      );
      if (!isCurrent()) return;
    }
    if ((delay.value ?? -1) > 0) {
      _aiLaneFailCount = 0;
      NetworkConnectivityGuard.instance.markPositiveProbe(target.proxyName);
      final ms = delay.value!;
      final delayNotifier = ref.read(delayDataSourceProvider.notifier);
      final defaultUrl = ref.read(appSettingProvider).testUrl;
      delayNotifier.setDelay(
        Delay(name: target.proxyName, url: kAiShieldHealthUrl, value: ms),
      );
      delayNotifier.setDelay(
        Delay(name: target.proxyName, url: info.availabilityTestUrl, value: ms),
      );
      if (defaultUrl.isNotEmpty) {
        delayNotifier.setDelay(
          Delay(name: target.proxyName, url: defaultUrl, value: ms),
        );
      }
      return;
    }
    _aiLaneFailCount++;
    if (_aiLaneFailCount < 2) return; // 连续 2 次才动，避免抖动误切
    final now = DateTime.now();
    if (_aiLaneLastSwitchAt != null &&
        now.difference(_aiLaneLastSwitchAt!) < smartProxyCooldown) {
      return; // 冷却中
    }
    final homeCfg = ref.read(beginnerHomeProvider);
    final matchingCustom = homeCfg.aiShield.customProxies
        .where((c) => c.name == target.proxyName)
        .firstOrNull;
    if (matchingCustom != null && matchingCustom.relayViaDailyProxy) {
      final relayGroup = ref.read(groupsProvider).getGroup('Mclash-AI-Relay');
      final relayDead =
          relayGroup != null &&
          relayGroup.all.length == 1 &&
          relayGroup.all.first.name == 'REJECT';
      if (relayDead) {
        _aiLaneLastSwitchAt = now;
        ref.read(aiShieldRuntimeProvider.notifier).pushEvent(
          severity: 'warn',
          title: '前置日常梯子跳板不可用',
          detail: '家宽「${matchingCustom.name}」依赖前置梯子中转，请换一条可用的日常节点或改用本机直连。',
        );
        globalState.showNotifier('AI 护航：前置日常梯子节点不可用，请切换日常节点或改用直连');
        return;
      }
    }
    if (target.type == BeginnerProxyTargetType.manual ||
        !homeCfg.aiShield.allowSameCountryFailover) {
      _aiLaneLastSwitchAt = now;
      ref.read(aiShieldRuntimeProvider.notifier).pushEvent(
        severity: 'bad',
        title: '锁定 AI 节点不可用（已触发防漏熔断）',
        detail: '节点「${target.proxyName}」连续探测超时，专口保持阻断保护，请换新代理恢复。',
      );
      globalState.showNotifier('AI 护航：当前锁定节点不可用，已触发防漏熔断保护，请检查或更换节点');
      return;
    }
    final aiRuntime = ref.read(aiShieldRuntimeProvider);
    final country =
        (target.countryCode ?? matchingCustom?.countryCode ?? info.defaultCountryCode)
            .toUpperCase();
    final allCountryCandidates = ref.read(smartProxyCandidatesProvider(country));
    final pinnedIp = extractExplicitIpv4FromNodeName(target.proxyName);
    final hasSameExplicitIpSiblings =
        pinnedIp != null &&
        allCountryCandidates.any(
          (c) =>
              c.proxyName != target.proxyName &&
              !aiRuntime.quarantinedProxies.contains(c.proxyName) &&
              c.countryCode.toUpperCase() == country &&
              extractExplicitIpv4FromNodeName(c.proxyName) == pinnedIp,
        );
    final pinnedPurity = aiRuntime.purityByProxy[target.proxyName];
    final customCandidates = <SmartProxyCandidate>[
      for (final c in homeCfg.aiShield.customProxies)
        if (c.name != target.proxyName &&
            c.countryCode.toUpperCase() == country &&
            !aiRuntime.quarantinedProxies.contains(c.name) &&
            isCompatibleAiFailoverCandidate(
              pinnedName: target.proxyName,
              pinnedIsCustom: matchingCustom != null,
              pinnedPurity: pinnedPurity,
              candidateName: c.name,
              candidateIsCustom: true,
              candidatePurity: aiRuntime.purityByProxy[c.name],
              hasSameExplicitIpSiblings: hasSameExplicitIpSiblings,
            ))
          SmartProxyCandidate(
            profileId: profileKey ?? '',
            groupName: 'GLOBAL',
            proxyName: c.name,
            countryCode: c.countryCode.toUpperCase(),
          ),
    ];
    final candidates = <SmartProxyCandidate>[
      ...customCandidates,
      ...allCountryCandidates.where((c) {
        if (c.proxyName == target.proxyName) return false;
        if (customCandidates.any((cc) => cc.proxyName == c.proxyName)) {
          return false;
        }
        if (aiRuntime.quarantinedProxies.contains(c.proxyName)) return false;
        final cached = aiRuntime.purityByProxy[c.proxyName];
        if (cached != null &&
            (cached.supportedRegion != true ||
                !cached.tier.isFailoverQualified ||
                cached.torOrAbuseFlag == true)) {
          return false;
        }
        return isCompatibleAiFailoverCandidate(
          pinnedName: target.proxyName,
          pinnedIsCustom: matchingCustom != null,
          pinnedPurity: pinnedPurity,
          candidateName: c.proxyName,
          candidateIsCustom: false,
          candidatePurity: cached,
          hasSameExplicitIpSiblings: hasSameExplicitIpSiblings,
        );
      }),
    ];
    if (candidates.isEmpty) {
      _aiLaneLastSwitchAt = now; // 节流提醒
      globalState.showNotifier('AI 专线：同国家暂无其他可用节点，请检查或手动更换');
      return;
    }
    for (final candidate in candidates.take(3)) {
      final backupDelay = await _core.getDelay(
        info.availabilityTestUrl,
        candidate.proxyName,
      );
      if (!isCurrent()) return;
      if ((backupDelay.value ?? -1) <= 0) continue;
      final applied = await _saveLane(
        LaneScene.ai,
        lane.copyWith(target: _laneTargetFrom(candidate)),
        verify: true,
      );
      if (!applied) return;
      if (_disposed ||
          profileKey != _profileKey ||
          laneOf(LaneScene.ai)?.enable != true ||
          laneOf(LaneScene.ai)?.target?.proxyName != candidate.proxyName) {
        return;
      }
      _aiLaneFailCount = 0;
      _aiLaneLastSwitchAt = DateTime.now();
      ref.read(aiShieldRuntimeProvider.notifier).pushEvent(
        severity: 'ok',
        title: 'AI 护航同国自动容灾成功',
        detail: '原节点超时，已平滑切换至同地区节点「${candidate.proxyName}」',
      );
      globalState.showNotifier('AI 专线节点异常，已自动切到同国家节点「${candidate.proxyName}」');
      return;
    }
  }

  Future<bool> configureMode(
    BeginnerHomeMode mode,
    BeginnerProxyTarget target, {
    bool deferSystemProxyDisable = false,
  }) async {
    final currentProfileId = ref.read(currentProfileIdProvider);
    final targetProfileId = target.profileId ?? currentProfileId;
    if (targetProfileId == null) {
      return false;
    }
    if (targetProfileId != currentProfileId) {
      final targetProfile = ref
          .read(profilesProvider)
          .getProfile(targetProfileId);
      if (targetProfile == null) {
        globalState.showNotifier('目标厂商配置不存在');
        return false;
      }
      final runtimeNotifier = ref.read(aiShieldRuntimeProvider.notifier);
      runtimeNotifier.beginExplicitProfileSwitch();
      try {
        if (currentProfileId != null) {
          final homeProps = ref.read(beginnerHomeProvider);
          final prevAi = homeProps.profiles['$currentProfileId']?.lanes
              .where((l) => l.scene == LaneScene.ai && l.enable)
              .firstOrNull;
          if (prevAi != null &&
              homeProps.aiShield.autoHandoverOnProfileSwitch) {
            final nextPreset =
                homeProps.profiles['$targetProfileId'] ??
                const BeginnerProfilePreset();
            if (!nextPreset.lanes.any(
              (l) => l.scene == LaneScene.ai && l.enable,
            )) {
              final nextProfiles = Map<String, BeginnerProfilePreset>.from(
                homeProps.profiles,
              )..['$targetProfileId'] = nextPreset.copyWith(
                  lanes: [
                    for (final l in nextPreset.lanes)
                      if (l.scene != LaneScene.ai) l,
                    prevAi,
                  ],
                );
              ref
                  .read(beginnerHomeProvider.notifier)
                  .update((s) => s.copyWith(profiles: nextProfiles));
            }
          }
        }
        ref.read(currentProfileIdProvider.notifier).value = targetProfileId;
      } finally {
        runtimeNotifier.endExplicitProfileSwitch();
      }
    }
    if (_profileKey == null || ref.read(currentProfileProvider) == null) {
      return false;
    }
    final normalizedTarget = target.profileId == null
        ? target
        : target.copyWith(profileId: targetProfileId);
    saveTarget(mode, normalizedTarget);
    ref
        .read(profilesActionProvider.notifier)
        .updateCurrentSelectedMap(
          normalizedTarget.groupName,
          normalizedTarget.proxyName,
        );
    // 给智能护航一个宽限期，避免刚手动选/应用的节点立刻被自动切走（PRD §8）。
    ref.read(smartProxyProbeControllerProvider).markManualSelect();
    if (!await ref.read(setupActionProvider.notifier).changeMode(Mode.rule)) {
      return false;
    }
    if (!deferSystemProxyDisable) {
      final switchingDeepToDaily =
          mode == BeginnerHomeMode.daily &&
          ref.read(isStartProvider) &&
          ref.read(realTunEnableProvider);
      ref
          .read(networkSettingProvider.notifier)
          .update(
            (state) =>
                state.copyWith(systemProxy: mode == BeginnerHomeMode.daily),
          );
      // 深度代理 (TUN) 切回日常代理时：先等待 OS 系统代理挂载完成，再卸载 utun 虚拟网卡，
      // 彻底消除 networksetup 执行期间 200~600ms 的「TUN 已拆、系统代理未挂」双关直连裸奔窗。
      if (switchingDeepToDaily &&
          !Platform.environment.containsKey('FLUTTER_TEST')) {
        final effectivePort =
            ref.read(transientMixedPortOverrideProvider) ??
            ref.read(patchClashConfigProvider).mixedPort;
        try {
          await proxy?.startProxy(
            effectivePort,
            ref.read(networkSettingProvider).bypassDomain,
          );
        } catch (_) {}
      }
    }
    ref
        .read(patchClashConfigProvider.notifier)
        .update(
          (state) => state.copyWith.tun(enable: mode == BeginnerHomeMode.deep),
        );
    ref
        .read(beginnerHomeProvider.notifier)
        .update((state) => state.copyWith(preferredMode: mode.name));
    ref
        .read(smartProxyProbeControllerProvider)
        .activate(
          mode == BeginnerHomeMode.daily
              ? SmartProxyPolicy.daily
              : SmartProxyPolicy.deep,
          normalizedTarget,
        );
    ref.read(selectedMapProvider);
    _autoLaneAllowed = true;
    return true;
  }

  Future<void> applyMode(BuildContext context, BeginnerHomeMode mode) async {
    if (beginnerHomeOperationNotifier.value != null) {
      globalState.showNotifier('当前操作还在处理中，请稍候');
      return;
    }
    if (ref.read(currentProfileProvider) == null) {
      ref.read(currentPageLabelProvider.notifier).toProfiles();
      globalState.showNotifier('请先添加一个订阅配置');
      return;
    }
    var target = targetFor(mode);
    if (target == null) {
      target = await showBeginnerTargetPicker(context, mode);
      if (target == null) return;
    }
    // 开启深度代理前先检测宿主机是否已有其他客户端（如 Clash Verge 的 Meta 网卡）占用了 198.18.0.x 隧道，
    // 防止在 Windows 上出现双虚拟网卡 Metric=0 静默抢包断网。
    if (mode == BeginnerHomeMode.deep && !ref.read(realTunEnableProvider)) {
      final externalTun =
          await AiShieldConflictDetector.detectExternalTunConflict(
            mclashTunActive: false,
          );
      if (externalTun != null) {
        commonPrint.log(
          '[TUN] 检测到本机已有活动虚拟网卡 ($externalTun) 占用隧道网段，已阻止双网卡冲突并保持当前连接',
          logLevel: LogLevel.warning,
        );
        await globalState.showMessage(
          title: '检测到其他代理软件已开启虚拟网卡',
          message: TextSpan(
            text:
                '当前电脑上已有另一张虚拟网卡（$externalTun，常见于 Clash Verge 等软件的 TUN 模式）正在接管全机流量。\n\n'
                '两张虚拟网卡同时争抢路由会导致网页打不开：\n'
                '• 若想开启 Mclash「深度代理」，请先关闭另一款软件的 TUN 开关后再试；\n'
                '• 若想两款软件同时开着，直接用 Mclash「日常代理」或「AI 护航并存模式」即可稳定工作。',
          ),
          confirmText: '知道了',
        );
        return;
      }
    }
    // 深度代理(TUN)首次开启需要管理员权限：事前告知并确认，
    // 而不是等系统授权框突然弹出、或失败后才补救。
    if (mode == BeginnerHomeMode.deep &&
        !ref.read(realTunEnableProvider) &&
        !await _system.checkIsAdmin()) {
      final isWin = _system.isWindows;
      final confirmed = await globalState.showMessage(
        title: '深度代理需要管理员权限',
        message: TextSpan(
          text: isWin
              ? '深度代理通过虚拟网卡（Wintun）接管全机流量，首次开启需注册并启动系统守护服务。\n\n'
                    '点「继续」后：请在弹出的 Windows「用户账户控制 (UAC)」窗口中点击「是」完成授权；'
                    '授权一次后后续可直接无感开启。'
              : '深度代理用虚拟网卡接管全部网络，需要管理员权限。\n\n'
                    '点「继续」后：若弹出系统密码框，请输入这台电脑的开机密码完成授权；'
                    '若没有弹框，说明之前已经授权过，会直接开启。',
        ),
        confirmText: '继续',
        cancelText: '取消',
      );
      if (confirmed != true) return;
    }
    final chosenTarget = target;
    final wasStarted = ref.read(isStartProvider);
    final previousProfileId = ref.read(currentProfileIdProvider);
    final previousSystemProxy = ref.read(networkSettingProvider).systemProxy;
    final previousTunEnable = ref.read(patchClashConfigProvider).tun.enable;
    final previousMode = ref.read(patchClashConfigProvider).mode;
    final previousPreferredMode = ref.read(beginnerHomeProvider).preferredMode;
    final previousSelectedProxy = previousProfileId == null
        ? null
        : ref
              .read(profilesProvider)
              .getProfile(previousProfileId)
              ?.selectedMap[chosenTarget.groupName];
    final smartController = ref.read(smartProxyProbeControllerProvider);
    final previousSmart = smartController.captureOwnership();
    final previousAutoLaneAllowed = _autoLaneAllowed;
    // 若当前已在运行日常代理，切深度代理时延迟关闭系统代理，
    // 直到 TUN 真正授权并启动成功（realTunEnable=true）后再切换，避免授权取消或启动失败导致断网。
    final deferSystemProxyDisable =
        mode == BeginnerHomeMode.deep && wasStarted && previousSystemProxy;

    Future<void> restorePreviousMode() async {
      if (_disposed) return;
      if (previousProfileId != null &&
          ref.read(currentProfileIdProvider) != previousProfileId) {
        ref.read(currentProfileIdProvider.notifier).value = previousProfileId;
      }
      if (wasStarted && previousProfileId != null) {
        final current = ref
            .read(profilesProvider)
            .getProfile(previousProfileId);
        if (current != null &&
            current.selectedMap[chosenTarget.groupName] !=
                previousSelectedProxy) {
          final restoredMap = Map<String, String>.from(current.selectedMap);
          if (previousSelectedProxy == null) {
            restoredMap.remove(chosenTarget.groupName);
          } else {
            restoredMap[chosenTarget.groupName] = previousSelectedProxy;
          }
          ref
              .read(profilesProvider.notifier)
              .put(current.copyWith(selectedMap: restoredMap));
        }
      }
      ref
          .read(networkSettingProvider.notifier)
          .update((state) => state.copyWith(systemProxy: previousSystemProxy));
      ref
          .read(patchClashConfigProvider.notifier)
          .update(
            (state) => state
                .copyWith(mode: previousMode)
                .copyWith
                .tun(enable: previousTunEnable),
          );
      ref
          .read(beginnerHomeProvider.notifier)
          .update((state) => state.copyWith(preferredMode: previousPreferredMode));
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
      _autoLaneAllowed = previousAutoLaneAllowed;
    }

    final configured = await configureMode(
      mode,
      chosenTarget,
      deferSystemProxyDisable: deferSystemProxyDisable,
    );
    if (!configured) {
      await restorePreviousMode();
      return;
    }
    beginnerHomeOperationNotifier.value = BeginnerHomeOperation(
      label: '正在启用${mode.label}',
      mode: mode,
    );
    try {
      final applied = await ref
          .read(setupActionProvider.notifier)
          .updateStatus(true, isInit: !ref.read(initProvider));
      final tunReady =
          mode != BeginnerHomeMode.deep || ref.read(realTunEnableProvider);
      if (!applied || !tunReady) {
        await restorePreviousMode();
        if (mode == BeginnerHomeMode.deep && !tunReady) {
          _maybeShowDeepPermissionGuide(mode);
        } else {
          globalState.showNotifier('代理配置未能应用，请检查配置后重试');
        }
        return;
      }
      if (deferSystemProxyDisable) {
        ref
            .read(networkSettingProvider.notifier)
            .update((state) => state.copyWith(systemProxy: false));
        // systemProxy 变更会触发 SmartProxyProbeController 的自动释放监听，
        // 此处由深度代理原子切换主动收尾，需重新确认 deep 护航归属权。
        smartController.activate(
          SmartProxyPolicy.deep,
          targetFor(mode) ?? chosenTarget,
        );
        _autoLaneAllowed = true;
      }
      await testTarget(
        mode,
        eventType: SmartProxyProbeEventType.applyModeProbe,
        manageOperation: false,
      );
      ref.read(checkIpNumProvider.notifier).add();
      _maybeShowDeepPermissionGuide(mode);
      // 明确反馈结果，避免“点完不知道到底开没开”。
      if (mode == BeginnerHomeMode.deep && ref.read(realTunEnableProvider)) {
        globalState.showNotifier('深度代理已开启');
      }
      _maybeShowCountryMismatchTip(mode, chosenTarget);
    } finally {
      beginnerHomeOperationNotifier.value = null;
    }
  }

  Future<void> closeProxy() async {
    if (beginnerHomeOperationNotifier.value != null) {
      globalState.showNotifier('当前操作还在处理中，请稍候');
      return;
    }
    beginnerHomeOperationNotifier.value = const BeginnerHomeOperation(
      label: '正在关闭代理',
    );
    try {
      final wasDeep =
          ref.read(realTunEnableProvider) ||
          ref.read(beginnerHomeProvider).preferredMode == 'deep';
      await ref.read(setupActionProvider.notifier).updateStatus(false);
      // 保留用户上次使用的档位意图（停止态下 ProxyManager 与 stopListeners 已完全卸载系统代理与虚拟网卡），
      // 确保后续从系统托盘、全局快捷键或开机自启再次启动时，仍能精准恢复接管而非空转。
      ref
          .read(beginnerHomeProvider.notifier)
          .update(
            (state) => state.copyWith(preferredMode: wasDeep ? 'deep' : 'daily'),
          );
      ref
          .read(networkSettingProvider.notifier)
          .update((state) => state.copyWith(systemProxy: !wasDeep));
      ref
          .read(patchClashConfigProvider.notifier)
          .update((state) => state.copyWith.tun(enable: wasDeep));
      ref.read(checkIpNumProvider.notifier).add();
    } finally {
      beginnerHomeOperationNotifier.value = null;
    }
  }

  Future<void> testTarget(
    BeginnerHomeMode mode, {
    SmartProxyProbeEventType eventType = SmartProxyProbeEventType.manualTest,
    bool manageOperation = true,
  }) async {
    if (manageOperation && beginnerHomeOperationNotifier.value != null) {
      globalState.showNotifier('当前操作还在处理中，请稍候');
      return;
    }
    final target = targetFor(mode);
    if (target == null) return;
    if (manageOperation) {
      beginnerHomeOperationNotifier.value = BeginnerHomeOperation(
        label: '正在测试${mode.label}',
        mode: mode,
      );
    }
    try {
      await testTargets([target], eventType: eventType);
    } finally {
      if (manageOperation) beginnerHomeOperationNotifier.value = null;
    }
  }

  Future<void> testTargets(
    Iterable<BeginnerProxyTarget> targets, {
    SmartProxyProbeEventType eventType = SmartProxyProbeEventType.manualTest,
    String? testUrlOverride,
  }) async {
    final uniqueTargets = <String, BeginnerProxyTarget>{};
    for (final target in targets) {
      uniqueTargets['${target.groupName}\n${target.proxyName}'] = target;
    }
    final items = uniqueTargets.values.toList();
    if (items.isEmpty) return;
    final collectedSamples = <SmartProxyProbeSample>[];
    await Future.wait(
      items.map(
        (target) => _testTargetDelay(
          target,
          eventType,
          testUrlOverride: testUrlOverride,
          batchCollector: collectedSamples,
        ),
      ),
    );
    if (collectedSamples.isNotEmpty) {
      ref.read(smartProxyProbeStoreProvider.notifier).addAll(collectedSamples);
    }
    ref.read(sortNumProvider.notifier).add();
  }

  Future<void> testFailoverTargets({
    required int profileId,
    required Iterable<BeginnerProxyTarget> targets,
  }) async {
    if (beginnerHomeOperationNotifier.value != null) {
      globalState.showNotifier('当前操作还在处理中，请稍候');
      return;
    }
    final items = targets.toList();
    if (items.isEmpty) return;
    final originProfileId = ref.read(currentProfileIdProvider);
    final testUrl = ref.read(realTestUrlProvider(null));
    _setFailoverDelays(
      profileId: profileId,
      testUrl: testUrl,
      targets: items,
      value: 0,
    );
    if (originProfileId == profileId) {
      await testTargets(items, testUrlOverride: testUrl);
      _captureFailoverDelays(
        profileId: profileId,
        testUrl: testUrl,
        targets: items,
      );
      return;
    }
    // Never swap currentProfileIdProvider on a live running AI Shield tunnel:
    // if AI Shield is actively protecting on originProfileId while connected,
    // carry a temporary Fail-Closed AI lane onto profileId for the probe window
    // and remove it cleanly when restoring originProfileId.
    var injectedTempAiGuard = false;
    final originHomeBeforeProbe = ref.read(beginnerHomeProvider);
    final activeOriginAiLane =
        originProfileId != null && ref.read(isStartProvider)
        ? originHomeBeforeProbe.profiles['$originProfileId']?.lanes
              .where((l) => l.scene == LaneScene.ai && l.enable)
              .firstOrNull
        : null;
    final targetKey = '$profileId';
    final priorTargetPreset = originHomeBeforeProbe.profiles[targetKey];
    if (activeOriginAiLane != null &&
        (priorTargetPreset == null ||
            !priorTargetPreset.lanes.any(
              (l) => l.scene == LaneScene.ai && l.enable,
            ))) {
      injectedTempAiGuard = true;
      final basePreset = priorTargetPreset ?? const BeginnerProfilePreset();
      final tempLanes = <ProxyLane>[
        for (final l in basePreset.lanes)
          if (l.scene != LaneScene.ai) l,
        activeOriginAiLane,
      ];
      final nextProfiles = Map<String, BeginnerProfilePreset>.from(
        originHomeBeforeProbe.profiles,
      )..[targetKey] = basePreset.copyWith(lanes: tempLanes);
      ref
          .read(beginnerHomeProvider.notifier)
          .update((s) => s.copyWith(profiles: nextProfiles));
    }

    final smartController = ref.read(smartProxyProbeControllerProvider);
    final previousSmart = smartController.captureOwnership();
    final previousAutoLaneAllowed = _autoLaneAllowed;
    beginnerHomeOperationNotifier.value = const BeginnerHomeOperation(
      label: '正在检测备用线路',
    );
    try {
      ref.read(currentProfileIdProvider.notifier).value = profileId;
      final switched = await ref
          .read(setupActionProvider.notifier)
          .applyProfileChecked(force: true, silence: true);
      if (_disposed ||
          !switched ||
          ref.read(currentProfileIdProvider) != profileId) {
        return;
      }
      await testTargets(items, testUrlOverride: testUrl);
      if (_disposed || ref.read(currentProfileIdProvider) != profileId) return;
      _captureFailoverDelays(
        profileId: profileId,
        testUrl: testUrl,
        targets: items,
      );
    } finally {
      if (!_disposed && injectedTempAiGuard) {
        final curHome = ref.read(beginnerHomeProvider);
        final nextProfiles = Map<String, BeginnerProfilePreset>.from(
          curHome.profiles,
        );
        if (priorTargetPreset == null) {
          nextProfiles.remove(targetKey);
        } else {
          nextProfiles[targetKey] = priorTargetPreset;
        }
        ref
            .read(beginnerHomeProvider.notifier)
            .update((s) => s.copyWith(profiles: nextProfiles));
      }
      if (!_disposed &&
          originProfileId != null &&
          ref.read(currentProfileIdProvider) == profileId) {
        ref.read(currentProfileIdProvider.notifier).value = originProfileId;
        final restored = await ref
            .read(setupActionProvider.notifier)
            .applyProfileChecked(force: true, silence: true);
        if (!_disposed &&
            restored &&
            ref.read(currentProfileIdProvider) == originProfileId) {
          if (previousSmart != null &&
              previousSmart.profileId == originProfileId) {
            smartController.activate(
              previousSmart.policy,
              previousSmart.target,
            );
          }
          _autoLaneAllowed = previousAutoLaneAllowed;
        }
      }
      beginnerHomeOperationNotifier.value = null;
    }
  }

  Future<void> _testTargetDelay(
    BeginnerProxyTarget target,
    SmartProxyProbeEventType eventType, {
    String? testUrlOverride,
    List<SmartProxyProbeSample>? batchCollector,
  }) async {
    final group = ref.read(groupsProvider).getGroup(target.groupName);
    final testUrl = testUrlOverride.takeFirstValid([
      ref.read(realTestUrlProvider(group?.testUrl)),
      defaultTestUrl,
    ]);
    ref
        .read(proxiesActionProvider.notifier)
        .setDelay(Delay(url: testUrl, name: target.proxyName, value: 0));
    try {
      final delay = await _core.getDelay(testUrl, target.proxyName);
      final normalizedDelay = Delay(
        url: testUrl,
        name: target.proxyName,
        value: delay.value,
      );
      ref.read(proxiesActionProvider.notifier).setDelay(normalizedDelay);
      _recordProbe(
        target,
        eventType,
        delay.value,
        testUrl: testUrl,
        batchCollector: batchCollector,
      );
    } catch (e) {
      ref
          .read(proxiesActionProvider.notifier)
          .setDelay(Delay(url: testUrl, name: target.proxyName, value: -1));
      _recordProbe(
        target,
        eventType,
        -1,
        testUrl: testUrl,
        batchCollector: batchCollector,
      );
      commonPrint.log('beginner target delay test failed: $e');
    }
  }

  void _setFailoverDelays({
    required int profileId,
    required String testUrl,
    required Iterable<BeginnerProxyTarget> targets,
    required int? value,
  }) {
    final next = Map<String, int?>.from(ref.read(_failoverDelayStoreProvider));
    for (final target in targets) {
      next[_failoverDelayKey(
            profileId: profileId,
            testUrl: testUrl,
            proxyName: target.proxyName,
          )] =
          value;
    }
    ref.read(_failoverDelayStoreProvider.notifier).setAll(next);
  }

  void _captureFailoverDelays({
    required int profileId,
    required String testUrl,
    required Iterable<BeginnerProxyTarget> targets,
  }) {
    final delayMap = ref.read(delayDataSourceProvider);
    final next = Map<String, int?>.from(ref.read(_failoverDelayStoreProvider));
    for (final target in targets) {
      next[_failoverDelayKey(
            profileId: profileId,
            testUrl: testUrl,
            proxyName: target.proxyName,
          )] =
          delayMap[testUrl]?[target.proxyName] ?? -1;
    }
    ref.read(_failoverDelayStoreProvider.notifier).setAll(next);
  }

  void _recordProbe(
    BeginnerProxyTarget target,
    SmartProxyProbeEventType eventType,
    int? delayMs, {
    String? testUrl,
    List<SmartProxyProbeSample>? batchCollector,
  }) {
    final profileId = _profileKey;
    if (profileId == null || delayMs == null) return;
    final candidate = candidateFromTarget(profileId: profileId, target: target);
    if (candidate == null) return;
    final sample = SmartProxyProbeSample.delay(
      candidate: candidate,
      eventType: eventType,
      delayMs: delayMs,
      createdAt: DateTime.now(),
      testUrl: testUrl,
    );
    if (batchCollector != null) {
      batchCollector.add(sample);
      return;
    }
    ref.read(smartProxyProbeStoreProvider.notifier).add(sample);
  }

  void _maybeShowDeepPermissionGuide(BeginnerHomeMode mode) {
    if (mode != BeginnerHomeMode.deep) return;
    if (ref.read(realTunEnableProvider)) return;
    final isWin = _system.isWindows;
    unawaited(
      globalState.showMessage(
        title: '深度代理未能开启',
        message: TextSpan(
          text: isWin
              ? '通常是未完成 Windows 管理员授权或虚拟网卡驱动被安全软件拦截。\n\n'
                    '请重新点击「深度代理」，并在弹出的「用户账户控制 (UAC)」提示中点击「是」；'
                    '若仍未成功，可点顶部状态栏打开「代理连接诊断」导出日志定位原因。'
              : '通常是没有完成管理员授权。\n\n'
                    '请重新点击「深度代理」，并在系统弹出的密码框里输入这台电脑的开机密码；'
                    '若一直没有弹框，请确认 Mclash 已拖入「应用程序」文件夹后再试。',
        ),
        confirmText: '知道了',
        cancelable: false,
      ),
    );
  }

  void _maybeShowCountryMismatchTip(
    BeginnerHomeMode mode,
    BeginnerProxyTarget target,
  ) {
    Future.delayed(const Duration(seconds: 4), () {
      if (_disposed) return;
      final ipInfo = ref.read(networkDetectionProvider).ipInfo;
      if (ipInfo == null) return;
      final expected = inferSmartProxyCountryCode(target.proxyName);
      if (expected == null || expected == ipInfo.countryCode.toUpperCase()) {
        return;
      }
      globalState.showNotifier('看起来没有切换成功，建议重试或切换深度代理');
    });
  }
}

class BeginnerHomeView extends ConsumerWidget {
  const BeginnerHomeView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return const _MinimalBeginnerHomeBody();
  }
}

/// 新手引导「3 步卡」：订阅 → 选节点 → 开代理。
/// 完成一步消一步（左侧状态圈变打勾置灰），三步全绿整卡自动消失（写持久化 onboardingDismissed）。
/// 全部复用现有动作，不新增可变状态；布局用有界约束，避免无限高崩溃。
class _OnboardingCard extends ConsumerWidget {
  /// 卡片可见时在底部留出与首页其它块一致的间距；隐藏时为 0，不留空白。
  final double bottomSpacing;

  const _OnboardingCard({this.bottomSpacing = 0});

  Future<void> _addProfile(WidgetRef ref) async {
    final url = await globalState.showCommonDialog<String>(
      child: const InputDialog(
        autovalidateMode: AutovalidateMode.onUnfocus,
        title: '添加订阅',
        labelText: '订阅链接',
        hintText: 'https://...',
        value: '',
      ),
    );
    if (url == null || url.isEmpty) return;
    await ref.read(profilesActionProvider.notifier).addProfileFormURL(url);
  }

  Future<void> _pickNode(BuildContext context, WidgetRef ref) async {
    final target = await showBeginnerTargetPicker(
      context,
      BeginnerHomeMode.daily,
    );
    if (target != null) {
      ref
          .read(beginnerHomeControllerProvider)
          .saveTarget(BeginnerHomeMode.daily, target);
    }
  }

  Future<void> _enableDaily(BuildContext context, WidgetRef ref) async {
    await ref
        .read(beginnerHomeControllerProvider)
        .applyMode(context, BeginnerHomeMode.daily);
  }

  void _dismiss(WidgetRef ref) {
    ref
        .read(beginnerHomeProvider.notifier)
        .update((state) => state.copyWith(onboardingDismissed: true));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = _MclashTheme.of(context);
    final dismissed = ref.watch(
      beginnerHomeProvider.select((s) => s.onboardingDismissed),
    );
    final progress = ref.watch(onboardingProgressProvider);

    // 三步全绿：自动写持久化并隐藏（post-frame 避免 build 期改状态）。
    if (progress.allDone && !dismissed) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _dismiss(ref));
    }
    if (dismissed || progress.allDone) {
      return const SizedBox.shrink();
    }

    return Padding(
      padding: EdgeInsets.only(bottom: bottomSpacing),
      child: _MclashPanel(
        padding: const EdgeInsets.all(13),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '三步开始上网',
                    style: context.textTheme.bodyLarge?.copyWith(
                      color: theme.ink,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: () => _dismiss(ref),
                  child: Text(
                    '跳过',
                    style: context.textTheme.bodySmall?.copyWith(
                      color: theme.muted,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 7),
            _OnboardingStep(
              index: 1,
              done: progress.step1,
              title: '添加一个订阅',
              desc: '把机场给你的链接填进来，就有了上网线路',
              actionLabel: '添加订阅',
              onAction: () => _addProfile(ref),
            ),
            // 把网址书签首次露在首页第一眼：默认机场可点直达。
            _OnboardingRecommendations(),
            if (!progress.step1)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: () => showAiProxyReplaceSheet(context, ref),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 4,
                        vertical: 3,
                      ),
                      child: Text(
                        '只有单条家宽 IP 或单节点链接？点此直接填入开启 AI 护航 ›',
                        style: context.textTheme.labelSmall?.copyWith(
                          color: theme.glow,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            const SizedBox(height: 9),
            _OnboardingStep(
              index: 2,
              done: progress.step2,
              title: '挑一个节点',
              desc: '选一条线路，决定你从哪里出网',
              actionLabel: '选节点',
              onAction: () => _pickNode(context, ref),
            ),
            const SizedBox(height: 9),
            _OnboardingStep(
              index: 3,
              done: progress.step3,
              title: '开启日常代理',
              desc: '一键启用，开始正常上网',
              actionLabel: '启用日常代理',
              onAction: () => _enableDaily(context, ref),
            ),
          ],
        ),
      ),
    );
  }
}

/// 引导单步行：左状态圈（待办/打勾置灰）+ 中标题说明 + 右「去完成」按钮。
class _OnboardingStep extends StatelessWidget {
  final int index;
  final bool done;
  final String title;
  final String desc;
  final String actionLabel;
  final Future<void> Function() onAction;

  const _OnboardingStep({
    required this.index,
    required this.done,
    required this.title,
    required this.desc,
    required this.actionLabel,
    required this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    final theme = _MclashTheme.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Container(
          width: 22,
          height: 22,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: done ? theme.muted.opacity12 : theme.glow.opacity12,
            border: Border.all(
              color: done ? theme.muted.opacity30 : theme.glow,
            ),
          ),
          alignment: Alignment.center,
          child: done
              ? Icon(Icons.check, size: 14, color: theme.muted)
              : Text(
                  '$index',
                  style: context.textTheme.bodySmall?.copyWith(
                    color: theme.glow,
                    fontWeight: FontWeight.w700,
                  ),
                ),
        ),
        const SizedBox(width: 9),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                title,
                style: context.textTheme.bodyMedium?.copyWith(
                  color: done ? theme.muted : theme.ink,
                  fontWeight: FontWeight.w600,
                  decoration: done ? TextDecoration.lineThrough : null,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                desc,
                style: context.textTheme.bodySmall?.copyWith(
                  color: theme.muted,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 7),
        if (done)
          Text(
            '已完成',
            style: context.textTheme.bodySmall?.copyWith(color: theme.muted),
          )
        else
          FilledButton.tonal(
            onPressed: onAction,
            style: FilledButton.styleFrom(
              visualDensity: VisualDensity.compact,
              padding: const EdgeInsets.symmetric(horizontal: 11),
            ),
            child: Text(actionLabel),
          ),
      ],
    );
  }
}

/// 第①步下方横向书签 chip：默认机场（三文鱼/TAG稳定）首页直达，点击外部打开。
class _OnboardingRecommendations extends ConsumerWidget {
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = _MclashTheme.of(context);
    final items = ref.watch(
      beginnerHomeProvider.select((s) => s.recommendations),
    );
    if (items.isEmpty) return const SizedBox.shrink();
    return Padding(
      // v9: left 31 = 缩小后状态圈(22) + 间距(9)，使书签与步骤标题左对齐。
      padding: const EdgeInsets.only(top: 6, left: 31),
      child: Wrap(
        spacing: 7,
        runSpacing: 7,
        children: [
          // 自绘书签 pill（不用 Material ActionChip：其内部 compact 行会 2px 溢出）。
          for (final item in items)
            Material(
              color: Colors.transparent,
              child: InkWell(
                borderRadius: BorderRadius.circular(999),
                onTap: () => globalState.openUrl(item.url),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: theme.line),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.public, size: 12, color: theme.glow),
                      const SizedBox(width: 5),
                      Text(
                        item.name,
                        style: context.textTheme.bodySmall?.copyWith(
                          color: theme.ink,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// 场景专线卡片（首期：AI 专线）。叠加在当前代理之上，把 AI 域名分流到独立美国线路。
/// 1 步生效（默认自动挑美国节点），通/不通可见，正面规避“规则静默失效”。
/// 首页“场景专线”区：AI/流媒体/游戏/直连 渲染成一排卡片（数据驱动，加场景不改 UI）。
/// 首页“场景分流”区：把 AI / 流媒体 / 国内直连 合并成一张卡、每个场景一行(紧凑)。
/// 三者可同时开(各管各的域名、互不冲突)。
/// 首页“场景分流”：三个场景做成一排横向小标签(chip)，点一下开/关，更简约。
/// 开启的节点场景在下方用一行紧凑显示 出口/延迟/换节点。三者可同时开。
/// 首页 AI 场景方块实时微动效胶囊（单行防溢出，零 emoji，展示专口/国家/纯净度/熔断态）。
class _AiLaneLiveCapsule extends StatelessWidget {
  final _MclashTheme theme;
  final AiShieldLiveSummary summary;

  const _AiLaneLiveCapsule({required this.theme, required this.summary});

  @override
  Widget build(BuildContext context) {
    final style = context.textTheme.bodySmall?.copyWith(
      fontFamily: FontFamily.jetBrainsMono.value,
      fontSize: 9.2,
      height: 1.25,
      letterSpacing: 0.2,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final isBroken =
        summary.status == AiShieldChannelStatus.circuitBroken ||
        summary.status == AiShieldChannelStatus.portConflict;
    final dotColor = isBroken
        ? theme.sand
        : (summary.isAuditing ? theme.glow : theme.aqua);
    final String label;
    if (summary.emergencyKillSwitch) {
      label = '断网保护中 · 点右侧恢复';
    } else if (summary.status == AiShieldChannelStatus.portConflict) {
      label = ':${summary.dedicatedPort} 端口待接管';
    } else if (summary.status == AiShieldChannelStatus.circuitBroken) {
      label = '已熔断防漏';
    } else if (summary.isAuditing) {
      label = ':${summary.dedicatedPort} · 核验中…';
    } else if (!summary.isRunning) {
      label = '随主连接已暂停';
    } else {
      final country = (summary.exitCountry ?? '').trim().toUpperCase();
      final countrySeg = country.isEmpty ? '护航中' : country;
      final metricSeg = summary.purity != null
          ? '净度${summary.purity!.tier.label}'
          : _compactDelayText(summary.exitDelay);
      label = summary.dedicatedIngressEnabled
          ? ':${summary.dedicatedPort} · $countrySeg · $metricSeg'
          : '$countrySeg · $metricSeg';
    }
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      mainAxisSize: MainAxisSize.min,
      children: [
        MorewaterPulseDot(
          color: dotColor,
          pulsing: summary.isRunning && !isBroken,
          sweeping: summary.isAuditing || summary.isBusy,
          size: 6.5,
        ),
        const SizedBox(width: 4),
        Flexible(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: style?.copyWith(
              color: isBroken ? theme.sand : theme.aqua,
            ),
          ),
        ),
      ],
    );
  }
}

/// 水位线状态绘制器(v7 核心)：每块底部一条水线。
///   开启 = 水位自下缓涨到约 30% 块高(fill 驱动)，水面一道 1px aqua 高光
///          + 自下而上 glow 渐变(0.14→0)；水面高光极慢左右荡 1-2px。
///   未开 = 水位贴底只剩一条静止暗水线(像清澈静止的水，不变暗)。
///   材质 = 上沿亮发丝(ink@16%) + 下沿微暗(玻璃厚度) + 边缘描边。
class _LaneFillPainter extends CustomPainter {
  final double fill;
  final bool hovered;
  final Color glass;
  final Color glow;
  final Color aqua;
  final Color ink;
  final Color border;
  final double radius;

  /// 开启态水位的目标高度(块高占比)，约 30%。
  static const double _targetLevel = 0.30;

  const _LaneFillPainter({
    required this.fill,
    required this.hovered,
    required this.glass,
    required this.glow,
    required this.aqua,
    required this.ink,
    required this.border,
    required this.radius,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final rrect = RRect.fromRectAndRadius(rect, Radius.circular(radius));

    // 1) 玻璃底色(静水通透：未开也清澈，不压暗)。
    canvas.drawRRect(rrect, Paint()..color = glass);

    canvas.save();
    canvas.clipRRect(rrect);

    // 2) 未开静止暗水线：水位贴底，只剩一条静止暗水线(像清澈静止的水)。
    //    始终画(开启时被注水水面盖过)，作“块底有一条水线”的基线语言。
    final baseY = size.height - 2.5;
    canvas.drawLine(
      Offset(size.width * 0.10, baseY),
      Offset(size.width * 0.90, baseY),
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(size.width * 0.10, baseY),
          Offset(size.width * 0.90, baseY),
          [
            ink.withValues(alpha: 0),
            ink.withValues(alpha: 0.16),
            ink.withValues(alpha: 0),
          ],
          const [0.0, 0.5, 1.0],
        )
        ..strokeWidth = 1
        ..strokeCap = StrokeCap.round,
    );

    // 3) 开启时自下而上注水到约 30% 块高：底部最亮、向上 glow 渐变(0.14→0)。
    if (fill > 0.001) {
      final level = _targetLevel * fill; // 实际水位占比(0→0.30)
      final waterTop = size.height * (1 - level); // 水面位置(随 fill 上涨)
      final waterRect = Rect.fromLTRB(0, waterTop, size.width, size.height);
      final waterPaint = Paint()
        ..shader = ui.Gradient.linear(
          Offset(0, size.height),
          Offset(0, waterTop),
          [
            // 自下而上青色渐变 glow 0.14→0(底亮顶隐)。
            glow.withValues(alpha: 0.14 * fill),
            glow.withValues(alpha: 0.0),
          ],
          const [0.0, 1.0],
        );
      canvas.drawRect(waterRect, waterPaint);

      // 水面一道 1px 高光(aqua@60%)：先一层极淡 blur 柔光，再一层 1px 清晰线。
      if (fill > 0.06) {
        final a = (0.60 * fill).clamp(0.0, 0.60);
        canvas.drawLine(
          Offset(size.width * 0.12, waterTop),
          Offset(size.width * 0.88, waterTop),
          Paint()
            ..shader = ui.Gradient.linear(
              Offset(size.width * 0.12, waterTop),
              Offset(size.width * 0.88, waterTop),
              [
                aqua.withValues(alpha: 0),
                aqua.withValues(alpha: a * 0.6),
                aqua.withValues(alpha: 0),
              ],
              const [0.0, 0.5, 1.0],
            )
            ..strokeWidth = 3
            ..strokeCap = StrokeCap.round
            ..maskFilter = const ui.MaskFilter.blur(ui.BlurStyle.normal, 2),
        );
        canvas.drawLine(
          Offset(size.width * 0.14, waterTop),
          Offset(size.width * 0.86, waterTop),
          Paint()
            ..shader = ui.Gradient.linear(
              Offset(size.width * 0.14, waterTop),
              Offset(size.width * 0.86, waterTop),
              [
                aqua.withValues(alpha: 0),
                aqua.withValues(alpha: a),
                aqua.withValues(alpha: 0),
              ],
              const [0.0, 0.5, 1.0],
            )
            ..strokeWidth = 1
            ..strokeCap = StrokeCap.round,
        );
        // 发光只在水面高光向上微晕(局部光，非整圈均匀 glow)。
        canvas.drawRect(
          Rect.fromLTWH(
            0,
            waterTop - size.height * 0.14,
            size.width,
            size.height * 0.14,
          ),
          Paint()
            ..shader = ui.Gradient.linear(
              Offset(0, waterTop),
              Offset(0, waterTop - size.height * 0.14),
              [glow.withValues(alpha: 0.10 * fill), glow.withValues(alpha: 0)],
            ),
        );
      }
    }
    canvas.restore();

    // 4) 边缘描边：未开=发丝描边 → 注水时发光青(由外层传入 border 控制)。
    canvas.drawRRect(
      rrect.deflate(0.5),
      Paint()
        ..color = border
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1,
    );

    // 5) 材质光影：上沿亮发丝(ink@16%) + 下沿微暗(玻璃厚度)。
    canvas.save();
    canvas.clipRRect(rrect);
    // 上沿一缕亮发丝。
    canvas.drawLine(
      Offset(radius, 1),
      Offset(size.width - radius, 1),
      Paint()
        ..color = ink.withValues(alpha: 0.16)
        ..strokeWidth = 1
        ..strokeCap = StrokeCap.round,
    );
    // 下沿微暗(玻璃厚度感)。
    canvas.drawLine(
      Offset(radius, size.height - 1),
      Offset(size.width - radius, size.height - 1),
      Paint()
        ..color = Colors.black.withValues(alpha: 0.12)
        ..strokeWidth = 1
        ..strokeCap = StrokeCap.round,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _LaneFillPainter old) {
    return old.fill != fill ||
        old.hovered != hovered ||
        old.glass != glass ||
        old.border != border;
  }
}

class _MclashGlyph extends StatelessWidget {
  final _MclashGlyphType type;
  final double size;
  final Color? color;
  final bool active;

  /// hover 微动强度(0~1)：lane glyph 据此让涟漪/波纹轻微外扩,呼应「水语言」。
  final double ripple;

  const _MclashGlyph({
    required this.type,
    this.size = 24,
    this.color,
    this.active = false,
    this.ripple = 0,
  });

  @override
  Widget build(BuildContext context) {
    final theme = _MclashTheme.of(context);
    return SizedBox.square(
      dimension: size,
      child: CustomPaint(
        painter: _MclashGlyphPainter(
          type: type,
          color: color ?? (active ? theme.glow : theme.soft),
          accent: theme.aqua,
          sand: theme.sand,
          active: active,
          ripple: ripple,
        ),
      ),
    );
  }
}

class _MclashGlyphPainter extends CustomPainter {
  final _MclashGlyphType type;
  final Color color;
  final Color accent;
  final Color sand;
  final bool active;

  /// hover 微动强度(0~1)：lane glyph 涟漪/波纹据此轻微外扩 + 点亮,呼应「水语言」。
  final double ripple;

  const _MclashGlyphPainter({
    required this.type,
    required this.color,
    required this.accent,
    required this.sand,
    required this.active,
    this.ripple = 0,
  });

  @override
  void paint(Canvas canvas, Size size) {
    // active(注水点亮)时给线条加一缕极淡发光,克制不刺眼。
    final glowFilter = active
        ? const ui.MaskFilter.blur(ui.BlurStyle.normal, 0.6)
        : null;
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(1.6, size.width * .08)
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..maskFilter = glowFilter;
    final fill = Paint()
      ..color = color
      ..style = PaintingStyle.fill;
    final accentStroke = Paint()
      ..color = accent.opacity80
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(1.2, size.width * .045)
      ..strokeCap = StrokeCap.round;
    // —— 场景分流三 glyph 的精修料(只这三个用):柔光晕透明度、内高光色、主描边 ——
    // haloAlpha:点亮(注水)时在 glyph 底铺一层极克制的柔光晕,作发光记忆点;暗静=0。
    final haloAlpha = active ? 0.18 : 0.0;
    // 内高光:一缕更亮的白/青,给水滴/中心点体积感。
    final highlightColor = Color.lerp(
      color,
      Colors.white,
      active ? 0.55 : 0.30,
    )!.withValues(alpha: active ? 0.9 : 0.55);
    // 统一笔触(A3)：场景分流三 glyph 同线宽 size*.06、圆端点、同留白，作方块视觉主体。
    final lanePaint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(1.7, size.width * .06)
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..maskFilter = glowFilter;
    // 场景分流三 glyph 内的水线(wave)也用统一笔触，三块一致。
    final laneWave = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(1.7, size.width * .06)
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..maskFilter = glowFilter;

    void wave(
      double y,
      double amp, {
      double start = .18,
      double end = .82,
      double phase = 0,
      Paint? paint,
    }) {
      final path = Path();
      final x0 = size.width * start;
      final x1 = size.width * end;
      path.moveTo(x0, size.height * y);
      for (double x = x0; x <= x1; x += size.width / 22) {
        final t = (x - x0) / (x1 - x0);
        path.lineTo(
          x,
          size.height * y +
              math.sin(t * math.pi * 2 + phase) * size.height * amp,
        );
      }
      canvas.drawPath(path, paint ?? stroke);
    }

    void drop({Offset? center, double scale = 1, Paint? paint}) {
      final c = center ?? Offset(size.width * .5, size.height * .5);
      final path = Path()
        ..moveTo(c.dx, c.dy - size.height * .28 * scale)
        ..cubicTo(
          c.dx + size.width * .24 * scale,
          c.dy - size.height * .06 * scale,
          c.dx + size.width * .18 * scale,
          c.dy + size.height * .26 * scale,
          c.dx,
          c.dy + size.height * .29 * scale,
        )
        ..cubicTo(
          c.dx - size.width * .18 * scale,
          c.dy + size.height * .26 * scale,
          c.dx - size.width * .24 * scale,
          c.dy - size.height * .06 * scale,
          c.dx,
          c.dy - size.height * .28 * scale,
        );
      canvas.drawPath(path, paint ?? stroke);
    }

    switch (type) {
      case _MclashGlyphType.mark:
        wave(.52, .08, start: .12, end: .88);
        canvas.drawCircle(
          Offset(size.width * .72, size.height * .30),
          size.width * .07,
          Paint()..color = sand,
        );
        break;
      case _MclashGlyphType.daily:
        wave(.55, .06);
        canvas.drawArc(
          Rect.fromCenter(
            center: Offset(size.width * .5, size.height * .48),
            width: size.width * .58,
            height: size.height * .58,
          ),
          math.pi * 1.08,
          math.pi * .84,
          false,
          accentStroke,
        );
        break;
      case _MclashGlyphType.deep:
        drop(scale: .88);
        wave(.58, .045, start: .32, end: .68);
        break;
      case _MclashGlyphType.custom:
        canvas.drawCircle(
          Offset(size.width * .33, size.height * .34),
          size.width * .075,
          fill,
        );
        canvas.drawCircle(
          Offset(size.width * .68, size.height * .46),
          size.width * .06,
          fill,
        );
        wave(.68, .035, start: .18, end: .82);
        break;
      case _MclashGlyphType.speed:
        wave(.66, .08, start: .14, end: .86);
        canvas.drawLine(
          Offset(size.width * .22, size.height * .34),
          Offset(size.width * .62, size.height * .34),
          stroke,
        );
        break;
      case _MclashGlyphType.country:
        canvas.drawCircle(
          Offset(size.width * .5, size.height * .5),
          size.width * .31,
          stroke,
        );
        wave(.50, .045, start: .24, end: .76);
        break;
      case _MclashGlyphType.traffic:
        wave(.36, .04, start: .18, end: .82);
        wave(.58, .04, start: .18, end: .82);
        wave(.78, .035, start: .28, end: .72);
        break;
      case _MclashGlyphType.choose:
        drop(center: Offset(size.width * .38, size.height * .48), scale: .55);
        canvas.drawCircle(
          Offset(size.width * .68, size.height * .68),
          size.width * .11,
          stroke,
        );
        break;
      case _MclashGlyphType.ping:
        for (final radius in [.13, .24, .35]) {
          canvas.drawArc(
            Rect.fromCircle(
              center: Offset(size.width * .50, size.height * .56),
              radius: size.width * radius,
            ),
            math.pi * 1.18,
            math.pi * .64,
            false,
            stroke,
          );
        }
        break;
      case _MclashGlyphType.diagnose:
        wave(.50, .05, start: .16, end: .72);
        canvas.drawCircle(
          Offset(size.width * .76, size.height * .42),
          size.width * .075,
          Paint()..color = active ? accent : sand,
        );
        break;
      case _MclashGlyphType.proxies:
        for (final offset in [.28, .50, .72]) {
          canvas.drawCircle(
            Offset(size.width * offset, size.height * .50),
            size.width * .07,
            fill,
          );
        }
        canvas.drawLine(
          Offset(size.width * .35, size.height * .50),
          Offset(size.width * .65, size.height * .50),
          stroke,
        );
        break;
      // AI 专线:一滴向下注入的水滴 + 滴落处的同心涟漪(智能注入)。
      // hover 时涟漪轻微外扩 + 淡入,呼应「水语言」。精修:水滴更大、双线高光、
      // 点亮态柔光晕,作方块视觉主体。
      case _MclashGlyphType.laneAi:
        final dropCenter = Offset(size.width * .5, size.height * .32);
        // 点亮态:水滴/涟漪底下先铺一层柔光晕(克制 glow),让它成为发光记忆点。
        if (haloAlpha > 0) {
          canvas.drawCircle(
            Offset(size.width * .5, size.height * .56),
            size.width * .30,
            Paint()
              ..color = accent.withValues(alpha: haloAlpha)
              ..maskFilter = ui.MaskFilter.blur(
                ui.BlurStyle.normal,
                size.width * .14,
              ),
          );
        }
        drop(center: dropCenter, scale: .76, paint: lanePaint);
        // 水滴内一缕冷高光(左上)增质感。
        canvas.drawCircle(
          dropCenter + Offset(-size.width * .06, -size.height * .03),
          math.max(0.7, size.width * .026),
          Paint()..color = highlightColor,
        );
        // 三块共享签名细节(A3)：水滴内一粒 sand 暖金高光(右下偏内)。
        canvas.drawCircle(
          dropCenter + Offset(size.width * .045, size.height * .035),
          math.max(0.8, size.width * .032),
          Paint()..color = sand.withValues(alpha: active ? 0.95 : 0.7),
        );
        // 滴落处的同心涟漪(两圈),hover 时半径外扩、淡入。
        final rippleCenter = Offset(size.width * .5, size.height * .74);
        for (var k = 0; k < 2; k++) {
          final base = 0.11 + k * 0.095;
          final r = size.width * (base + ripple * 0.045 * (k + 1));
          final a = (k == 0 ? 0.95 : 0.52) * (0.55 + ripple * 0.45);
          canvas.drawCircle(
            rippleCenter,
            r,
            Paint()
              ..color = (active ? accent : color).withValues(alpha: a)
              ..style = PaintingStyle.stroke
              ..strokeWidth = math.max(1.2, size.width * .052)
              ..strokeCap = StrokeCap.round,
          );
        }
        break;
      // 流媒体:同心扩散波纹(广播/流动)。中心实心点 + 外圈波纹,
      // hover 时最外圈外扩淡入,像水面被点开。精修:点亮柔光晕 + 中心高光点。
      case _MclashGlyphType.laneStreaming:
        if (haloAlpha > 0) {
          canvas.drawCircle(
            Offset(size.width * .5, size.height * .5),
            size.width * .34,
            Paint()
              ..color = accent.withValues(alpha: haloAlpha)
              ..maskFilter = ui.MaskFilter.blur(
                ui.BlurStyle.normal,
                size.width * .15,
              ),
          );
        }
        final center = Offset(size.width * .5, size.height * .5);
        canvas.drawCircle(center, size.width * .075, Paint()..color = color);
        // 三块共享签名细节：中心一粒 sand 暖金高光(作发光焦点)。
        canvas.drawCircle(
          center,
          math.max(0.8, size.width * .034),
          Paint()..color = sand.withValues(alpha: active ? 0.95 : 0.7),
        );
        for (var k = 0; k < 3; k++) {
          final base = 0.19 + k * 0.125;
          final r = size.width * (base + ripple * 0.035 * (k + 1));
          final a = (1 - k * 0.26) * (0.62 + ripple * 0.38);
          canvas.drawCircle(
            center,
            r,
            Paint()
              ..color = (active ? accent : color).withValues(
                alpha: a.clamp(0.0, 1.0),
              )
              ..style = PaintingStyle.stroke
              ..strokeWidth = math.max(1.3, size.width * .055)
              ..strokeCap = StrokeCap.round
              ..maskFilter = glowFilter,
          );
        }
        break;
      // 直连:水流绕回(就近循环,不出海)。去掉机械刷新箭头(A3)，改两道反向交错的
      // 水线在两端汇成一个柔和回环——上行一道、下行一道,首尾用两段小弧扣合成环。
      case _MclashGlyphType.laneDirect:
        if (haloAlpha > 0) {
          canvas.drawCircle(
            Offset(size.width * .5, size.height * .5),
            size.width * .30,
            Paint()
              ..color = accent.withValues(alpha: haloAlpha)
              ..maskFilter = ui.MaskFilter.blur(
                ui.BlurStyle.normal,
                size.width * .14,
              ),
          );
        }
        // 两道反向交错水线(上行相位 0、下行相位 π，互为镜像，像水流来回绕)。
        wave(
          .40,
          .055 + ripple * 0.02,
          start: .20,
          end: .80,
          phase: 0,
          paint: laneWave,
        );
        wave(
          .60,
          .055 + ripple * 0.02,
          start: .20,
          end: .80,
          phase: math.pi,
          paint: laneWave,
        );
        // 两端各一段小弧把上下两道水线扣合成柔和回环(水流绕回，无箭头)。
        canvas.drawArc(
          Rect.fromCircle(
            center: Offset(size.width * .80, size.height * .50),
            radius: size.height * .10,
          ),
          -math.pi * 0.5,
          math.pi,
          false,
          laneWave,
        );
        canvas.drawArc(
          Rect.fromCircle(
            center: Offset(size.width * .20, size.height * .50),
            radius: size.height * .10,
          ),
          math.pi * 0.5,
          math.pi,
          false,
          laneWave,
        );
        // 三块共享签名细节：回环中心一粒 sand 暖金高光。
        canvas.drawCircle(
          Offset(size.width * .5, size.height * .5),
          math.max(0.8, size.width * .032),
          Paint()..color = sand.withValues(alpha: active ? 0.95 : 0.7),
        );
        break;
    }
  }

  @override
  bool shouldRepaint(covariant _MclashGlyphPainter oldDelegate) {
    return oldDelegate.type != type ||
        oldDelegate.color != color ||
        oldDelegate.accent != accent ||
        oldDelegate.sand != sand ||
        oldDelegate.active != active ||
        oldDelegate.ripple != ripple;
  }
}

class _MclashHomeSurface extends StatelessWidget {
  final bool isEdit;
  final double spacing;
  final Widget child;

  const _MclashHomeSurface({
    required this.isEdit,
    required this.spacing,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final theme = _MclashTheme.of(context);
    // 深海三层垂直渐变:顶端透一缕极淡 glow(Hero 上方)→ 中深海青 → 底深渊蓝黑。
    // 越往下越深,营造“下潜”体感。
    final gradient = theme.isDark
        ? LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Color.lerp(theme.backgroundAlt, theme.glow, 0.06)!,
              theme.backgroundAlt,
              theme.background,
            ],
            stops: const [0.0, 0.34, 1.0],
          )
        : LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [theme.background, theme.backgroundAlt],
          );
    return Container(
      constraints: const BoxConstraints(maxWidth: 1180),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        gradient: gradient,
        border: Border.all(color: theme.line),
        boxShadow: [
          BoxShadow(
            color: theme.ink.opacity10,
            blurRadius: isEdit ? 18 : 44,
            spreadRadius: isEdit ? 0 : 2,
          ),
        ],
      ),
      child: Stack(
        children: [
          // 背景常驻焦散光斑(caustics):极淡冷青、极慢漂移,隔离重绘。仅深色启用。
          if (theme.isDark && !isEdit)
            Positioned.fill(
              child: RepaintBoundary(
                child: IgnorePointer(child: _MclashCaustics(theme: theme)),
              ),
            ),
          Positioned.fill(
            child: IgnorePointer(
              child: CustomPaint(
                painter: _MclashGrainPainter(color: theme.ink.opacity10),
              ),
            ),
          ),
          Padding(padding: EdgeInsets.all(spacing), child: child),
        ],
      ),
    );
  }
}

/// Hero 专用外壳:在标准面板上叠一缕从顶部透下的极淡 glow 辉光,
/// 让 Hero 比其它卡更有分量、成为绝对焦点。激活时辉光更亮。
class _MclashHeroShell extends StatelessWidget {
  final _MclashTheme theme;
  final bool isActive;
  final Widget child;

  const _MclashHeroShell({
    required this.theme,
    required this.isActive,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final glowAlpha = isActive ? 0.12 : 0.07;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        // 顶部一缕极淡 glow → 透明,营造“从上方注入的光”。
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            theme.glow.withValues(alpha: glowAlpha),
            theme.glow.withValues(alpha: 0),
          ],
          stops: const [0.0, 0.55],
        ),
        border: Border.all(color: theme.glow.withValues(alpha: 0.18)),
        boxShadow: [
          if (isActive)
            BoxShadow(
              color: theme.glow.withValues(alpha: 0.16),
              blurRadius: 40,
              spreadRadius: -8,
            ),
        ],
      ),
      child: _MclashPanel(
        deep: false,
        padding: const EdgeInsets.all(16),
        child: child,
      ),
    );
  }
}

class _MclashPanel extends StatelessWidget {
  final Widget child;
  final bool isSelected;
  // 下潜面板:用更深的 panelDeep 冷青墨玻璃(网速/流量等靠下的卡),强化越下越深。
  final bool deep;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onPressed;

  const _MclashPanel({
    required this.child,
    this.isSelected = false,
    this.deep = false,
    this.padding = const EdgeInsets.all(11),
    this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    final theme = _MclashTheme.of(context);
    final borderColor = isSelected ? theme.glow.opacity80 : theme.line;
    final baseColor = deep ? theme.panelDeep : theme.panel;
    final body = AnimatedContainer(
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        color: isSelected ? theme.glow.opacity10 : baseColor,
        border: Border.all(color: borderColor),
        boxShadow: [
          if (isSelected)
            BoxShadow(
              color: theme.glow.opacity30,
              blurRadius: 28,
              spreadRadius: -4,
            ),
        ],
      ),
      child: Padding(padding: padding, child: child),
    );
    if (onPressed == null) return body;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onPressed,
        child: body,
      ),
    );
  }
}

class _MclashStatusDot extends StatelessWidget {
  final bool isActive;
  final Color? activeColor;

  const _MclashStatusDot({required this.isActive, this.activeColor});

  @override
  Widget build(BuildContext context) {
    final theme = _MclashTheme.of(context);
    final color = activeColor ?? theme.glow;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 260),
      width: 10,
      height: 10,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: isActive ? color : theme.muted,
        boxShadow: [
          if (isActive)
            BoxShadow(color: color.opacity60, blurRadius: 14, spreadRadius: 2),
        ],
      ),
    );
  }
}

/// 海底品牌浮标的静态规格(每场景构建一次并缓存)。lane 哪个开 → 浮哪组品牌字。
/// 性能硬指标:TextPainter 在构建时 layout 一次后复用,绝不在每帧/build 里重建。
class _HeroFloater {
  final LaneScene scene;
  final TextPainter painter; // 预排版好的白色品牌字
  final double baseX; // 0~1 水平基准位
  final double phase; // 0~1 上浮相位偏移(各自错开,避免同步)
  final double speed; // 上浮速度系数(相位推进比例)
  final double swayAmp; // 左右晃动幅度(px)
  final double maxAlpha; // 该字的峰值透明度(0.08~0.28 层次)
  final double drift; // 水波横向折射扭曲幅度(px)

  const _HeroFloater({
    required this.scene,
    required this.painter,
    required this.baseX,
    required this.phase,
    required this.speed,
    required this.swayAmp,
    required this.maxAlpha,
    required this.drift,
  });
}

// 各场景的品牌词组(克制:每组取 3-4 个)。direct(国内直连)不浮字。
const Map<LaneScene, List<String>> _heroFloaterWords = {
  LaneScene.ai: ['GPT', 'Claude', 'Gemini', 'Grok'],
  LaneScene.streaming: ['Netflix', 'YouTube', 'Disney+'],
};

// 构建某场景的浮标列表(含已 layout 的 TextPainter)。纯白字 + 不同透明度做层次。
// 由 Hero 状态缓存,只在首次访问时调用一次。
List<_HeroFloater> _buildHeroFloaters(LaneScene scene, _MclashTheme theme) {
  final words = _heroFloaterWords[scene] ?? const <String>[];
  // 固定但“看起来随机”的参数表(确定性 → 缓存稳定、shouldRepaint 友好)。
  // 横向均匀错开 + 各自相位/透明度/字号,避免同步与拥挤。
  final result = <_HeroFloater>[];
  final n = words.length;
  for (var i = 0; i < n; i++) {
    final word = words[i];
    // 透明度落在 0.08~0.28 区间,深浅不一(用索引做确定性分布)。
    final maxAlpha = 0.10 + (i % 4) * 0.055; // 0.10 / 0.155 / 0.21 / 0.265
    final fontSize = 15.0 + (i % 3) * 3.0; // 15 / 18 / 21
    final tp = TextPainter(
      text: TextSpan(
        text: word,
        style: TextStyle(
          color: Colors.white, // 纯白文字(透明度在绘制时按相位叠加)
          fontSize: fontSize,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.5,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    result.add(
      _HeroFloater(
        scene: scene,
        painter: tp,
        // 横向均匀分布 + 半格偏移,避免落在同一竖直线。
        baseX: (i + 0.5) / n,
        phase: (i * 0.37) % 1.0,
        speed: 0.85 + (i % 3) * 0.12,
        swayAmp: 6.0 + (i % 3) * 2.5,
        maxAlpha: maxAlpha,
        drift: 2.5 + (i % 2) * 1.5,
      ),
    );
  }
  return result;
}

/// 沉浸式深海 Hero 主视觉。一个 painter 渲染:大体积水体(垂直渐变,上水面光/下深渊暗)
/// + 横贯 Hero 的青色发光流动水线(已连接态常驻、横向流动、中间一颗漂移亮点)
/// + 海底缓慢上浮的品牌浮标(随场景分流联动)。
/// v3 改动:① 去掉 v2 的中心扩散涟漪光环 + 连接源核 + 注入光柱;② 水体氛围随激活模式(daily 平缓 /
/// deep 更深邃+光呼吸)变化;③ 渲染海底品牌浮标(上浮+晃动+顶部渐隐+水波扭曲)。
/// 性能:全部为 gradient/path/drawParagraph 等 GPU 友好绘制,无逐像素循环;液面波形 step=6;
/// 浮标 TextPainter 由 Hero 缓存;由 RepaintBoundary 隔离,shouldRepaint 仅在动画值/状态变化触发。
class _WaterlinePainter extends CustomPainter {
  final double progress;
  final bool isActive;
  final Color accent; // 状态色:连接=glow,异常=error,未连接=muted
  final _MclashTheme theme;
  final BeginnerHomeMode? mode; // 激活模式:daily 平缓 / deep 深邃强光 / null 静止沉浸
  final List<_HeroFloater> floaters; // 当前要渲染的浮标(空=纯深海水)
  final Map<LaneScene, double> presence; // 各场景在场度 0~1(淡入淡出系数)
  // 横贯 Hero 的「青色发光流动水线」可见度 0~1:已连接(daily/deep)浮现,未连接淡出为 0
  // → 纯净深海(只剩体积水体、浮标,无那条发光水线)。平滑过渡。
  final double waterline;

  _WaterlinePainter({
    required this.progress,
    required this.isActive,
    required this.accent,
    required this.theme,
    required this.mode,
    required this.floaters,
    required this.presence,
    required this.waterline,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final w = size.width;
    final h = size.height;
    // 液面位于上 ~30%,下方留大片水体营造体积/下潜感。
    final y = h * 0.30;
    final p2 = progress * math.pi * 2;

    // —— 模式氛围系数 ——
    // deep:更强深海感(水体更深邃)+ 发光水线/漂移亮点更亮 + 缓慢光强呼吸。
    // daily:海面平缓(波动小、光柔和、整体安静),发光水线更细更克制。
    // null:介于之间的静止沉浸态。
    final isDeep = mode == BeginnerHomeMode.deep;
    final isDaily = mode == BeginnerHomeMode.daily;
    // 光呼吸:仅 deep 有明显呼吸,使发光水线/水体亮度缓慢起伏。
    final breath = isDeep ? (0.85 + 0.15 * (0.5 + 0.5 * math.sin(p2))) : 1.0;
    // 波幅:daily 更小更安静;deep 略大;未连接极微。
    final waveAmp = isActive ? (isDaily ? 3.2 : (isDeep ? 5.0 : 4.4)) : 1.4;
    // 水体顶部亮度:deep 更深(顶部冷光更聚、整体更暗)→ 上调对比;daily 更柔。
    final bodyAlphaTop = isActive
        ? (isDeep ? 0.34 * breath : (isDaily ? 0.24 : 0.30))
        : 0.16;

    canvas.save();
    canvas.clipRRect(
      RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(18)),
    );

    // 液面波形:连接态明显流动,静止态极微呼吸。step=6 控算量。
    Path buildSurface() {
      final path = Path()..moveTo(0, y);
      for (double x = 0; x <= w; x += 6) {
        final t = x / w;
        final wave =
            math.sin(t * math.pi * 2.2 + p2) * waveAmp +
            math.sin(t * math.pi * 4.6 - p2) * (waveAmp * 0.32);
        path.lineTo(x, y + wave);
      }
      path.lineTo(w, y);
      return path;
    }

    final surface = buildSurface();

    // 1) 大体积水体:液面以下整片,上亮(水面折射光)→ 下暗(深渊)的垂直渐变。
    final body = Path.from(surface)
      ..lineTo(w, h)
      ..lineTo(0, h)
      ..close();
    canvas.drawPath(
      body,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            theme.glow.withValues(alpha: bodyAlphaTop),
            theme.aqua.withValues(alpha: bodyAlphaTop * 0.42),
            // deep 时底部更接近全黑(深渊感更强)。
            theme.glow.withValues(alpha: isDeep ? 0.005 : 0.02),
          ],
          stops: const [0.0, 0.45, 1.0],
        ).createShader(Rect.fromLTWH(0, y, w, h - y)),
    );

    // 2) 海底品牌浮标:画在水体之上、液面与高光带之下(像在水里看到的字)。
    //    上浮 + 左右晃动 + 接近液面渐隐 + 轻微正弦横向折射扭曲。
    if (floaters.isNotEmpty) {
      _paintFloaters(canvas, size, y, p2);
    }

    // —— 以下 3)4)5)6) 为「横贯 Hero 的青色发光流动水线」整组,已连接(daily/deep)浮现 ——
    // waterline(0~1)是其平滑可见度:未连接淡出为 0 → 纯净深海(无发光水线);
    // 已连接淡入为 1 → 发光水线 + 折射高光 + 一颗横向漂移亮点浮现。乘到各 alpha 实现淡入淡出。
    // daily 平缓克制(线更细更柔)、deep 更亮更活,对齐"你的网络正在流动"。
    if (waterline > 0.004) {
      // 4) 折射高光带:液面正下一层极薄亮带,模拟水面折射高光(有质感)。
      final highlight = Path.from(surface)
        ..lineTo(w, y + 10)
        ..lineTo(0, y + 10)
        ..close();
      canvas.drawPath(
        highlight,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              theme.glow.withValues(
                alpha:
                    (isActive ? (isDaily ? 0.26 : 0.34 * breath) : 0.10) *
                    waterline,
              ),
              theme.glow.withValues(alpha: 0),
            ],
          ).createShader(Rect.fromLTWH(0, y, w, 14)),
      );

      // 5) 发光液面:一层 blur glow 打底,再一层清晰折射高光线。
      canvas.drawPath(
        surface,
        Paint()
          ..color = theme.glow.withValues(
            alpha:
                (isActive ? (isDaily ? 0.46 : 0.60 * breath) : 0.22) *
                waterline,
          )
          ..style = PaintingStyle.stroke
          ..strokeWidth = isActive ? (isDaily ? 3.8 : 4.6) : 2.6
          ..strokeCap = StrokeCap.round
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
      );
      canvas.drawPath(
        surface,
        Paint()
          ..shader = LinearGradient(
            colors: [
              theme.glow.opacity0,
              theme.glow.withValues(alpha: waterline),
              theme.aqua.withValues(alpha: waterline),
              theme.glow.withValues(alpha: waterline),
              theme.glow.opacity0,
            ],
            stops: const [0.0, 0.28, 0.5, 0.72, 1.0],
          ).createShader(Offset.zero & size)
          ..strokeWidth = isActive ? 2.4 : 1.6
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round,
      );
      // 6) 沿水线横向漂移的一颗发光亮点(对齐参考图"中间一个小亮点",克制的灵动)。
      //    随 progress 一路向右漂、贴着水线起伏;随 waterline 一起淡入/淡出。
      //    单点(非一撮散点):简洁、对齐参考图、且更省 CPU(性能硬指标)。
      final dotX = w * ((progress + .12) % 1);
      final dotY = y + math.sin(dotX / w * math.pi * 2.2 + p2) * waveAmp;
      // 外层柔光晕 + 内层实心点,组成"发光圆点";deep 略大略亮、daily 更克制。
      final dotR = isDeep ? 3.0 : 2.6;
      canvas.drawCircle(
        Offset(dotX, dotY),
        dotR + 1.4,
        Paint()
          ..color = theme.glow.withValues(alpha: waterline * 0.45)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.4),
      );
      canvas.drawCircle(
        Offset(dotX, dotY),
        dotR,
        Paint()
          ..color = theme.aqua.withValues(alpha: waterline)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1.2),
      );
    }

    canvas.restore();
  }

  // 海底品牌浮标:每个字从水体底部缓慢上浮 → 接近液面(顶部)渐隐 → 循环。
  // 横向带正弦晃动 + 折射扭曲(像水下看到的字);整体低透明、克制、不抢镜。
  void _paintFloaters(Canvas canvas, Size size, double surfaceY, double p2) {
    final w = size.width;
    final h = size.height;
    // 上浮区间:从底部稍上一点 → 液面下方一点(不穿出水面)。
    final bottomY = h - 6;
    final topY = surfaceY + 10;
    final span = bottomY - topY;
    for (final f in floaters) {
      final pres = presence[f.scene] ?? 0;
      if (pres <= 0.001) continue;
      // 上浮相位:progress 推进 + 各自相位偏移,0=底 1=顶,循环。
      final rise = (progress * f.speed + f.phase) % 1.0;
      final cy = bottomY - rise * span;
      // 透明度包络:刚出水底淡入、中段最清晰、接近液面渐隐(sin 包络)。
      final env = math.sin(rise * math.pi);
      final alpha = f.maxAlpha * env * pres;
      if (alpha <= 0.004) continue;
      // 横向:基准位 + 缓慢晃动 + 水波折射(随高度变化的正弦扭曲)。
      final sway = math.sin(p2 + f.phase * math.pi * 2) * f.swayAmp;
      final refract = math.sin((cy / h) * math.pi * 3 + p2) * f.drift;
      final cx = f.baseX * w + sway + refract;
      final tp = f.painter;
      final dx = cx - tp.width / 2;
      final dy = cy - tp.height / 2;
      // 用 saveLayer + colorFilter 把预排版的白字整体压到目标透明度(不重建 TextPainter)。
      final layerRect = Rect.fromLTWH(
        dx - 2,
        dy - 2,
        tp.width + 4,
        tp.height + 4,
      );
      canvas.saveLayer(
        layerRect,
        Paint()
          ..colorFilter = ColorFilter.mode(
            Colors.white.withValues(alpha: alpha),
            BlendMode.modulate,
          ),
      );
      tp.paint(canvas, Offset(dx, dy));
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant _WaterlinePainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.isActive != isActive ||
        oldDelegate.accent != accent ||
        oldDelegate.theme != theme ||
        oldDelegate.mode != mode ||
        oldDelegate.waterline != waterline ||
        oldDelegate.floaters.length != floaters.length ||
        oldDelegate.presence[LaneScene.ai] != presence[LaneScene.ai] ||
        oldDelegate.presence[LaneScene.streaming] !=
            presence[LaneScene.streaming];
  }
}

class _MclashGrainPainter extends CustomPainter {
  final Color color;

  const _MclashGrainPainter({required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color;
    for (var i = 0; i < 70; i++) {
      final x = (i * 47 % math.max(size.width, 1).round()).toDouble();
      final y = (i * 83 % math.max(size.height, 1).round()).toDouble();
      canvas.drawCircle(Offset(x, y), i.isEven ? .45 : .3, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _MclashGrainPainter oldDelegate) {
    return oldDelegate.color != color;
  }
}

/// 背景常驻焦散光斑（caustics）：单 controller、极慢周期，2 层 sin 叠加的极淡冷青光，
/// 透明度仅 3-4%，营造深海水面折射的氛围。已由调用方包 RepaintBoundary 隔离。
class _MclashCaustics extends StatefulWidget {
  final _MclashTheme theme;

  const _MclashCaustics({required this.theme});

  @override
  State<_MclashCaustics> createState() => _MclashCausticsState();
}

class _MclashCausticsState extends State<_MclashCaustics>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 11),
    );
    ambientMotionActiveNotifier.addListener(_syncAmbientState);
    _syncAmbientState();
  }

  void _syncAmbientState() {
    if (!mounted) return;
    if (ambientMotionActiveNotifier.value) {
      if (!_controller.isAnimating) {
        _controller.repeat();
      }
    } else if (_controller.isAnimating) {
      _controller.stop();
    }
  }

  @override
  void dispose() {
    ambientMotionActiveNotifier.removeListener(_syncAmbientState);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final listenable = disableAnimations
        ? kAlwaysDismissedAnimation
        : _controller;
    return AnimatedBuilder(
      animation: listenable,
      builder: (_, _) {
        final quantized = (listenable.value * 120).round() / 120.0;
        return CustomPaint(
          painter: _MclashCausticsPainter(
            progress: quantized,
            glow: widget.theme.glow,
            aqua: widget.theme.aqua,
          ),
          child: const SizedBox.expand(),
        );
      },
    );
  }
}

class _MclashCausticsPainter extends CustomPainter {
  final double progress;
  final Color glow;
  final Color aqua;

  const _MclashCausticsPainter({
    required this.progress,
    required this.glow,
    required this.aqua,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final t = progress * math.pi * 2;
    // 3 团缓慢漂移的极淡冷青径向辉光（透明度 3-4%）。
    final blobs = <_BlobSpec>[
      _BlobSpec(
        cx: 0.26 + math.sin(t) * 0.05,
        cy: 0.18 + math.cos(t * 0.8) * 0.04,
        r: 0.55,
        color: glow.withValues(alpha: 0.040),
      ),
      _BlobSpec(
        cx: 0.78 + math.cos(t * 0.9) * 0.05,
        cy: 0.42 + math.sin(t * 1.1) * 0.05,
        r: 0.50,
        color: aqua.withValues(alpha: 0.030),
      ),
      _BlobSpec(
        cx: 0.50 + math.sin(t * 0.7 + 1.2) * 0.06,
        cy: 0.82 + math.cos(t) * 0.03,
        r: 0.62,
        color: glow.withValues(alpha: 0.028),
      ),
    ];
    for (final b in blobs) {
      final center = Offset(size.width * b.cx, size.height * b.cy);
      final radius = size.shortestSide * b.r;
      final paint = Paint()
        ..shader = RadialGradient(
          colors: [b.color, b.color.withValues(alpha: 0)],
        ).createShader(Rect.fromCircle(center: center, radius: radius));
      canvas.drawCircle(center, radius, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _MclashCausticsPainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.glow != glow ||
        oldDelegate.aqua != aqua;
  }
}

class _BlobSpec {
  final double cx;
  final double cy;
  final double r;
  final Color color;

  const _BlobSpec({
    required this.cx,
    required this.cy,
    required this.r,
    required this.color,
  });
}

class _MclashTheme {
  final Color background;
  final Color backgroundAlt;
  final Color panel;
  // 比 panel 更深一度的冷青墨玻璃：用于越往下潜的卡（网速/流量），强化下潜感。
  final Color panelDeep;
  final Color panelActive;
  final Color ink;
  final Color soft;
  final Color muted;
  final Color line;
  final Color glow;
  final Color aqua;
  final Color sand;
  final bool isDark;

  const _MclashTheme({
    required this.background,
    required this.backgroundAlt,
    required this.panel,
    required this.panelDeep,
    required this.panelActive,
    required this.ink,
    required this.soft,
    required this.muted,
    required this.line,
    required this.glow,
    required this.aqua,
    required this.sand,
    required this.isDark,
  });

  static _MclashTheme of(BuildContext context) {
    final colorScheme = context.colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    if (isDark) {
      // 深渊·静谧 Abyss Still：深海三层——底深渊蓝黑 → 中深海青。
      // Panel 不再是中性灰，改比底深一度的半透明冷青墨玻璃；panelDeep 再深一度。
      return _MclashTheme(
        background: const Color(0xFF040A0F), // 深渊蓝黑（底）
        backgroundAlt: const Color(0xFF081820), // 深海青（中）
        panel: const Color(0xFF0B1C24).opacity80, // 冷青墨玻璃
        panelDeep: const Color(0xFF07151C).opacity80, // 更深的下潜玻璃
        panelActive: const Color(0xFF0E2A33).opacity80,
        ink: const Color(0xFFF3F1EA),
        soft: const Color(0xFFC9C2B5),
        muted: const Color(0xFF7E8C88),
        line: const Color(0xFF9FE8FF).opacity12, // 冷青描边，非中性白
        glow: const Color(0xFF65D7FF),
        aqua: const Color(0xFFA7ECDB),
        sand: const Color(0xFFD0B98A),
        isDark: true,
      );
    }
    return _MclashTheme(
      background: const Color(0xFFF7F7F2),
      backgroundAlt: const Color(0xFFEFEFEB),
      panel: Colors.white.opacity80,
      panelDeep: const Color(0xFFEEF6F6).opacity80,
      panelActive: const Color(0xFFE5F7F8),
      ink: const Color(0xFF151713),
      soft: const Color(0xFF4E5B55),
      muted: const Color(0xFF748078),
      line: const Color(0xFF151713).opacity12,
      glow: colorScheme.primary,
      aqua: const Color(0xFF3BB8C8),
      sand: const Color(0xFFB99D62),
      isDark: false,
    );
  }
}

class BeginnerModePanel extends StatelessWidget {
  const BeginnerModePanel({super.key});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final isCompact = constraints.maxWidth < 760;
        const cards = [
          BeginnerModeCard(mode: BeginnerHomeMode.daily),
          BeginnerModeCard(mode: BeginnerHomeMode.deep),
          BeginnerCustomModeCard(),
        ];
        return SizedBox(
          height: isCompact ? getWidgetHeight(8) : getWidgetHeight(4),
          child: isCompact
              ? Column(
                  children: [
                    for (final card in cards) ...[
                      Expanded(child: card),
                      if (card != cards.last) const SizedBox(height: 9),
                    ],
                  ],
                )
              : Row(
                  children: [
                    for (final card in cards) ...[
                      Expanded(child: card),
                      if (card != cards.last) const SizedBox(width: 9),
                    ],
                  ],
                ),
        );
      },
    );
  }
}

class BeginnerModeCard extends ConsumerWidget {
  final BeginnerHomeMode mode;

  const BeginnerModeCard({super.key, required this.mode});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final activeMode = ref.watch(beginnerActiveModeProvider);
    final isStart = ref.watch(isStartProvider);
    final target = ref.watch(beginnerTargetProvider(mode));
    final group = target == null
        ? null
        : ref.watch(
            groupsProvider.select(
              (groups) => groups.getGroup(target.groupName),
            ),
          );
    final delay = target == null
        ? null
        : ref.watch(
            delayProvider(proxyName: target.proxyName, testUrl: group?.testUrl),
          );
    final recommendation = ref.watch(beginnerSmartRecommendationProvider(mode));
    final delayText = _delayText(delay);
    return ValueListenableBuilder<BeginnerHomeOperation?>(
      valueListenable: beginnerHomeOperationNotifier,
      builder: (_, operation, _) {
        final isBusy = operation != null;
        final isCurrentOperation = operation?.mode == mode;
        final isActiveStarted = isStart && activeMode == mode;
        return _MclashPanel(
          isSelected: isActiveStarted,
          child: Padding(
            padding: EdgeInsets.zero,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    _MclashGlyph(
                      type: mode.glyph,
                      size: 18,
                      color: isActiveStarted
                          ? _MclashTheme.of(context).glow
                          : context.colorScheme.primary,
                      active: isActiveStarted,
                    ),
                    const SizedBox(width: 7),
                    Expanded(
                      child: Text(
                        mode.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.textTheme.titleMedium?.toSoftBold,
                      ),
                    ),
                    _ModeStatusBadge(isActive: isActiveStarted),
                  ],
                ),
                const SizedBox(height: 7),
                Text(
                  mode.description,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: context.textTheme.bodySmall?.copyWith(
                    color: context.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 9),
                Text(
                  target == null
                      ? '未选择节点'
                      : '${target.groupName} · ${target.proxyName}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: context.textTheme.bodyMedium,
                ),
                const SizedBox(height: 5),
                Row(
                  children: [
                    _MclashGlyph(
                      type: _MclashGlyphType.speed,
                      size: 14,
                      color: _delayColor(context, delay),
                    ),
                    const SizedBox(width: 5),
                    Expanded(
                      child: Text(
                        delayText,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.textTheme.bodySmall?.copyWith(
                          color: _delayColor(context, delay),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  _smartProxyText(
                    recommendation: recommendation,
                    target: target,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.textTheme.bodySmall?.copyWith(
                    color: _smartProxyColor(context, recommendation.value),
                  ),
                ),
                const Spacer(),
                SizedBox(
                  width: double.infinity,
                  child: _MclashPrimaryAction(
                    isActive: isActiveStarted,
                    onPressed: isBusy
                        ? null
                        : () {
                            ref
                                .read(smartProxyProbeControllerProvider)
                                .release();
                            ref
                                .read(beginnerHomeControllerProvider)
                                .applyMode(context, mode);
                          },
                    icon: isCurrentOperation
                        ? const SizedBox.square(
                            dimension: 14,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : _MclashGlyph(
                            type: mode.glyph,
                            size: 16,
                            active: isActiveStarted,
                          ),
                    label: isCurrentOperation
                        ? operation!.label
                        : isActiveStarted
                        ? '正在使用${mode.label}'
                        : '启用${mode.label}',
                  ),
                ),
                const SizedBox(height: 7),
                SizedBox(
                  height: 32,
                  child: Row(
                    children: [
                      IconButton(
                        tooltip: '选择节点',
                        iconSize: 16,
                        visualDensity: VisualDensity.compact,
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints.tightFor(
                          width: 30,
                          height: 30,
                        ),
                        onPressed: isBusy
                            ? null
                            : () async {
                                final target = await showBeginnerTargetPicker(
                                  context,
                                  mode,
                                );
                                if (target != null) {
                                  ref
                                      .read(beginnerHomeControllerProvider)
                                      .saveTarget(mode, target);
                                }
                              },
                        icon: const Icon(Icons.hub_outlined),
                      ),
                      IconButton(
                        tooltip: '测速',
                        iconSize: 16,
                        visualDensity: VisualDensity.compact,
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints.tightFor(
                          width: 30,
                          height: 30,
                        ),
                        onPressed: target == null || isBusy
                            ? null
                            : () {
                                ref
                                    .read(beginnerHomeControllerProvider)
                                    .testTarget(mode);
                              },
                        icon: const Icon(Icons.network_ping),
                      ),
                      IconButton(
                        tooltip: '智能诊断',
                        iconSize: 16,
                        visualDensity: VisualDensity.compact,
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints.tightFor(
                          width: 30,
                          height: 30,
                        ),
                        onPressed: isBusy
                            ? null
                            : () {
                                showSmartProxyDetails(context, mode);
                              },
                        icon: const Icon(Icons.health_and_safety_outlined),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class BeginnerCustomModeCard extends ConsumerWidget {
  const BeginnerCustomModeCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ValueListenableBuilder<BeginnerHomeOperation?>(
      valueListenable: beginnerHomeOperationNotifier,
      builder: (_, operation, _) {
        final isBusy = operation != null;
        return _MclashPanel(
          child: Padding(
            padding: EdgeInsets.zero,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    _MclashGlyph(
                      type: _MclashGlyphType.custom,
                      size: 18,
                      color: context.colorScheme.primary,
                    ),
                    const SizedBox(width: 7),
                    Expanded(
                      child: Text(
                        '自定义模式',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.textTheme.titleMedium?.toSoftBold,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 7),
                Text(
                  '进入高级控制台，手动调整规则、代理组、端口和模块布局。',
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: context.textTheme.bodySmall?.copyWith(
                    color: context.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 9),
                Text(
                  '不会自动修改当前代理配置',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.textTheme.bodyMedium,
                ),
                const SizedBox(height: 5),
                Text(
                  '适合熟悉规则和分组的用户',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.textTheme.bodySmall?.copyWith(
                    color: context.colorScheme.onSurfaceVariant,
                  ),
                ),
                const Spacer(),
                SizedBox(
                  width: double.infinity,
                  child: _MclashPrimaryAction(
                    isActive: false,
                    onPressed: isBusy
                        ? null
                        : () {
                            globalState.container
                                .read(currentPageLabelProvider.notifier)
                                .toPage(PageLabel.dashboard);
                          },
                    icon: const _MclashGlyph(
                      type: _MclashGlyphType.custom,
                      size: 16,
                    ),
                    label: '进入自定义模式',
                  ),
                ),
                const SizedBox(height: 7),
                SizedBox(
                  height: 32,
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: IconButton(
                      tooltip: '代理组',
                      iconSize: 16,
                      visualDensity: VisualDensity.compact,
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints.tightFor(
                        width: 30,
                        height: 30,
                      ),
                      onPressed: isBusy
                          ? null
                          : () {
                              globalState.container
                                  .read(currentPageLabelProvider.notifier)
                                  .toPage(PageLabel.proxies);
                            },
                      icon: const Icon(Icons.account_tree_outlined),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _ModeStatusBadge extends StatelessWidget {
  final bool isActive;

  const _ModeStatusBadge({required this.isActive});

  @override
  Widget build(BuildContext context) {
    final theme = _MclashTheme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: ShapeDecoration(
        color: isActive ? theme.glow.opacity15 : theme.panel,
        shape: const StadiumBorder(),
      ),
      child: Text(
        isActive ? '已生效' : '待选择',
        style: context.textTheme.labelSmall?.copyWith(
          color: isActive ? theme.glow : theme.muted,
        ),
      ),
    );
  }
}

class _MclashPrimaryAction extends StatelessWidget {
  final bool isActive;
  final VoidCallback? onPressed;
  final Widget icon;
  final String label;

  const _MclashPrimaryAction({
    required this.isActive,
    required this.onPressed,
    required this.icon,
    required this.label,
  });

  @override
  Widget build(BuildContext context) {
    final theme = _MclashTheme.of(context);
    return AnimatedContainer(
      duration: const Duration(milliseconds: 240),
      curve: Curves.easeOutCubic,
      decoration: ShapeDecoration(
        color: isActive ? theme.glow.opacity15 : theme.glow,
        shape: StadiumBorder(
          side: BorderSide(color: isActive ? theme.glow.opacity80 : theme.glow),
        ),
      ),
      child: FilledButton.icon(
        style: FilledButton.styleFrom(
          backgroundColor: Colors.transparent,
          foregroundColor: isActive ? theme.glow : Colors.black,
          disabledBackgroundColor: Colors.transparent,
          disabledForegroundColor: theme.muted,
          shadowColor: Colors.transparent,
        ),
        onPressed: onPressed,
        icon: icon,
        label: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
      ),
    );
  }
}

Future<BeginnerProxyTarget?> showBeginnerTargetPicker(
  BuildContext context,
  BeginnerHomeMode mode,
) async {
  final container = globalState.container;
  final before = container.read(beginnerTargetProvider(mode));
  final explicit = await showExtend<BeginnerProxyTarget>(
    context,
    props: const ExtendProps(maxWidth: 520),
    builder: (_) => _BeginnerTargetPicker(mode: mode),
  );
  if (explicit != null) {
    return explicit;
  }
  final after = container.read(beginnerTargetProvider(mode));
  return after != before ? after : null;
}

Future<void> showSmartProxyDetails(
  BuildContext context,
  BeginnerHomeMode mode,
) {
  return showSheet<void>(
    context: context,
    props: const SheetProps(maxWidth: 520, isScrollControlled: true),
    builder: (_) => _SmartProxyDetailsSheet(mode: mode),
  );
}

class _SmartProxyDetailsSheet extends ConsumerStatefulWidget {
  final BeginnerHomeMode mode;

  const _SmartProxyDetailsSheet({required this.mode});

  @override
  ConsumerState<_SmartProxyDetailsSheet> createState() =>
      _SmartProxyDetailsSheetState();
}

class _SmartProxyDetailsSheetState
    extends ConsumerState<_SmartProxyDetailsSheet> {
  var _isBatchTesting = false;

  Future<void> _testCandidates(List<SmartProxyCandidate> candidates) async {
    if (_isBatchTesting || candidates.isEmpty) return;
    setState(() {
      _isBatchTesting = true;
    });
    try {
      final targets = candidates.map(
        (candidate) => BeginnerProxyTarget(
          groupName: candidate.groupName,
          proxyName: candidate.proxyName,
        ),
      );
      await ref.read(beginnerHomeControllerProvider).testTargets(targets);
      ref.invalidate(beginnerSmartRecommendationProvider(widget.mode));
      globalState.showNotifier('测速完成');
    } finally {
      if (mounted) {
        setState(() {
          _isBatchTesting = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final mode = widget.mode;
    final target = ref.watch(beginnerTargetProvider(mode));
    final profileId = ref.watch(currentProfileIdProvider)?.toString();
    final currentCandidate = profileId == null || target == null
        ? null
        : candidateFromTarget(profileId: profileId, target: target);
    final candidates = currentCandidate == null
        ? const <SmartProxyCandidate>[]
        : ref.watch(smartProxyCandidatesProvider(currentCandidate.countryCode));
    final recommendation = ref.watch(beginnerSmartRecommendationProvider(mode));
    Future<void> switchCandidate(SmartProxyCandidate candidate) async {
      final controller = ref.read(beginnerHomeControllerProvider);
      final target = BeginnerProxyTarget(
        groupName: candidate.groupName,
        proxyName: candidate.proxyName,
      );
      controller.saveTarget(mode, target);
      Navigator.of(context).pop();
      await controller.applyMode(
        globalState.navigatorKey.currentContext ?? context,
        mode,
      );
    }

    return AdaptiveSheetScaffold(
      title: '${mode.label}智能诊断',
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          CommonCard(
            type: CommonCardType.filled,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    mode.label,
                    style: context.textTheme.titleMedium?.toSoftBold,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    target == null
                        ? '还没有绑定节点，先选择一个国家或节点后再诊断。'
                        : '${target.groupName} · ${target.proxyName}',
                    style: context.textTheme.bodyMedium?.copyWith(
                      color: context.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    currentCandidate == null
                        ? '未识别国家，暂不参与同国家择优。'
                        : '国家 ${currentCandidate.countryCode} · 候选 ${candidates.length} 个',
                    style: context.textTheme.bodySmall?.copyWith(
                      color: context.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          Text('稳定性建议', style: context.textTheme.titleSmall?.toSoftBold),
          const SizedBox(height: 8),
          _SmartProxyRecommendationCard(
            recommendation: recommendation,
            onSwitch: switchCandidate,
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: Text(
                  '同国家候选',
                  style: context.textTheme.titleSmall?.toSoftBold,
                ),
              ),
              FilledButton.tonalIcon(
                onPressed: candidates.isEmpty || _isBatchTesting
                    ? null
                    : () {
                        unawaited(_testCandidates(candidates));
                      },
                icon: _isBatchTesting
                    ? const SizedBox.square(
                        dimension: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const _MclashGlyph(type: _MclashGlyphType.ping, size: 18),
                label: Text(_isBatchTesting ? '测速中' : '测速'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (candidates.isEmpty)
            CommonCard(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  '暂无可治理候选。请确认节点名或分组名包含国家信息，例如 JP、日本、SG、新加坡。',
                  style: context.textTheme.bodyMedium,
                ),
              ),
            )
          else
            ...candidates.take(8).map((candidate) {
              final score = _scoreForCandidate(recommendation.value, candidate);
              final group = ref.watch(
                groupsProvider.select(
                  (groups) => groups.getGroup(candidate.groupName),
                ),
              );
              final delay = ref.watch(
                delayProvider(
                  proxyName: candidate.proxyName,
                  testUrl: group?.testUrl,
                ),
              );
              if (delay != null &&
                  !isSmartProxyScoreVisibleOrUntested(score, delay)) {
                return const SizedBox.shrink();
              }
              final grade = score == null
                  ? _gradeFromDelay(delay)
                  : gradeSmartProxyScore(score);
              return Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: CommonCard(
                  isSelected: candidate.id == currentCandidate?.id,
                  child: _TargetCandidateTile(
                    title: candidate.proxyName,
                    subtitle:
                        '${candidate.groupName} · ${_smartProxyScoreText(score)}',
                    delay: score?.medianDelay ?? delay,
                    grade: grade,
                    isSelected: candidate.id == currentCandidate?.id,
                    onSwitch: () {
                      unawaited(switchCandidate(candidate));
                    },
                  ),
                ),
              );
            }),
        ],
      ),
    );
  }
}

class _SmartProxyRecommendationCard extends StatelessWidget {
  final AsyncValue<SmartProxyRecommendation?> recommendation;
  final ValueChanged<SmartProxyCandidate> onSwitch;

  const _SmartProxyRecommendationCard({
    required this.recommendation,
    required this.onSwitch,
  });

  @override
  Widget build(BuildContext context) {
    final value = recommendation.value;
    return CommonCard(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: recommendation.when(
          loading: () => const Text('正在读取稳定性记录...'),
          error: (_, _) => const Text('稳定性记录暂不可用'),
          data: (data) {
            if (data == null) return const Text('选择节点后可获得稳定性建议');
            final score = data.recommended ?? data.current;
            final recommended = data.recommended?.candidate;
            final canSwitch =
                recommended != null &&
                recommended.id != data.current?.candidate.id;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _smartProxyDecisionText(data.decision),
                  style: context.textTheme.titleSmall?.copyWith(
                    color: _smartProxyColor(context, value),
                  ),
                ),
                const SizedBox(height: 8),
                Text(data.reason, style: context.textTheme.bodyMedium),
                if (score != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    '${score.candidate.proxyName} · ${_smartProxyScoreText(score)}',
                    style: context.textTheme.bodySmall?.copyWith(
                      color: context.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
                if (canSwitch) ...[
                  const SizedBox(height: 12),
                  Align(
                    alignment: Alignment.centerRight,
                    child: FilledButton.tonalIcon(
                      onPressed: () {
                        onSwitch(recommended);
                      },
                      icon: const _MclashGlyph(
                        type: _MclashGlyphType.diagnose,
                        size: 18,
                      ),
                      label: const Text('切换推荐节点'),
                    ),
                  ),
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}

class _BeginnerTargetPicker extends ConsumerStatefulWidget {
  final BeginnerHomeMode mode;

  const _BeginnerTargetPicker({required this.mode});

  @override
  ConsumerState<_BeginnerTargetPicker> createState() =>
      _BeginnerTargetPickerState();
}

enum _BeginnerTargetPickerTab { manual, auto, failover }

class _BeginnerTargetPickerState extends ConsumerState<_BeginnerTargetPicker> {
  int? _profileId;
  _BeginnerTargetPickerTab _tab = _BeginnerTargetPickerTab.manual;
  var _isBatchTesting = false;

  void _selectTarget(BeginnerProxyTarget target, {String message = '已选择节点'}) {
    ref.read(beginnerHomeControllerProvider).saveTarget(widget.mode, target);
    globalState.showNotifier(message);
  }

  void _closeWithCurrentTarget() {
    Navigator.of(context).pop(ref.read(beginnerTargetProvider(widget.mode)));
  }

  Future<void> _testManualGroups({
    required int profileId,
    required int? currentProfileId,
    required List<Group> groups,
  }) async {
    final targets = _manualTargetsForGroups(
      profileId: profileId,
      groups: groups,
    );
    if (_isBatchTesting || targets.isEmpty) return;
    setState(() {
      _isBatchTesting = true;
    });
    try {
      if (profileId == currentProfileId) {
        await ref.read(beginnerHomeControllerProvider).testTargets(targets);
      } else {
        await ref
            .read(beginnerHomeControllerProvider)
            .testFailoverTargets(profileId: profileId, targets: targets);
      }
      globalState.showNotifier('测速完成');
    } finally {
      if (mounted) {
        setState(() {
          _isBatchTesting = false;
        });
      }
    }
  }

  Widget _buildTabs(BuildContext context) {
    Widget item(_BeginnerTargetPickerTab tab, String label) {
      return Padding(
        padding: const EdgeInsets.only(right: 8),
        child: SettingTextCard(
          label,
          isSelected: _tab == tab,
          onPressed: () {
            setState(() {
              _tab = tab;
            });
          },
        ),
      );
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          item(_BeginnerTargetPickerTab.manual, '选择节点'),
          item(_BeginnerTargetPickerTab.auto, '智能护航'),
          item(_BeginnerTargetPickerTab.failover, '备用厂商'),
        ],
      ),
    );
  }

  Widget _buildManualTab(
    BuildContext context,
    List<Profile> profiles,
    int? currentProfileId,
    int selectedProfileId,
    List<Group> groups,
    BeginnerProxyTarget? currentTarget,
  ) {
    final defaultTestUrl = ref.watch(realTestUrlProvider(null));
    final sections = _manualSectionsForGroups(
      ref,
      groups: groups,
      selectedProfileId: selectedProfileId,
      currentProfileId: currentProfileId,
      defaultTestUrl: defaultTestUrl,
    );
    final visibleCount = sections.fold<int>(
      0,
      (count, section) => count + section.proxies.length,
    );
    final totalCount = groups.fold<int>(
      0,
      (count, group) => count + group.all.where(_isBeginnerProxyVisible).length,
    );
    return Column(
      children: [
        SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final profile in profiles)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: SettingTextCard(
                    profile.realLabel,
                    isSelected: profile.id == selectedProfileId,
                    onPressed: () {
                      setState(() {
                        _profileId = profile.id;
                      });
                    },
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        _TargetPickerToolbar(
          title:
              '${profiles.getProfile(selectedProfileId)?.realLabel ?? selectedProfileId} · 可用 $visibleCount/$totalCount',
          isTesting: _isBatchTesting,
          onTest: groups.isEmpty || _isBatchTesting
              ? null
              : () {
                  unawaited(
                    _testManualGroups(
                      profileId: selectedProfileId,
                      currentProfileId: currentProfileId,
                      groups: groups,
                    ),
                  );
                },
        ),
        const Divider(height: 0),
        Expanded(
          child: sections.isEmpty
              ? const Center(child: Text('当前厂商暂无可用节点，异常节点已隐藏'))
              : ListView(
                  children: [
                    for (final section in sections) ...[
                      _ManualGroupHeader(
                        name: section.group.name,
                        count: section.proxies.length,
                      ),
                      for (final item in section.proxies)
                        _ManualProxyTile(
                          profileLabel:
                              profiles
                                  .getProfile(selectedProfileId)
                                  ?.realLabel ??
                              selectedProfileId.toString(),
                          selectedProfileId: selectedProfileId,
                          currentProfileId: currentProfileId,
                          currentTarget: currentTarget,
                          group: section.group,
                          proxy: item.proxy,
                          delay: item.delay,
                          onSwitch: () {
                            _selectTarget(
                              BeginnerProxyTarget(
                                groupName: section.group.name,
                                proxyName: item.proxy.name,
                                type: BeginnerProxyTargetType.manual,
                                profileId: selectedProfileId == currentProfileId
                                    ? null
                                    : selectedProfileId,
                                countryCode: inferSmartProxyCountryCode(
                                  '${section.group.name} ${item.proxy.name}',
                                ),
                              ),
                              message: '已选择${item.proxy.name}',
                            );
                          },
                        ),
                    ],
                  ],
                ),
        ),
      ],
    );
  }

  Widget _buildAutoTab(BuildContext context, List<Group> groups) {
    final currentTarget = ref.watch(beginnerTargetProvider(widget.mode));
    if (currentTarget == null) {
      return const Center(child: Text('先在“选择节点”里选择一个主节点'));
    }
    final bestByCountry =
        <String, ({SmartProxyCandidate candidate, int? delay, int count})>{};
    final activeProfileId =
        ref.watch(currentProfileIdProvider)?.toString() ?? '';
    final filteredCandidates = buildSmartProxyCandidates(
      profileId: activeProfileId,
      groups: groups,
    );
    for (final candidate in filteredCandidates) {
      final group = groups.getGroup(candidate.groupName);
      final code = candidate.countryCode;
      final delay = ref.watch(
        delayProvider(proxyName: candidate.proxyName, testUrl: group?.testUrl),
      );
      if (!_isBeginnerDelayVisible(delay)) continue;
      final previous = bestByCountry[code];
      if (previous == null ||
          _delayRank(delay) < _delayRank(previous.delay)) {
        bestByCountry[code] = (
          candidate: candidate,
          delay: delay,
          count: (previous?.count ?? 0) + 1,
        );
      } else {
        bestByCountry[code] = (
          candidate: previous.candidate,
          delay: previous.delay,
          count: previous.count + 1,
        );
      }
    }
    final items = bestByCountry.values.toList()
      ..sort(
        (a, b) => a.candidate.countryCode.compareTo(b.candidate.countryCode),
      );
    if (items.isEmpty) {
      return const Center(child: Text('暂无可用国家节点，异常节点已隐藏'));
    }
    return ListView.builder(
      itemCount: items.length,
      itemBuilder: (_, index) {
        final item = items[index];
        return _TargetCandidateTile(
          title:
              '${_countryCodeToEmoji(item.candidate.countryCode)} ${item.candidate.countryCode}',
          subtitle:
              '锁定此国家·智能护航：节点或厂商异常时自动换同国家其他线路 · 可用 ${item.count} 个 · 最快 ${item.candidate.proxyName}',
          delay: item.delay,
          grade: _gradeFromDelay(item.delay),
          isSelected:
              currentTarget.type == BeginnerProxyTargetType.autoCountry &&
              currentTarget.countryCode?.toUpperCase() ==
                  item.candidate.countryCode,
          actionText:
              currentTarget.type == BeginnerProxyTargetType.autoCountry &&
                  currentTarget.countryCode?.toUpperCase() ==
                      item.candidate.countryCode
              ? '护航中'
              : '开启护航',
          onSwitch: () {
            final isSameCountry =
                currentTarget.countryCode?.toUpperCase() ==
                item.candidate.countryCode.toUpperCase();
            _selectTarget(
              isSameCountry
                  ? currentTarget.copyWith(
                      type: BeginnerProxyTargetType.autoCountry,
                      countryCode: item.candidate.countryCode,
                    )
                  : currentTarget.copyWith(
                      groupName: item.candidate.groupName,
                      proxyName: item.candidate.proxyName,
                      profileId: null,
                      type: BeginnerProxyTargetType.autoCountry,
                      countryCode: item.candidate.countryCode,
                    ),
              message: '已对${item.candidate.countryCode}开启智能护航',
            );
          },
        );
      },
    );
  }

  Widget _buildFailoverTab(BuildContext context) {
    final profiles = ref.watch(profilesProvider);
    final currentProfileId = ref.watch(currentProfileIdProvider);
    final backupProfiles = profiles
        .where((profile) => profile.id != currentProfileId)
        .toList();
    if (backupProfiles.isEmpty) {
      return const Center(child: Text('暂无其他订阅配置可作为故障转移'));
    }
    return ListView(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Text(
            '自动故障转移严格仅切换到已勾选的同国家备用订阅节点，绝不跨国家静默漂移；再次点击可取消备用。',
            style: context.textTheme.bodySmall?.copyWith(
              color: context.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        for (final profile in backupProfiles)
          _FailoverProfileSection(profile: profile, mode: widget.mode),
      ],
    );
  }

  int _delayRank(int? delay) {
    if (delay == null) return 100000;
    if (delay <= 0) return 99999;
    return delay;
  }

  @override
  Widget build(BuildContext context) {
    final groups = ref.watch(currentGroupsStateProvider).value;
    final profiles = ref.watch(profilesProvider);
    final currentProfileId = ref.watch(currentProfileIdProvider);
    final preferredProfileId = _profileId;
    final selectedProfileId =
        profiles.any((profile) => profile.id == preferredProfileId)
        ? preferredProfileId!
        : currentProfileId ?? (profiles.isEmpty ? null : profiles.first.id);
    final profileGroupsValue =
        selectedProfileId != null && selectedProfileId != currentProfileId
        ? ref.watch(_beginnerProfileGroupsProvider(selectedProfileId))
        : null;
    final selectedRawGroups = selectedProfileId == null
        ? const <Group>[]
        : selectedProfileId == currentProfileId
        ? groups
        : profileGroupsValue?.value ?? const <Group>[];
    final manualGroups = _manualGroupsForBeginnerPicker(selectedRawGroups);
    final currentTarget = ref.watch(beginnerTargetProvider(widget.mode));
    return AdaptiveSheetScaffold(
      title: '选择${widget.mode.label}节点',
      actions: [
        IconButtonData(icon: Icons.check, onPressed: _closeWithCurrentTarget),
      ],
      body: groups.isEmpty || selectedProfileId == null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  '当前还没有可选择的代理组，请先添加订阅并完成一次配置加载。',
                  textAlign: TextAlign.center,
                  style: context.textTheme.bodyMedium,
                ),
              ),
            )
          : Column(
              children: [
                _buildTabs(context),
                const Divider(height: 0),
                Expanded(
                  child: switch (_tab) {
                    _BeginnerTargetPickerTab.manual =>
                      profileGroupsValue?.isLoading == true &&
                              manualGroups.isEmpty
                          ? const Center(child: CommonCircleLoading())
                          : profileGroupsValue?.hasError == true &&
                                manualGroups.isEmpty
                          ? const Center(child: Text('该厂商配置暂不可读取'))
                          : _buildManualTab(
                              context,
                              profiles,
                              currentProfileId,
                              selectedProfileId,
                              manualGroups,
                              currentTarget,
                            ),
                    _BeginnerTargetPickerTab.auto => _buildAutoTab(
                      context,
                      groups,
                    ),
                    _BeginnerTargetPickerTab.failover => _buildFailoverTab(
                      context,
                    ),
                  },
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                  child: SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: _closeWithCurrentTarget,
                      child: const Text('完成'),
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}

class _TargetPickerToolbar extends StatelessWidget {
  final String title;
  final bool isTesting;
  final VoidCallback? onTest;

  const _TargetPickerToolbar({
    required this.title,
    required this.isTesting,
    required this.onTest,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: context.textTheme.bodySmall?.copyWith(
                color: context.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          FilledButton.tonalIcon(
            onPressed: onTest,
            icon: isTesting
                ? const SizedBox.square(
                    dimension: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const _MclashGlyph(type: _MclashGlyphType.ping, size: 18),
            label: Text(isTesting ? '测速中' : '测速'),
          ),
        ],
      ),
    );
  }
}

class _ManualGroupHeader extends StatelessWidget {
  final String name;
  final int count;

  const _ManualGroupHeader({required this.name, required this.count});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      child: Text(
        '$name · $count 个节点',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: context.textTheme.labelLarge?.copyWith(
          color: context.colorScheme.onSurfaceVariant,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _ManualProxyTile extends StatelessWidget {
  final String profileLabel;
  final int selectedProfileId;
  final int? currentProfileId;
  final BeginnerProxyTarget? currentTarget;
  final Group group;
  final Proxy proxy;
  final int? delay;
  final VoidCallback onSwitch;

  const _ManualProxyTile({
    required this.profileLabel,
    required this.selectedProfileId,
    required this.currentProfileId,
    required this.currentTarget,
    required this.group,
    required this.proxy,
    required this.delay,
    required this.onSwitch,
  });

  @override
  Widget build(BuildContext context) {
    final targetProfileId = currentTarget?.profileId ?? currentProfileId;
    final isSelected =
        targetProfileId == selectedProfileId &&
        currentTarget?.groupName == group.name &&
        currentTarget?.proxyName == proxy.name;
    return _TargetCandidateTile(
      title: proxy.name,
      subtitle: '$profileLabel · ${group.name} · ${proxy.type}',
      delay: delay,
      grade: _gradeFromDelay(delay),
      isSelected: isSelected,
      onSwitch: onSwitch,
    );
  }
}

class _TargetCandidateTile extends StatelessWidget {
  final String title;
  final String subtitle;
  final int? delay;
  final SmartProxyGrade grade;
  final bool isSelected;
  final bool allowReselect;
  final VoidCallback onSwitch;
  final String actionText;

  const _TargetCandidateTile({
    required this.title,
    required this.subtitle,
    required this.delay,
    required this.grade,
    required this.onSwitch,
    this.isSelected = false,
    this.allowReselect = false,
    this.actionText = '切换',
  });

  @override
  Widget build(BuildContext context) {
    final theme = _MclashTheme.of(context);
    final selectedColor = theme.glow;
    final selectedBackground = theme.isDark
        ? Color.alphaBlend(selectedColor.withValues(alpha: 0.18), theme.panel)
        : theme.panelActive;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: isSelected ? selectedBackground : null,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: isSelected
                ? selectedColor.withValues(alpha: 0.92)
                : Colors.transparent,
            width: isSelected ? 1.4 : 1,
          ),
          boxShadow: isSelected
              ? [
                  BoxShadow(
                    color: selectedColor.withValues(alpha: 0.14),
                    blurRadius: 18,
                    offset: const Offset(0, 6),
                  ),
                ]
              : null,
        ),
        child: ListItem(
          leading: _MclashGlyph(
            type: _MclashGlyphType.country,
            size: 22,
            active: isSelected,
            color: isSelected ? selectedColor : null,
          ),
          title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: Text(
            subtitle,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _SmartProxyGradeBadge(grade: grade, delay: delay),
              const SizedBox(width: 8),
              if (isSelected && !allowReselect)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: ShapeDecoration(
                    color: selectedColor.withValues(alpha: 0.18),
                    shape: StadiumBorder(
                      side: BorderSide(
                        color: selectedColor.withValues(alpha: 0.55),
                      ),
                    ),
                  ),
                  child: Text(
                    '已选',
                    style: context.textTheme.labelMedium?.copyWith(
                      color: selectedColor,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                )
              else
                TextButton(onPressed: onSwitch, child: Text(actionText)),
            ],
          ),
          onTap: (isSelected && !allowReselect) ? null : onSwitch,
        ),
      ),
    );
  }
}

class _SmartProxyGradeBadge extends StatelessWidget {
  final SmartProxyGrade grade;
  final int? delay;

  const _SmartProxyGradeBadge({required this.grade, required this.delay});

  @override
  Widget build(BuildContext context) {
    final color = _delayBandColor(context, delayBandForMs(delay));
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Text(
          grade.label,
          style: context.textTheme.labelMedium?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        Text(
          _compactDelayText(delay),
          style: context.textTheme.labelSmall?.copyWith(
            color: color,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );
  }
}

class _FailoverProfileSection extends ConsumerStatefulWidget {
  final Profile profile;
  final BeginnerHomeMode mode;

  const _FailoverProfileSection({required this.profile, required this.mode});

  @override
  ConsumerState<_FailoverProfileSection> createState() =>
      _FailoverProfileSectionState();
}

class _FailoverProfileSectionState
    extends ConsumerState<_FailoverProfileSection> {
  var _isTesting = false;

  Future<void> _testTargets(List<BeginnerProxyTarget> targets) async {
    if (_isTesting || targets.isEmpty) return;
    setState(() {
      _isTesting = true;
    });
    try {
      await ref
          .read(beginnerHomeControllerProvider)
          .testFailoverTargets(profileId: widget.profile.id, targets: targets);
      globalState.showNotifier('备用线路检测完成');
    } finally {
      if (mounted) {
        setState(() {
          _isTesting = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final currentTarget = ref.watch(beginnerTargetProvider(widget.mode));
    final currentCountry = currentTarget == null
        ? null
        : candidateFromTarget(
            profileId: ref.watch(currentProfileIdProvider)?.toString() ?? '',
            target: currentTarget,
          )?.countryCode;
    final candidates = ref.watch(
      smartProxyProfileCandidatesProvider(widget.profile.id),
    );
    return candidates.when(
      loading: () => const Padding(
        padding: EdgeInsets.all(16),
        child: CommonCircleLoading(),
      ),
      error: (_, _) => Padding(
        padding: const EdgeInsets.all(16),
        child: Text('${widget.profile.label} 配置暂不可读取'),
      ),
      data: (items) {
        final defaultTestUrl = ref.watch(realTestUrlProvider(null));
        final targets = items
            .map(
              (candidate) => _targetForFailoverCandidate(
                candidate,
                fallbackProfileId: widget.profile.id,
              ),
            )
            .toList();
        final orderedTargets = currentCountry == null
            ? targets
            : orderFailoverTargets(
                targets: targets,
                countryCode: currentCountry,
              );
        final visibleTargets = orderedTargets.where((target) {
          final delay = _failoverRawDelay(
            ref,
            profileId: widget.profile.id,
            proxyName: target.proxyName,
            testUrl: defaultTestUrl,
          );
          return _isBeginnerDelayVisible(delay);
        }).toList();
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: CommonCard(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            widget.profile.label.isEmpty
                                ? '备用配置 ${widget.profile.id}'
                                : widget.profile.label,
                            style: context.textTheme.titleSmall?.toSoftBold,
                          ),
                        ),
                        TextButton.icon(
                          onPressed: _isTesting
                              ? null
                              : () {
                                  if (orderedTargets.isEmpty) {
                                    globalState.showNotifier('没有识别到可检测的备用节点');
                                    return;
                                  }
                                  unawaited(
                                    _testTargets(
                                      orderedTargets.take(12).toList(),
                                    ),
                                  );
                                },
                          icon: _isTesting
                              ? const SizedBox(
                                  width: 14,
                                  height: 14,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(Icons.wifi_tethering, size: 16),
                          label: Text(_isTesting ? '检测中' : '检测备用'),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                    child: Text(
                      '检测会短暂加载备用配置，完成后自动恢复当前配置。',
                      style: context.textTheme.bodySmall?.copyWith(
                        color: context.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  if (visibleTargets.isEmpty)
                    const Padding(
                      padding: EdgeInsets.all(16),
                      child: Text('没有可用备用节点，Timeout 节点已隐藏'),
                    )
                  else
                    ...visibleTargets.take(6).map((target) {
                      final delay = _failoverRawDelay(
                        ref,
                        profileId: widget.profile.id,
                        proxyName: target.proxyName,
                        testUrl: defaultTestUrl,
                      );
                      final isSameCountry =
                          currentCountry != null &&
                          (target.countryCode?.toUpperCase() == currentCountry);
                      final isSelected =
                          currentTarget?.failoverTargets.any(
                            (item) =>
                                item.profileId == target.profileId &&
                                item.groupName == target.groupName &&
                                item.proxyName == target.proxyName,
                          ) ??
                          false;
                      return _TargetCandidateTile(
                        title:
                            '${_countryCodeToEmoji(target.countryCode ?? '')} ${target.proxyName}',
                        subtitle:
                            '${target.groupName} · ${isSameCountry ? '同国家自动容灾可用' : '不同国家（仅支持手动切换）'}',
                        delay: delay,
                        grade: _gradeFromDelay(delay),
                        isSelected: isSelected,
                        allowReselect: true,
                        actionText: isSelected ? '移除备用' : '设为备用',
                        onSwitch: currentTarget == null
                            ? () {
                                globalState.showNotifier('请先设置主线路，再添加故障转移备用');
                              }
                            : () {
                                final nextTargets = isSelected
                                    ? currentTarget.failoverTargets
                                          .where(
                                            (item) =>
                                                !(item.profileId ==
                                                        target.profileId &&
                                                    item.groupName ==
                                                        target.groupName &&
                                                    item.proxyName ==
                                                        target.proxyName),
                                          )
                                          .toList()
                                    : [
                                        ...currentTarget.failoverTargets,
                                        target,
                                      ];
                                ref
                                    .read(beginnerHomeControllerProvider)
                                    .saveTarget(
                                      widget.mode,
                                      currentTarget.copyWith(
                                        failoverTargets: nextTargets,
                                      ),
                                    );
                                globalState.showNotifier(
                                  isSelected ? '已从备用线路移除' : '已加入备用线路',
                                );
                              },
                      );
                    }),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

BeginnerProxyTarget _targetForFailoverCandidate(
  SmartProxyCandidate candidate, {
  required int fallbackProfileId,
}) {
  return BeginnerProxyTarget(
    groupName: candidate.groupName,
    proxyName: candidate.proxyName,
    type: BeginnerProxyTargetType.manual,
    countryCode: candidate.countryCode,
    profileId: fallbackProfileId,
  );
}

final beginnerTargetProvider =
    Provider.family<BeginnerProxyTarget?, BeginnerHomeMode>((ref, mode) {
      final profileId = ref.watch(currentProfileIdProvider)?.toString();
      if (profileId == null) return null;
      final preset = ref.watch(
        beginnerHomeProvider.select((state) => state.profiles[profileId]),
      );
      if (preset == null) return null;
      return mode.targetOf(preset);
    });

final beginnerActiveModeProvider = Provider<BeginnerHomeMode?>((ref) {
  if (!ref.watch(isStartProvider) ||
      ref.watch(coreStatusProvider) != CoreStatus.connected) {
    return null;
  }
  final mode = ref.watch(
    patchClashConfigProvider.select((state) => state.mode),
  );
  if (mode != Mode.rule) return null;
  final tun = ref.watch(realTunEnableProvider);
  final systemProxy = ref.watch(
    networkSettingProvider.select((state) => state.systemProxy),
  );
  if (tun) return BeginnerHomeMode.deep;
  if (systemProxy) return BeginnerHomeMode.daily;
  return null;
});

/// 新手引导三步进度（纯派生，不新增可变状态）：
/// step1 有订阅、step2 任一模式已选节点、step3 已开任一模式代理。
class OnboardingProgress {
  final bool step1;
  final bool step2;
  final bool step3;

  const OnboardingProgress({
    required this.step1,
    required this.step2,
    required this.step3,
  });

  bool get allDone => step1 && step2 && step3;
}

final onboardingProgressProvider = Provider<OnboardingProgress>((ref) {
  final step1 = ref.watch(profilesProvider).isNotEmpty;
  final step2 =
      ref.watch(beginnerTargetProvider(BeginnerHomeMode.daily)) != null ||
      ref.watch(beginnerTargetProvider(BeginnerHomeMode.deep)) != null;
  final step3 = ref.watch(beginnerActiveModeProvider) != null;
  return OnboardingProgress(step1: step1, step2: step2, step3: step3);
});

final beginnerActiveDelayTextProvider = Provider<String>((ref) {
  final mode = ref.watch(beginnerActiveModeProvider);
  if (mode == null) return '未测试';
  final target = ref.watch(beginnerTargetProvider(mode));
  if (target == null) return '未测试';
  final group = ref.watch(
    groupsProvider.select((groups) => groups.getGroup(target.groupName)),
  );
  final delay = ref.watch(
    delayProvider(proxyName: target.proxyName, testUrl: group?.testUrl),
  );
  return _delayText(delay);
});

final beginnerSmartRecommendationProvider =
    FutureProvider.family<SmartProxyRecommendation?, BeginnerHomeMode>((
      ref,
      mode,
    ) async {
      final profileId = ref.watch(currentProfileIdProvider)?.toString();
      final target = ref.watch(beginnerTargetProvider(mode));
      if (profileId == null || target == null) return null;
      final currentCandidate = candidateFromTarget(
        profileId: profileId,
        target: target,
      );
      if (currentCandidate == null) return null;
      final candidates = ref.watch(
        smartProxyCandidatesProvider(currentCandidate.countryCode),
      );
      final samples = ref.watch(smartProxyProbeStoreProvider);
      final policy = mode == BeginnerHomeMode.daily
          ? SmartProxyPolicy.daily
          : SmartProxyPolicy.deep;
      final request = SmartProxyRecommendationRequest(
        policy: policy,
        currentCandidate: currentCandidate,
        candidates: candidates,
        sessionSamples: samples,
        now: DateTime.now(),
      );
      return ref
          .read(smartProxyProbeRepositoryProvider)
          .recommend(request, ref.read(smartProxyScorerProvider));
    });

String _delayText(int? delay) {
  if (delay == null) return '未测试';
  if (delay == 0) return '测试中';
  if (delay < 0) return '超时';
  if (delay <= 150) return '很快 · $delay ms';
  if (delay <= 500) return '可用 · $delay ms';
  return '较慢 · $delay ms';
}

String _compactDelayText(int? delay) {
  if (delay == null) return '未测';
  if (delay == 0) return '测速中';
  if (delay < 0) return '超时';
  return '${delay}ms';
}

Color _delayColor(BuildContext context, int? delay) {
  if (delay == null || delay == 0) {
    return context.colorScheme.onSurfaceVariant;
  }
  if (delay < 0) return context.colorScheme.error;
  return utils.getDelayColor(delay) ?? context.colorScheme.onSurfaceVariant;
}

Color _delayBandColor(BuildContext context, SmartProxyDelayBand band) {
  return switch (band) {
    SmartProxyDelayBand.fast => Colors.green,
    SmartProxyDelayBand.normal => Colors.amber,
    SmartProxyDelayBand.slow => Colors.orange,
    SmartProxyDelayBand.hidden => context.colorScheme.error,
    SmartProxyDelayBand.unknown => context.colorScheme.onSurfaceVariant,
  };
}

SmartProxyGrade _gradeFromDelay(int? delay) {
  return switch (delayBandForMs(delay)) {
    SmartProxyDelayBand.fast => SmartProxyGrade.a,
    SmartProxyDelayBand.normal => SmartProxyGrade.b,
    SmartProxyDelayBand.slow ||
    SmartProxyDelayBand.unknown => SmartProxyGrade.c,
    SmartProxyDelayBand.hidden => SmartProxyGrade.hidden,
  };
}

bool _isBeginnerDelayVisible(int? delay) {
  if (delay == null || delay == 0) return true;
  return delay > 0 && delay <= 500;
}

int? _failoverRawDelay(
  WidgetRef ref, {
  required int profileId,
  required String proxyName,
  required String testUrl,
}) {
  final key = _failoverDelayKey(
    profileId: profileId,
    testUrl: testUrl,
    proxyName: proxyName,
  );
  final failoverDelay = ref.watch(
    _failoverDelayStoreProvider.select((state) => state[key]),
  );
  if (failoverDelay != null) return failoverDelay;
  return ref.watch(
    delayDataSourceProvider.select((state) => state[testUrl]?[proxyName]),
  );
}

int? _manualTargetDelay(
  WidgetRef ref, {
  required int selectedProfileId,
  required int? currentProfileId,
  required Group group,
  required String proxyName,
  required String defaultTestUrl,
}) {
  if (selectedProfileId == currentProfileId) {
    return ref.watch(
      delayProvider(proxyName: proxyName, testUrl: group.testUrl),
    );
  }
  return _failoverRawDelay(
    ref,
    profileId: selectedProfileId,
    proxyName: proxyName,
    testUrl: defaultTestUrl,
  );
}

List<_ManualGroupSection> _manualSectionsForGroups(
  WidgetRef ref, {
  required List<Group> groups,
  required int selectedProfileId,
  required int? currentProfileId,
  required String defaultTestUrl,
}) {
  final sections = <_ManualGroupSection>[];
  for (final group in groups) {
    final items = <_ManualProxyItem>[];
    for (final proxy in group.all) {
      if (!_isBeginnerProxyVisible(proxy)) continue;
      final delay = _manualTargetDelay(
        ref,
        selectedProfileId: selectedProfileId,
        currentProfileId: currentProfileId,
        group: group,
        proxyName: proxy.name,
        defaultTestUrl: defaultTestUrl,
      );
      if (!_isBeginnerDelayVisible(delay)) continue;
      items.add(_ManualProxyItem(proxy: proxy, delay: delay));
    }
    if (items.isNotEmpty) {
      sections.add(_ManualGroupSection(group: group, proxies: items));
    }
  }
  return sections;
}

List<BeginnerProxyTarget> _manualTargetsForGroups({
  required int profileId,
  required List<Group> groups,
}) {
  final targets = <BeginnerProxyTarget>[];
  for (final group in groups) {
    for (final proxy in group.all) {
      if (!_isBeginnerProxyVisible(proxy)) continue;
      targets.add(
        BeginnerProxyTarget(
          groupName: group.name,
          proxyName: proxy.name,
          profileId: profileId,
        ),
      );
    }
  }
  return targets;
}

class _ManualGroupSection {
  final Group group;
  final List<_ManualProxyItem> proxies;

  const _ManualGroupSection({required this.group, required this.proxies});
}

class _ManualProxyItem {
  final Proxy proxy;
  final int? delay;

  const _ManualProxyItem({required this.proxy, required this.delay});
}

String _failoverDelayKey({
  required int profileId,
  required String testUrl,
  required String proxyName,
}) {
  return '$profileId\n$testUrl\n$proxyName';
}

List<Group> _manualGroupsForBeginnerPicker(List<Group> groups) {
  final primaryGroups = groups.where((group) {
    if (group.hidden == true || group.all.isEmpty) return false;
    if (group.type.isComputedSelected) return false;
    return !_isSubscriptionAutomationGroupName(group.name);
  }).toList();
  if (primaryGroups.isNotEmpty) return primaryGroups;
  return groups
      .where((group) => group.hidden != true && group.all.isNotEmpty)
      .toList();
}

List<Group> _beginnerGroupsFromConfigMap(Map<String, dynamic> configMap) {
  final proxies = configMap['proxies'];
  final proxyTypes = <String, String>{};
  if (proxies is List) {
    for (final item in proxies) {
      if (item is! Map) continue;
      final name = item['name']?.toString();
      final type = item['type']?.toString();
      if (name == null || type == null) continue;
      proxyTypes[name] = type;
    }
  }

  final rawGroups = configMap['proxy-groups'];
  if (rawGroups is! List) return const [];
  final groupTypes = <String, GroupType>{};
  for (final item in rawGroups) {
    if (item is! Map) continue;
    final name = item['name']?.toString();
    if (name == null) continue;
    groupTypes[name] = _parseGroupType(item['type']?.toString());
  }

  final groups = <Group>[];
  for (final item in rawGroups) {
    if (item is! Map) continue;
    final name = item['name']?.toString();
    final rawProxies = item['proxies'];
    if (name == null || rawProxies is! List) continue;
    groups.add(
      Group(
        name: name,
        type: _parseGroupType(item['type']?.toString()),
        now: item['now']?.toString(),
        hidden: item['hidden'] == true,
        testUrl: item['url']?.toString(),
        all: rawProxies.map((proxy) {
          final proxyName = proxy.toString();
          final proxyType =
              proxyTypes[proxyName] ?? groupTypes[proxyName]?.name ?? '';
          return Proxy(name: proxyName, type: proxyType);
        }).toList(),
      ),
    );
  }
  return groups;
}

GroupType _parseGroupType(String? value) {
  if (value == null) return GroupType.Selector;
  try {
    return GroupType.parse(value);
  } catch (_) {
    return GroupType.Selector;
  }
}

bool _isBeginnerProxyVisible(Proxy proxy) {
  if (_isSubscriptionAutomationGroupName(proxy.name)) return false;
  if (_isSubscriptionMetadataProxyName(proxy.name)) return false;
  return !_isProxyTypeGroup(proxy.type);
}

bool _isProxyTypeGroup(String type) {
  final value = type.toLowerCase();
  return value == GroupType.URLTest.name.toLowerCase() ||
      value == GroupType.Fallback.name.toLowerCase() ||
      value == GroupType.LoadBalance.name.toLowerCase() ||
      value == GroupType.Relay.name.toLowerCase();
}

bool _isSubscriptionAutomationGroupName(String name) {
  final value = name.trim().toLowerCase();
  return value == '自动选择' ||
      value == '故障转移' ||
      value == 'auto' ||
      value == 'urltest' ||
      value == 'fallback' ||
      value.contains('auto select') ||
      value.contains('url-test');
}

bool _isSubscriptionMetadataProxyName(String name) {
  final value = name.trim().toLowerCase();
  if (value.isEmpty) return true;
  const markers = [
    '剩余流量',
    '流量剩余',
    '距离下次',
    '重置',
    '套餐到期',
    '到期',
    '邮箱',
    '官网',
    'traffic reset',
    'expire date',
    'gb |',
    '流量',
    '订阅',
    '不要泄露',
    '感谢您选择',
  ];
  return markers.any((marker) => value.contains(marker));
}

String _smartProxyText({
  required AsyncValue<SmartProxyRecommendation?> recommendation,
  required BeginnerProxyTarget? target,
}) {
  if (target == null) return '选择节点后可获得稳定性建议';
  if (recommendation.isLoading) return '读取稳定性记录…';
  if (recommendation.hasError) return '稳定性记录暂不可用';
  final value = recommendation.value;
  if (value == null) return '未识别国家，暂不参与智能择优';
  final score = value.recommended ?? value.current;
  if (score == null) return value.reason;
  final nodeText = score.candidate.proxyName == target.proxyName
      ? '当前节点'
      : score.candidate.proxyName;
  return '${gradeSmartProxyScore(score).label} · $nodeText · ${value.reason}';
}

Color _smartProxyColor(
  BuildContext context,
  SmartProxyRecommendation? recommendation,
) {
  final level =
      recommendation?.recommended?.level ?? recommendation?.current?.level;
  return switch (level) {
    SmartProxyStabilityLevel.down ||
    SmartProxyStabilityLevel.risky => context.colorScheme.error,
    SmartProxyStabilityLevel.excellent ||
    SmartProxyStabilityLevel.stable => context.colorScheme.primary,
    _ => context.colorScheme.onSurfaceVariant,
  };
}

SmartProxyScore? _scoreForCandidate(
  SmartProxyRecommendation? recommendation,
  SmartProxyCandidate candidate,
) {
  final scores = [
    recommendation?.current,
    recommendation?.recommended,
  ].whereType<SmartProxyScore>();
  for (final score in scores) {
    if (score.candidate.id == candidate.id) return score;
  }
  return null;
}

String _smartProxyScoreText(SmartProxyScore? score) {
  if (score == null) return '未测试';
  final delay = score.medianDelay == null ? '暂无延迟' : '${score.medianDelay}ms';
  // 去掉工程术语“N分”，只给小白看得懂的“等级 · 延迟”。
  return '${gradeSmartProxyScore(score).label} · $delay';
}

String _smartProxyDecisionText(SmartProxyDecisionType decision) {
  return switch (decision) {
    SmartProxyDecisionType.noCandidate => '暂无候选',
    SmartProxyDecisionType.keepCurrent => '保持当前节点',
    SmartProxyDecisionType.recommendSwitch => '建议换个更稳的',
    SmartProxyDecisionType.fastFailover => '节点不稳，正在换线',
    SmartProxyDecisionType.cooldown => '刚换过，先观察一会',
    SmartProxyDecisionType.manualOverride => '用你手动选的',
  };
}

String _countryCodeToEmoji(String countryCode) {
  final code = countryCode.trim().toUpperCase();
  if (code.length != 2) return countryCode;
  if (system.isWindows) {
    // Windows Segoe UI Emoji lacks Regional Indicator flag glyphs; render crisp bracketed ISO code.
    return '[$code]';
  }
  final firstLetter = code.codeUnitAt(0) - 0x41 + 0x1F1E6;
  final secondLetter = code.codeUnitAt(1) - 0x41 + 0x1F1E6;
  return String.fromCharCode(firstLetter) + String.fromCharCode(secondLetter);
}

// 国家识别统一改用 smart_proxy 的 inferSmartProxyCountryCode（覆盖更多国家+token化），
// 原 _inferCountryCode 已删除，避免两套口径不一致。

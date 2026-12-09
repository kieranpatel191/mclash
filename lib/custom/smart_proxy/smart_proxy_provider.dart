import 'dart:async';
import 'dart:io' show Platform;

import 'package:drift/drift.dart';
import 'package:fl_clash/common/network_connectivity_guard.dart';
import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/custom/ai_shield/ai_shield_provider.dart';
import 'package:fl_clash/database/database.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'smart_proxy_models.dart';
import 'smart_proxy_scoring.dart';

const _maxSamples = 240;
const _retention = Duration(days: 14);
const _maxProbeCandidates = 3;

final smartProxyScorerProvider = Provider((ref) => const SmartProxyScorer());

final smartProxyProbeControllerProvider = Provider(
  (ref) => SmartProxyProbeController(ref),
);

final smartProxyProbeRepositoryProvider = Provider(
  (ref) => SmartProxyProbeRepository(database.smartProxyProbeRecordsDao),
);

final smartProxyProbeStoreProvider =
    NotifierProvider<SmartProxyProbeStore, List<SmartProxyProbeSample>>(
      SmartProxyProbeStore.new,
    );

class SmartProxyProbeStore extends Notifier<List<SmartProxyProbeSample>> {
  @override
  List<SmartProxyProbeSample> build() => const [];

  void add(SmartProxyProbeSample sample) {
    final next = [...state, sample];
    state = next.length > _maxSamples
        ? next.sublist(next.length - _maxSamples)
        : next;
    unawaited(ref.read(smartProxyProbeRepositoryProvider).put(sample));
  }

  void addAll(List<SmartProxyProbeSample> samples) {
    if (samples.isEmpty) return;
    final next = [...state, ...samples];
    state = next.length > _maxSamples
        ? next.sublist(next.length - _maxSamples)
        : next;
    unawaited(ref.read(smartProxyProbeRepositoryProvider).putAll(samples));
  }
}

class SmartProxyProbeRepository {
  static const _pruneInterval = Duration(minutes: 15);
  final SmartProxyProbeRecordsDao dao;
  final DateTime Function() clock;
  DateTime? _lastPrunedAt;

  SmartProxyProbeRepository(this.dao, {this.clock = DateTime.now});

  Future<void> _pruneIfNeeded() async {
    final now = clock();
    final last = _lastPrunedAt;
    if (last != null && now.difference(last).abs() < _pruneInterval) {
      return;
    }
    _lastPrunedAt = now;
    await dao.deleteBefore(now.subtract(_retention));
  }

  Future<int> put(SmartProxyProbeSample sample) async {
    final id = await dao.put(sample.toCompanion());
    await _pruneIfNeeded();
    return id;
  }

  Future<void> putAll(List<SmartProxyProbeSample> samples) async {
    if (samples.isEmpty) return;
    await dao.putAll([for (final sample in samples) sample.toCompanion()]);
    await _pruneIfNeeded();
  }

  Future<List<SmartProxyProbeSample>> queryWindow({
    required String profileId,
    required String countryCode,
    required DateTime since,
  }) async {
    final records = await dao.queryWindow(
      profileId: profileId,
      countryCode: countryCode,
      since: since,
    );
    return records.map((record) => record.toSample()).toList();
  }

  Future<SmartProxyRecommendation> recommend(
    SmartProxyRecommendationRequest request,
    SmartProxyScorer scorer,
  ) async {
    final historySamples = await queryWindow(
      profileId: request.currentCandidate.profileId,
      countryCode: request.currentCandidate.countryCode,
      since: request.now.subtract(request.historyWindow),
    );
    return scorer.recommend(
      candidates: request.candidates,
      samples: mergeSmartProxySamples([
        ...historySamples,
        ...request.sessionSamples,
      ]),
      now: request.now,
      policy: request.policy,
      currentCandidateId: request.currentCandidate.id,
      lastSwitchAt: request.lastSwitchAt,
      manualOverrideAt: request.manualOverrideAt,
    );
  }
}

final smartProxyCandidatesProvider =
    Provider.family<List<SmartProxyCandidate>, String?>((ref, countryCode) {
      final profileId = ref.watch(currentProfileIdProvider)?.toString();
      if (profileId == null) return const [];
      final groups = ref.watch(currentGroupsStateProvider).value;
      final customNames = ref.watch(
        beginnerHomeProvider.select(
          (s) => s.aiShield.customProxies.map((c) => c.name).toSet(),
        ),
      );
      return buildSmartProxyCandidates(
        profileId: profileId,
        groups: groups,
        countryCode: countryCode,
        excludedProxyNames: customNames,
      );
    });

final smartProxyProfileCandidatesProvider =
    FutureProvider.family<List<SmartProxyCandidate>, int>((
      ref,
      profileId,
    ) async {
      final profile = ref.watch(profileProvider(profileId));
      if (profile == null) return const [];
      final configMap = await coreController.getConfig(profileId);
      return buildSmartProxyCandidatesFromConfigMap(
        profileId: profileId.toString(),
        configMap: configMap,
        source: profile.label,
      );
    });

class SmartProxyProbeController {
  final Ref ref;
  final CoreController? _injectedCore;
  CoreController get _core => _injectedCore ?? coreController;
  final Map<String, DateTime> _lastProbeAt = {};
  DateTime? _lastSwitchAt;
  DateTime? _lastManualAt;
  DateTime? _lastNoticeAt;
  SmartProxyPolicy? _ownedPolicy;
  int? _ownedProfileId;
  BeginnerProxyTarget? _ownedTarget;
  int _generation = 0;
  bool _probing = false;
  bool _disposed = false;

  SmartProxyProbeController(this.ref, {CoreController? core})
    : _injectedCore = core {
    ref.listen(currentProfileIdProvider, (_, _) => release());
    ref.listen(selectedMapProvider, (_, _) => release());
    ref.listen(
      patchClashConfigProvider.select((s) => (s.mode, s.tun.enable)),
      (_, _) => release(),
    );
    ref.listen(
      networkSettingProvider.select((s) => s.systemProxy),
      (_, _) => release(),
    );
    ref.listen(isStartProvider, (_, _) => _generation++);
    ref.listen(beginnerHomeProvider, (_, _) => _generation++);
    ref.listen(currentPageLabelProvider, (_, page) {
      if (page == PageLabel.dashboard) release();
    });
    ref.onDispose(() => _disposed = true);
  }

  ({SmartProxyPolicy policy, int profileId, BeginnerProxyTarget target})?
  captureOwnership() {
    final policy = _ownedPolicy;
    final profileId = _ownedProfileId;
    final target = _ownedTarget;
    if (policy == null || profileId == null || target == null) return null;
    return (policy: policy, profileId: profileId, target: target);
  }

  void activate(SmartProxyPolicy policy, BeginnerProxyTarget target) {
    // Flush the derived selection before claiming changes made by this operation.
    ref.read(selectedMapProvider);
    _generation++;
    _ownedPolicy = policy;
    _ownedProfileId = ref.read(currentProfileIdProvider);
    _ownedTarget = target;
  }

  void release() {
    _generation++;
    _ownedPolicy = null;
    _ownedProfileId = null;
    _ownedTarget = null;
  }

  bool _isCurrent(int generation) =>
      !_disposed &&
      generation == _generation &&
      ref.read(isStartProvider) &&
      _activePolicy() != null;

  /// 用户刚手动选择/应用节点时调用：给智能护航一段宽限期，
  /// 避免刚选好就被自动切走（PRD §8 尊重手动选择）。
  void markManualSelect() {
    _generation++;
    _lastManualAt = DateTime.now();
  }

  Future<void> probeCurrentMode(
    SmartProxyProbeEventType eventType, {
    bool force = false,
  }) async {
    if (_probing || _disposed) return;
    _probing = true;
    try {
      await _probeCurrentMode(eventType, force: force);
    } finally {
      _probing = false;
    }
  }

  Future<void> _probeCurrentMode(
    SmartProxyProbeEventType eventType, {
    required bool force,
  }) async {
    if (!ref.read(isStartProvider)) return;
    if (!force &&
        !Platform.environment.containsKey('FLUTTER_TEST') &&
        NetworkConnectivityGuard.instance.isInNetworkBlindWindow) {
      return;
    }
    final generation = _generation;
    final plan = _buildPlan();
    if (plan == null) return;
    final now = DateTime.now();
    final key =
        '${plan.currentCandidate.profileId}:${plan.policy.name}:'
        '${eventType.name}:${plan.currentCandidate.countryCode}';
    if (!force && !_canProbe(key, eventType, now)) return;
    _lastProbeAt[key] = now;
    final groups = ref.read(groupsProvider);
    final samples = <SmartProxyProbeSample>[];
    for (final candidate in plan.candidates.take(_maxProbeCandidates)) {
      final group = groups.getGroup(candidate.groupName);
      final testUrl = ref.read(realTestUrlProvider(group?.testUrl));
      final delay = await _core.getDelay(testUrl, candidate.proxyName);
      if (!_isCurrent(generation)) return;
      ref.read(proxiesActionProvider.notifier).setDelay(delay);
      final sample = SmartProxyProbeSample.delay(
        candidate: candidate,
        eventType: eventType,
        delayMs: delay.value ?? -1,
        createdAt: DateTime.now(),
        testUrl: testUrl,
      );
      samples.add(sample);
    }
    if (samples.isNotEmpty) {
      ref.read(smartProxyProbeStoreProvider.notifier).addAll(samples);
    }
    await _maybeFastFailover(plan, samples, now, generation);
  }

  SmartProxyProbePlan? _buildPlan() {
    final profileId = ref.read(currentProfileIdProvider)?.toString();
    final mode = _activePolicy();
    if (profileId == null || mode == null) return null;
    final target = _ownedTarget;
    if (target == null) return null;
    final groups = ref.read(groupsProvider);
    final group = groups.getGroup(target.groupName);
    final currentName = group?.now?.isNotEmpty == true
        ? group!.now
        : ref.read(selectedMapProvider)[target.groupName];
    if (currentName == null || currentName.isEmpty) return null;
    final currentCountry =
        inferSmartProxyCountryCode(currentName) ?? target.countryCode;
    if (currentCountry == null ||
        (target.countryCode != null &&
            currentCountry.toUpperCase() !=
                target.countryCode!.toUpperCase())) {
      return null;
    }
    final currentCandidate = candidateFromTarget(
      profileId: profileId,
      target: target.copyWith(
        proxyName: currentName,
        countryCode: currentCountry,
      ),
    );
    if (currentCandidate == null) return null;
    final allCandidates = buildSmartProxyCandidates(
      profileId: profileId,
      groups: group == null ? const [] : [group],
      countryCode: currentCandidate.countryCode,
    );
    final candidates = selectSmartProxyProbeCandidates(
      currentCandidate: currentCandidate,
      candidates: allCandidates,
      maxCandidates: _maxProbeCandidates,
    );
    if (candidates.isEmpty) return null;
    return SmartProxyProbePlan(
      target: target,
      policy: mode,
      currentCandidate: currentCandidate,
      candidates: candidates,
    );
  }

  SmartProxyPolicy? _activePolicy() {
    if (_ownedPolicy == null ||
        _ownedProfileId != ref.read(currentProfileIdProvider)) {
      return null;
    }
    final mode = ref.read(patchClashConfigProvider).mode;
    if (mode != Mode.rule) return null;
    if (ref.read(patchClashConfigProvider).tun.enable) {
      return _ownedPolicy == SmartProxyPolicy.deep ? _ownedPolicy : null;
    }
    if (ref.read(networkSettingProvider).systemProxy) {
      return _ownedPolicy == SmartProxyPolicy.daily ? _ownedPolicy : null;
    }
    return null;
  }

  bool _canProbe(String key, SmartProxyProbeEventType eventType, DateTime now) {
    final last = _lastProbeAt[key];
    if (last == null) return true;
    final interval = switch (eventType) {
      SmartProxyProbeEventType.startupProbe => const Duration(minutes: 3),
      SmartProxyProbeEventType.connectivityChanged => const Duration(
        minutes: 2,
      ),
      SmartProxyProbeEventType.backgroundProbe => const Duration(minutes: 20),
      _ => Duration.zero,
    };
    return now.difference(last) >= interval;
  }

  Future<void> _maybeFastFailover(
    SmartProxyProbePlan plan,
    List<SmartProxyProbeSample> samples,
    DateTime now,
    int generation,
  ) async {
    // 冷却：两次切换/提醒之间至少间隔 smartProxyCooldown，避免来回横跳。
    if (_lastSwitchAt != null &&
        now.difference(_lastSwitchAt!) < smartProxyCooldown) {
      return;
    }
    // 尊重手动选择：用户刚选/应用节点后的宽限期内不自动切（PRD §8）。
    if (_lastManualAt != null &&
        now.difference(_lastManualAt!) < smartProxyCooldown) {
      return;
    }
    final mergedSamples = mergeSmartProxySamples([
      ...ref.read(smartProxyProbeStoreProvider),
      ...samples,
    ]);
    final recommendation = await ref
        .read(smartProxyProbeRepositoryProvider)
        .recommend(
          SmartProxyRecommendationRequest(
            policy: plan.policy,
            currentCandidate: plan.currentCandidate,
            candidates: plan.candidates,
            sessionSamples: [
              ...ref.read(smartProxyProbeStoreProvider),
              ...samples,
            ],
            now: now,
            lastSwitchAt: _lastSwitchAt,
          ),
          ref.read(smartProxyScorerProvider),
        );
    if (!_isCurrent(generation)) return;
    final next = recommendation.recommended?.candidate;

    // 节点类型决定行为：
    // manual      = 用户锁定单节点  → 只提醒、不自动切（副驾）。
    // autoCountry / failover = 智能护航 → 严格锁“同一个国家”自动切换。
    final isSmart =
        plan.target.type == BeginnerProxyTargetType.autoCountry ||
        plan.target.type == BeginnerProxyTargetType.failover;

    if (!isSmart) {
      if (recommendation.decision != SmartProxyDecisionType.fastFailover) {
        return;
      }
      if (next == null || next.id == plan.currentCandidate.id) return;
      _notify(
        '当前节点「${plan.currentCandidate.proxyName}」似乎不稳定，'
        '可在首页切换到「${next.proxyName}」',
      );
      return;
    }

    // 智能护航 1) 同国家有更稳的节点 → 直接切（plan.candidates 已按国家过滤）。
    if (recommendation.decision == SmartProxyDecisionType.fastFailover &&
        next != null &&
        next.id != plan.currentCandidate.id &&
        samples.any(
          (sample) =>
              sample.candidate.id == next.id &&
              sample.success &&
              (sample.delayMs ?? -1) > 0,
        )) {
      final alternatives = [next, ...plan.candidates];
      final tried = <String>{plan.currentCandidate.id};
      for (final candidate in alternatives) {
        if (!tried.add(candidate.id) ||
            !samples.any(
              (sample) =>
                  sample.candidate.id == candidate.id &&
                  sample.success &&
                  (sample.delayMs ?? -1) > 0,
            )) {
          continue;
        }
        if (!_isCurrent(generation)) return;
        if (await _switchTo(candidate, 'fastFailover', plan, generation)) {
          globalState.showNotifier('智能护航：已自动切到同国家更稳节点「${candidate.proxyName}」');
          return;
        }
      }
    }

    // 智能护航 2) 当前节点明显不稳、同厂商同国家已无更优 → 换“同国家”其他厂商。
    final scores = ref
        .read(smartProxyScorerProvider)
        .score(
          candidates: plan.candidates,
          samples: mergedSamples,
          now: now,
          currentCandidateId: plan.currentCandidate.id,
        );
    SmartProxyScore? currentScore;
    for (final score in scores) {
      if (score.candidate.id == plan.currentCandidate.id) {
        currentScore = score;
        break;
      }
    }
    final currentUnhealthy =
        currentScore != null && currentScore.consecutiveFailures >= 2;
    if (!currentUnhealthy) return;

    final switched = await _maybeSameCountryVendorFailover(plan, generation);
    if (switched == false) {
      // 智能护航 3) 同一个国家彻底没有可用线路：绝不跨国兜底（保住 IP 一致性），只提醒。
      _notify('智能护航：同一国家暂时没有可用线路，请检查网络或手动更换节点/国家');
    }
  }

  void _notify(String message) {
    final now = DateTime.now();
    if (_lastNoticeAt != null &&
        now.difference(_lastNoticeAt!) < smartProxyCooldown) {
      return;
    }
    _lastNoticeAt = now;
    globalState.showNotifier(message);
  }

  // 在当前订阅内切到指定（同国家）候选节点。
  Future<bool> _switchTo(
    SmartProxyCandidate next,
    String reason,
    SmartProxyProbePlan plan,
    int generation,
  ) async {
    if (!_isCurrent(generation)) return false;
    try {
      await ref
          .read(proxiesActionProvider.notifier)
          .changeProxy(groupName: next.groupName, proxyName: next.proxyName);
      if (!_isCurrent(generation)) return false;
      await ref.read(proxiesActionProvider.notifier).updateGroups();
    } catch (_) {
      return false;
    }
    if (!_isCurrent(generation)) return false;
    if (ref.read(groupsProvider).getGroup(next.groupName)?.now !=
        next.proxyName) {
      return false;
    }
    ref
        .read(profilesActionProvider.notifier)
        .updateCurrentSelectedMap(next.groupName, next.proxyName);
    activate(plan.policy, plan.target);
    _lastSwitchAt = DateTime.now();
    // 若 AI 护航正启用链式家宽中转，同步更新前置中转组 Mclash-AI-Relay 首选跳板。
    final aiCfg = ref.read(beginnerHomeProvider).aiShield;
    if (ref.read(isStartProvider) &&
        aiCfg.customProxies.any((c) => c.relayViaDailyProxy)) {
      ref.read(setupActionProvider.notifier).applyProfileDebounce(silence: true);
    }
    ref
        .read(smartProxyProbeStoreProvider.notifier)
        .add(
          SmartProxyProbeSample(
            candidate: next,
            eventType: SmartProxyProbeEventType.switchEvent,
            delayMs: null,
            success: true,
            createdAt: _lastSwitchAt!,
            failureReason: reason,
          ),
        );
    return true;
  }

  // 切到“同一个国家”的其他厂商（订阅）。严格过滤同国家，绝不跨国。
  Future<bool?> _maybeSameCountryVendorFailover(
    SmartProxyProbePlan plan,
    int generation,
  ) async {
    final country = plan.currentCandidate.countryCode.toUpperCase();
    final ordered = orderFailoverTargets(
      targets: plan.target.failoverTargets,
      countryCode: country,
    );
    final sameCountry = ordered.where((target) {
      final code =
          target.countryCode?.toUpperCase() ??
          inferSmartProxyCountryCode('${target.groupName} ${target.proxyName}');
      return code == country;
    });
    final currentProfileId = ref.read(currentProfileIdProvider);
    var operation = generation;
    for (final target in sameCountry) {
      if (!_isCurrent(operation)) return null;
      final profileId = target.profileId;
      if (profileId == null || profileId == currentProfileId) continue;
      final profile = ref.read(profilesProvider).getProfile(profileId);
      if (profile == null) continue;
      final candidate = candidateFromTarget(
        profileId: profileId.toString(),
        target: target,
      );
      if (candidate == null) continue;
      final selectedMap = Map<String, String>.from(profile.selectedMap)
        ..[target.groupName] = target.proxyName;
      ref
          .read(profilesProvider.notifier)
          .put(profile.copyWith(selectedMap: selectedMap));
      // Carry over active AI Shield Fail-Closed state to the backup vendor profile
      // so cross-vendor failover never disarms :27890 or TUN AI domain rules.
      final backupTarget = target.copyWith(
        type: plan.target.type,
        failoverTargets: plan.target.failoverTargets,
      );
      var updatedBackupPreset = false;
      final nextKey = '$profileId';
      BeginnerProfilePreset? priorNextPreset;
      ProxyLane? carriedAiLane;
      if (currentProfileId != null) {
        final homeProps = ref.read(beginnerHomeProvider);
        priorNextPreset = homeProps.profiles[nextKey];
        var nextPreset = priorNextPreset ?? const BeginnerProfilePreset();
        nextPreset = plan.policy == SmartProxyPolicy.deep
            ? nextPreset.copyWith(deep: backupTarget)
            : nextPreset.copyWith(daily: backupTarget);
        final prevAiLane = homeProps.profiles['$currentProfileId']?.lanes
            .where((l) => l.scene == LaneScene.ai && l.enable)
            .firstOrNull;
        if (prevAiLane != null) {
          final hasAiAlready = nextPreset.lanes.any(
            (l) => l.scene == LaneScene.ai && l.enable,
          );
          if (!hasAiAlready) {
            carriedAiLane = prevAiLane.copyWith(target: prevAiLane.target);
            final mergedLanes = <ProxyLane>[
              for (final l in nextPreset.lanes)
                if (l.scene != LaneScene.ai) l,
              carriedAiLane,
            ];
            nextPreset = nextPreset.copyWith(lanes: mergedLanes);
          }
        }
        updatedBackupPreset = true;
        final nextProfiles = Map<String, BeginnerProfilePreset>.from(
          homeProps.profiles,
        )..[nextKey] = nextPreset;
        ref
            .read(beginnerHomeProvider.notifier)
            .update((s) => s.copyWith(profiles: nextProfiles));
      }
      ref.read(currentProfileIdProvider.notifier).value = profileId;
      activate(plan.policy, backupTarget);
      operation = _generation;
      var healthy = false;
      try {
        final applied = await ref
            .read(setupActionProvider.notifier)
            .applyProfileChecked(force: true, silence: true);
        if (!_isCurrent(operation)) return null;
        final group = ref.read(groupsProvider).getGroup(target.groupName);
        if (applied &&
            group != null &&
            group.all.any((proxy) => proxy.name == target.proxyName)) {
          final url = ref.read(realTestUrlProvider(group.testUrl));
          final delay = await _core.getDelay(url, target.proxyName);
          if (!_isCurrent(operation)) return null;
          if ((delay.value ?? -1) > 0) {
            await ref
                .read(proxiesActionProvider.notifier)
                .changeProxy(
                  groupName: target.groupName,
                  proxyName: target.proxyName,
                );
            if (!_isCurrent(operation)) return null;
            await ref.read(proxiesActionProvider.notifier).updateGroups();
            if (!_isCurrent(operation)) return null;
            healthy =
                ref.read(groupsProvider).getGroup(target.groupName)?.now ==
                target.proxyName;
          }
        }
      } catch (_) {
        if (!_isCurrent(operation)) return null;
      }
      if (!healthy) {
        // Roll back only while this operation still owns the active profile.
        // A user change takes precedence over recovery from an old probe.
        if (updatedBackupPreset) {
          final curHome = ref.read(beginnerHomeProvider);
          final nextProfiles = Map<String, BeginnerProfilePreset>.from(
            curHome.profiles,
          );
          if (priorNextPreset == null) {
            nextProfiles.remove(nextKey);
          } else {
            nextProfiles[nextKey] = priorNextPreset;
          }
          ref
              .read(beginnerHomeProvider.notifier)
              .update((s) => s.copyWith(profiles: nextProfiles));
        }
        ref.read(profilesProvider.notifier).put(profile);
        ref.read(currentProfileIdProvider.notifier).value = currentProfileId;
        activate(plan.policy, plan.target);
        operation = _generation;
        final restored = await ref
            .read(setupActionProvider.notifier)
            .applyProfileChecked(force: true, silence: true);
        if (!_isCurrent(operation) || !restored) return null;
        continue;
      }
      _lastSwitchAt = DateTime.now();
      // 若跨订阅容灾后携带的旧订阅 AI 节点在新订阅中不存在而落入 REJECT 熔断，自动触发新订阅 AI 节点交接。
      final aiIngressGroup = ref
          .read(groupsProvider)
          .getGroup('Mclash-AI-Ingress');
      if (carriedAiLane != null &&
          aiIngressGroup != null &&
          aiIngressGroup.now == 'REJECT') {
        unawaited(
          ref
              .read(aiShieldControllerProvider)
              .resolveHandoverForProfile(
                profileId,
                prevLane: carriedAiLane,
                silentIfValid: true,
              ),
        );
      }
      ref
          .read(smartProxyProbeStoreProvider.notifier)
          .add(
            SmartProxyProbeSample(
              candidate: candidate,
              eventType: SmartProxyProbeEventType.switchEvent,
              delayMs: null,
              success: true,
              createdAt: _lastSwitchAt!,
              failureReason: 'sameCountryVendorFailover',
            ),
          );
      globalState.showNotifier('智能护航：主厂商异常，已切到同国家厂商「${target.proxyName}」');
      return true;
    }
    return _isCurrent(operation) ? false : null;
  }
}

SmartProxyCandidate? candidateFromTarget({
  required String profileId,
  required BeginnerProxyTarget target,
}) {
  final code =
      target.countryCode?.toUpperCase() ??
      inferSmartProxyCountryCode('${target.groupName} ${target.proxyName}');
  if (code == null) return null;
  return SmartProxyCandidate(
    profileId: (target.profileId ?? int.tryParse(profileId) ?? profileId)
        .toString(),
    groupName: target.groupName,
    proxyName: target.proxyName,
    countryCode: code,
  );
}

BeginnerProxyTarget targetFromCandidate(
  SmartProxyCandidate candidate, {
  BeginnerProxyTargetType type = BeginnerProxyTargetType.manual,
  List<BeginnerProxyTarget> failoverTargets = const [],
}) {
  return BeginnerProxyTarget(
    groupName: candidate.groupName,
    proxyName: candidate.proxyName,
    type: type,
    countryCode: candidate.countryCode,
    profileId: int.tryParse(candidate.profileId),
    failoverTargets: failoverTargets,
  );
}

List<BeginnerProxyTarget> orderFailoverTargets({
  required Iterable<BeginnerProxyTarget> targets,
  required String countryCode,
}) {
  final normalizedCountry = countryCode.toUpperCase();
  final items = targets.where((target) => target.profileId != null).toList();
  final sameCountry = items.where((target) {
    final code =
        target.countryCode?.toUpperCase() ??
        inferSmartProxyCountryCode('${target.groupName} ${target.proxyName}');
    return code == normalizedCountry;
  });
  final otherCountries = items.where((target) {
    final code =
        target.countryCode?.toUpperCase() ??
        inferSmartProxyCountryCode('${target.groupName} ${target.proxyName}');
    return code != normalizedCountry;
  });
  return [...sameCountry, ...otherCountries];
}

const Set<String> _kNonCandidateProxyNames = {
  'DIRECT',
  'REJECT',
  'REJECT-DROP',
  'COMPATIBLE',
  'PASS',
  'GLOBAL',
};

const Set<String> _kGroupProxyTypes = {
  'Selector',
  'URLTest',
  'Fallback',
  'Relay',
  'LoadBalance',
  'select',
  'url-test',
  'fallback',
  'relay',
  'load-balance',
};

bool _isSubscriptionMetadataNode(String name) {
  final lower = name.toLowerCase();
  return name.contains('剩余流量') ||
      name.contains('套餐到期') ||
      name.contains('距离下次重置') ||
      name.contains('流量重置') ||
      name.contains('官网') ||
      name.contains('网址') ||
      lower.contains('expire:') ||
      lower.contains('expire date') ||
      lower.contains('traffic:') ||
      lower.contains('traffic reset') ||
      lower.contains('days left') ||
      RegExp(
        r'\b\d+(?:\.\d+)?\s*[tgmk]i?b\s*\|\s*\d+(?:\.\d+)?\s*[tgmk]i?b\b',
      ).hasMatch(lower);
}

String? _inferCandidateCountry({
  required String groupName,
  required String proxyName,
}) {
  final fromProxy = inferSmartProxyCountryCode(proxyName);
  if (fromProxy != null) return fromProxy;
  final groupCountries = _allMatchedSmartProxyCountries(groupName);
  if (groupCountries.length == 1) {
    return groupCountries.first;
  }
  return null;
}

bool _isSyntheticInternalGroupName(String name) {
  final n = name.trim();
  return n == 'GLOBAL' ||
      n.startsWith('Mclash-AI-') ||
      n.startsWith('Mclash-Streaming');
}

List<SmartProxyCandidate> buildSmartProxyCandidates({
  required String profileId,
  required List<Group> groups,
  String? countryCode,
  Set<String> excludedProxyNames = const {},
}) {
  final groupNames = groups.map((g) => g.name).toSet();
  final candidates = <SmartProxyCandidate>[];
  for (final group in groups) {
    if (_isSyntheticInternalGroupName(group.name)) continue;
    for (final proxy in group.all) {
      final trimmed = proxy.name.trim();
      if (trimmed.isEmpty ||
          excludedProxyNames.contains(trimmed) ||
          _kNonCandidateProxyNames.contains(trimmed.toUpperCase()) ||
          groupNames.contains(trimmed) ||
          _kGroupProxyTypes.contains(proxy.type) ||
          _isSubscriptionMetadataNode(trimmed)) {
        continue;
      }
      final code = _inferCandidateCountry(
        groupName: group.name,
        proxyName: trimmed,
      );
      if (code == null) continue;
      if (countryCode != null && code != countryCode.toUpperCase()) {
        continue;
      }
      candidates.add(
        SmartProxyCandidate(
          profileId: profileId,
          groupName: group.name,
          proxyName: proxy.name,
          countryCode: code,
        ),
      );
    }
  }
  return candidates;
}

List<SmartProxyCandidate> buildSmartProxyCandidatesFromConfigMap({
  required String profileId,
  required Map<String, dynamic> configMap,
  String? source,
  String? countryCode,
}) {
  final groups = configMap['proxy-groups'];
  final groupNames = <String>{
    if (groups is List)
      for (final item in groups)
        if (item is Map && item['name'] != null) item['name'].toString(),
  };
  final candidates = <SmartProxyCandidate>[];
  String? fallbackSelectorGroup;
  if (groups is List) {
    for (final item in groups) {
      if (item is! Map) continue;
      final groupName = item['name']?.toString();
      if (groupName == null || _isSyntheticInternalGroupName(groupName)) {
        continue;
      }
      fallbackSelectorGroup ??= groupName;
      final proxies = item['proxies'];
      if (proxies is! List) continue;
      for (final proxy in proxies) {
        final proxyName = proxy.toString().trim();
        if (proxyName.isEmpty ||
            _kNonCandidateProxyNames.contains(proxyName.toUpperCase()) ||
            groupNames.contains(proxyName) ||
            _isSubscriptionMetadataNode(proxyName)) {
          continue;
        }
        final code = _inferCandidateCountry(
          groupName: groupName,
          proxyName: proxyName,
        );
        if (code == null) continue;
        if (countryCode != null && code != countryCode.toUpperCase()) continue;
        candidates.add(
          SmartProxyCandidate(
            profileId: profileId,
            groupName: groupName,
            proxyName: proxy.toString(),
            countryCode: code,
            source: source,
          ),
        );
      }
    }
  }
  // 兜底：若 proxy-groups 使用 `use:` / `include-all` 未显式列出 `proxies` 数组，
  // 直接从顶层 `proxies` 列表提取真实叶子节点，避免误判订阅无可用节点。
  if (candidates.isEmpty && configMap['proxies'] is List) {
    final targetGroup = fallbackSelectorGroup ?? 'GLOBAL';
    for (final item in configMap['proxies'] as List) {
      if (item is! Map) continue;
      final proxyName = item['name']?.toString().trim() ?? '';
      if (proxyName.isEmpty ||
          _kNonCandidateProxyNames.contains(proxyName.toUpperCase()) ||
          groupNames.contains(proxyName) ||
          _isSubscriptionMetadataNode(proxyName)) {
        continue;
      }
      final code = _inferCandidateCountry(
        groupName: targetGroup,
        proxyName: proxyName,
      );
      if (code == null) continue;
      if (countryCode != null && code != countryCode.toUpperCase()) continue;
      candidates.add(
        SmartProxyCandidate(
          profileId: profileId,
          groupName: targetGroup,
          proxyName: proxyName,
          countryCode: code,
          source: source,
        ),
      );
    }
  }
  return candidates;
}

List<SmartProxyCandidate> selectSmartProxyProbeCandidates({
  required SmartProxyCandidate currentCandidate,
  required List<SmartProxyCandidate> candidates,
  int maxCandidates = _maxProbeCandidates,
}) {
  final deduped = <String, SmartProxyCandidate>{
    currentCandidate.id: currentCandidate,
  };
  for (final candidate in candidates) {
    if (candidate.countryCode != currentCandidate.countryCode) continue;
    deduped.putIfAbsent(candidate.id, () => candidate);
    if (deduped.length >= maxCandidates) break;
  }
  return deduped.values.toList();
}

const Map<String, List<String>> _kSmartProxyCountryAliases = {
  'HK': ['🇭🇰', 'HK', '香港', 'HONG KONG', 'HONGKONG'],
  'JP': ['🇯🇵', 'JP', '日本', 'JAPAN', 'TOKYO', 'OSAKA'],
  'SG': ['🇸🇬', 'SG', '新加坡', '狮城', 'SINGAPORE'],
  'US': ['🇺🇸', 'US', '美国', 'UNITED STATES', 'USA', 'LOS ANGELES', 'SAN JOSE', 'SEATTLE'],
  'TW': ['🇹🇼', 'TW', '台湾', '台灣', 'TAIWAN', 'TAIPEI'],
  'KR': ['🇰🇷', 'KR', '韩国', '韓國', 'KOREA', 'SEOUL'],
  'GB': ['🇬🇧', 'GB', 'UK', '英国', '英國', 'UNITED KINGDOM', 'LONDON'],
  'DE': ['🇩🇪', 'DE', '德国', '德國', 'GERMANY', 'FRANKFURT'],
  'FR': ['🇫🇷', 'FR', '法国', '法國', 'FRANCE', 'PARIS'],
  'CN': ['🇨🇳', 'CN', '中国', '中國', '大陆', '回国', 'CHINA', 'SHANGHAI', 'BEIJING', 'SHENZHEN'],
  'RU': ['🇷🇺', 'RU', '俄罗斯', '俄羅斯', 'RUSSIA', 'MOSCOW'],
  'CA': ['🇨🇦', 'CA', '加拿大', 'CANADA', 'TORONTO', 'VANCOUVER'],
  'AU': ['🇦🇺', 'AU', '澳大利亚', '澳洲', 'AUSTRALIA', 'SYDNEY'],
  'NL': ['🇳🇱', 'NL', '荷兰', '荷蘭', 'NETHERLANDS', 'AMSTERDAM'],
  'IN': ['🇮🇳', 'IN', '印度', 'INDIA', 'MUMBAI'],
  'TR': ['🇹🇷', 'TR', '土耳其', 'TURKEY', 'ISTANBUL'],
};

List<String> _allMatchedSmartProxyCountries(String value) {
  if (value.isEmpty) return const [];
  final upper = value.toUpperCase();
  final hits = <({String code, int pos})>[];
  final tokenRegex = RegExp(r'[A-Z]{2,}');
  final tokenMatches = tokenRegex.allMatches(upper).toList();

  for (final entry in _kSmartProxyCountryAliases.entries) {
    var bestPos = -1;
    for (final alias in entry.value) {
      final upperAlias = alias.toUpperCase();
      if (RegExp(r'^[A-Z]{2}$').hasMatch(upperAlias)) {
        for (final m in tokenMatches) {
          if (m.group(0) == upperAlias && m.start > bestPos) {
            bestPos = m.start;
          }
        }
      } else {
        final idx = upper.lastIndexOf(upperAlias);
        if (idx > bestPos) {
          bestPos = idx;
        }
      }
    }
    if (bestPos >= 0) {
      hits.add((code: entry.key, pos: bestPos));
    }
  }
  hits.sort((a, b) => a.pos.compareTo(b.pos));
  return [for (final h in hits) h.code];
}

String? inferSmartProxyCountryCode(String value) {
  final matches = _allMatchedSmartProxyCountries(value);
  if (matches.isEmpty) return null;
  // Take the last matched country token so relay labels like "[HK-Relay] -> 美国 01"
  // resolve to the actual egress country ('US') rather than the entry hop ('HK').
  return matches.last;
}

extension SmartProxyStabilityLevelText on SmartProxyStabilityLevel {
  String get label => switch (this) {
    SmartProxyStabilityLevel.untested => '未测试',
    SmartProxyStabilityLevel.excellent => '优秀',
    SmartProxyStabilityLevel.stable => '稳定',
    SmartProxyStabilityLevel.normal => '一般',
    SmartProxyStabilityLevel.risky => '风险',
    SmartProxyStabilityLevel.down => '不可用',
  };
}

List<SmartProxyProbeSample> mergeSmartProxySamples(
  List<SmartProxyProbeSample> samples,
) {
  final items = <String, SmartProxyProbeSample>{};
  for (final sample in samples) {
    items[_sampleKey(sample)] = sample;
  }
  return items.values.toList()
    ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
}

String _sampleKey(SmartProxyProbeSample sample) {
  return [
    sample.candidate.id,
    sample.eventType.name,
    sample.createdAt.microsecondsSinceEpoch,
    sample.delayMs?.toString() ?? '',
  ].join('|');
}

extension SmartProxyProbeSampleDb on SmartProxyProbeSample {
  SmartProxyProbeRecordsCompanion toCompanion() {
    return SmartProxyProbeRecordsCompanion.insert(
      profileId: candidate.profileId,
      groupName: candidate.groupName,
      proxyName: candidate.proxyName,
      countryCode: candidate.countryCode,
      providerName: Value(candidate.source),
      eventType: eventType.name,
      testUrl: Value(testUrl),
      delayMs: Value(delayMs),
      success: success,
      failureReason: Value(failureReason),
      createdAt: createdAt,
    );
  }
}

extension SmartProxyProbeRecordExt on SmartProxyProbeRecord {
  SmartProxyProbeSample toSample() {
    return SmartProxyProbeSample(
      candidate: SmartProxyCandidate(
        profileId: profileId,
        groupName: groupName,
        proxyName: this.proxyName,
        countryCode: countryCode,
        source: providerName,
      ),
      eventType: SmartProxyProbeEventType.values.firstWhere(
        (type) => type.name == eventType,
        orElse: () => SmartProxyProbeEventType.manualTest,
      ),
      delayMs: delayMs,
      success: success,
      createdAt: createdAt,
      failureReason: failureReason,
      testUrl: testUrl,
    );
  }
}

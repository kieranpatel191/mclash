import 'dart:async';

import 'package:drift/drift.dart';
import 'package:fl_clash/core/core.dart';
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
}

class SmartProxyProbeRepository {
  final SmartProxyProbeRecordsDao dao;
  final DateTime Function() clock;

  const SmartProxyProbeRepository(this.dao, {this.clock = DateTime.now});

  Future<int> put(SmartProxyProbeSample sample) async {
    final id = await dao.put(sample.toCompanion());
    await dao.deleteBefore(clock().subtract(_retention));
    return id;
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
      return buildSmartProxyCandidates(
        profileId: profileId,
        groups: groups,
        countryCode: countryCode,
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
      ref.read(smartProxyProbeStoreProvider.notifier).add(sample);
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
      ref.read(currentProfileIdProvider.notifier).value = profileId;
      final backupTarget = target.copyWith(
        type: plan.target.type,
        failoverTargets: plan.target.failoverTargets,
      );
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

List<SmartProxyCandidate> buildSmartProxyCandidates({
  required String profileId,
  required List<Group> groups,
  String? countryCode,
}) {
  final candidates = <SmartProxyCandidate>[];
  for (final group in groups) {
    for (final proxy in group.all) {
      final code = inferSmartProxyCountryCode('${group.name} ${proxy.name}');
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
  if (groups is! List) return const [];
  final candidates = <SmartProxyCandidate>[];
  for (final item in groups) {
    if (item is! Map) continue;
    final groupName = item['name']?.toString();
    final proxies = item['proxies'];
    if (groupName == null || proxies is! List) continue;
    for (final proxy in proxies) {
      final proxyName = proxy.toString();
      final code = inferSmartProxyCountryCode('$groupName $proxyName');
      if (code == null) continue;
      if (countryCode != null && code != countryCode.toUpperCase()) continue;
      candidates.add(
        SmartProxyCandidate(
          profileId: profileId,
          groupName: groupName,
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

String? inferSmartProxyCountryCode(String value) {
  final normalized = value.toUpperCase();
  final tokens = normalized
      .split(RegExp(r'[^A-Z0-9]+'))
      .where((token) => token.isNotEmpty)
      .toSet();
  const aliases = {
    'HK': ['HK', '香港', 'HONG KONG'],
    'JP': ['JP', '日本', 'JAPAN', 'TOKYO', 'OSAKA'],
    'SG': ['SG', '新加坡', 'SINGAPORE'],
    'US': ['US', '美国', 'UNITED STATES', 'USA', 'LOS ANGELES'],
    'TW': ['TW', '台湾', 'TAIWAN'],
    'KR': ['KR', '韩国', 'KOREA', 'SEOUL'],
    'GB': ['GB', 'UK', '英国', 'UNITED KINGDOM', 'LONDON'],
    'DE': ['DE', '德国', 'GERMANY'],
    'FR': ['FR', '法国', 'FRANCE'],
  };
  for (final entry in aliases.entries) {
    if (entry.value.any((alias) {
      final normalizedAlias = alias.toUpperCase();
      if (RegExp(r'^[A-Z]{2}$').hasMatch(normalizedAlias)) {
        return tokens.contains(normalizedAlias);
      }
      return normalized.contains(normalizedAlias);
    })) {
      return entry.key;
    }
  }
  return null;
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

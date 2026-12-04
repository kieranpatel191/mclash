import 'dart:async';
import 'dart:convert';

import 'package:fl_clash/core/controller.dart';
import 'package:fl_clash/core/interface.dart';
import 'package:fl_clash/custom/custom.dart';
import 'package:fl_clash/database/database.dart' show SmartProxyProbeRecordsDao;
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/providers/lane_routes.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:riverpod/riverpod.dart';

class _Core extends Mock implements CoreHandlerInterface {}

class _Dao extends Mock implements SmartProxyProbeRecordsDao {}

const _target = BeginnerProxyTarget(
  groupName: 'Auto',
  proxyName: 'US Saved',
  countryCode: 'US',
  type: BeginnerProxyTargetType.autoCountry,
);
const _backup = SmartProxyCandidate(
  profileId: '1',
  groupName: 'Auto',
  proxyName: 'US Backup',
  countryCode: 'US',
);

Group _group(String now, {bool backup = true}) => Group(
  name: 'Auto',
  type: GroupType.Selector,
  hidden: false,
  now: now,
  all: [
    Proxy(name: now, type: 'ss'),
    if (backup && now != 'US Backup')
      const Proxy(name: 'US Backup', type: 'ss'),
  ],
);

class _Profiles extends Profiles {
  @override
  List<Profile> build() => [
    for (final id in [1, 2, 3])
      Profile(
        id: id,
        label: 'Vendor $id',
        autoUpdateDuration: const Duration(days: 1),
        selectedMap: {'Auto': id == 1 ? 'US Live' : 'US Vendor $id'},
      ),
  ];

  @override
  void put(Profile profile) => state = [
    for (final old in state)
      if (old.id == profile.id) profile else old,
  ];
}

class _Repository extends SmartProxyProbeRepository {
  final requests = <SmartProxyRecommendationRequest>[];
  final written = <SmartProxyProbeSample>[];
  Completer<void>? pause;
  Completer<void>? entered;
  _Repository() : super(_Dao());

  @override
  Future<int> put(SmartProxyProbeSample sample) async {
    written.add(sample);
    return written.length;
  }

  @override
  Future<void> putAll(List<SmartProxyProbeSample> samples) async {
    written.addAll(samples);
  }

  @override
  Future<SmartProxyRecommendation> recommend(
    SmartProxyRecommendationRequest request,
    SmartProxyScorer scorer,
  ) async {
    requests.add(request);
    entered?.complete();
    if (pause != null) await pause!.future;
    return scorer.recommend(
      candidates: request.candidates,
      samples: mergeSmartProxySamples(request.sessionSamples),
      now: request.now,
      policy: request.policy,
      currentCandidateId: request.currentCandidate.id,
    );
  }
}

class _Setup extends SetupAction {
  final List<int?> applied = [];
  bool fail = false;
  bool directLane = false;
  Future<void> Function()? beforeApply;
  @override
  void build() {}
  @override
  Future<void> applyProfile({
    bool silence = false,
    bool force = false,
    VoidCallback? preloadInvoke,
  }) async {}
  @override
  Future<bool> applyProfileChecked({
    bool silence = false,
    bool force = false,
    VoidCallback? preloadInvoke,
  }) async {
    final id = ref.read(currentProfileIdProvider);
    applied.add(id);
    await beforeApply?.call();
    ref.read(groupsProvider.notifier).value = [
      _group(id == 1 ? 'US Live' : 'US Vendor $id', backup: id == 1),
      Group(
        name: 'Mclash-AI-Ingress',
        type: GroupType.Fallback,
        hidden: true,
        now: directLane
            ? 'DIRECT'
            : ref
                  .read(beginnerHomeProvider)
                  .profiles['$id']
                  ?.lanes
                  .firstOrNull
                  ?.target
                  ?.proxyName,
        all: const [],
      ),
    ];
    ref.read(activeLaneRoutesProvider.notifier).replace({
      LaneScene.ai: 'Mclash-AI-Ingress',
    });
    return !fail;
  }
}

class _Proxies extends ProxiesAction {
  final List<String> switched = [];
  bool fail = false;
  final rejected = <String>{};
  @override
  void build() {}
  @override
  Future<void> updateGroups() async {}
  @override
  Future<void> changeProxy({
    required String groupName,
    required String proxyName,
  }) async {
    switched.add(proxyName);
    if (fail || rejected.contains(proxyName)) {
      throw StateError('core rejected selection');
    }
    ref.read(groupsProvider.notifier).value = [_group(proxyName)];
  }
}

class _Harness {
  final core = _Core();
  final repository = _Repository();
  final setup = _Setup();
  final proxies = _Proxies();
  final List<String> probes = [];
  late final ProviderContainer container;
  Future<int> Function(String name) delay = (_) async => 80;

  _Harness({
    BeginnerProxyTarget target = _target,
    bool sameVendorBackup = true,
    bool allowSameCountryFailover = true,
  }) {
    when(() => core.asyncTestDelay(any(), any())).thenAnswer((
      invocation,
    ) async {
      final name = invocation.positionalArguments[1] as String;
      probes.add(name);
      return jsonEncode({
        'name': name,
        'url': invocation.positionalArguments[0],
        'value': await delay(name),
      });
    });
    final controller = CoreController.test(core);
    container = ProviderContainer(
      overrides: [
        isStartProvider.overrideWith((ref) => true),
        currentProfileIdProvider.overrideWithBuild((_, _) => 1),
        profilesProvider.overrideWith(_Profiles.new),
        groupsProvider.overrideWithBuild(
          (_, _) => [_group('US Live', backup: sameVendorBackup)],
        ),
        beginnerHomeProvider.overrideWithBuild(
          (_, _) => BeginnerHomeProps(
            aiShield: AiShieldConfig(
              allowSameCountryFailover: allowSameCountryFailover,
            ),
            profiles: {
              '1': BeginnerProfilePreset(
                daily: target,
                lanes: [
                  ProxyLane(scene: LaneScene.ai, enable: true, target: target),
                ],
              ),
            },
          ),
        ),
        smartProxyProbeRepositoryProvider.overrideWithValue(repository),
        setupActionProvider.overrideWith(() => setup),
        proxiesActionProvider.overrideWith(() => proxies),
        smartProxyProbeControllerProvider.overrideWith(
          (ref) => SmartProxyProbeController(ref, core: controller),
        ),
        beginnerHomeControllerProvider.overrideWith(
          (ref) => BeginnerHomeController(ref, core: controller),
        ),
        smartProxyCandidatesProvider('US').overrideWith((ref) => [_backup]),
      ],
    );
    container
        .read(networkSettingProvider.notifier)
        .update((s) => s.copyWith(systemProxy: true));
    addTearDown(container.dispose);
  }

  SmartProxyProbeController get smart =>
      container.read(smartProxyProbeControllerProvider);
  BeginnerHomeController get home =>
      container.read(beginnerHomeControllerProvider);
  Future<void> probe() => smart.probeCurrentMode(
    SmartProxyProbeEventType.backgroundProbe,
    force: true,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'advanced rule/system-proxy settings alone never grant smart ownership',
    () async {
      final h = _Harness();
      await h.probe();
      expect(h.probes, isEmpty);
      h.smart.activate(SmartProxyPolicy.daily, _target);
      await h.probe();
      expect(
        h.repository.requests.single.currentCandidate.proxyName,
        'US Live',
      );
      h.smart.release();
      final count = h.probes.length;
      await h.probe();
      expect(h.probes, hasLength(count));
    },
  );

  for (final action in [
    'disable',
    'profile',
    'node',
    'mode',
    'selection',
    'advanced',
  ]) {
    test('AI probe cannot mutate after user changes $action', () async {
      final h = _Harness();
      h.delay = (_) async => -1;
      await h.home.probeAiLane();
      final pending = Completer<int>();
      h.delay = (_) => pending.future;
      final oldProbe = h.home.probeAiLane();
      if (action == 'disable') {
        await h.home.disableLane(LaneScene.ai);
      } else if (action == 'profile') {
        h.container.read(currentProfileIdProvider.notifier).value = 2;
      } else if (action == 'node') {
        await h.home.setLaneNode(LaneScene.ai, _backup, notify: false);
      } else if (action == 'mode') {
        h.container
            .read(patchClashConfigProvider.notifier)
            .update((s) => s.copyWith(mode: Mode.global));
      } else if (action == 'selection') {
        h.container
            .read(profilesActionProvider.notifier)
            .updateCurrentSelectedMap('Auto', 'US Manual');
        h.container.read(selectedMapProvider);
      } else {
        h.container
            .read(currentPageLabelProvider.notifier)
            .toPage(PageLabel.dashboard);
      }
      pending.complete(-1);
      await oldProbe;
      expect(h.setup.applied, isEmpty);
      final saved = h.container
          .read(beginnerHomeProvider)
          .profiles['1']!
          .lanes
          .single;
      expect(saved.enable, action != 'disable');
      expect(
        saved.target!.proxyName,
        action == 'node' ? 'US Backup' : 'US Saved',
      );
    });
  }

  test(
    'overlapping AI probes are coalesced and backups must pass a probe',
    () async {
      final h = _Harness();
      final pending = Completer<int>();
      h.delay = (_) => pending.future;
      final first = h.home.probeAiLane();
      await h.home.probeAiLane();
      expect(h.probes, hasLength(1));
      pending.complete(-1);
      await first;
      h.delay = (_) async => -1;
      await h.home.probeAiLane();
      expect(h.probes, contains('US Backup'));
      expect(h.setup.applied, isEmpty);
      expect(h.home.laneOf(LaneScene.ai)!.target!.proxyName, 'US Saved');
    },
  );

  test('manual AI target is never automatically replaced', () async {
    final h = _Harness(
      target: _target.copyWith(type: BeginnerProxyTargetType.manual),
    );
    h.delay = (_) async => -1;
    await h.home.probeAiLane();
    await h.home.probeAiLane();
    expect(h.probes, everyElement('US Saved'));
    expect(h.setup.applied, isEmpty);
  });

  test(
    'default AI Shield single-node lock never auto-switches when allowSameCountryFailover is false',
    () async {
      final h = _Harness(allowSameCountryFailover: false);
      h.delay = (_) async => -1;
      await h.home.probeAiLane();
      await h.home.probeAiLane();
      expect(h.probes, everyElement('US Saved'));
      expect(h.setup.applied, isEmpty);
      expect(h.home.laneOf(LaneScene.ai)!.target!.proxyName, 'US Saved');
    },
  );

  test('failed AI apply preserves previous target', () async {
    final h = _Harness();
    h.delay = (name) async => name == 'US Backup' ? 80 : -1;
    h.setup.fail = true;
    await h.home.probeAiLane();
    await h.home.probeAiLane();
    expect(h.setup.applied, [1, 1]);
    expect(h.home.laneOf(LaneScene.ai)!.target!.proxyName, 'US Saved');
    expect(h.container.read(activeLaneRoutesProvider), isEmpty);
  });

  test(
    'AI success requires the actual lane exit, not a preserved DIRECT selection',
    () async {
      final h = _Harness();
      h.setup.directLane = true;
      h.delay = (name) async => name == 'US Backup' ? 80 : -1;
      await h.home.probeAiLane();
      await h.home.probeAiLane();
      expect(h.setup.applied, [1, 1]);
      expect(h.home.laneOf(LaneScene.ai)!.target!.proxyName, 'US Saved');
      h.setup.directLane = false;
      await h.home.probeAiLane();
      await h.home.probeAiLane();
      expect(h.home.laneOf(LaneScene.ai)!.target!.proxyName, 'US Backup');
    },
  );

  test(
    'failed first same-country switch tries the next healthy node',
    () async {
      final h = _Harness();
      h.container.read(groupsProvider.notifier).value = [
        _group('US Live').copyWith(
          all: const [
            Proxy(name: 'US Live', type: 'ss'),
            Proxy(name: 'US Backup', type: 'ss'),
            Proxy(name: 'US Second', type: 'ss'),
          ],
        ),
      ];
      h.smart.activate(SmartProxyPolicy.daily, _target);
      h.proxies.rejected.add('US Backup');
      h.delay = (name) async =>
          name == 'US Live' ? -1 : (name == 'US Backup' ? 20 : 100);
      await h.probe();
      await h.probe();
      expect(h.proxies.switched, ['US Backup', 'US Second']);
      expect(h.container.read(selectedMapProvider)['Auto'], 'US Second');
    },
  );

  test('late recommendation cannot switch a newly selected profile', () async {
    final h = _Harness();
    h.smart.activate(SmartProxyPolicy.daily, _target);
    h.delay = (name) async => name == 'US Live' ? -1 : 80;
    await h.probe();
    h.repository.pause = Completer<void>();
    h.repository.entered = Completer<void>();
    final pending = h.probe();
    await h.repository.entered!.future.timeout(
      const Duration(seconds: 2),
      onTimeout: () {
        throw StateError(
          'recommendation not reached: probes=${h.probes}, requests=${h.repository.requests.length}, switches=${h.proxies.switched}',
        );
      },
    );
    h.container.read(currentProfileIdProvider.notifier).value = 2;
    h.repository.pause!.complete();
    await pending;
    expect(h.proxies.switched, isEmpty);
    expect(h.container.read(currentProfileIdProvider), 2);
  });

  test('two failed nodes do not create a successful failover', () async {
    final h = _Harness();
    h.smart.activate(SmartProxyPolicy.daily, _target);
    h.delay = (_) async => -1;
    await h.probe();
    await h.probe();
    expect(h.proxies.switched, isEmpty);
    expect(h.container.read(selectedMapProvider)['Auto'], 'US Live');
  });

  test(
    'rejected core switch neither persists selection nor starts cooldown',
    () async {
      final h = _Harness();
      h.smart.activate(SmartProxyPolicy.daily, _target);
      h.delay = (name) async => name == 'US Live' ? -1 : 80;
      h.proxies.fail = true;
      await h.probe();
      await h.probe();
      expect(h.proxies.switched, ['US Backup']);
      expect(h.container.read(selectedMapProvider)['Auto'], 'US Live');
      expect(
        h.repository.written.where(
          (s) => s.eventType == SmartProxyProbeEventType.switchEvent,
        ),
        isEmpty,
      );
      h.proxies.fail = false;
      await h.probe();
      expect(h.proxies.switched, ['US Backup', 'US Backup']);
      expect(h.container.read(selectedMapProvider)['Auto'], 'US Backup');
      expect(
        h.repository.written.where(
          (s) => s.eventType == SmartProxyProbeEventType.switchEvent,
        ),
        hasLength(1),
      );
    },
  );

  test(
    'unhealthy explicit vendor backup rolls back without recording success',
    () async {
      final target = _target.copyWith(
        failoverTargets: [
          const BeginnerProxyTarget(
            profileId: 2,
            groupName: 'Auto',
            proxyName: 'US Vendor 2',
            countryCode: 'US',
          ),
        ],
      );
      final h = _Harness(target: target, sameVendorBackup: false);
      h.smart.activate(SmartProxyPolicy.daily, target);
      h.delay = (_) async => -1;
      await h.probe();
      await h.probe();
      expect(h.setup.applied, [2, 1]);
      expect(h.container.read(currentProfileIdProvider), 1);
      expect(h.proxies.switched, isEmpty);
      expect(
        h.repository.written.where(
          (s) => s.eventType == SmartProxyProbeEventType.switchEvent,
        ),
        isEmpty,
      );
    },
  );

  test(
    'user profile change during vendor apply defeats stale rollback',
    () async {
      final target = _target.copyWith(
        failoverTargets: [
          const BeginnerProxyTarget(
            profileId: 2,
            groupName: 'Auto',
            proxyName: 'US Vendor 2',
            countryCode: 'US',
          ),
        ],
      );
      final h = _Harness(target: target, sameVendorBackup: false);
      h.smart.activate(SmartProxyPolicy.daily, target);
      h.delay = (_) async => -1;
      await h.probe();
      h.setup.beforeApply = () async {
        h.container.read(currentProfileIdProvider.notifier).value = 3;
      };
      await h.probe();
      expect(h.setup.applied, [2]);
      expect(h.container.read(currentProfileIdProvider), 3);
      expect(h.proxies.switched, isEmpty);
    },
  );

  test(
    'healthy explicit backup commits once and never automatically returns to main',
    () async {
      final target = _target.copyWith(
        failoverTargets: [
          const BeginnerProxyTarget(
            profileId: 2,
            groupName: 'Auto',
            proxyName: 'US Vendor 2',
            countryCode: 'US',
          ),
          const BeginnerProxyTarget(
            profileId: 3,
            groupName: 'Auto',
            proxyName: 'JP Vendor 3',
            countryCode: 'JP',
          ),
        ],
      );
      final h = _Harness(target: target, sameVendorBackup: false);
      h.smart.activate(SmartProxyPolicy.daily, target);
      h.delay = (name) async => name == 'US Vendor 2' ? 60 : -1;
      await h.probe();
      await h.probe();
      expect(h.setup.applied, [2]);
      expect(h.container.read(currentProfileIdProvider), 2);
      expect(h.proxies.switched, ['US Vendor 2']);
      final switches = h.repository.written
          .where((s) => s.eventType == SmartProxyProbeEventType.switchEvent)
          .toList();
      expect(switches, hasLength(1));
      expect(switches.single.candidate.profileId, '2');
      h.probes.clear();
      await h.probe();
      expect(h.probes.first, 'US Vendor 2');
      expect(h.container.read(currentProfileIdProvider), 2);
      expect(h.setup.applied, [2]);
    },
  );

  test(
    'cross-profile failover delay check preserves smart ownership and AI lane automation',
    () async {
      final h = _Harness();
      h.smart.activate(SmartProxyPolicy.daily, _target);
      await h.home.testFailoverTargets(
        profileId: 2,
        targets: const [
          BeginnerProxyTarget(
            profileId: 2,
            groupName: 'Auto',
            proxyName: 'US Vendor 2',
            countryCode: 'US',
          ),
        ],
      );
      expect(h.container.read(currentProfileIdProvider), 1);
      expect(h.setup.applied, [2, 1]);
      expect(h.smart.captureOwnership()?.profileId, 1);

      h.probes.clear();
      h.delay = (name) async => name == 'US Backup' ? 45 : -1;
      await h.probe();
      expect(h.probes, contains('US Live'));

      await h.home.probeAiLane();
      await h.home.probeAiLane();
      expect(h.home.laneOf(LaneScene.ai)!.target!.proxyName, 'US Backup');
    },
  );

  test(
    'user profile switch during cross-profile failover check is not overwritten',
    () async {
      final h = _Harness();
      h.smart.activate(SmartProxyPolicy.daily, _target);
      h.setup.beforeApply = () async {
        h.container.read(currentProfileIdProvider.notifier).value = 3;
      };
      await h.home.testFailoverTargets(
        profileId: 2,
        targets: const [
          BeginnerProxyTarget(
            profileId: 2,
            groupName: 'Auto',
            proxyName: 'US Vendor 2',
            countryCode: 'US',
          ),
        ],
      );
      expect(h.container.read(currentProfileIdProvider), 3);
      expect(h.smart.captureOwnership(), isNull);
    },
  );
}

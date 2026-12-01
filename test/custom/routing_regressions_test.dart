import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/providers/lane_routes.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riverpod/riverpod.dart';
import 'package:yaml/yaml.dart';
import 'package:fl_clash/custom/beginner_home.dart';

MakeRealProfileState _state(Map<String, dynamic> rawConfig) =>
    MakeRealProfileState(
      profilesPath: '/tmp/mclash-test-unused',
      profileId: 1,
      rawConfig: rawConfig,
      realPatchConfig: const PatchClashConfig(),
      overrideDns: false,
      appendSystemDns: false,
      proxyGroups: const [],
      rules: const [],
      addedRules: const [],
      defaultUA: 'test',
      lanes: const [
        ProxyLane(
          scene: LaneScene.ai,
          enable: true,
          target: BeginnerProxyTarget(
            groupName: 'PROXY',
            proxyName: 'US (1)+test',
            countryCode: 'US',
          ),
        ),
      ],
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'provider-only lane retains exact node filter without direct-first fallback',
    () async {
      final result = await makeRealProfileTask(
        _state({
          'proxy-providers': {
            'Vendor': {'type': 'file', 'path': 'nodes.yaml'},
          },
          'proxy-groups': [
            {
              'name': 'PROXY',
              'type': 'select',
              'use': ['Vendor'],
            },
          ],
          'rules': ['MATCH,PROXY'],
        }),
      );
      final yaml = loadYaml(result.yaml) as YamlMap;
      final name = result.laneRoutes[LaneScene.ai];
      final lane = (yaml['proxy-groups'] as List).singleWhere(
        (g) => g['name'] == name,
      );
      expect(lane['use'], ['Vendor']);
      expect(lane['proxies'], isNull);
      final filter = RegExp(lane['filter'] as String);
      expect(filter.hasMatch('US (1)+test'), isTrue);
      expect(filter.hasMatch('US 1test'), isFalse);
      expect(filter.hasMatch('US (1)+test other'), isFalse);
    },
  );

  test(
    'subscription groups and rule providers survive generated-name collisions',
    () async {
      final result = await makeRealProfileTask(
        _state({
          'proxies': [
            {'name': 'US (1)+test', 'type': 'ss'},
          ],
          'proxy-groups': [
            {
              'name': 'Mclash-AI-Ingress',
              'type': 'select',
              'proxies': ['DIRECT'],
            },
            {
              'name': 'Mclash-AI-Ingress (2)',
              'type': 'select',
              'proxies': ['DIRECT'],
            },
          ],
          'rule-providers': {
            'mclash-AI-aicn': {'type': 'file', 'path': 'user.yaml'},
          },
          'rules': ['MATCH,DIRECT'],
        }),
      );
      final yaml = loadYaml(result.yaml) as YamlMap;
      final names = (yaml['proxy-groups'] as List)
          .map((g) => g['name'])
          .toList();
      expect(names.toSet(), hasLength(names.length));
      expect(result.laneRoutes[LaneScene.ai], 'Mclash-AI-Ingress (3)');
      expect(yaml['rule-providers']['mclash-AI-aicn']['path'], 'user.yaml');
      expect(
        yaml['rules'],
        contains('RULE-SET,mclash-AI-aicn-2,Mclash-AI-Ingress (3)'),
      );
    },
  );

  test('lane status resolves real nested direct and detects cyclic groups', () {
    const groups = [
      Group(name: 'lane', type: GroupType.Selector, now: 'subscription'),
      Group(name: 'subscription', type: GroupType.Selector, now: 'DIRECT'),
      Group(name: 'loop', type: GroupType.Selector, now: 'loop'),
    ];
    expect(resolveLaneExit('lane', groups), 'DIRECT');
    expect(resolveLaneExit('loop', groups), isNull);
    expect(resolveLaneExit('COMPATIBLE', groups), 'DIRECT');
  });

  test('core disconnect stops system proxy state even with stale runtime', () {
    final container = ProviderContainer(
      overrides: [
        runTimeProvider.overrideWithBuild((_, _) => 1000),
        suspendProvider.overrideWith((ref) => false),
      ],
    );
    addTearDown(container.dispose);
    container.read(coreStatusProvider.notifier).value = CoreStatus.connected;
    expect(container.read(proxyStateProvider).isStart, isTrue);
    container.read(coreStatusProvider.notifier).value = CoreStatus.disconnected;
    expect(container.read(proxyStateProvider).isStart, isFalse);
  });

  test('a requested TUN setting is not an active deep connection', () {
    final container = ProviderContainer(
      overrides: [isStartProvider.overrideWith((_) => true)],
    );
    addTearDown(container.dispose);
    container.listen(beginnerActiveModeProvider, (_, _) {});
    container.read(coreStatusProvider.notifier).value = CoreStatus.connected;
    container
        .read(networkSettingProvider.notifier)
        .update((s) => s.copyWith(systemProxy: false));
    container
        .read(patchClashConfigProvider.notifier)
        .update((s) => s.copyWith.tun(enable: true));
    expect(container.read(beginnerActiveModeProvider), isNull);
    container.read(realTunEnableProvider.notifier).value = true;
    expect(container.read(beginnerActiveModeProvider), BeginnerHomeMode.deep);
    container.read(coreStatusProvider.notifier).value = CoreStatus.disconnected;
    expect(container.read(beginnerActiveModeProvider), isNull);
  });
}

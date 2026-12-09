import 'dart:async';
import 'dart:convert';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/controller.dart';
import 'package:fl_clash/core/interface.dart';
import 'package:fl_clash/custom/custom.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yaml/yaml.dart';

class _FakeCoreHandler extends CoreHandlerInterface {
  final Map<int, Map<String, dynamic>> configsByProfile;
  final Map<String, int?> delaysByProxy;
  String validateMessage = '';

  _FakeCoreHandler({
    this.configsByProfile = const {},
    this.delaysByProxy = const {},
  });

  @override
  Completer<void> get completer => Completer<void>()..complete();

  @override
  Future<String> asyncTestDelay(String url, String proxyName) async {
    final val = delaysByProxy.containsKey(proxyName)
        ? delaysByProxy[proxyName]
        : 88;
    return jsonEncode({'name': proxyName, 'url': url, 'value': val});
  }

  @override
  Future<Result> getConfig(String path) async {
    final base = path.split('/').last.replaceAll('.yaml', '');
    final id = int.tryParse(base) ?? 0;
    final cfg = configsByProfile[id] ?? const <String, dynamic>{};
    return Result.success(Map<String, dynamic>.from(cfg));
  }

  @override
  Future<String> validateConfig(String path) async => validateMessage;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _MutableTestProfiles extends Profiles {
  final List<Profile> initial;

  _MutableTestProfiles(this.initial);

  @override
  List<Profile> build() => initial;

  @override
  void put(Profile profile) {
    final idx = state.indexWhere((e) => e.id == profile.id);
    if (idx >= 0) {
      final copy = [...state];
      copy[idx] = profile;
      state = copy;
    } else {
      state = [...state, profile];
    }
  }

  @override
  Future<bool> putChecked(Profile profile) async {
    put(profile);
    return true;
  }
}

class _TrackingSetupAction extends SetupAction {
  int applyCalls = 0;
  int updateStatusCalls = 0;
  bool shouldFailApply = false;

  @override
  void build() {}

  @override
  Future<bool> changeMode(Mode mode) async {
    ref
        .read(patchClashConfigProvider.notifier)
        .update((s) => s.copyWith(mode: mode));
    return true;
  }

  @override
  Future<bool> updateStatus(bool isStart, {bool isInit = false}) async {
    updateStatusCalls++;
    if (shouldFailApply && isStart) {
      ref
          .read(patchClashConfigProvider.notifier)
          .update((s) => s.copyWith.tun(enable: false));
      ref.read(realTunEnableProvider.notifier).value = false;
      return false;
    }
    ref.read(realTunEnableProvider.notifier).value =
        isStart && ref.read(patchClashConfigProvider).tun.enable;
    return true;
  }

  @override
  Future<bool> applyProfileChecked({
    bool silence = false,
    bool force = false,
    VoidCallback? preloadInvoke,
  }) async {
    applyCalls++;
    return !shouldFailApply;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (_) async => '/tmp/mclash-ai-replace-unit',
        );
  });

  tearDown(() {
    CoreController.resetInstance();
  });

  group('1. Universal AI Residential & Single-Node Parser', () {
    test('parses commercial residential shorthands and preserves special chars in passwords', () {
      // Standard 4-part ip:port:user:pass (with colon inside password!)
      final r1 = parseAiCustomProxyInput('38.154.227.167:5868:isp_user:pa:ss:123');
      expect(r1.kind, AiParsedInputKind.customProxy);
      expect(r1.entry!.protocol, 'socks5');
      expect(r1.entry!.relayViaDailyProxy, isTrue);
      expect(r1.entry!.proxyConfig['server'], '38.154.227.167');
      expect(r1.entry!.proxyConfig['port'], 5868);
      expect(r1.entry!.proxyConfig['username'], 'isp_user');
      expect(r1.entry!.proxyConfig['password'], 'pa:ss:123');
      // Privacy redline: display name and endpointHint never expose full raw IP
      expect(r1.entry!.name, isNot(contains('38.154.227.167')));
      expect(r1.entry!.endpointHint, '38.154.*.*:5868 · 含认证');

      // user:pass@ip:port with unescaped '@' inside password!
      final r2 = parseAiCustomProxyInput(
        'myuser:P@ssw0rd!@104.28.15.99:10800#🇺🇸 洛杉矶静态家宽',
        defaultShorthandProtocol: 'http',
      );
      expect(r2.kind, AiParsedInputKind.customProxy);
      expect(r2.entry!.protocol, 'http');
      expect(r2.entry!.countryCode, 'US');
      expect(r2.entry!.proxyConfig['username'], 'myuser');
      expect(r2.entry!.proxyConfig['password'], 'P@ssw0rd!');
      expect(r2.entry!.proxyConfig['port'], 10800);

      // Domestic panel format ip:port@user:pass
      final r3 = parseAiCustomProxyInput('45.89.12.34:9001@u88:p99');
      expect(r3.kind, AiParsedInputKind.customProxy);
      expect(r3.entry!.proxyConfig['server'], '45.89.12.34');
      expect(r3.entry!.proxyConfig['port'], 9001);
      expect(r3.entry!.proxyConfig['username'], 'u88');
      expect(r3.entry!.proxyConfig['password'], 'p99');

      // Terminal snippet wrapper extraction (`export https_proxy="..."`)
      final r4 = parseAiCustomProxyInput(
        'export https_proxy="socks5://alice:P@ss@198.51.100.42:1080"',
      );
      expect(r4.kind, AiParsedInputKind.customProxy);
      expect(r4.entry!.protocol, 'socks5');
      expect(r4.entry!.proxyConfig['username'], 'alice');
      expect(r4.entry!.proxyConfig['password'], 'P@ss');
    });

    test('parses AnyTLS, VLESS Reality, VMess Base64, Hy2 port-hopping, Trojan, SS, TUIC & Clash JSON', () {
      final anytls = parseAiCustomProxyInput(
        'anytls://secretPass@us-west.example.net:8443?sni=cdn.example.net&insecure=0#US-9929-AnyTLS',
      );
      expect(anytls.kind, AiParsedInputKind.customProxy);
      expect(anytls.entry!.protocol, 'anytls');
      expect(anytls.entry!.relayViaDailyProxy, isFalse);
      expect(anytls.entry!.proxyConfig['password'], 'secretPass');
      expect(anytls.entry!.proxyConfig['sni'], 'cdn.example.net');
      expect(anytls.entry!.proxyConfig['port'], 8443);

      final vless = parseAiCustomProxyInput(
        'vless://b831381d-6324-4d53-ad4f-8cda48b30811@jp-tokyo.example.com:443?encryption=none&flow=xtls-rprx-vision&security=reality&sni=www.microsoft.com&fp=chrome&pbk=PUBKEY123&sid=abcd&type=tcp#JP-Tokyo-Vision',
      );
      expect(vless.kind, AiParsedInputKind.customProxy);
      expect(vless.entry!.protocol, 'vless');
      expect(vless.entry!.countryCode, 'JP');
      expect(vless.entry!.proxyConfig['tls'], isTrue);
      expect(vless.entry!.proxyConfig['flow'], 'xtls-rprx-vision');
      expect((vless.entry!.proxyConfig['reality-opts'] as Map)['public-key'], 'PUBKEY123');

      final vmessPayload = base64Encode(
        utf8.encode(
          jsonEncode({
            'v': '2',
            'ps': 'SG 新加坡专线',
            'add': 'sg.node.example.org',
            'port': '443',
            'id': 'b831381d-6324-4d53-ad4f-8cda48b30811',
            'aid': '0',
            'net': 'ws',
            'host': 'sg.node.example.org',
            'path': '/ws',
            'tls': 'tls',
          }),
        ),
      );
      final vmess = parseAiCustomProxyInput('vmess://$vmessPayload');
      expect(vmess.kind, AiParsedInputKind.customProxy);
      expect(vmess.entry!.protocol, 'vmess');
      expect(vmess.entry!.countryCode, 'SG');
      expect(vmess.entry!.proxyConfig['tls'], isTrue);
      expect((vmess.entry!.proxyConfig['ws-opts'] as Map)['path'], '/ws');

      final hy2 = parseAiCustomProxyInput(
        'hy2://hyPass@us.hy2.example.com:443,20000-30000?sni=us.hy2.example.com&obfs=salamander&obfs-password=op#US-Hy2',
      );
      expect(hy2.kind, AiParsedInputKind.customProxy);
      expect(hy2.entry!.protocol, 'hysteria2');
      expect(hy2.entry!.proxyConfig['ports'], '20000-30000');
      expect(hy2.entry!.proxyConfig['password'], 'hyPass');

      final ssRaw = base64Url.encode(utf8.encode('2022-blake3-aes-128-gcm:myKey=='));
      final ss = parseAiCustomProxyInput('ss://$ssRaw@gb.example.com:8388#GB-London');
      expect(ss.kind, AiParsedInputKind.customProxy);
      expect(ss.entry!.protocol, 'ss');
      expect(ss.entry!.countryCode, 'GB');
      expect(ss.entry!.proxyConfig['cipher'], '2022-blake3-aes-128-gcm');

      final flowYaml = parseAiCustomProxyInput(
        '- { name: "US Static Residential", type: socks5, server: 198.51.100.77, port: 1080, username: u1, password: p1 }',
      );
      expect(flowYaml.kind, AiParsedInputKind.customProxy);
      expect(flowYaml.entry!.name, 'US Static Residential');
      expect(flowYaml.entry!.proxyConfig['port'], 1080);
    });

    test('distinguishes subscription URLs, blocks restricted regions, and rejects loopback self-loops', () {
      final sub = parseAiCustomProxyInput(
        'https://sub.airport.example/api/v1/client/subscribe?token=abcdef12345',
      );
      expect(sub.kind, AiParsedInputKind.subscriptionUrl);
      expect(
        sub.subscriptionUrl,
        'https://sub.airport.example/api/v1/client/subscribe?token=abcdef12345',
      );

      // Explicit proxy with credentials is NOT misclassified as subscription URL
      final httpProxy = parseAiCustomProxyInput(
        'http://user1:pass1@198.51.100.88:3128',
      );
      expect(httpProxy.kind, AiParsedInputKind.customProxy);
      expect(httpProxy.entry!.protocol, 'http');

      // Restricted region (HK) is strictly rejected
      final hkBlocked = parseAiCustomProxyInput(
        'socks5://u:p@203.0.113.5:1080#香港原生节点',
      );
      expect(hkBlocked.kind, AiParsedInputKind.invalid);
      expect(hkBlocked.errorMessage, contains('受限地区'));

      // Loopback self-port (:27890 / :7890) is strictly rejected to prevent infinite proxy loops
      final selfLoop = parseAiCustomProxyInput(
        'http://127.0.0.1:27890',
        forbiddenLocalPort: 27890,
        forbiddenMixedPort: 7890,
      );
      expect(selfLoop.kind, AiParsedInputKind.invalid);
      expect(selfLoop.errorMessage, contains('自身的本地监听端口'));
    });

    test('AiShieldConfig round-trips customProxies and isolates corrupted items in safeFromJson', () {
      final parsed = parseAiCustomProxyInput('38.154.227.167:5868:u1:p1').entry!;
      final cfg = AiShieldConfig(
        customProxies: [parsed],
        autoHandoverOnProfileSwitch: true,
      );
      final encoded = jsonEncode(BeginnerHomeProps(aiShield: cfg).toJson());
      final decoded = BeginnerHomeProps.fromJson(
        jsonDecode(encoded) as Map<String, Object?>,
      );
      expect(decoded.aiShield.customProxies.length, 1);
      expect(decoded.aiShield.customProxies.first, parsed);

      final safe = AiShieldConfig.safeFromJson({
        'customProxies': [
          parsed.toJson(),
          {'id': 'broken', 'name': '', 'proxyConfig': 'not-a-map'},
        ],
      });
      expect(safe.customProxies.length, 1);
      expect(safe.customProxies.first.name, parsed.name);
    });
  });

  group('2. Compiler Upstream/Downstream Relay & Fail-Closed Chain', () {
    test('compiles custom residential proxy with Mclash-AI-Relay dialer-proxy, preferred relay priority, and DNS loop exclusion', () async {
      final customRes = parseAiCustomProxyInput(
        'socks5://isp_u:isp_p@relay-gw.openai.com:5868#US 静态家宽',
        relayViaDailyOverride: true,
      );
      final customEntry = customRes.entry!;

      final state = MakeRealProfileState(
        profilesPath: '/tmp/mclash-replace-test',
        profileId: 1,
        rawConfig: {
          'dns': {
            'enable': true,
            'enhanced-mode': 'fake-ip',
            'nameserver': ['https://1.1.1.1/dns-query'],
          },
          'proxies': [
            {'name': 'HK-IPLC-Fast', 'type': 'ss', 'server': '203.0.113.10', 'port': 443},
            {'name': 'US-Daily-01', 'type': 'ss', 'server': '198.51.100.10', 'port': 443},
            {'name': '剩余流量：99GB', 'type': 'ss', 'server': '127.0.0.1', 'port': 1},
          ],
          'proxy-groups': [
            {
              'name': 'PROXY',
              'type': 'select',
              'proxies': ['US-Daily-01', 'HK-IPLC-Fast', 'DIRECT'],
            },
          ],
          'rules': ['MATCH,PROXY'],
        },
        realPatchConfig: const PatchClashConfig(mode: Mode.rule),
        overrideDns: false,
        appendSystemDns: false,
        proxyGroups: const [],
        rules: const [],
        addedRules: const [],
        defaultUA: 'MclashTest/1.0',
        preferredRelayProxy: 'US-Daily-01',
        lanes: [
          ProxyLane(
            scene: LaneScene.ai,
            enable: true,
            target: BeginnerProxyTarget(
              groupName: kAiShieldBaseGroupName,
              proxyName: customEntry.name,
              countryCode: 'US',
            ),
          ),
        ],
        aiShield: AiShieldConfig(customProxies: [customEntry]),
      );

      final prepared = await makeRealProfileTask(state);
      final doc = loadYaml(prepared.yaml) as YamlMap;

      // 1) Custom proxy is injected into proxies with dialer-proxy: Mclash-AI-Relay
      final proxies = (doc['proxies'] as YamlList).toList();
      final injectedCustom = proxies.firstWhere(
        (p) => (p as YamlMap)['name'] == customEntry.name,
      ) as YamlMap;
      expect(injectedCustom['type'], 'socks5');
      expect(injectedCustom['port'], 5868);
      expect(injectedCustom['dialer-proxy'], kAiShieldRelayBaseGroupName);

      // 2) Mclash-AI-Relay prioritizes preferredRelayProxy ('US-Daily-01'), excludes metadata pseudo-nodes,
      //    excludes customEntry itself (zero circular dependency!), excludes DIRECT, and ends with REJECT
      final groups = (doc['proxy-groups'] as YamlList).toList();
      final relayGroup = groups.firstWhere(
        (g) => (g as YamlMap)['name'] == kAiShieldRelayBaseGroupName,
      ) as YamlMap;
      final relayMembers = (relayGroup['proxies'] as YamlList).cast<String>().toList();
      expect(relayMembers.first, 'US-Daily-01');
      expect(relayMembers, contains('HK-IPLC-Fast'));
      expect(relayMembers, isNot(contains('剩余流量：99GB')));
      expect(relayMembers, isNot(contains(customEntry.name)));
      expect(relayMembers, isNot(contains('DIRECT')));
      expect(relayMembers, isNot(contains('REJECT')));
      expect(relayGroup['empty-fallback'], 'REJECT');

      // 3) Mclash-AI-Ingress locks onto customEntry with disable-udp: true and REJECT tail
      final aiGroup = groups.firstWhere(
        (g) => (g as YamlMap)['name'] == kAiShieldBaseGroupName,
      ) as YamlMap;
      expect(aiGroup['disable-udp'], isTrue);
      expect((aiGroup['proxies'] as YamlList).toList(), [customEntry.name, 'REJECT']);

      // 4) DNS circular loop prevention: custom server host `relay-gw.openai.com` prevented `+openai.com` self-tunneling
      final policy = (doc['dns'] as YamlMap)['nameserver-policy'] as YamlMap;
      expect(policy.containsKey('+.openai.com'), isFalse);
      expect(policy.containsKey('+.anthropic.com'), isTrue);
    });
  });

  group('3. Cross-Subscription Handover & Circuit-Break Rescue State Machine', () {
    test('circuitBroken root-cause fires even when :27890 port is open and routes to replace_ai_proxy', () {
      final container = ProviderContainer(
        overrides: [
          isStartProvider.overrideWith((_) => true),
          currentProfileIdProvider.overrideWithBuild((_, _) => 1),
          profilesProvider.overrideWith(
            () => _MutableTestProfiles(const [
              Profile(
                id: 1,
                label: 'Expired Sub',
                autoUpdateDuration: Duration(days: 1),
              ),
            ]),
          ),
          beginnerHomeProvider.overrideWithBuild(
            (_, _) => const BeginnerHomeProps(
              profiles: {
                '1': BeginnerProfilePreset(
                  lanes: [
                    ProxyLane(
                      scene: LaneScene.ai,
                      enable: true,
                      target: BeginnerProxyTarget(
                        groupName: 'PROXY',
                        proxyName: 'Dead-Old-US-Node',
                        countryCode: 'US',
                      ),
                    ),
                  ],
                ),
              },
            ),
          ),
          groupsProvider.overrideWithBuild(
            (_, _) => const [
              Group(
                name: 'Mclash-AI-Ingress',
                type: GroupType.Selector,
                now: 'REJECT',
                all: [Proxy(name: 'REJECT', type: 'Reject')],
              ),
            ],
          ),
        ],
      );
      addTearDown(container.dispose);

      // Simulate macOS host snapshot reporting :27890 listener IS open while node is circuit-broken!
      container.read(aiShieldRuntimeProvider.notifier).recordHostSnapshot(
        const AiHostProtectionSnapshot(
          dedicatedPort: 27890,
          dedicatedPortOpen: true,
          everydayPort: 7890,
          everydayPortOpen: true,
          desktopTakeoverActive: true,
          hasBackupManifest: true,
          backupEntryCount: 1,
          legacyBackupDetected: false,
          legacyBackupImported: false,
          shellBlockInstalled: true,
          installedCount: 1,
          runningCount: 1,
          protectedCount: 1,
          pendingRestartCount: 0,
          overallScore: 60,
          headline: '测试快照',
          sandboxInstalled: true,
          installedWrappers: ['claude'],
          agents: [],
        ),
      );

      final summary = container.read(aiShieldLiveSummaryProvider);
      expect(summary.status, AiShieldChannelStatus.circuitBroken);

      final cockpit = container.read(aiCockpitComputedProvider);
      expect(cockpit.circuitTripped, isTrue);
      expect(cockpit.diagnosis.primaryCauses, isNotEmpty);
      expect(cockpit.diagnosis.primaryCauses.first.id, 'circuit_broken');
      expect(cockpit.diagnosis.primaryActionKey, 'replace_ai_proxy');
      expect(cockpit.diagnosis.primaryActionLabel, '一键更换可用代理');
    });

    test('switching currentProfileIdProvider or importing a new subscription seamlessly hands over AI Shield to compliant residential node', () async {
      final fakeCore = _FakeCoreHandler(
        configsByProfile: {
          1: {
            'proxies': [
              {'name': 'Old-US-Dead', 'type': 'ss', 'server': '198.51.100.1', 'port': 443},
            ],
            'proxy-groups': [
              {
                'name': 'PROXY',
                'type': 'select',
                'proxies': ['Old-US-Dead'],
              },
            ],
          },
          2: {
            'proxies': [
              {'name': '🇭🇰 香港中转 01', 'type': 'ss', 'server': '203.0.113.1', 'port': 443},
              {'name': '🇺🇸 纽约普通机房', 'type': 'ss', 'server': '198.51.100.20', 'port': 443},
              {'name': '🇺🇸 洛杉矶静态家宽 ISP ①', 'type': 'anytls', 'server': '198.51.100.21', 'port': 443},
            ],
            'proxy-groups': [
              {
                'name': '节点选择',
                'type': 'select',
                'proxies': ['🇭🇰 香港中转 01', '🇺🇸 纽约普通机房', '🇺🇸 洛杉矶静态家宽 ISP ①'],
              },
            ],
          },
          3: {
            'proxies': [
              {'name': '🇺🇸 达拉斯双ISP原生家宽', 'type': 'vless', 'server': '198.51.100.99', 'port': 443},
            ],
            'proxy-groups': [
              {
                'name': 'PROXIES',
                'type': 'select',
                'proxies': ['🇺🇸 达拉斯双ISP原生家宽'],
              },
            ],
          },
        },
      );
      final testCore = CoreController.test(fakeCore);

      final fakeSetup = _TrackingSetupAction();
      final container = ProviderContainer(
        overrides: [
          aiShieldCoreProvider.overrideWithValue(testCore),
          isStartProvider.overrideWith((_) => true),
          initProvider.overrideWithBuild((_, _) => true),
          setupActionProvider.overrideWith(() => fakeSetup),
          currentProfileIdProvider.overrideWithBuild((_, _) => 1),
          profilesProvider.overrideWith(
            () => _MutableTestProfiles(const [
              Profile(
                id: 1,
                label: 'Old Expired Sub',
                autoUpdateDuration: Duration(days: 1),
              ),
              Profile(
                id: 2,
                label: 'PPVPN',
                autoUpdateDuration: Duration(days: 1),
              ),
            ]),
          ),
          beginnerHomeProvider.overrideWithBuild(
            (_, _) => const BeginnerHomeProps(
              aiShield: AiShieldConfig(autoVerifyPurityOnSwitch: false),
              profiles: {
                '1': BeginnerProfilePreset(
                  lanes: [
                    ProxyLane(
                      scene: LaneScene.ai,
                      enable: true,
                      target: BeginnerProxyTarget(
                        groupName: 'PROXY',
                        proxyName: 'Old-US-Dead',
                        countryCode: 'US',
                      ),
                    ),
                  ],
                ),
              },
            ),
          ),
          aiSubscriptionImporterProvider.overrideWithValue(
            (url) async => const Profile(
              id: 3,
              label: 'New Residential Sub',
              url: 'https://new-sub.example/clash',
              autoUpdateDuration: Duration(days: 1),
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      // Activate AiShieldRuntimeNotifier listener
      container.read(aiShieldRuntimeProvider);

      // A) Simulate user switching from Profile 1 -> Profile 2 in Profiles page
      container.read(currentProfileIdProvider.notifier).value = 2;
      await Future<void>.delayed(const Duration(milliseconds: 30));

      final laneOn2 = container
          .read(beginnerHomeProvider)
          .profiles['2']
          ?.lanes
          .where((l) => l.scene == LaneScene.ai)
          .firstOrNull;
      expect(laneOn2, isNotNull);
      expect(laneOn2!.enable, isTrue);
      // Automatically prioritized the US residential ISP node over HK and generic US datacenter!
      expect(laneOn2.target?.proxyName, '🇺🇸 洛杉矶静态家宽 ISP ①');

      // B) Simulate user importing a brand-new subscription URL via importSubscriptionAndTakeoverAi
      final importRes = await container
          .read(aiShieldControllerProvider)
          .importSubscriptionAndTakeoverAi('https://new-sub.example/clash');
      expect(importRes.ok, isTrue);
      expect(container.read(currentProfileIdProvider), 3);
      final laneOn3 = container
          .read(beginnerHomeProvider)
          .profiles['3']
          ?.lanes
          .where((l) => l.scene == LaneScene.ai)
          .firstOrNull;
      expect(laneOn3?.enable, isTrue);
      expect(laneOn3?.target?.proxyName, '🇺🇸 达拉斯双ISP原生家宽');
    });

    test('upsertAndActivateCustomProxy replaces dead node immediately and removeCustomProxy falls back cleanly', () async {
      final fakeCore = _FakeCoreHandler(
        delaysByProxy: {'美西静态家宽': 64},
      );
      final testCore = CoreController.test(fakeCore);
      final fakeSetup = _TrackingSetupAction();

      final container = ProviderContainer(
        overrides: [
          aiShieldCoreProvider.overrideWithValue(testCore),
          isStartProvider.overrideWith((_) => true),
          initProvider.overrideWithBuild((_, _) => true),
          setupActionProvider.overrideWith(() => fakeSetup),
          currentProfileIdProvider.overrideWithBuild((_, _) => 1),
          profilesProvider.overrideWith(
            () => _MutableTestProfiles(const [
              Profile(
                id: 1,
                label: 'Main Sub',
                autoUpdateDuration: Duration(days: 1),
              ),
            ]),
          ),
          beginnerHomeProvider.overrideWithBuild(
            (_, _) => const BeginnerHomeProps(
              aiShield: AiShieldConfig(autoVerifyPurityOnSwitch: false),
              profiles: {
                '1': BeginnerProfilePreset(
                  lanes: [
                    ProxyLane(
                      scene: LaneScene.ai,
                      enable: true,
                      target: BeginnerProxyTarget(
                        groupName: 'PROXY',
                        proxyName: 'Dead-Node',
                        countryCode: 'US',
                      ),
                    ),
                  ],
                ),
              },
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      final parsed = parseAiCustomProxyInput(
        '38.154.227.167:5868:userA:passB',
        customNameOverride: '美西静态家宽',
      ).entry!;

      final ctrl = container.read(aiShieldControllerProvider);
      final res = await ctrl.upsertAndActivateCustomProxy(parsed);
      expect(res.ok, isTrue);
      expect(res.delayMs, 64);

      final laneAfterAdd = container
          .read(beginnerHomeProvider)
          .profiles['1']!
          .lanes
          .firstWhere((l) => l.scene == LaneScene.ai);
      expect(laneAfterAdd.target?.proxyName, '美西静态家宽');
      expect(
        container.read(aiShieldConfigProvider).customProxies.single.relayViaDailyProxy,
        isTrue,
      );

      // Toggle relay off and verify live update
      final toggleRes = await ctrl.toggleCustomProxyRelay(parsed.id, false);
      expect(toggleRes.ok, isTrue);
      expect(
        container.read(aiShieldConfigProvider).customProxies.single.relayViaDailyProxy,
        isFalse,
      );

      // Remove custom proxy while active -> cleanly removes and clears ghost target into Fail-Closed null
      await ctrl.removeCustomProxy(parsed.id);
      expect(container.read(aiShieldConfigProvider).customProxies, isEmpty);
      final laneAfterRemove = container
          .read(beginnerHomeProvider)
          .profiles['1']!
          .lanes
          .firstWhere((l) => l.scene == LaneScene.ai);
      expect(laneAfterRemove.enable, isTrue);
      expect(laneAfterRemove.target, isNull);
    });
  });

  group('4. Humane Widget UX Flows (AiProxyReplaceSheet)', () {
    testWidgets(
      'pasting residential ip:port:user:pass previews masked endpoint and replaces dead proxy in 1 tap; pasting sub URL shows smart redirect',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1024, 820));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final fakeCore = _FakeCoreHandler(
          delaysByProxy: {'美国独立家宽 · Socks5': 72},
          configsByProfile: {
            9: {
              'proxies': [
                {'name': '🇺🇸 西雅图家宽 ISP', 'type': 'anytls', 'server': '198.51.100.55', 'port': 443},
              ],
              'proxy-groups': [
                {
                  'name': 'PROXY',
                  'type': 'select',
                  'proxies': ['🇺🇸 西雅图家宽 ISP'],
                },
              ],
            },
          },
        );
        final testCore = CoreController.test(fakeCore);
        final fakeSetup = _TrackingSetupAction();

        final container = ProviderContainer(
          overrides: [
            aiShieldCoreProvider.overrideWithValue(testCore),
            isStartProvider.overrideWith((_) => true),
            initProvider.overrideWithBuild((_, _) => true),
            setupActionProvider.overrideWith(() => fakeSetup),
            currentProfileIdProvider.overrideWithBuild((_, _) => 1),
            profilesProvider.overrideWith(
              () => _MutableTestProfiles(const [
                Profile(
                  id: 1,
                  label: 'Expired Sub',
                  autoUpdateDuration: Duration(days: 1),
                ),
              ]),
            ),
            beginnerHomeProvider.overrideWithBuild(
              (_, _) => const BeginnerHomeProps(
                aiShield: AiShieldConfig(autoVerifyPurityOnSwitch: false),
                profiles: {
                  '1': BeginnerProfilePreset(
                    lanes: [
                      ProxyLane(
                        scene: LaneScene.ai,
                        enable: true,
                        target: BeginnerProxyTarget(
                          groupName: 'PROXY',
                          proxyName: 'Dead-Node',
                          countryCode: 'US',
                        ),
                      ),
                    ],
                  ),
                },
              ),
            ),
            groupsProvider.overrideWithBuild(
              (_, _) => const [
                Group(
                  name: 'Mclash-AI-Ingress',
                  type: GroupType.Selector,
                  now: 'REJECT',
                  all: [Proxy(name: 'REJECT', type: 'Reject')],
                ),
              ],
            ),
            aiSubscriptionImporterProvider.overrideWithValue(
              (url) async => const Profile(
                id: 9,
                label: 'Fresh Sub',
                url: 'https://fresh.example/sub?token=1',
                autoUpdateDuration: Duration(days: 1),
              ),
            ),
          ],
        );
        addTearDown(container.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: ThemeData.dark(useMaterial3: true),
              localizationsDelegates: const [
                AppLocalizations.delegate,
                GlobalMaterialLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
                GlobalCupertinoLocalizations.delegate,
              ],
              supportedLocales: AppLocalizations.delegate.supportedLocales,
              locale: const Locale('zh', 'CN'),
              home: const Scaffold(body: AiShieldView()),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 250));

        // Circuit-broken state shows rescue header capsule & root-cause action button!
        expect(find.textContaining('代理已失效 · 点此换新'), findsOneWidget);
        expect(find.text('一键更换可用代理'), findsOneWidget);

        // Tap the rescue button right on the Cockpit Root-Cause Banner!
        await tester.tap(find.text('一键更换可用代理'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));

        // Opens directly to Tab 1 ('粘贴家宽 / 单节点') with rescue headline
        expect(find.text('原代理已失效 · 一键更换可用 AI 代理'), findsOneWidget);

        // First test smart redirect when user accidentally pastes a subscription URL in Tab 1!
        await tester.enterText(
          find.byKey(const ValueKey('ai-custom-proxy-paste-input')),
          'https://fresh.example/sub?token=1',
        );
        await tester.pump();
        expect(find.byKey(const ValueKey('ai-smart-redirect-import-sub')), findsOneWidget);

        // Now paste a real commercial static residential Socks5 shorthand `ip:port:user:pass`
        await tester.enterText(
          find.byKey(const ValueKey('ai-custom-proxy-paste-input')),
          '38.154.227.167:5868:homeuser:homepass',
        );
        await tester.pump();

        // Masked endpoint preview shown; full raw IP never leaked in preview label
        expect(find.textContaining('38.154.*.*:5868 · 含认证'), findsOneWidget);
        expect(find.textContaining('美国独立家宽 · Socks5'), findsOneWidget);

        // Submit and verify 1-tap replacement closes sheet and updates active AI target!
        await tester.tap(find.byKey(const ValueKey('ai-apply-custom-proxy-btn')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));

        final updatedLane = container
            .read(beginnerHomeProvider)
            .profiles['1']!
            .lanes
            .firstWhere((l) => l.scene == LaneScene.ai);
        expect(updatedLane.target?.proxyName, '美国独立家宽 · Socks5');
      },
    );

    testWidgets(
      'compact 600x600 viewport keeps primary replace CTA above the fold and replaces existing custom proxy in place without #2 clutter',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(600, 600));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final oldEntry = parseAiCustomProxyInput(
          '198.51.100.11:5000:old_u:old_p',
          hasSubscriptionRelayAvailable: false,
        ).entry!;

        final fakeCore = _FakeCoreHandler(
          delaysByProxy: {'美国独立家宽 · Socks5': 59},
        );
        final testCore = CoreController.test(fakeCore);
        final fakeSetup = _TrackingSetupAction();

        final container = ProviderContainer(
          overrides: [
            aiShieldCoreProvider.overrideWithValue(testCore),
            isStartProvider.overrideWith((_) => true),
            initProvider.overrideWithBuild((_, _) => true),
            setupActionProvider.overrideWith(() => fakeSetup),
            currentProfileIdProvider.overrideWithBuild((_, _) => 1),
            profilesProvider.overrideWith(
              () => _MutableTestProfiles(const [
                Profile(
                  id: 1,
                  label: 'AI 独立代理底座',
                  autoUpdateDuration: Duration(days: 1),
                ),
              ]),
            ),
            beginnerHomeProvider.overrideWithBuild(
              (_, _) => BeginnerHomeProps(
                aiShield: AiShieldConfig(
                  autoVerifyPurityOnSwitch: false,
                  customProxies: [oldEntry],
                ),
                profiles: {
                  '1': BeginnerProfilePreset(
                    lanes: [
                      ProxyLane(
                        scene: LaneScene.ai,
                        enable: true,
                        target: BeginnerProxyTarget(
                          groupName: kAiShieldBaseGroupName,
                          proxyName: oldEntry.name,
                          countryCode: 'US',
                        ),
                      ),
                    ],
                  ),
                },
              ),
            ),
            groupsProvider.overrideWithBuild(
              (_, _) => const [
                Group(
                  name: 'Mclash-AI-Ingress',
                  type: GroupType.Selector,
                  now: 'REJECT',
                  all: [Proxy(name: 'REJECT', type: 'Reject')],
                ),
              ],
            ),
          ],
        );
        addTearDown(container.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: ThemeData.dark(useMaterial3: true),
              localizationsDelegates: const [
                AppLocalizations.delegate,
                GlobalMaterialLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
                GlobalCupertinoLocalizations.delegate,
              ],
              supportedLocales: AppLocalizations.delegate.supportedLocales,
              locale: const Locale('zh', 'CN'),
              home: const Scaffold(body: AiProxyReplaceSheet()),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 200));

        // Paste multi-line vendor block on 0-subscription profile
        await tester.enterText(
          find.byKey(const ValueKey('ai-custom-proxy-paste-input')),
          'IP: 203.0.113.88\n端口: 5868\n账号: new_u\n密码: new_p',
        );
        await tester.pump();

        // Submit button MUST stay visible above the fold inside 600x600!
        final btnFinder = find.byKey(
          const ValueKey('ai-apply-custom-proxy-btn'),
        );
        expect(btnFinder, findsOneWidget);
        final btnRect = tester.getRect(btnFinder);
        expect(btnRect.bottom, lessThanOrEqualTo(600));

        await tester.tap(btnFinder);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        // Replaced old entry in-place (count == 1, clean name preserved without #2, relay == false on 0-sub!)
        final savedCustom = container.read(aiShieldConfigProvider).customProxies;
        expect(savedCustom.length, 1);
        expect(savedCustom.single.name, '美国独立家宽 · Socks5');
        expect(savedCustom.single.proxyConfig['server'], '203.0.113.88');
        expect(savedCustom.single.relayViaDailyProxy, isFalse);
      },
    );
  });

  group('5. Audit Regressions — Multi-Line Paste, Region Gate, Include-All Isolation & Atomic Rollback', () {
    test('multi-line KV, header+line, hybrid socks5://ip:port:u:p, SS-2022 slash key, indented YAML, and bare IPv6/emoji scrub', () {
      // Multi-line labeled vendor copy
      final kv = parseAiCustomProxyInput(
        '代理地址：198.51.100.77\n端口：6080\n用户名：u_isp\n密码：p_isp\n地区：日本原生',
        hasSubscriptionRelayAvailable: false,
      );
      expect(kv.kind, AiParsedInputKind.customProxy);
      expect(kv.entry!.countryCode, 'JP');
      expect(kv.entry!.relayViaDailyProxy, isFalse);
      expect(kv.entry!.proxyConfig['server'], '198.51.100.77');

      // Title line + proxy line
      final headerAndLine = parseAiCustomProxyInput(
        '🔥 新加坡静态住宅 Socks5：\nsocks5://198.51.100.88:1080:sg_u:sg_p',
      );
      expect(headerAndLine.kind, AiParsedInputKind.customProxy);
      expect(headerAndLine.entry!.countryCode, 'SG');
      expect(headerAndLine.entry!.name, isNot(contains('🔥')));
      expect(headerAndLine.entry!.proxyConfig['username'], 'sg_u');

      // SS-2022 with '/' inside Base64 key
      final ssSlash = parseAiCustomProxyInput(
        'ss://2022-blake3-aes-256-gcm:iK9/3aB+cD==@198.51.100.90:8388#⚡英国节点 2001:4860:4860::8888',
      );
      expect(ssSlash.kind, AiParsedInputKind.customProxy);
      expect(ssSlash.entry!.countryCode, 'GB');
      expect(ssSlash.entry!.proxyConfig['password'], 'iK9/3aB+cD==');
      expect(ssSlash.entry!.name, isNot(contains('2001:4860')));
      expect(ssSlash.entry!.name, isNot(contains('⚡')));

      // Indented multi-line Clash YAML with nested ws-opts & bracketed IPv6 server
      final yamlBlock = parseAiCustomProxyInput('''
- name: "US-WS-Node"
  type: vless
  server: "[2001:db8::99]"
  port: 443
  uuid: b831381d-6324-4d53-ad4f-8cda48b30811
  tls: true
  network: ws
  ws-opts:
    path: /vless-ws
    headers:
      Host: ws.example.com
''');
      expect(yamlBlock.kind, AiParsedInputKind.customProxy);
      expect(yamlBlock.entry!.proxyConfig['server'], '2001:db8::99');
      expect((yamlBlock.entry!.proxyConfig['ws-opts'] as Map)['path'], '/vless-ws');

      // Restricted region (#香港) MUST be blocked even if countryCodeOverride == 'US'!
      final bypassAttempt = parseAiCustomProxyInput(
        'vless://b831381d-6324-4d53-ad4f-8cda48b30811@203.0.113.9:443#🇭🇰 香港HK专线',
        countryCodeOverride: 'US',
      );
      expect(bypassAttempt.kind, AiParsedInputKind.invalid);
      expect(bypassAttempt.errorMessage, contains('受限地区'));
    });

    test('compiler excludes custom proxies from subscription include-all groups and skips empty relay group', () async {
      final activeCustom = parseAiCustomProxyInput(
        '198.51.100.50:5868:u:p',
        customNameOverride: 'US-Static-Home',
        relayViaDailyOverride: true,
      ).entry!;
      final unreferencedCustom = parseAiCustomProxyInput(
        '198.51.100.51:5868:u2:p2',
        customNameOverride: 'Old-Unused-Custom',
      ).entry!;

      // 0 subscription leaves -> Mclash-AI-Relay must NOT be wired as [REJECT] deadlock!
      final zeroLeafState = MakeRealProfileState(
        profilesPath: '/tmp/mclash-audit-reg',
        profileId: 1,
        rawConfig: {
          'proxies': <Map<String, dynamic>>[],
          'proxy-groups': [
            {
              'name': 'Auto-All',
              'type': 'url-test',
              'include-all': true,
              'url': 'https://www.gstatic.com/generate_204',
            },
          ],
          'rules': ['MATCH,DIRECT'],
        },
        realPatchConfig: const PatchClashConfig(mode: Mode.rule),
        overrideDns: false,
        appendSystemDns: false,
        proxyGroups: const [],
        rules: const [],
        addedRules: const [],
        defaultUA: 'MclashTest/1.0',
        lanes: [
          ProxyLane(
            scene: LaneScene.ai,
            enable: true,
            target: BeginnerProxyTarget(
              groupName: kAiShieldBaseGroupName,
              proxyName: activeCustom.name,
              countryCode: 'US',
            ),
          ),
        ],
        aiShield: AiShieldConfig(
          customProxies: [activeCustom, unreferencedCustom],
        ),
      );

      final prepared = await makeRealProfileTask(zeroLeafState);
      final doc = loadYaml(prepared.yaml) as YamlMap;
      final proxies = (doc['proxies'] as YamlList).toList();
      // Only activeCustom injected; unreferencedCustom omitted!
      expect(proxies.length, 1);
      final injected = proxies.single as YamlMap;
      expect(injected['name'], 'US-Static-Home');
      expect(injected.containsKey('dialer-proxy'), isFalse);

      // Subscription `include-all` group has exclude-filter shielding metered AI proxy!
      final groups = (doc['proxy-groups'] as YamlList).toList();
      final autoGroup = groups.firstWhere(
        (g) => (g as YamlMap)['name'] == 'Auto-All',
      ) as YamlMap;
      expect('${autoGroup['exclude-filter']}', contains('US-Static-Home'));
    });

    test('atomic rollback restores prior customProxies & lane on kernel setup failure, and HK audit forces Red alert', () async {
      final priorGood = parseAiCustomProxyInput(
        '198.51.100.10:5868:good_u:good_p',
        customNameOverride: 'Good-US-Proxy',
      ).entry!;
      final badAttempt = parseAiCustomProxyInput(
        '198.51.100.99:5868:bad_u:bad_p',
        customNameOverride: 'Rejected-Proxy',
      ).entry!;

      final fakeSetup = _TrackingSetupAction()..shouldFailApply = true;
      final container = ProviderContainer(
        overrides: [
          aiShieldCoreProvider.overrideWithValue(
            CoreController.test(_FakeCoreHandler()),
          ),
          isStartProvider.overrideWith((_) => true),
          initProvider.overrideWithBuild((_, _) => true),
          setupActionProvider.overrideWith(() => fakeSetup),
          currentProfileIdProvider.overrideWithBuild((_, _) => 1),
          profilesProvider.overrideWith(
            () => _MutableTestProfiles(const [
              Profile(
                id: 1,
                label: 'Main Sub',
                autoUpdateDuration: Duration(days: 1),
              ),
            ]),
          ),
          beginnerHomeProvider.overrideWithBuild(
            (_, _) => BeginnerHomeProps(
              aiShield: AiShieldConfig(
                autoVerifyPurityOnSwitch: false,
                customProxies: [priorGood],
              ),
              profiles: {
                '1': BeginnerProfilePreset(
                  lanes: [
                    ProxyLane(
                      scene: LaneScene.ai,
                      enable: true,
                      target: BeginnerProxyTarget(
                        groupName: kAiShieldBaseGroupName,
                        proxyName: priorGood.name,
                        countryCode: 'US',
                      ),
                    ),
                  ],
                ),
              },
            ),
          ),
          groupsProvider.overrideWithBuild(
            (_, _) => [
              Group(
                name: 'Mclash-AI-Ingress',
                type: GroupType.Fallback,
                now: priorGood.name,
                all: [
                  Proxy(name: priorGood.name, type: 'socks5'),
                  const Proxy(name: 'REJECT', type: 'Reject'),
                ],
              ),
            ],
          ),
        ],
      );
      addTearDown(container.dispose);

      final res = await container
          .read(aiShieldControllerProvider)
          .upsertAndActivateCustomProxy(badAttempt);
      expect(res.ok, isFalse);
      // Rolled back atomically to priorGood!
      expect(
        container.read(aiShieldConfigProvider).customProxies.map((c) => c.name),
        ['Good-US-Proxy'],
      );
      expect(
        container
            .read(beginnerHomeProvider)
            .profiles['1']!
            .lanes
            .single
            .target
            ?.proxyName,
        'Good-US-Proxy',
      );

      // Now simulate purity audit discovering the exit actually lands in HK (`supportedRegion: false`)
      container.read(aiShieldRuntimeProvider.notifier).recordAuditReport(
        AiShieldAuditReport(
          checkedAt: DateTime(2026, 12, 2),
          proxyName: priorGood.name,
          port: 27890,
          channelStatus: AiShieldChannelStatus.protecting,
          domainChecks: const [],
          purity: const AiPuritySummary(
            score: 45,
            tier: AiPurityTier.d,
            lineTypeLabel: '机房转发',
            regionLabel: 'HK · 受限地区',
            countryCode: 'HK',
            supportedRegion: false,
            sourceNote: '内存核验',
          ),
        ),
      );

      final cockpit = container.read(aiCockpitComputedProvider);
      expect(cockpit.light, AiTrafficLight.red);
      expect(cockpit.diagnosis.primaryCauses.first.id, 'unsafe_exit_region');
      expect(cockpit.diagnosis.primaryActionKey, 'replace_ai_proxy');
    });
  });
}

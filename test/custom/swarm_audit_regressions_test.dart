import 'package:fl_clash/common/service_log_buffer.dart';
import 'package:fl_clash/custom/ai_shield/ai_shield_compiler.dart';
import 'package:fl_clash/custom/ai_shield/ai_shield_provider.dart';
import 'package:fl_clash/custom/ai_shield/tabs/ai_purity_audit_tab.dart';
import 'package:fl_clash/custom/ai_shield/widgets/ai_topology_3d_stage.dart';
import 'package:fl_clash/custom/smart_proxy/smart_proxy.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('ServiceLogBuffer adversarial redaction', () {
    test('redacts subscription hostnames, spoofed domains, loopback subconverter, and proxy URIs', () {
      const sample = '''
fetch https://sub.secret-airport.example.com:8443/api/v1/client/subscribe?token=abc123456
spoof https://cp.cloudflare.com.evil-airport.xyz/sub?token=xyz999
subconv http://127.0.0.1:25500/sub?target=clash&url=https%3A%2F%2Fmy-secret-sub.org%2Flink
safe https://challenges.cloudflare.com/cdn-cgi/trace
wg wireguard://privkey@198.51.100.7:51820/?publickey=abc
anytls anytls://pass@node1.vendor.net:443#US-01
tuic tuic://uuid:pass@node2.vendor.net:8443
''';
      final redacted = ServiceLogBuffer.redactSensitiveText(sample);
      expect(redacted, isNot(contains('sub.secret-airport.example.com')));
      expect(redacted, isNot(contains('abc123456')));
      expect(redacted, isNot(contains('evil-airport.xyz')));
      expect(redacted, isNot(contains('xyz999')));
      expect(redacted, isNot(contains('my-secret-sub.org')));
      expect(redacted, contains('challenges.cloudflare.com'));
      expect(redacted, isNot(contains('198.51.100.7')));
      expect(redacted, isNot(contains('node1.vendor.net')));
      expect(redacted, isNot(contains('node2.vendor.net')));
    });

    test('redacts bare host:port, DNS lookup/x509 FQDNs, compound secrets, and Windows user paths', () {
      const sample = r'''
dial tcp: lookup hk01.private-vendor.io: no such host
x509: certificate is valid for sni.private-vendor.io, not example.com
connect edge-99.private-vendor.io:2096 failed
auth access_token=eyJhbGciOiJIUzI1NiJ9.secret api_key=sk-ant-123456789
Authorization: Basic dXNlcjpwYXNz
win1 c:\users\john doe\AppData\Roaming\com.follow.mclash\profiles\1.yaml
win2 D:\Users\Admin_01\Desktop\sub.yaml
win3 C:\\Users\\Alice Smith\\config.yaml
''';
      final redacted = ServiceLogBuffer.redactSensitiveText(sample);
      expect(redacted, isNot(contains('hk01.private-vendor.io')));
      expect(redacted, isNot(contains('sni.private-vendor.io')));
      expect(redacted, isNot(contains('edge-99.private-vendor.io')));
      expect(redacted, isNot(contains('eyJhbGciOiJIUzI1NiJ9')));
      expect(redacted, isNot(contains('sk-ant-123456789')));
      expect(redacted, isNot(contains('dXNlcjpwYXNz')));
      expect(redacted, isNot(contains('john doe')));
      expect(redacted, isNot(contains('Admin_01')));
      expect(redacted, isNot(contains('Alice Smith')));
    });
  });

  group('SmartProxy candidate hygiene & egress country inference', () {
    test('resolves relay chains to egress hop, parses emoji flags, and marks 0ms delay as timeout', () {
      expect(inferSmartProxyCountryCode('[HK-Relay] -> 美国原生 01'), 'US');
      expect(inferSmartProxyCountryCode('🇺🇸 Los Angeles 01'), 'US');
      expect(inferSmartProxyCountryCode('🇯🇵 Tokyo Direct'), 'JP');
      expect(inferSmartProxyCountryCode('🇩🇪 Frankfurt'), 'DE');
      expect(inferSmartProxyCountryCode('🇷🇺 Moscow'), 'RU');

      const candidate = SmartProxyCandidate(
        profileId: '1',
        groupName: 'Proxy',
        proxyName: 'US 01',
        countryCode: 'US',
      );
      final zeroSample = SmartProxyProbeSample.delay(
        candidate: candidate,
        eventType: SmartProxyProbeEventType.manualTest,
        delayMs: 0,
        createdAt: DateTime.utc(2026, 12, 1),
      );
      expect(zeroSample.success, isFalse);
      expect(zeroSample.failureReason, 'timeout');
    });

    test('filters DIRECT/REJECT/nested groups/metadata and avoids misclassifying foreign nodes inside country group', () {
      final configMap = <String, dynamic>{
        'proxy-groups': [
          {
            'name': '自动选择',
            'type': 'url-test',
            'proxies': ['HK 01'],
          },
          {
            'name': '美国专线',
            'type': 'select',
            'proxies': [
              'DIRECT',
              'REJECT',
              '自动选择',
              '剩余流量：88.5 GB',
              '套餐到期：2027-01-01',
              '俄罗斯 01',
              'IEPL 专线 01',
              '美国原生 02',
            ],
          },
          {
            'name': '港日新专线',
            'type': 'select',
            'proxies': ['IEPL 节点 A'],
          },
        ],
      };

      final allCandidates = buildSmartProxyCandidatesFromConfigMap(
        profileId: '101',
        configMap: configMap,
      );
      final names = allCandidates.map((c) => c.proxyName).toSet();
      expect(names, isNot(contains('DIRECT')));
      expect(names, isNot(contains('REJECT')));
      expect(names, isNot(contains('自动选择')));
      expect(names, isNot(contains('剩余流量：88.5 GB')));
      expect(names, isNot(contains('套餐到期：2027-01-01')));
      expect(names, isNot(contains('IEPL 节点 A')));

      final ruNode = allCandidates.firstWhere((c) => c.proxyName == '俄罗斯 01');
      expect(ruNode.countryCode, 'RU');

      final usInherited = allCandidates.firstWhere((c) => c.proxyName == 'IEPL 专线 01');
      expect(usInherited.countryCode, 'US');

      final usOnly = buildSmartProxyCandidatesFromConfigMap(
        profileId: '101',
        configMap: configMap,
        countryCode: 'US',
      );
      expect(usOnly.map((c) => c.proxyName), containsAll(['IEPL 专线 01', '美国原生 02']));
      expect(usOnly.map((c) => c.proxyName), isNot(contains('俄罗斯 01')));
    });
  });

  group('AI Shield Fail-Closed compiler & DNS isolation', () {
    test('compiles null target to REJECT circuit-breaker, rejects nested groups, and scopes encrypted DNS', () {
      final rawConfig = <String, dynamic>{
        'proxies': [
          {'name': 'US-Clean-01', 'type': 'ss'},
          {'name': 'US-Clean-02', 'type': 'ss'},
        ],
        'proxy-groups': [
          {
            'name': 'Auto-Group',
            'type': 'url-test',
            'proxies': ['DIRECT'],
          },
        ],
        'dns': {
          'enable': true,
          'enhanced-mode': 'fake-ip',
          'fake-ip-filter': ['+.lan', '+.openai.com', '*.claude.ai'],
        },
      };
      final groups = List<dynamic>.from(rawConfig['proxy-groups'] as List);
      final ruleProviders = <String, dynamic>{};

      // Case 1: target == null -> REJECT circuit-breaker
      final brokenRes = injectAiShieldConfig(
        aiLane: const ProxyLane(scene: LaneScene.ai, enable: true),
        shieldConfig: const AiShieldConfig(),
        outboundMode: Mode.rule,
        rawConfig: rawConfig,
        ruleProviders: ruleProviders,
        groups: groups,
        validProxyNames: {'US-Clean-01', 'US-Clean-02', 'Auto-Group'},
        verifiedBackupProxies: const ['Auto-Group'],
        providerPathBuilder: (t, u) => '/tmp/$t',
      );
      expect(brokenRes.isCircuitBroken, isTrue);
      final brokenGroup = groups.firstWhere(
        (g) => g is Map && g['name'] == brokenRes.groupName,
      ) as Map;
      expect(brokenGroup['proxies'], ['REJECT']);

      // Case 2: nested group target rejected; valid leaf + DoH policy + Mode.direct hard-lock
      final rawConfig2 = <String, dynamic>{
        'proxies': [
          {'name': 'US-Clean-01', 'type': 'ss'},
          {'name': 'US-Clean-02', 'type': 'ss'},
        ],
        'proxy-groups': [
          {
            'name': 'Auto-Group',
            'type': 'url-test',
            'proxies': ['DIRECT'],
          },
        ],
        'dns': {
          'enable': true,
          'enhanced-mode': 'fake-ip',
          'fake-ip-filter': ['+.lan', '+.openai.com', '*.claude.ai'],
        },
      };
      final groups2 = List<dynamic>.from(rawConfig2['proxy-groups'] as List);
      final nestedTargetRes = injectAiShieldConfig(
        aiLane: const ProxyLane(
          scene: LaneScene.ai,
          enable: true,
          target: BeginnerProxyTarget(
            groupName: 'Proxy',
            proxyName: 'Auto-Group',
          ),
        ),
        shieldConfig: const AiShieldConfig(allowSameCountryFailover: true),
        outboundMode: Mode.direct,
        rawConfig: rawConfig2,
        ruleProviders: <String, dynamic>{},
        groups: groups2,
        validProxyNames: {'US-Clean-01', 'US-Clean-02', 'Auto-Group'},
        verifiedBackupProxies: const ['Auto-Group'],
        providerPathBuilder: (t, u) => '/tmp/$t',
      );
      expect(nestedTargetRes.isCircuitBroken, isTrue);

      // Case 3: valid leaf under Mode.direct binds listener to proxy (not sub-rule) and scopes DNS via #Mclash-AI-Ingress
      final rawConfig3 = <String, dynamic>{
        'proxies': [
          {'name': 'US-Clean-01', 'type': 'ss'},
          {'name': 'US-Clean-02', 'type': 'ss'},
        ],
        'proxy-groups': [
          {
            'name': 'Auto-Group',
            'type': 'url-test',
            'proxies': ['DIRECT'],
          },
        ],
        'dns': {
          'enable': true,
          'enhanced-mode': 'fake-ip',
          'fake-ip-filter': [
            '+.lan',
            '+.openai.com',
            '*.claude.ai',
            '+.gemini.google.com',
            '*.cursor.com',
            '+.poe.com',
          ],
        },
      };
      final groups3 = List<dynamic>.from(rawConfig3['proxy-groups'] as List);
      final validRes = injectAiShieldConfig(
        aiLane: const ProxyLane(
          scene: LaneScene.ai,
          enable: true,
          target: BeginnerProxyTarget(
            groupName: 'Proxy',
            proxyName: 'US-Clean-01',
          ),
          extraDomains: ['+.poe.com'],
        ),
        shieldConfig: const AiShieldConfig(allowSameCountryFailover: true),
        outboundMode: Mode.direct,
        rawConfig: rawConfig3,
        ruleProviders: <String, dynamic>{},
        groups: groups3,
        validProxyNames: {'US-Clean-01', 'US-Clean-02', 'Auto-Group'},
        verifiedBackupProxies: const ['Auto-Group', 'US-Clean-02'],
        providerPathBuilder: (t, u) => '/tmp/$t',
      );
      expect(validRes.isCircuitBroken, isFalse);
      final aiGroup3 = groups3.firstWhere(
        (g) => g is Map && g['name'] == validRes.groupName,
      ) as Map;
      expect(aiGroup3['proxies'], ['US-Clean-01', 'US-Clean-02', 'REJECT']);

      final listeners = List<dynamic>.from(rawConfig3['listeners'] as List);
      final aiListener = listeners.firstWhere(
        (l) => l is Map && l['name'] == kAiShieldListenerName,
      ) as Map;
      expect(aiListener['proxy'], validRes.groupName);
      expect(aiListener.containsKey('rule'), isFalse);

      final dns3 = rawConfig3['dns'] as Map;
      final fakeIpFilter = List<String>.from(dns3['fake-ip-filter'] as List);
      expect(fakeIpFilter, contains('+.lan'));
      expect(fakeIpFilter, isNot(contains('+.openai.com')));
      expect(fakeIpFilter, isNot(contains('*.claude.ai')));
      expect(fakeIpFilter, isNot(contains('+.gemini.google.com')));
      expect(fakeIpFilter, isNot(contains('*.cursor.com')));
      expect(fakeIpFilter, isNot(contains('+.poe.com')));

      final nsPolicy = dns3['nameserver-policy'] as Map;
      expect(
        nsPolicy.keys.any((k) => k.toString().contains('+.+.')),
        isFalse,
        reason: 'nameserver-policy must never emit +.+. double wildcards',
      );
      expect(nsPolicy.containsKey('+.gemini.google.com'), isTrue);
      expect(nsPolicy.containsKey('+.cursor.com'), isTrue);
      expect(nsPolicy.containsKey('+.poe.com'), isTrue);
      final openaiServers = List<String>.from(nsPolicy['+.openai.com'] as List);
      expect(
        openaiServers.every((s) => s.contains('#${validRes.groupName}')),
        isTrue,
      );
    });
  });

  group('Narrow 380x400 viewport responsive layout', () {
    testWidgets('AiTopology3dStage & AiPurityAuditTab render cleanly at 380x400 without RenderFlex overflow', (tester) async {
      await tester.binding.setSurfaceSize(const Size(380, 400));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: MediaQuery(
              data: const MediaQueryData(
                size: Size(380, 400),
                disableAnimations: true,
              ),
              child: Scaffold(
                body: SingleChildScrollView(
                  child: SizedBox(
                    width: 380,
                    child: Column(
                      children: [
                        Consumer(
                          builder: (context, ref, _) {
                            final summary = ref.watch(aiShieldLiveSummaryProvider);
                            final cockpit = ref.watch(aiCockpitComputedProvider);
                            return AiTopology3dStage(
                              summary: summary,
                              cockpit: cockpit,
                              host: null,
                              onSelectTab: (_) {},
                            );
                          },
                        ),
                        const AiPurityAuditTab(),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
    });
  });
}

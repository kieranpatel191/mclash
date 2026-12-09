import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/common/theme.dart';
import 'package:fl_clash/core/controller.dart';
import 'package:fl_clash/core/interface.dart';
import 'package:fl_clash/custom/custom.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/lane_routes.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yaml/yaml.dart';

class _TrackingKillCore extends CoreHandlerInterface {
  int closeConnectionsCalls = 0;
  String? lastValidatedPath;

  @override
  Future<bool> closeConnections() async {
    closeConnectionsCalls++;
    return true;
  }

  @override
  Future<String> validateConfig(String path) async {
    lastValidatedPath = path;
    return '';
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _TestProfiles extends Profiles {
  @override
  List<Profile> build() => const [
    Profile(
      id: 1,
      label: 'Primary Sub',
      autoUpdateDuration: Duration(days: 1),
      currentGroupName: 'PROXY',
      selectedMap: {'PROXY': 'US-Clean-01'},
    ),
  ];

  @override
  void put(Profile profile) {
    state = [
      for (final item in state)
        if (item.id == profile.id) profile else item,
    ];
  }

  @override
  Future<bool> putChecked(Profile profile) async {
    put(profile);
    return true;
  }
}

class _FakeSetupAction extends SetupAction {
  int updateStatusCalls = 0;
  bool? lastUpdateStatusArg;
  int applyCheckedCalls = 0;
  Mode lastMode = Mode.rule;
  bool shouldFailTun = false;
  bool? systemProxyDuringUpdateStatus;

  @override
  void build() {}

  @override
  Future<bool> changeMode(Mode mode) async {
    lastMode = mode;
    ref
        .read(patchClashConfigProvider.notifier)
        .update((s) => s.copyWith(mode: mode));
    return true;
  }

  @override
  Future<bool> updateStatus(bool isStart, {bool isInit = false}) async {
    updateStatusCalls++;
    lastUpdateStatusArg = isStart;
    systemProxyDuringUpdateStatus =
        ref.read(networkSettingProvider).systemProxy;
    if (shouldFailTun && isStart && ref.read(patchClashConfigProvider).tun.enable) {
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
    applyCheckedCalls++;
    return true;
  }
}

MakeRealProfileState _buildCompileState({
  required ProxyLane aiLane,
  AiShieldConfig aiShield = const AiShieldConfig(),
  Mode mode = Mode.rule,
  List<String> verifiedBackups = const [],
  List<Map<String, dynamic>> proxies = const [
    {'name': 'US-Clean-01', 'type': 'ss', 'server': '198.51.100.1', 'port': 443},
    {'name': 'US-Clean-02', 'type': 'ss', 'server': '198.51.100.2', 'port': 443},
  ],
}) {
  return MakeRealProfileState(
    profilesPath: '/tmp/mclash-ai-shield-test',
    profileId: 1,
    rawConfig: {
      'proxies': proxies,
      'proxy-groups': [
        {
          'name': 'PROXY',
          'type': 'select',
          'proxies': ['US-Clean-01', 'DIRECT'],
        },
      ],
      'rules': ['GEOIP,CN,DIRECT', 'MATCH,PROXY'],
    },
    realPatchConfig: PatchClashConfig(mode: mode),
    overrideDns: false,
    appendSystemDns: false,
    proxyGroups: const [],
    rules: const [],
    addedRules: const [],
    defaultUA: 'MclashTest/1.0',
    lanes: [aiLane],
    aiShield: aiShield,
    aiShieldVerifiedBackupProxies: verifiedBackups,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('AiShieldConfig & BeginnerHomeProps safeFromJson', () {
    test('defaults enforce 27890 anti-leak capabilities ON and auto-failover OFF', () {
      const cfg = AiShieldConfig();
      expect(cfg.dedicatedIngressEnabled, isTrue);
      expect(cfg.dedicatedPort, 27890);
      expect(cfg.pinBrowserAuthDomains, isTrue);
      expect(cfg.blockAgentTelemetryDomains, isTrue);
      expect(cfg.autoVerifyPurityOnSwitch, isTrue);
      expect(cfg.allowSameCountryFailover, isFalse);
      expect(cfg.allowAnonymousPurityCheck, isTrue);
    });

    test('safeFromJson tolerates null, invalid port, and wrong field types', () {
      expect(AiShieldConfig.safeFromJson(null), const AiShieldConfig());
      final recovered = AiShieldConfig.safeFromJson({
        'dedicatedPort': 80, // Invalid (<1024) -> falls back to 27890
        'dedicatedIngressEnabled': 'corrupted',
        'allowSameCountryFailover': true,
      });
      expect(recovered.dedicatedPort, 27890);
      expect(recovered.dedicatedIngressEnabled, isTrue);
      expect(recovered.allowSameCountryFailover, isTrue);

      final props = BeginnerHomeProps.safeFromJson({
        'aiShield': {'dedicatedPort': 27895, 'allowSameCountryFailover': true},
      });
      expect(props.aiShield.dedicatedPort, 27895);
      expect(props.aiShield.allowSameCountryFailover, isTrue);
    });
  });

  group('AI Shield Compiler & Fail-Closed Invariants', () {
    const baseLane = ProxyLane(
      scene: LaneScene.ai,
      enable: true,
      target: BeginnerProxyTarget(
        groupName: 'PROXY',
        proxyName: 'US-Clean-01',
        countryCode: 'US',
      ),
    );

    test('compiles 127.0.0.1:27890 listener, sub-rules telemetry REJECT, UDP 443 block, and 9 auth domains', () async {
      final prepared = await makeRealProfileTask(_buildCompileState(aiLane: baseLane));
      final doc = loadYaml(prepared.yaml) as YamlMap;

      final listeners = doc['listeners'] as YamlList;
      final ingress = listeners.singleWhere((l) => l['name'] == kAiShieldListenerName);
      expect(ingress['type'], 'mixed');
      expect(ingress['listen'], '127.0.0.1');
      expect(ingress['port'], 27890);
      expect(ingress['udp'], isFalse);
      expect(ingress['rule'], kAiShieldSubRuleName);
      expect(ingress['proxy'], isNull);

      final subRule = (doc['sub-rules'] as YamlMap)[kAiShieldSubRuleName] as YamlList;
      expect(
        subRule.toList(),
        equals([
          'DOMAIN,play.googleapis.com,REJECT',
          'DOMAIN,dsh-otel-collector.deepseeksvc.com,REJECT',
          'DOMAIN,ingest.t3.codes,REJECT',
          'MATCH,Mclash-AI-Ingress',
        ]),
      );

      final aiGroup = (doc['proxy-groups'] as YamlList).singleWhere(
        (g) => g['name'] == 'Mclash-AI-Ingress',
      );
      expect(aiGroup['type'], 'select');
      expect(aiGroup['interval'], isNull);
      expect(aiGroup['url'], isNull);
      expect(aiGroup['disable-udp'], isTrue);
      expect(aiGroup['empty-fallback'], 'REJECT');
      expect((aiGroup['proxies'] as YamlList).toList(), ['US-Clean-01', 'REJECT']);

      final rules = (doc['rules'] as YamlList).cast<String>().toList();
      // Process-scoped play.googleapis.com (never global DOMAIN,play.googleapis.com,REJECT)
      expect(rules, isNot(contains('DOMAIN,play.googleapis.com,REJECT')));
      expect(
        rules,
        contains('AND,((DOMAIN,play.googleapis.com),(PROCESS-NAME,Antigravity)),REJECT'),
      );
      expect(rules, contains('DOMAIN,dsh-otel-collector.deepseeksvc.com,REJECT'));
      expect(rules, contains('DOMAIN,ingest.t3.codes,REJECT'));
      expect(
        rules,
        contains('AND,((NETWORK,UDP),(DST-PORT,443),(RULE-SET,mclash-AI-aicn)),REJECT'),
      );
      for (final authDomain in kAiShieldBrowserAuthDomains) {
        expect(rules, contains('DOMAIN-SUFFIX,$authDomain,Mclash-AI-Ingress'));
      }
    });

    test('Mode.direct and Mode.global switch listener to hard proxy Mclash-AI-Ingress to prevent non-rule leak', () async {
      for (final nonRuleMode in [Mode.direct, Mode.global]) {
        final prepared = await makeRealProfileTask(
          _buildCompileState(aiLane: baseLane, mode: nonRuleMode),
        );
        final doc = loadYaml(prepared.yaml) as YamlMap;
        final ingress = (doc['listeners'] as YamlList).singleWhere(
          (l) => l['name'] == kAiShieldListenerName,
        );
        expect(ingress['proxy'], 'Mclash-AI-Ingress');
        expect(ingress['rule'], isNull);
      }
    });

    test('allowSameCountryFailover injects verified backups only when explicitly enabled', () async {
      final locked = await makeRealProfileTask(
        _buildCompileState(
          aiLane: baseLane,
          aiShield: const AiShieldConfig(allowSameCountryFailover: false),
          verifiedBackups: const ['US-Clean-02'],
        ),
      );
      final lockedDoc = loadYaml(locked.yaml) as YamlMap;
      final lockedGroup = (lockedDoc['proxy-groups'] as YamlList).singleWhere(
        (g) => g['name'] == 'Mclash-AI-Ingress',
      );
      expect(lockedGroup['type'], 'select');
      expect((lockedGroup['proxies'] as YamlList).toList(), ['US-Clean-01', 'REJECT']);

      final withBackup = await makeRealProfileTask(
        _buildCompileState(
          aiLane: baseLane,
          aiShield: const AiShieldConfig(allowSameCountryFailover: true),
          verifiedBackups: const ['US-Clean-02'],
        ),
      );
      final backupDoc = loadYaml(withBackup.yaml) as YamlMap;
      final backupGroup = (backupDoc['proxy-groups'] as YamlList).singleWhere(
        (g) => g['name'] == 'Mclash-AI-Ingress',
      );
      expect(backupGroup['type'], 'fallback');
      expect(backupGroup['lazy'], isTrue);
      expect(
        (backupGroup['proxies'] as YamlList).toList(),
        ['US-Clean-01', 'US-Clean-02', 'REJECT'],
      );
    });

    test('assertAiShieldInvariants throws StateError if DIRECT or UDP slips into AI group/listener', () {
      expect(
        () => assertAiShieldInvariants(
          rawConfig: {
            'listeners': [
              {
                'name': kAiShieldListenerName,
                'listen': '127.0.0.1',
                'port': 27890,
                'udp': false,
                'proxy': 'Mclash-AI-Ingress',
              },
            ],
          },
          groups: [
            {
              'name': 'Mclash-AI-Ingress',
              'disable-udp': true,
              'empty-fallback': 'REJECT',
              'proxies': ['US-Clean-01', 'DIRECT', 'REJECT'],
            },
          ],
          groupName: 'Mclash-AI-Ingress',
          dedicatedIngressEnabled: true,
          expectedPort: 27890,
        ),
        throwsStateError,
      );
    });
  });

  group('AiShieldAuditService (6-domain consistency & zero plaintext IP)', () {
    test('6/6 consistent residential US exit scores A+ and retains zero plaintext IP', () async {
      const secretIp = '198.51.100.77';
      final service = AiShieldAuditService(
        portProbe: (_, _) async => true,
        httpGet: (uri, {required proxyPort, required timeout}) async {
          expect(proxyPort, 27890);
          if (uri.host == 'api.ipapi.is') {
            return (
              statusCode: 200,
              body: '''
              {
                "ip": "$secretIp",
                "location": {"country_code": "US", "city": "Los Angeles"},
                "company": {"type": "isp", "abuser_score": "0.0005 (Very Low)"},
                "asn": {"type": "isp"},
                "is_datacenter": false,
                "is_vpn": false,
                "is_proxy": false,
                "is_tor": false,
                "is_abuser": false
              }
              ''',
              latencyMs: 65,
            );
          }
          return (
            statusCode: 200,
            body: 'fl=29f1\nh=${uri.host}\nip=$secretIp\nloc=US\n',
            latencyMs: 52,
          );
        },
      );

      final report = await service.runAudit(
        port: 27890,
        currentGroupExit: 'US-Clean-01',
        dedicatedIngressEnabled: true,
        allowAnonymousPurityCheck: true,
        isNonRuleMode: false,
      );

      expect(report.channelStatus, AiShieldChannelStatus.protecting);
      expect(report.consistentDomainCount, 6);
      expect(report.allDomainsConsistent, isTrue);
      expect(report.purity.tier, AiPurityTier.aPlus);
      expect(report.purity.score, greaterThanOrEqualTo(85));
      expect(report.purity.countryCode, 'US');
      expect(report.isFailoverEligible, isTrue);

      // Redline #3: Ensure secretIp never leaks into any field/detail/summary string!
      final serializedDump = [
        report.channelStatus.label,
        report.purity.lineTypeLabel,
        report.purity.regionLabel,
        report.purity.sourceNote,
        ...report.domainChecks.map((d) => '${d.domain}|${d.detail}'),
      ].join(' || ');
      expect(serializedDump, isNot(contains(secretIp)));
      expect(serializedDump, isNot(contains('Los Angeles')));
    });

    test('detects split exit across 6 domains and rejects HK/Tor nodes', () async {
      final service = AiShieldAuditService(
        portProbe: (_, _) async => true,
        httpGet: (uri, {required proxyPort, required timeout}) async {
          if (uri.host == 'api.ipapi.is') {
            return (
              statusCode: 200,
              body: '''
              {
                "location": {"country_code": "HK"},
                "is_datacenter": true,
                "is_tor": true,
                "is_abuser": true
              }
              ''',
              latencyMs: 90,
            );
          }
          final ip = uri.host == 'claude.ai' ? '203.0.113.99' : '203.0.113.11';
          return (
            statusCode: 200,
            body: 'ip=$ip\nloc=HK\n',
            latencyMs: 48,
          );
        },
      );

      final report = await service.runAudit(
        port: 27890,
        currentGroupExit: 'HK-Risky',
        dedicatedIngressEnabled: true,
        allowAnonymousPurityCheck: true,
        isNonRuleMode: false,
      );

      expect(
        report.domainChecks.where((d) => d.consistentWithDedicated == true).length,
        5,
      );
      expect(report.consistentDomainCount, 0); // HK is an unsupported region
      expect(report.allDomainsConsistent, isFalse);
      final claudeCheck = report.domainChecks.singleWhere(
        (d) => d.domain == 'claude.ai',
      );
      expect(claudeCheck.consistentWithDedicated, isFalse);
      expect(report.purity.tier, AiPurityTier.f);
      expect(report.purity.supportedRegion, isFalse);
      expect(report.isFailoverEligible, isFalse);
    });
  });

  group('AiShieldConflictDetector (root verge-mihomo & Mclash ownership)', () {
    test('detects root-owned verge-mihomo via TCP + pgrep even when non-root lsof is empty', () async {
      final detector = AiShieldConflictDetector(
        tcpProbe: (_, port) async => port == 27890,
        canBindPort: (port) async => port != 27890,
        runner: (executable, arguments) async {
          if (executable.endsWith('lsof')) {
            return ProcessResult(1, 1, '', '');
          }
          return ProcessResult(
            2,
            0,
            '38423 /Library/PrivilegedHelperTools/verge-mihomo\n235 /Applications/SSAFE.app/Contents/MacOS/SSAFE\n',
            '',
          );
        },
      );

      final info = await detector.inspect(port: 27890, ownedByMclash: false);
      expect(info.hasConflict, isTrue);
      expect(info.hasClashVerge, isTrue);
      expect(info.hasExternalGuardProcess, isTrue);
      expect(info.suggestedBackupPort, 27891);
    });

    test('skips conflict when port is already owned by running Mclash session', () async {
      final detector = AiShieldConflictDetector(
        tcpProbe: (_, _) async => true,
        canBindPort: (_) async => true,
      );
      final info = await detector.inspect(port: 27890, ownedByMclash: true);
      expect(info.hasConflict, isFalse);
    });

    test('bind failure without any listener is not treated as external conflict (TIME_WAIT)', () async {
      final detector = AiShieldConflictDetector(
        tcpProbe: (_, _) async => false,
        canBindPort: (_) async => false,
      );
      final info = await detector.inspect(port: 7890, ownedByMclash: false);
      expect(info.hasConflict, isFalse);
      expect(info.ownerLabel, isEmpty);
    });
  });

  group('AiShieldController Decisions A3 & A4', () {
    test('Decision A3: enabling AI Shield while stopped auto-starts Daily Proxy', () async {
      final fakeSetup = _FakeSetupAction();
      final container = ProviderContainer(
        overrides: [
          isStartProvider.overrideWith((_) => false),
          initProvider.overrideWithBuild((_, _) => true),
          currentProfileIdProvider.overrideWithBuild((_, _) => 1),
          profilesProvider.overrideWith(_TestProfiles.new),
          setupActionProvider.overrideWith(() => fakeSetup),
          smartProxyCandidatesProvider('US').overrideWith(
            (_) => const [
              SmartProxyCandidate(
                profileId: '1',
                groupName: 'PROXY',
                proxyName: 'US-Clean-01',
                countryCode: 'US',
              ),
            ],
          ),
          aiShieldConflictDetectorProvider.overrideWithValue(
            AiShieldConflictDetector(
              tcpProbe: (_, _) async => false,
              canBindPort: (_) async => true,
            ),
          ),
          aiShieldAuditServiceProvider.overrideWithValue(
            AiShieldAuditService(
              portProbe: (_, _) async => true,
              httpGet: (uri, {required proxyPort, required timeout}) async => (
                statusCode: 200,
                body: 'ip=198.51.100.10\nloc=US\n',
                latencyMs: 35,
              ),
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      final ok = await container.read(aiShieldControllerProvider).enableAiShield();
      expect(ok, isTrue);
      expect(fakeSetup.updateStatusCalls, 1);
      expect(fakeSetup.lastUpdateStatusArg, isTrue);
      expect(container.read(networkSettingProvider).systemProxy, isFalse);
      expect(container.read(patchClashConfigProvider).tun.enable, isTrue);
      expect(container.read(realTunEnableProvider), isTrue);
      expect(container.read(beginnerHomeProvider).preferredMode, 'deep');
    });

    test('Enabling AI Shield while in Daily mode atomically promotes to TUN and defers systemProxy disable', () async {
      final fakeSetup = _FakeSetupAction();
      final container = ProviderContainer(
        overrides: [
          isStartProvider.overrideWith((_) => true),
          initProvider.overrideWithBuild((_, _) => true),
          currentProfileIdProvider.overrideWithBuild((_, _) => 1),
          profilesProvider.overrideWith(_TestProfiles.new),
          setupActionProvider.overrideWith(() => fakeSetup),
          networkSettingProvider.overrideWithBuild(
            (_, _) => const NetworkProps(systemProxy: true),
          ),
          smartProxyCandidatesProvider('US').overrideWith(
            (_) => const [
              SmartProxyCandidate(
                profileId: '1',
                groupName: 'PROXY',
                proxyName: 'US-Clean-01',
                countryCode: 'US',
              ),
            ],
          ),
          aiShieldConflictDetectorProvider.overrideWithValue(
            AiShieldConflictDetector(
              tcpProbe: (_, _) async => false,
              canBindPort: (_) async => true,
            ),
          ),
          aiShieldAuditServiceProvider.overrideWithValue(
            AiShieldAuditService(
              portProbe: (_, _) async => true,
              httpGet: (uri, {required proxyPort, required timeout}) async => (
                statusCode: 200,
                body: 'ip=198.51.100.10\nloc=US\n',
                latencyMs: 35,
              ),
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      final ok = await container.read(aiShieldControllerProvider).enableAiShield();
      expect(ok, isTrue);
      // Kept systemProxy enabled during TUN privilege escalation to prevent packet drop!
      expect(fakeSetup.systemProxyDuringUpdateStatus, isTrue);
      // Switched off systemProxy and locked TUN once realTunEnable == true
      expect(container.read(networkSettingProvider).systemProxy, isFalse);
      expect(container.read(patchClashConfigProvider).tun.enable, isTrue);
      expect(container.read(realTunEnableProvider), isTrue);
      expect(container.read(beginnerHomeProvider).preferredMode, 'deep');
    });

    test('TUN authorization cancel/failure rolls back AI Shield cleanly and preserves active Daily mode', () async {
      final fakeSetup = _FakeSetupAction()..shouldFailTun = true;
      final container = ProviderContainer(
        overrides: [
          isStartProvider.overrideWith((_) => true),
          coreStatusProvider.overrideWithBuild((_, _) => CoreStatus.connected),
          initProvider.overrideWithBuild((_, _) => true),
          currentProfileIdProvider.overrideWithBuild((_, _) => 1),
          profilesProvider.overrideWith(_TestProfiles.new),
          setupActionProvider.overrideWith(() => fakeSetup),
          networkSettingProvider.overrideWithBuild(
            (_, _) => const NetworkProps(systemProxy: true),
          ),
          smartProxyCandidatesProvider('US').overrideWith(
            (_) => const [
              SmartProxyCandidate(
                profileId: '1',
                groupName: 'PROXY',
                proxyName: 'US-Clean-01',
                countryCode: 'US',
              ),
            ],
          ),
          aiShieldConflictDetectorProvider.overrideWithValue(
            AiShieldConflictDetector(
              tcpProbe: (_, _) async => false,
              canBindPort: (_) async => true,
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      final ok = await container.read(aiShieldControllerProvider).enableAiShield();
      expect(ok, isFalse);
      // AI Shield must NOT falsely report enabled when TUN failed!
      expect(container.read(aiShieldLiveSummaryProvider).enabled, isFalse);
      // Previous Daily proxy remains online without connectivity drop!
      expect(container.read(networkSettingProvider).systemProxy, isTrue);
      expect(container.read(patchClashConfigProvider).tun.enable, isFalse);
      expect(container.read(beginnerHomeProvider).preferredMode, 'daily');
    });

    test('Decision A4: failover backup scoring < B is automatically quarantined and excluded', () async {
      final fakeSetup = _FakeSetupAction();
      final container = ProviderContainer(
        overrides: [
          isStartProvider.overrideWith((_) => true),
          initProvider.overrideWithBuild((_, _) => true),
          currentProfileIdProvider.overrideWithBuild((_, _) => 1),
          profilesProvider.overrideWith(_TestProfiles.new),
          setupActionProvider.overrideWith(() => fakeSetup),
          beginnerHomeProvider.overrideWithBuild(
            (_, _) => const BeginnerHomeProps(
              aiShield: AiShieldConfig(allowSameCountryFailover: true),
              profiles: {
                '1': BeginnerProfilePreset(
                  lanes: [
                    ProxyLane(
                      scene: LaneScene.ai,
                      enable: true,
                      target: BeginnerProxyTarget(
                        groupName: 'PROXY',
                        proxyName: 'US-Clean-01',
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
                type: GroupType.Fallback,
                now: 'US-Dirty-Backup',
                all: [
                  Proxy(name: 'US-Clean-01', type: 'ss'),
                  Proxy(name: 'US-Dirty-Backup', type: 'ss'),
                  Proxy(name: 'REJECT', type: 'Reject'),
                ],
              ),
            ],
          ),
          smartProxyCandidatesProvider('US').overrideWith(
            (_) => const [
              SmartProxyCandidate(
                profileId: '1',
                groupName: 'PROXY',
                proxyName: 'US-Clean-01',
                countryCode: 'US',
              ),
              SmartProxyCandidate(
                profileId: '1',
                groupName: 'PROXY',
                proxyName: 'US-Dirty-Backup',
                countryCode: 'US',
              ),
            ],
          ),
          aiShieldAuditServiceProvider.overrideWithValue(
            AiShieldAuditService(
              portProbe: (_, _) async => true,
              httpGet: (uri, {required proxyPort, required timeout}) async {
                if (uri.host == 'api.ipapi.is') {
                  return (
                    statusCode: 200,
                    body: '''
                    {
                      "location": {"country_code": "US"},
                      "company": {"type": "hosting", "abuser_score": "0.025 (Elevated)"},
                      "asn": {"type": "hosting"},
                      "is_datacenter": true,
                      "is_vpn": true,
                      "is_proxy": true
                    }
                    ''',
                    latencyMs: 50,
                  );
                }
                return (
                  statusCode: 200,
                  body: 'ip=198.51.100.88\nloc=US\n',
                  latencyMs: 40,
                );
              },
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      container
          .read(activeLaneRoutesProvider.notifier)
          .replace(const {LaneScene.ai: 'Mclash-AI-Ingress'});
      expect(
        container.read(aiShieldVerifiedBackupsProvider(1)),
        contains('US-Dirty-Backup'),
      );

      final report = await container
          .read(aiShieldControllerProvider)
          .runAuditAndEnforceGate();
      expect(report, isNotNull);
      expect(report!.isFailoverEligible, isFalse);
      expect(
        container.read(aiShieldRuntimeProvider).quarantinedProxies,
        contains('US-Dirty-Backup'),
      );
      expect(
        container.read(aiShieldVerifiedBackupsProvider(1)),
        isNot(contains('US-Dirty-Backup')),
      );
      expect(fakeSetup.applyCheckedCalls, 1);
    });
  });

  group('Morewater UI & Navigation Redline Verification', () {
    test('Navigation registers PageLabel.aiShield right after PageLabel.home with custom ShieldIcon', () {
      final items = navigation.getItems(hasProxies: true, openLogs: true);
      expect(items[0].label, PageLabel.home);
      expect(items[1].label, PageLabel.aiShield);
      expect(items[1].icon, isA<MorewaterShieldIcon>());
    });

    testWidgets('AiShieldView renders Morewater 4-panel layout with zero SSAFE text', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1100, 1500));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            isStartProvider.overrideWith((_) => true),
            currentProfileIdProvider.overrideWithBuild((_, _) => 1),
            profilesProvider.overrideWith(_TestProfiles.new),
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
                          proxyName: 'US-Clean-01',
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
                  type: GroupType.Fallback,
                  now: 'US-Clean-01',
                  all: [
                    Proxy(name: 'US-Clean-01', type: 'ss'),
                    Proxy(name: 'REJECT', type: 'Reject'),
                  ],
                ),
              ],
            ),
          ],
          child: MaterialApp(
            theme: ThemeData.dark(useMaterial3: true),
            home: const MediaQuery(
              data: MediaQueryData(
                size: Size(1100, 1500),
                disableAnimations: true,
              ),
              child: AiShieldView(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('AI 护航'), findsWidgets);
      expect(find.byKey(const ValueKey('ai-master-toggle-btn')), findsOneWidget);
      expect(find.byKey(const ValueKey('ai-pillar-escort')), findsOneWidget);
      expect(find.byKey(const ValueKey('ai-fact-port')), findsOneWidget);
      expect(find.byKey(const ValueKey('ai-pillar-audit')), findsOneWidget);
      expect(find.byKey(const ValueKey('ai-pillar-apps')), findsOneWidget);
      expect(find.byKey(const ValueKey('ai-pillar-killswitch')), findsOneWidget);
      expect(find.byKey(const ValueKey('ai-pillar-telemetry')), findsOneWidget);
      expect(find.byKey(const ValueKey('ai-advanced-drawer')), findsOneWidget);
      expect(find.text('AI 软件实时连接去向'), findsOneWidget);
      expect(find.textContaining('路径待确认'), findsNothing);
      expect(find.byType(DropdownButton), findsNothing);

      // Click Kill-Switch fact cell -> 1-click direct drill-down into Defense sub-page
      await tester.tap(find.byKey(const ValueKey('ai-pillar-killswitch')));
      await tester.pumpAndSettle();
      expect(find.text('‹ 返回护航主页'), findsOneWidget);
      expect(find.text('驾驶舱总览'), findsOneWidget);
      expect(find.text('纯净度与 IP 体检'), findsOneWidget);
      expect(find.text('三层防线与选线'), findsOneWidget);
      expect(find.text('AI 应用与启动'), findsOneWidget);
      expect(find.text('四层遥测静默'), findsOneWidget);
      expect(find.text('动态日志与快照'), findsOneWidget);
      expect(find.text('同国高洁净备线自动接替'), findsNothing);
      expect(find.textContaining('严格单点锁定'), findsOneWidget);
      expect(find.textContaining(':27890'), findsWidgets);

      // Redline #2: Zero occurrence of "SSAFE" anywhere in UI text!
      for (final element in find.byType(Text).evaluate()) {
        final widget = element.widget as Text;
        final content = widget.data ?? widget.textSpan?.toPlainText() ?? '';
        expect(content.toUpperCase(), isNot(contains('SSAFE')));
      }
      for (final element in find.byType(SelectableText).evaluate()) {
        final widget = element.widget as SelectableText;
        final content = widget.data ?? widget.textSpan?.toPlainText() ?? '';
        expect(content.toUpperCase(), isNot(contains('SSAFE')));
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'AiShieldView numerical 3-stage pipeline renders zero overflow across standard/pro modes and narrow/wide viewports',
      (tester) async {
        for (final size in const [Size(1100, 900), Size(460, 880)]) {
          await tester.binding.setSurfaceSize(size);
          final container = ProviderContainer(
            overrides: [
              isStartProvider.overrideWith((_) => true),
              currentProfileIdProvider.overrideWithBuild((_, _) => 1),
              profilesProvider.overrideWith(_TestProfiles.new),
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
                            proxyName: 'US-Clean-01',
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
                    type: GroupType.Fallback,
                    now: 'REJECT',
                    all: [
                      Proxy(name: 'US-Clean-01', type: 'ss'),
                      Proxy(name: 'REJECT', type: 'Reject'),
                    ],
                  ),
                ],
              ),
            ],
          );
          addTearDown(container.dispose);

          container
              .read(activeLaneRoutesProvider.notifier)
              .replace(const {LaneScene.ai: 'Mclash-AI-Ingress'});

          await tester.pumpWidget(
            UncontrolledProviderScope(
              container: container,
              child: MaterialApp(
                theme: ThemeData.dark(useMaterial3: true),
                home: MediaQuery(
                  data: MediaQueryData(size: size, disableAnimations: true),
                  child: AiShieldView(key: ValueKey('view-${size.width}')),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(find.text('已熔断阻断'), findsOneWidget);
          expect(find.text('原节点连接中断，已自动锁死防止漏回直连'), findsOneWidget);
          expect(find.text('一键更换可用代理'), findsOneWidget);
          expect(tester.takeException(), isNull);

          // Expand Level-3 telemetry drawer without overflow on both wide and narrow viewports
          await tester.ensureVisible(
            find.byKey(const ValueKey('ai-advanced-drawer')),
          );
          await tester.tap(find.byKey(const ValueKey('ai-advanced-drawer')));
          await tester.pumpAndSettle();
          expect(find.text('双通道响应与稳定性示波仪'), findsOneWidget);
          expect(find.text('实时连接分流与防泄漏仪'), findsOneWidget);
          expect(tester.takeException(), isNull);

          // Navigate across capability sub-pages and return to overview with zero overflow
          final auditDetail = find.descendant(
            of: find.byKey(const ValueKey('ai-pillar-audit')),
            matching: find.text('详情 ›'),
          );
          await tester.ensureVisible(auditDetail);
          await tester.tap(auditDetail);
          await tester.pumpAndSettle();
          expect(find.text('12 项全链路纯净度与 IP 风控体检中心'), findsOneWidget);
          expect(tester.takeException(), isNull);

          await tester.tap(find.byKey(const ValueKey('ai-back-to-master-btn')));
          await tester.pumpAndSettle();
          final teleDetail = find.descendant(
            of: find.byKey(const ValueKey('ai-pillar-telemetry')),
            matching: find.text('详情 ›'),
          );
          await tester.ensureVisible(teleDetail);
          await tester.tap(teleDetail);
          await tester.pumpAndSettle();
          expect(find.text('一键关闭全部本机遥测'), findsOneWidget);
          expect(tester.takeException(), isNull);
        }
        await tester.binding.setSurfaceSize(null);
      },
    );

    testWidgets(
      'BeginnerHomeView renders live AI capsule (:27890 · US · 净度A+) and navigates to PageLabel.aiShield',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1200, 1200));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final container = ProviderContainer(
          overrides: [
            isStartProvider.overrideWith((_) => true),
            currentProfileIdProvider.overrideWithBuild((_, _) => 1),
            profilesProvider.overrideWith(_TestProfiles.new),
            beginnerHomeProvider.overrideWithBuild(
              (_, _) => const BeginnerHomeProps(
                profiles: {
                  '1': BeginnerProfilePreset(
                    daily: BeginnerProxyTarget(
                      groupName: 'PROXY',
                      proxyName: 'US-Clean-01',
                      countryCode: 'US',
                    ),
                    lanes: [
                      ProxyLane(
                        scene: LaneScene.ai,
                        enable: true,
                        target: BeginnerProxyTarget(
                          groupName: 'PROXY',
                          proxyName: 'US-Clean-01',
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
                  type: GroupType.Fallback,
                  now: 'US-Clean-01',
                  all: [
                    Proxy(name: 'US-Clean-01', type: 'ss'),
                    Proxy(name: 'REJECT', type: 'Reject'),
                  ],
                ),
              ],
            ),
          ],
        );
        addTearDown(container.dispose);

        container
            .read(activeLaneRoutesProvider.notifier)
            .replace(const {LaneScene.ai: 'Mclash-AI-Ingress'});
        container
            .read(aiShieldRuntimeProvider.notifier)
            .recordAuditReport(
              AiShieldAuditReport(
                checkedAt: DateTime(2026, 11, 30),
                proxyName: 'US-Clean-01',
                port: 27890,
                channelStatus: AiShieldChannelStatus.protecting,
                domainChecks: const [],
                purity: const AiPuritySummary(
                  score: 96,
                  tier: AiPurityTier.aPlus,
                  lineTypeLabel: '原生家宽',
                  regionLabel: 'US · 合规支持区',
                  countryCode: 'US',
                  supportedRegion: true,
                  sourceNote: '内存核验',
                ),
              ),
            );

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
              home: MediaQuery(
                data: const MediaQueryData(
                  size: Size(1200, 1200),
                  disableAnimations: true,
                ),
                child: Builder(
                  builder: (ctx) {
                    globalState.measure = Measure.of(ctx, 1.0);
                    globalState.theme = CommonTheme.of(ctx, 1.0);
                    return const BeginnerHomeView();
                  },
                ),
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 700));

        expect(find.text(':27890 · US · 净度A+'), findsOneWidget);
        final detailBtn = find.byKey(const ValueKey('home-ai-shield-detail-entry'));
        expect(detailBtn, findsOneWidget);
        await tester.tap(detailBtn);
        await tester.pump();
        expect(container.read(currentPageLabelProvider), PageLabel.aiShield);
      },
    );

    test(
      'TUN + AI Shield synergy: UDP 443 QUIC is rejected even when dedicated ingress is disabled, and TUN+Global triggers explicit yellow warning',
      () {
        final rawConfig = <String, dynamic>{};
        final ruleProviders = <String, dynamic>{};
        final groups = <dynamic>[];
        final validProxyNames = <String>{'DIRECT', 'REJECT', 'US-Clean-01'};

        final compiled = injectAiShieldConfig(
          aiLane: const ProxyLane(
            scene: LaneScene.ai,
            enable: true,
            target: BeginnerProxyTarget(
              groupName: 'Proxy',
              proxyName: 'US-Clean-01',
              countryCode: 'US',
            ),
            extraDomains: ['custom-ai.example'],
          ),
          shieldConfig: const AiShieldConfig(
            dedicatedIngressEnabled: false,
            pinBrowserAuthDomains: true,
          ),
          outboundMode: Mode.rule,
          rawConfig: rawConfig,
          ruleProviders: ruleProviders,
          groups: groups,
          validProxyNames: validProxyNames,
          verifiedBackupProxies: const [],
          providerPathBuilder: (t, u) => '/tmp/$t/$u',
        );

        expect(
          compiled.topRules,
          contains('AND,((NETWORK,UDP),(DST-PORT,443),(DOMAIN-SUFFIX,claude.ai)),REJECT'),
        );
        expect(
          compiled.topRules,
          contains('AND,((NETWORK,UDP),(DST-PORT,443),(DOMAIN-SUFFIX,custom-ai.example)),REJECT'),
        );
        expect(
          compiled.topRules.any((r) => r.startsWith('AND,((NETWORK,UDP),(DST-PORT,443),(RULE-SET,')),
          isTrue,
        );

        // Verify Cockpit detects TUN + Mode.global bypass hazard instead of false-greening
        final container = ProviderContainer(
          overrides: [
            currentProfileIdProvider.overrideWithValue(1),
            runTimeProvider.overrideWithValue(1000),
            realTunEnableProvider.overrideWithBuild((_, _) => true),
            patchClashConfigProvider.overrideWithValue(
              defaultClashConfig.copyWith(mode: Mode.global).copyWith.tun(enable: true),
            ),
            beginnerHomeProvider.overrideWithValue(
              const BeginnerHomeProps(
                profiles: {
                  '1': BeginnerProfilePreset(
                    lanes: [
                      ProxyLane(
                        scene: LaneScene.ai,
                        enable: true,
                        target: BeginnerProxyTarget(
                          groupName: 'Proxy',
                          proxyName: 'US-Clean-01',
                          countryCode: 'US',
                        ),
                      ),
                    ],
                  ),
                },
              ),
            ),
            groupsProvider.overrideWithValue([
              const Group(
                name: 'Mclash-AI-Ingress',
                type: GroupType.Fallback,
                now: 'US-Clean-01',
                all: [
                  Proxy(name: 'US-Clean-01', type: 'Trojan'),
                  Proxy(name: 'REJECT', type: 'Reject'),
                ],
              ),
            ]),
            activeLaneRoutesProvider.overrideWithBuild(
              (_, _) => const {LaneScene.ai: 'Mclash-AI-Ingress'},
            ),
          ],
        );
        addTearDown(container.dispose);

        final cockpit = container.read(aiCockpitComputedProvider);
        expect(cockpit.light, AiTrafficLight.yellow);
        expect(
          cockpit.diagnosis.primaryCauses.any((c) => c.id == 'tun_non_rule_mode'),
          isTrue,
        );
      },
    );

    test(
      'makeRealProfileTask in Mode.global stages YAML mode=rule while keeping :27890 hard-locked via listener.proxy, and dead-node probe trips circuitBroken',
      () async {
        final prepared = await makeRealProfileTask(
          MakeRealProfileState(
            profilesPath: '/tmp/profiles',
            profileId: 1,
            rawConfig: {
              'proxies': [
                {'name': 'US-Clean-01', 'type': 'trojan', 'server': '1.2.3.4', 'port': 443},
              ],
              'proxy-groups': [
                {'name': 'Proxy', 'type': 'select', 'proxies': ['US-Clean-01']},
              ],
              'rules': ['MATCH,Proxy'],
            },
            realPatchConfig: defaultClashConfig.copyWith(mode: Mode.global),
            overrideDns: false,
            appendSystemDns: false,
            proxyGroups: const [],
            rules: const [],
            addedRules: const [],
            defaultUA: 'Mclash',
            lanes: const [
              ProxyLane(
                scene: LaneScene.ai,
                enable: true,
                target: BeginnerProxyTarget(
                  groupName: 'Proxy',
                  proxyName: 'US-Clean-01',
                  countryCode: 'US',
                ),
              ),
            ],
            aiShield: const AiShieldConfig(
              dedicatedIngressEnabled: true,
              dedicatedPort: 27890,
              blockAgentTelemetryDomains: true,
            ),
          ),
        );

        // Staged mode is 'rule' for safe GLOBAL bootstrap, YET listener MUST use 'proxy: Mclash-AI-Ingress' (not 'rule')!
        expect(prepared.yaml, contains('mode: "rule"'));
        expect(prepared.yaml, contains('proxy: "Mclash-AI-Ingress"'));
        expect(prepared.yaml, isNot(contains('rule: "mclash-ai-ingress"')));

        // Runtime dead-node circuit breaker: when all real members of Mclash-AI-Ingress have delay <= 0,
        // Cockpit immediately flips to red circuitBroken even if mihomo Fallback.now still reports US-Clean-01!
        final deadContainer = ProviderContainer(
          overrides: [
            currentProfileIdProvider.overrideWithValue(1),
            runTimeProvider.overrideWithValue(1000),
            delayDataSourceProvider.overrideWithBuild(
              (_, _) => {
                defaultTestUrl: {'US-Clean-01': -1},
              },
            ),
            beginnerHomeProvider.overrideWithValue(
              const BeginnerHomeProps(
                profiles: {
                  '1': BeginnerProfilePreset(
                    lanes: [
                      ProxyLane(
                        scene: LaneScene.ai,
                        enable: true,
                        target: BeginnerProxyTarget(
                          groupName: 'Proxy',
                          proxyName: 'US-Clean-01',
                          countryCode: 'US',
                        ),
                      ),
                    ],
                  ),
                },
              ),
            ),
            groupsProvider.overrideWithValue([
              const Group(
                name: 'Mclash-AI-Ingress',
                type: GroupType.Fallback,
                now: 'US-Clean-01',
                all: [
                  Proxy(name: 'US-Clean-01', type: 'Trojan'),
                  Proxy(name: 'REJECT', type: 'Reject'),
                ],
              ),
            ]),
            activeLaneRoutesProvider.overrideWithBuild(
              (_, _) => const {LaneScene.ai: 'Mclash-AI-Ingress'},
            ),
          ],
        );
        addTearDown(deadContainer.dispose);

        final deadSummary = deadContainer.read(aiShieldLiveSummaryProvider);
        expect(deadSummary.status, AiShieldChannelStatus.circuitBroken);
        final deadCockpit = deadContainer.read(aiCockpitComputedProvider);
        expect(deadCockpit.light, AiTrafficLight.red);
        expect(deadCockpit.circuitTripped, isTrue);
      },
    );

    test(
      'Emergency Kill Switch compiles REJECT + DNS rcode://refused, and auto-cutoff trips on IP region leak & DNS leak',
      () async {
        // 1. Compiler locks both TCP/UDP (REJECT) and AI DNS (rcode://refused) when emergencyKillSwitch is true
        final rawConfig = <String, dynamic>{
          'proxies': [
            {'name': 'US-Clean-01', 'type': 'ss'},
          ],
          'proxy-groups': <Map<String, dynamic>>[],
          'dns': {
            'enable': true,
            'enhanced-mode': 'fake-ip',
            'fake-ip-filter': ['+.lan', '+.openai.com', '*.claude.ai'],
          },
        };
        final groups = <dynamic>[];
        final res = injectAiShieldConfig(
          aiLane: const ProxyLane(
            scene: LaneScene.ai,
            enable: true,
            target: BeginnerProxyTarget(
              groupName: 'PROXY',
              proxyName: 'US-Clean-01',
              countryCode: 'US',
            ),
          ),
          shieldConfig: const AiShieldConfig(
            emergencyKillSwitch: true,
            killSwitchReason: '手动开启一键断网锁死',
          ),
          outboundMode: Mode.rule,
          rawConfig: rawConfig,
          ruleProviders: <String, dynamic>{},
          groups: groups,
          validProxyNames: {'US-Clean-01'},
          verifiedBackupProxies: const [],
          providerPathBuilder: (t, u) => '/tmp/$t',
        );
        expect(res.isCircuitBroken, isTrue);
        final aiGroup = groups.firstWhere(
          (g) => g is Map && g['name'] == res.groupName,
        ) as Map;
        expect(aiGroup['proxies'], ['REJECT']);
        final dnsMap = rawConfig['dns'] as Map;
        final nsPolicy = dnsMap['nameserver-policy'] as Map;
        expect(nsPolicy['+.openai.com'], 'rcode://refused');
        expect(nsPolicy['+.claude.ai'], 'rcode://refused');
        expect(
          List<String>.from(dnsMap['fake-ip-filter'] as List),
          isNot(contains('+.openai.com')),
        );

        // 1b. Turning strictFailClosed OFF cleanly disables hard REJECT cutoff and falls back to main proxy group
        final softRaw = <String, dynamic>{
          'proxies': [
            {'name': 'US-Clean-01', 'type': 'ss'},
          ],
          'proxy-groups': [
            {
              'name': 'PROXY',
              'type': 'select',
              'proxies': ['US-Clean-01'],
            },
          ],
        };
        final softGroups = List<dynamic>.from(softRaw['proxy-groups'] as List);
        final softRes = injectAiShieldConfig(
          aiLane: const ProxyLane(
            scene: LaneScene.ai,
            enable: true,
            target: BeginnerProxyTarget(
              groupName: 'PROXY',
              proxyName: 'Missing-Node',
              countryCode: 'US',
            ),
          ),
          shieldConfig: const AiShieldConfig(strictFailClosed: false),
          outboundMode: Mode.rule,
          rawConfig: softRaw,
          ruleProviders: <String, dynamic>{},
          groups: softGroups,
          validProxyNames: {'US-Clean-01', 'PROXY'},
          verifiedBackupProxies: const [],
          providerPathBuilder: (t, u) => '/tmp/$t',
        );
        expect(softRes.isCircuitBroken, isFalse);
        final softAiGroup = softGroups.firstWhere(
          (g) => g is Map && g['name'] == softRes.groupName,
        ) as Map;
        expect(softAiGroup['proxies'], ['PROXY']);
        expect(
          softAiGroup['empty-fallback'],
          'US-Clean-01',
          reason:
              'Mihomo parser.go:81 forbids proxy-groups in empty-fallback; must resolve to leaf proxy or REJECT',
        );

        // 1c. Pinned leaf node with strictFailClosed: false keeps proxy-group in proxies tail while pinning empty-fallback to leaf
        final pinnedSoftGroups = <dynamic>[
          {
            'name': '🚀 节点选择',
            'type': 'select',
            'proxies': ['🇺🇸洛杉矶家宽 IP ①'],
          },
        ];
        final pinnedSoftRes = injectAiShieldConfig(
          aiLane: const ProxyLane(
            scene: LaneScene.ai,
            enable: true,
            target: BeginnerProxyTarget(
              groupName: '🚀 节点选择',
              proxyName: '🇺🇸洛杉矶家宽 IP ①',
              countryCode: 'US',
            ),
          ),
          shieldConfig: const AiShieldConfig(strictFailClosed: false),
          outboundMode: Mode.rule,
          rawConfig: <String, dynamic>{
            'proxies': [
              {'name': '🇺🇸洛杉矶家宽 IP ①', 'type': 'ss'},
            ],
            'proxy-groups': pinnedSoftGroups,
          },
          ruleProviders: <String, dynamic>{},
          groups: pinnedSoftGroups,
          validProxyNames: {'🇺🇸洛杉矶家宽 IP ①', '🚀 节点选择'},
          verifiedBackupProxies: const [],
          providerPathBuilder: (t, u) => '/tmp/$t',
        );
        final pinnedSoftGroup = pinnedSoftGroups.firstWhere(
          (g) => g is Map && g['name'] == pinnedSoftRes.groupName,
        ) as Map;
        expect(pinnedSoftGroup['proxies'], ['🇺🇸洛杉矶家宽 IP ①', '🚀 节点选择']);
        expect(pinnedSoftGroup['empty-fallback'], '🇺🇸洛杉矶家宽 IP ①');
        expect(
          () => assertAiShieldInvariants(
            rawConfig: const <String, dynamic>{},
            groups: [
              ...pinnedSoftGroups.where((g) => (g as Map)['name'] != pinnedSoftRes.groupName),
              {
                ...pinnedSoftGroup,
                'empty-fallback': '🚀 节点选择',
              },
            ],
            groupName: pinnedSoftRes.groupName,
            dedicatedIngressEnabled: false,
            expectedPort: 27890,
            strictFailClosed: false,
          ),
          throwsStateError,
        );

        // 2. Deterministic IP & DNS leak detector covers HK/CN leak, cross-country split, direct_dns fail, and TUN direct leak
        expect(
          detectAutoLeakCutoffReason(report: null, tunDirectLeak: true),
          contains('DNS 旁路泄露'),
        );
        expect(
          detectAutoLeakCutoffReason(
            report: null,
            sandboxAudit: AiSandboxAuditSnapshot(
              checkedAt: DateTime(2026, 12, 2),
              sandboxEnabled: true,
              sandboxInstalled: true,
              allowLocalhostDev: true,
              passCount: 3,
              warnCount: 0,
              failCount: 1,
              summary: 'DNS fail',
              checks: const [
                AiSandboxCheckItem(
                  id: 'direct_dns',
                  title: '本机 DNS 阻断实测',
                  state: 'fail',
                  headline: '未阻断',
                  detail: 'DNS leaked',
                ),
              ],
            ),
          ),
          contains('DNS 直连旁路泄露'),
        );

        // 3. runAuditAndEnforceGate automatically engages Kill Switch + severs active connections when IP leaks to HK
        final fakeSetup = _FakeSetupAction();
        final trackingCore = _TrackingKillCore();
        final container = ProviderContainer(
          overrides: [
            aiShieldCoreProvider.overrideWithValue(
              CoreController.test(trackingCore),
            ),
            isStartProvider.overrideWith((_) => true),
            setupActionProvider.overrideWith(() => fakeSetup),
            currentProfileIdProvider.overrideWithBuild((_, _) => 1),
            profilesProvider.overrideWith(_TestProfiles.new),
            groupsProvider.overrideWithBuild(
              (_, _) => const [
                Group(
                  name: 'Mclash-AI-Ingress',
                  type: GroupType.Fallback,
                  now: 'US-Clean-01',
                  all: [
                    Proxy(name: 'US-Clean-01', type: 'ss'),
                    Proxy(name: 'REJECT', type: 'Reject'),
                  ],
                ),
              ],
            ),
            aiShieldAuditServiceProvider.overrideWithValue(
              AiShieldAuditService(
                portProbe: (_, _) async => true,
                httpGet: (uri, {required proxyPort, required timeout}) async {
                  if (uri.host == 'api.ipapi.is') {
                    return (
                      statusCode: 200,
                      body: '{"location": {"country_code": "HK"}, "is_datacenter": true}',
                      latencyMs: 35,
                    );
                  }
                  return (
                    statusCode: 200,
                    body: 'ip=203.0.113.77\nloc=HK\ncolo=HKG\n',
                    latencyMs: 30,
                  );
                },
              ),
            ),
          ],
        );
        addTearDown(() {
          CoreController.resetInstance();
          container.dispose();
        });

        container.read(beginnerHomeProvider.notifier).update(
          (s) => s.copyWith(
            profiles: const {
              '1': BeginnerProfilePreset(
                lanes: [
                  ProxyLane(
                    scene: LaneScene.ai,
                    enable: true,
                    target: BeginnerProxyTarget(
                      groupName: 'PROXY',
                      proxyName: 'US-Clean-01',
                      countryCode: 'US',
                    ),
                  ),
                ],
              ),
            },
          ),
        );

        await container.read(aiShieldControllerProvider).runAuditAndEnforceGate();
        final cfgAfterLeak = container.read(aiShieldConfigProvider);
        expect(cfgAfterLeak.emergencyKillSwitch, isTrue);
        expect(cfgAfterLeak.killSwitchReason, contains('HK'));
        expect(fakeSetup.applyCheckedCalls, greaterThanOrEqualTo(1));
        expect(trackingCore.closeConnectionsCalls, 1);
      },
    );

    testWidgets(
      'AiShieldView renders One-Click Kill Switch button and toggles manual lock cleanly',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1180, 960));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final fakeSetup = _FakeSetupAction();
        final trackingCore = _TrackingKillCore();
        final container = ProviderContainer(
          overrides: [
            aiShieldCoreProvider.overrideWithValue(
              CoreController.test(trackingCore),
            ),
            isStartProvider.overrideWith((_) => true),
            setupActionProvider.overrideWith(() => fakeSetup),
            currentProfileIdProvider.overrideWithBuild((_, _) => 1),
            profilesProvider.overrideWith(_TestProfiles.new),
            groupsProvider.overrideWithBuild(
              (_, _) => const [
                Group(
                  name: 'Mclash-AI-Ingress',
                  type: GroupType.Fallback,
                  now: 'US-Clean-01',
                  all: [
                    Proxy(name: 'US-Clean-01', type: 'ss'),
                    Proxy(name: 'REJECT', type: 'Reject'),
                  ],
                ),
              ],
            ),
          ],
        );
        addTearDown(() {
          CoreController.resetInstance();
          container.dispose();
        });

        container.read(beginnerHomeProvider.notifier).update(
          (s) => s.copyWith(
            aiShield: const AiShieldConfig(autoVerifyPurityOnSwitch: false),
            profiles: const {
              '1': BeginnerProfilePreset(
                lanes: [
                  ProxyLane(
                    scene: LaneScene.ai,
                    enable: true,
                    target: BeginnerProxyTarget(
                      groupName: 'PROXY',
                      proxyName: 'US-Clean-01',
                      countryCode: 'US',
                    ),
                  ),
                ],
              ),
            },
          ),
        );

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: ThemeData.dark(useMaterial3: true),
              home: const MediaQuery(
                data: MediaQueryData(
                  size: Size(1180, 960),
                  disableAnimations: true,
                ),
                child: AiShieldView(),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Top bar keeps clean single Master CTA; manual cutoff test lives inside Pillar ③ (自动断网保护)
        expect(
          find.byKey(const ValueKey('ai-emergency-kill-switch-btn')),
          findsNothing,
        );
        await tester.tap(find.byKey(const ValueKey('ai-pillar-killswitch')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('ai-emergency-kill-switch-btn')),
          findsOneWidget,
        );
        expect(find.text('应急手动断流锁死测试'), findsOneWidget);

        // Engage emergency cutoff -> locks AI traffic & DNS and severs open connections
        await tester.tap(
          find.byKey(const ValueKey('ai-emergency-kill-switch-btn')),
        );
        await tester.pumpAndSettle();
        expect(container.read(aiShieldConfigProvider).emergencyKillSwitch, isTrue);
        expect(trackingCore.closeConnectionsCalls, 1);
        expect(find.text('1 秒恢复联网'), findsOneWidget);

        // Return to Cockpit overview -> Hero Card shows prominent kill-switch rescue CTA
        await tester.tap(find.byKey(const ValueKey('ai-back-to-master-btn')));
        await tester.pumpAndSettle();
        expect(
          find.text('已开启紧急断流锁死 · AI 流量与 DNS 100% 阻断保护中'),
          findsOneWidget,
        );
        expect(find.text('已自动跳闸保护'), findsOneWidget);

        // Tap Disengage -> restores normal AI protection cleanly
        await tester.tap(find.byKey(const ValueKey('ai-master-toggle-btn')));
        await tester.pumpAndSettle();
        expect(container.read(aiShieldConfigProvider).emergencyKillSwitch, isFalse);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'v7 Cockpit merges dedicated+tunFakeIp into binary safe flow and surfaces 1-click legacy/timezone actions',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1180, 960));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final container = ProviderContainer(
          overrides: [
            isStartProvider.overrideWith((_) => true),
            currentProfileIdProvider.overrideWithBuild((_, _) => 1),
            profilesProvider.overrideWith(_TestProfiles.new),
            groupsProvider.overrideWithBuild(
              (_, _) => const [
                Group(
                  name: 'Mclash-AI-Ingress',
                  type: GroupType.Fallback,
                  now: '洛杉矶家宽 IP 108.241.85.47',
                  all: [
                    Proxy(name: '洛杉矶家宽 IP 108.241.85.47', type: 'socks5'),
                    Proxy(name: 'REJECT', type: 'Reject'),
                  ],
                ),
              ],
            ),
          ],
        );
        addTearDown(container.dispose);

        container.read(beginnerHomeProvider.notifier).update(
          (s) => s.copyWith(
            aiShield: const AiShieldConfig(autoVerifyPurityOnSwitch: false),
            profiles: const {
              '1': BeginnerProfilePreset(
                lanes: [
                  ProxyLane(
                    scene: LaneScene.ai,
                    enable: true,
                    target: BeginnerProxyTarget(
                      groupName: 'PROXY',
                      proxyName: '洛杉矶家宽 IP 108.241.85.47',
                      countryCode: 'US',
                    ),
                  ),
                ],
              ),
            },
          ),
        );

        container.read(aiShieldRuntimeProvider.notifier).recordHostSnapshot(
          const AiHostProtectionSnapshot(
            dedicatedPort: 27890,
            dedicatedPortOpen: true,
            desktopTakeoverActive: true,
            hasBackupManifest: true,
            backupEntryCount: 2,
            legacyBackupDetected: false,
            legacyBackupImported: false,
            shellBlockInstalled: true,
            installedCount: 4,
            runningCount: 2,
            protectedCount: 4,
            pendingRestartCount: 0,
            overallScore: 96,
            headline: '正常',
            timeZoneId: 'America/Los_Angeles',
            autoTimeZoneActive: false,
            sockets: AiHostSocketSummary(
              dedicated: 3,
              tunFakeIp: 2,
              everyday: 1,
              offGuard: 0,
              total: 6,
            ),
            agents: [],
          ),
        );

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: ThemeData.dark(useMaterial3: true),
              home: const MediaQuery(
                data: MediaQueryData(
                  size: Size(1180, 960),
                  disableAnimations: true,
                ),
                child: AiShieldView(),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // 3 dedicated + 2 tunFakeIp = 5 safe sockets; 1 legacy socket -> 1-click guide CTA
        expect(find.text('已走 AI 专线 5'), findsOneWidget);
        expect(find.text('待切入旧会话 1'), findsOneWidget);
        expect(find.text('查看并切入旧连接'), findsOneWidget);
        expect(find.textContaining('路径待确认'), findsNothing);

        // When timezone is unaligned (Asia/Shanghai vs US exit), Hero Card promotes 1-click TZ alignment CTA
        container.read(aiShieldRuntimeProvider.notifier).recordHostSnapshot(
          const AiHostProtectionSnapshot(
            dedicatedPort: 27890,
            dedicatedPortOpen: true,
            desktopTakeoverActive: true,
            hasBackupManifest: true,
            backupEntryCount: 2,
            legacyBackupDetected: false,
            legacyBackupImported: false,
            shellBlockInstalled: true,
            installedCount: 4,
            runningCount: 2,
            protectedCount: 4,
            pendingRestartCount: 0,
            overallScore: 96,
            headline: '正常',
            timeZoneId: 'Asia/Shanghai',
            autoTimeZoneActive: true,
            sockets: AiHostSocketSummary(
              dedicated: 5,
              tunFakeIp: 0,
              everyday: 0,
              offGuard: 0,
              total: 5,
            ),
            agents: [],
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('一键对齐出口时区'), findsOneWidget);
        expect(find.textContaining('108.241.*.*'), findsWidgets);
        expect(find.textContaining('108.241.85.47'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    test(
      'v0.9.15 guards: OrderedMap DNS priority, dual-stack TUN IPv6 capture, full IPv6 redaction, and whitespace-tolerant residential parser',
      () async {
        // 1. Whitespace-padded & space-mixed residential inputs trim cleanly
        final spaced = parseAiCustomProxyInput(
          ' 154.23.45.67 : 5868 : user01 : pass01 ',
        );
        expect(spaced.entry, isNotNull);
        expect(spaced.entry!.proxyConfig['username'], 'user01');
        expect(spaced.entry!.proxyConfig['password'], 'pass01');

        final spaceMixed = parseAiCustomProxyInput(
          '154.23.45.67:5868 user02 pass02',
        );
        expect(spaceMixed.entry, isNotNull);
        expect(spaceMixed.entry!.proxyConfig['username'], 'user02');
        expect(spaceMixed.entry!.proxyConfig['password'], 'pass02');

        // 2. Compressed IPv6 redaction leaves zero trailing hex segments exposed
        final redacted = AiShieldAuditService.redactPlaintextIp(
          'exit=2408:8207:1a2b::dead:beef backup=2400::cafe',
        );
        expect(redacted, isNot(contains('dead:beef')));
        expect(redacted, isNot(contains('cafe')));

        // 3. OrderedMap DNS priority puts custom host & AI rules BEFORE subscription geosite:!cn, plus TUN IPv6 capture
        final domainHome = parseAiCustomProxyInput(
          'socks5://u:p@home-gw.openai.com:1080#US-ISP',
          countryCodeOverride: 'US',
          relayViaDailyOverride: false,
        ).entry!;

        final prepared = await makeRealProfileTask(
          MakeRealProfileState(
            profilesPath: '/tmp/mclash-v0915-test',
            profileId: 1,
            rawConfig: {
              'proxies': [
                {'name': 'US-Clean-01', 'type': 'ss', 'server': '198.51.100.1', 'port': 443},
              ],
              'proxy-groups': [
                {'name': 'PROXY', 'type': 'select', 'proxies': ['US-Clean-01']},
              ],
              'dns': {
                'enable': true,
                'enhanced-mode': 'fake-ip',
                'nameserver': ['https://doh.pub/dns-query'],
                'nameserver-policy': {
                  'geosite:geolocation-!cn': 'https://airport-leak.example/dns-query',
                },
                'fake-ip-filter': ['*', 'geosite:geolocation-!cn', '+.lan'],
              },
              'rules': ['MATCH,PROXY'],
            },
            realPatchConfig: defaultClashConfig.copyWith(
              ipv6: false,
              tun: defaultTun.copyWith(enable: true),
            ),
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
                  proxyName: domainHome.name,
                  countryCode: 'US',
                ),
              ),
            ],
            aiShield: AiShieldConfig(customProxies: [domainHome]),
          ),
        );

        final doc = loadYaml(prepared.yaml) as YamlMap;
        expect(doc['ipv6'], isTrue);
        final tun = doc['tun'] as YamlMap;
        expect(tun['mtu'], 1500);
        expect(
          List<String>.from(tun['inet6-address'] as List),
          equals(['fdfe:dcba:9876::1/126']),
        );
        final dns = doc['dns'] as YamlMap;
        expect(dns['ipv6'], isFalse);
        final policyKeys = (dns['nameserver-policy'] as YamlMap).keys
            .map((k) => k.toString())
            .toList();
        final idxCustom = policyKeys.indexOf('home-gw.openai.com');
        final idxClaude = policyKeys.indexOf('+.claude.ai');
        final idxRuleSet = policyKeys.indexOf('rule-set:mclash-AI-aicn');
        final idxAirport = policyKeys.indexOf('geosite:geolocation-!cn');
        expect(idxCustom, greaterThanOrEqualTo(0));
        expect(idxCustom, lessThan(idxClaude));
        expect(idxClaude, lessThan(idxRuleSet));
        expect(idxRuleSet, lessThan(idxAirport));

        final rules = List<String>.from(doc['rules'] as List);
        final idxCnTelecomV6 = rules.indexOf('IP-CIDR6,240e::/18,DIRECT,no-resolve');
        final idxRejectAllV6 = rules.indexOf('IP-CIDR6,::/0,REJECT,no-resolve');
        expect(idxCnTelecomV6, greaterThanOrEqualTo(0));
        expect(idxRejectAllV6, greaterThan(idxCnTelecomV6));
        expect(
          List<String>.from(dns['fake-ip-filter'] as List),
          isNot(contains('*')),
        );
      },
    );

    test(
      'v0.9.16 cross-platform subscription import: tempFilePath stays inside homeDirPath and external files stage safely without escaping data root',
      () async {
        final prevDataDir = appPath.dataDir;
        final prevTempDir = appPath.tempDir;
        final isolatedRoot = await Directory.systemTemp.createTemp(
          'mclash-v0916-root-',
        );
        final externalTemp = await Directory.systemTemp.createTemp(
          'mclash-v0916-local-temp-',
        );
        addTearDown(() async {
          appPath.dataDir = prevDataDir;
          appPath.tempDir = prevTempDir;
          CoreController.resetInstance();
          await isolatedRoot.delete(recursive: true);
          await externalTemp.delete(recursive: true);
        });

        // Simulate Windows split directories: AppData\Roaming\com.follow\mclash vs AppData\Local\Temp
        appPath.dataDir = Completer<Directory>()..complete(isolatedRoot);
        appPath.tempDir = Completer<Directory>()..complete(externalTemp);

        final generatedTemp = await appPath.tempFilePath;
        expect(generatedTemp.startsWith(isolatedRoot.path), isTrue);
        expect(generatedTemp.startsWith(externalTemp.path), isFalse);

        final trackingCore = _TrackingKillCore();
        final testController = CoreController.test(trackingCore);

        // External file with old mtime (> 5 hours ago) must have mtime refreshed upon staging
        // and stay inside isolatedRoot/temp before validateConfig!
        final externalYaml = File('${externalTemp.path}/downloaded-sub.yaml');
        await externalYaml.writeAsString('proxies: []\nrules:\n  - MATCH,DIRECT\n');
        await externalYaml.setLastModified(
          DateTime.now().subtract(const Duration(hours: 5)),
        );
        final err = await testController.validateConfig(externalYaml.path);
        expect(err, isEmpty);
        expect(trackingCore.lastValidatedPath, isNotNull);
        expect(
          trackingCore.lastValidatedPath!.startsWith(isolatedRoot.path),
          isTrue,
          reason: 'Core must only ever receive paths inside homeDirPath data root',
        );
        // Staged file is cleaned up immediately after validation
        expect(await File(trackingCore.lastValidatedPath!).exists(), isFalse);
      },
    );

    test(
      'Scheme A security & state-machine guards: strips untrusted inbound keys, forces Mode.rule on emergency kill-switch, and blocks double-tap re-entrancy',
      () async {
        // 1. Untrusted subscription inbound keys are stripped before compilation while Mclash :27890 stays intact
        final prepared = await makeRealProfileTask(
          const MakeRealProfileState(
            profilesPath: '/tmp/mclash-scheme-a-test',
            profileId: 1,
            rawConfig: {
              'tunnels': ['tcp/udp,127.0.0.1:6553,10.0.0.1:80,PROXY'],
              'tuic-server': {'enable': true, 'listen': '0.0.0.0:8443'},
              'iptables': {'enable': true},
              'listeners': [
                {'name': 'rogue-in', 'type': 'mixed', 'port': 29999, 'listen': '0.0.0.0'},
              ],
              'dns': {
                'enable': true,
                'listen': '0.0.0.0:1053',
                'nameserver': ['https://doh.pub/dns-query'],
              },
              'proxies': [
                {'name': 'US-Clean-01', 'type': 'ss', 'server': '198.51.100.1', 'port': 443},
              ],
              'proxy-groups': [
                {'name': 'PROXY', 'type': 'select', 'proxies': ['US-Clean-01']},
              ],
              'rules': ['MATCH,PROXY'],
            },
            realPatchConfig: defaultClashConfig,
            overrideDns: false,
            appendSystemDns: false,
            proxyGroups: [],
            rules: [],
            addedRules: [],
            defaultUA: 'MclashTest/1.0',
            lanes: [
              ProxyLane(
                scene: LaneScene.ai,
                enable: true,
                target: BeginnerProxyTarget(
                  groupName: 'PROXY',
                  proxyName: 'US-Clean-01',
                  countryCode: 'US',
                ),
              ),
            ],
            aiShield: AiShieldConfig(),
          ),
        );
        final compiled = loadYaml(prepared.yaml) as YamlMap;
        expect(compiled.containsKey('tunnels'), isFalse);
        expect(compiled.containsKey('tuic-server'), isFalse);
        expect(compiled.containsKey('iptables'), isFalse);
        expect((compiled['dns'] as YamlMap).containsKey('listen'), isFalse);
        final listeners = List<YamlMap>.from(compiled['listeners'] as List);
        expect(listeners, hasLength(1));
        expect(listeners.single['name'], 'mclash-ai-ingress');
        expect(listeners.single['listen'], '127.0.0.1');

        // 2. Emergency Kill-Switch forces Mode.direct -> Mode.rule so TUN traffic cannot bypass REJECT rules
        final trackingCore = _TrackingKillCore();
        final container = ProviderContainer(
          overrides: [
            aiShieldCoreProvider.overrideWithValue(
              CoreController.test(trackingCore),
            ),
          ],
        );
        addTearDown(() {
          container.dispose();
          CoreController.resetInstance();
        });

        container
            .read(patchClashConfigProvider.notifier)
            .update((s) => s.copyWith(mode: Mode.direct));
        await container
            .read(aiShieldControllerProvider)
            .engageEmergencyKillSwitch();
        expect(container.read(patchClashConfigProvider).mode, Mode.rule);
      },
    );

    test(
      'disengageEmergencyKillSwitch self-heals stale sandbox & suppresses infinite re-cutoff loop on healthy US exit',
      () async {
        var syncCalls = 0;
        final stubbornSandboxBridge = _StubbornSandboxHostBridge(
          onSync: () => syncCalls++,
        );
        final fakeSetup = _FakeSetupAction();
        final trackingCore = _TrackingKillCore();
        final container = ProviderContainer(
          overrides: [
            aiHostProtectionBridgeProvider.overrideWithValue(
              stubbornSandboxBridge,
            ),
            aiShieldCoreProvider.overrideWithValue(
              CoreController.test(trackingCore),
            ),
            isStartProvider.overrideWith((_) => true),
            setupActionProvider.overrideWith(() => fakeSetup),
            currentProfileIdProvider.overrideWithBuild((_, _) => 1),
            profilesProvider.overrideWith(_TestProfiles.new),
            groupsProvider.overrideWithBuild(
              (_, _) => const [
                Group(
                  name: 'Mclash-AI-Ingress',
                  type: GroupType.Fallback,
                  now: 'US-Clean-01',
                  all: [
                    Proxy(name: 'US-Clean-01', type: 'ss'),
                    Proxy(name: 'REJECT', type: 'Reject'),
                  ],
                ),
              ],
            ),
            aiShieldAuditServiceProvider.overrideWithValue(
              AiShieldAuditService(
                portProbe: (_, _) async => true,
                httpGet: (uri, {required proxyPort, required timeout}) async {
                  if (uri.host == 'api.ipapi.is') {
                    return (
                      statusCode: 200,
                      body:
                          '{"location": {"country_code": "US"}, "is_datacenter": false}',
                      latencyMs: 32,
                    );
                  }
                  return (
                    statusCode: 200,
                    body: 'ip=198.51.100.25\nloc=US\ncolo=LAX\n',
                    latencyMs: 28,
                  );
                },
              ),
            ),
          ],
        );
        addTearDown(() {
          container.dispose();
          CoreController.resetInstance();
        });

        container.read(beginnerHomeProvider.notifier).update(
          (s) => s.copyWith(
            profiles: const {
              '1': BeginnerProfilePreset(
                lanes: [
                  ProxyLane(
                    scene: LaneScene.ai,
                    enable: true,
                    target: BeginnerProxyTarget(
                      groupName: 'PROXY',
                      proxyName: 'US-Clean-01',
                      countryCode: 'US',
                    ),
                  ),
                ],
              ),
            },
            aiShield: s.aiShield.copyWith(
              strictFailClosed: true,
              autoVerifyPurityOnSwitch: true,
              emergencyKillSwitch: true,
              killSwitchReason: '检测到本机 DNS 直连旁路泄露（防本机 DNS 泄露未通过）',
            ),
          ),
        );

        final ok = await container
            .read(aiShieldControllerProvider)
            .disengageEmergencyKillSwitch();
        expect(ok, isTrue);
        // Allow post-disengage unawaited audit to complete.
        await Future<void>.delayed(const Duration(milliseconds: 80));
        expect(syncCalls, greaterThanOrEqualTo(1));
        expect(
          container.read(aiShieldConfigProvider).emergencyKillSwitch,
          isFalse,
        );
      },
    );

    test(
      'v0.9.20 domestic split-tunneling & zero-leak coexistence: heals blocked 1.1.1.1 nameserver, keeps Taobao/Xiaohongshu/Bilibili/WeChat/Stype DIRECT, and isolates AI DNS & routes',
      () async {
        final prepared = await makeRealProfileTask(
          MakeRealProfileState(
            profilesPath: '/tmp/mclash-v0920-profiles',
            profileId: 20261204,
            rawConfig: {
              'proxies': [
                {
                  'name': 'US-Residential-01',
                  'type': 'socks5',
                  'server': '198.51.100.25',
                  'port': 1080,
                },
              ],
              'proxy-groups': [
                {
                  'name': '🚀 节点选择',
                  'type': 'select',
                  'proxies': ['US-Residential-01'],
                },
              ],
              'dns': {
                'enable': true,
                'respect-rules': false,
                'enhanced-mode': 'fake-ip',
                'nameserver': [
                  'https://1.1.1.1/dns-query',
                  'https://dns.google/dns-query',
                ],
                'default-nameserver': ['8.8.8.8'],
              },
              'rules': ['MATCH,🚀 节点选择'],
            },
            realPatchConfig: const PatchClashConfig(
              mode: Mode.rule,
              ipv6: false,
              tun: Tun(enable: true),
            ),
            overrideDns: false,
            appendSystemDns: false,
            proxyGroups: const [],
            rules: const [],
            addedRules: const [],
            defaultUA: 'MclashTest/0.9.20',
            lanes: const [
              ProxyLane(
                scene: LaneScene.ai,
                enable: true,
                target: BeginnerProxyTarget(
                  groupName: '🚀 节点选择',
                  proxyName: 'US-Residential-01',
                  countryCode: 'US',
                ),
              ),
            ],
            aiShield: const AiShieldConfig(),
          ),
        );

        final doc = loadYaml(prepared.yaml) as YamlMap;
        final dns = doc['dns'] as YamlMap;
        final nameservers = List<String>.from(dns['nameserver'] as List);
        final defaultNs = List<String>.from(dns['default-nameserver'] as List);
        // 1) Dead unproxied overseas DoH resolvers are automatically bound to #🚀 节点选择
        //    (preventing both GFW timeout AND ip.net.coffee general DNS leaks to 223.5.5.5!),
        //    while domestic domains resolve directly via nameserver-policy (doh.pub / alidns).
        expect(nameservers, isNot(contains('https://1.1.1.1/dns-query')));
        expect(nameservers, isNot(contains('https://dns.google/dns-query')));
        expect(
          nameservers,
          everyElement(contains('#🚀 节点选择')),
        );
        expect(defaultNs, contains('223.5.5.5'));
        expect(defaultNs, isNot(contains('8.8.8.8')));

        // 2) AI DNS stays 100% locked inside encrypted #Mclash-AI-Ingress tunnel,
        //    and domestic domains use doh.pub / alidns via nameserver-policy
        final policy = dns['nameserver-policy'] as YamlMap;
        expect(
          List<String>.from(policy['+.weixin.qq.com'] as List),
          contains('https://doh.pub/dns-query'),
        );
        expect(
          List<String>.from(policy['+.claude.ai'] as List),
          everyElement(contains('#Mclash-AI-Ingress')),
        );
        expect(
          List<String>.from(policy['+.openai.com'] as List),
          everyElement(contains('#Mclash-AI-Ingress')),
        );

        // 3) Fake-IP filter exempts WeChat MMTLS & Stype/Volcengine real-time ASR/LLM
        final fakeIpFilter = List<String>.from(dns['fake-ip-filter'] as List);
        expect(fakeIpFilter, contains('+.weixin.qq.com'));
        expect(fakeIpFilter, contains('+.qpic.cn'));
        expect(fakeIpFilter, contains('+.volces.com'));
        expect(fakeIpFilter, contains('openspeech.bytedance.com'));
        expect(fakeIpFilter, isNot(contains('+.claude.ai')));

        // 4) AI rules precede domestic rules; Taobao/Xiaohongshu/Bilibili/WeChat/Stype & CN fallback precede MATCH
        final rules = List<String>.from(doc['rules'] as List);
        final idxClaude = rules.indexOf('DOMAIN-SUFFIX,claude.ai,Mclash-AI-Ingress');
        final idxTaobao = rules.indexOf('DOMAIN-SUFFIX,taobao.com,DIRECT');
        final idxXhs = rules.indexOf('DOMAIN-SUFFIX,xiaohongshu.com,DIRECT');
        final idxBili = rules.indexOf('DOMAIN-SUFFIX,bilibili.com,DIRECT');
        final idxWeChat = rules.indexOf('DOMAIN-SUFFIX,weixin.qq.com,DIRECT');
        final idxStype = rules.indexOf('DOMAIN,openspeech.bytedance.com,DIRECT');
        final idxCnTld = rules.indexOf('DOMAIN-SUFFIX,cn,DIRECT');
        final idxMatch = rules.indexOf('MATCH,🚀 节点选择');
        expect(idxClaude, greaterThan(0));
        expect(idxTaobao, greaterThan(idxClaude));
        expect(idxXhs, greaterThan(idxClaude));
        expect(idxBili, greaterThan(idxClaude));
        expect(idxWeChat, greaterThan(idxClaude));
        expect(idxStype, greaterThan(idxClaude));
        expect(idxCnTld, greaterThan(idxClaude));
        expect(idxMatch, greaterThan(idxStype));
      },
    );

    test(
      'v0.9.20 timezone & cross-platform Claude privacy integration: maps multi-country timezones and persists Claude cloud privacy confirmation',
      () async {
        expect(isCompliantOverseasTimeZone('America/Los_Angeles'), isTrue);
        expect(isCompliantOverseasTimeZone('Asia/Tokyo'), isTrue);
        expect(isCompliantOverseasTimeZone('Asia/Singapore'), isTrue);
        expect(isCompliantOverseasTimeZone('Europe/London'), isTrue);
        expect(isCompliantOverseasTimeZone('Pacific Standard Time'), isTrue);
        expect(isCompliantOverseasTimeZone('Asia/Shanghai'), isFalse);
        expect(isCompliantOverseasTimeZone('China Standard Time'), isFalse);
        expect(inferAiCountryFromTimeZone('Asia/Tokyo'), 'JP');
        expect(inferAiCountryFromTimeZone('Asia/Singapore'), 'SG');
        expect(recommendedTimeZoneForCountry('JP'), 'Asia/Tokyo');
        expect(recommendedTimeZoneForCountry('SG'), 'Asia/Singapore');

        final prevDataDir = appPath.dataDir;
        final tempRoot = await Directory.systemTemp.createTemp('mclash-v0920-host-');
        addTearDown(() async {
          appPath.dataDir = prevDataDir;
          await tempRoot.delete(recursive: true);
        });
        appPath.dataDir = Completer<Directory>()..complete(tempRoot);

        const bridge = Phase1HostProtectionBridge();
        final snap1 = await bridge.queryStatus(port: 27890, everydayPort: 7892);
        expect(snap1, isNotNull);
        expect(snap1!.agents, isNotEmpty);
        final claudeBefore = snap1.agents.firstWhere((a) => a.id == 'claudeCode');
        expect(claudeBefore.manualPathTitle, contains('claude.ai'));
        expect(claudeBefore.manualConfirmed, isFalse);

        final confirmRes = await bridge.confirmManualPrivacy(
          agentId: 'claudeCode',
          confirmed: true,
        );
        expect(confirmRes.ok, isTrue);

        final snap2 = await bridge.queryStatus(port: 27890, everydayPort: 7892);
        final claudeAfter = snap2!.agents.firstWhere((a) => a.id == 'claudeCode');
        expect(claudeAfter.manualConfirmed, isTrue);
      },
    );

    test(
      'v0.9.20 Codex connectivity & airport split resilience: pins openai.org OAuth domains, enforces rcode://refused bypass on circuit break, and never false-trips kill-switch on compliant JP/US airport unlock',
      () async {
        // 1) Airport compliant JP/US multi-region unlock keeps Codex/Claude alive (null cutoff),
        //    while any restricted region (HK/CN) still immediately trips kill-switch!
        final compliantAuditSvc = AiShieldAuditService(
          portProbe: (_, _) async => true,
          httpGet: (uri, {required proxyPort, required timeout}) async {
            if (uri.host == 'api.ipapi.is') {
              return (
                statusCode: 200,
                body: '{"location": {"country_code": "JP"}, "is_datacenter": true}',
                latencyMs: 30,
              );
            }
            if (uri.host == 'chatgpt.com') {
              return (
                statusCode: 200,
                body: 'ip=198.51.100.200\nloc=US\ncolo=LAX\n',
                latencyMs: 32,
              );
            }
            return (
              statusCode: 200,
              body: 'ip=203.0.113.88\nloc=JP\ncolo=NRT\n',
              latencyMs: 28,
            );
          },
        );
        final compliantSplitReport = await compliantAuditSvc.runAudit(
          port: 27890,
          currentGroupExit: 'SSRDOG-JP-01',
          dedicatedIngressEnabled: true,
          allowAnonymousPurityCheck: true,
          isNonRuleMode: false,
        );
        expect(detectAutoLeakCutoffReason(report: compliantSplitReport), isNull);

        final leakedHkAuditSvc = AiShieldAuditService(
          portProbe: (_, _) async => true,
          httpGet: (uri, {required proxyPort, required timeout}) async {
            if (uri.host == 'api.ipapi.is') {
              return (
                statusCode: 200,
                body: '{"location": {"country_code": "JP"}, "is_datacenter": true}',
                latencyMs: 30,
              );
            }
            if (uri.host == 'chatgpt.com') {
              return (
                statusCode: 200,
                body: 'ip=203.0.113.99\nloc=HK\ncolo=HKG\n',
                latencyMs: 18,
              );
            }
            return (
              statusCode: 200,
              body: 'ip=203.0.113.88\nloc=JP\ncolo=NRT\n',
              latencyMs: 28,
            );
          },
        );
        final leakedHkSplitReport = await leakedHkAuditSvc.runAudit(
          port: 27890,
          currentGroupExit: 'SSRDOG-JP-01',
          dedicatedIngressEnabled: true,
          allowAnonymousPurityCheck: true,
          isNonRuleMode: false,
        );
        expect(
          detectAutoLeakCutoffReason(report: leakedHkSplitReport),
          contains('HK'),
        );

        // 2) openai.org OAuth domain binding + circuit-break fake-ip-filter rcode://refused enforcement
        final normalPrepared = await makeRealProfileTask(
          MakeRealProfileState(
            profilesPath: '/tmp/mclash-v0920-codex',
            profileId: 99,
            rawConfig: {
              'proxies': [
                {'name': 'JP-01', 'type': 'socks5', 'server': '198.51.100.88', 'port': 1080},
              ],
              'proxy-groups': [
                {'name': 'PROXY', 'type': 'select', 'proxies': ['JP-01']},
              ],
              'dns': {'enable': true, 'enhanced-mode': 'fake-ip'},
              'rules': ['MATCH,PROXY'],
            },
            realPatchConfig: const PatchClashConfig(mode: Mode.rule, tun: Tun(enable: true)),
            overrideDns: false,
            appendSystemDns: false,
            proxyGroups: const [],
            rules: const [],
            addedRules: const [],
            defaultUA: 'MclashTest/0.9.20',
            lanes: const [
              ProxyLane(
                scene: LaneScene.ai,
                enable: true,
                target: BeginnerProxyTarget(
                  groupName: 'PROXY',
                  proxyName: 'JP-01',
                  countryCode: 'JP',
                ),
              ),
            ],
            aiShield: const AiShieldConfig(),
          ),
        );
        final normalDoc = loadYaml(normalPrepared.yaml) as YamlMap;
        final normalPolicy = (normalDoc['dns'] as YamlMap)['nameserver-policy'] as YamlMap;
        expect(normalPolicy['+.openai.org'], isNotNull);
        expect(normalPolicy['+.auth.api.openai.org'], isNotNull);
        final normalRules = List<String>.from(normalDoc['rules'] as List);
        expect(normalRules, contains('DOMAIN-SUFFIX,openai.org,Mclash-AI-Ingress'));
        expect(normalRules, contains('DOMAIN-SUFFIX,auth.api.openai.org,Mclash-AI-Ingress'));

        final brokenPrepared = await makeRealProfileTask(
          MakeRealProfileState(
            profilesPath: '/tmp/mclash-v0920-codex',
            profileId: 99,
            rawConfig: {
              'proxies': [
                {'name': 'JP-01', 'type': 'socks5', 'server': '198.51.100.88', 'port': 1080},
              ],
              'proxy-groups': [
                {'name': 'PROXY', 'type': 'select', 'proxies': ['JP-01']},
              ],
              'dns': {'enable': true, 'enhanced-mode': 'fake-ip'},
              'rules': ['MATCH,PROXY'],
            },
            realPatchConfig: const PatchClashConfig(mode: Mode.rule, tun: Tun(enable: true)),
            overrideDns: false,
            appendSystemDns: false,
            proxyGroups: const [],
            rules: const [],
            addedRules: const [],
            defaultUA: 'MclashTest/0.9.20',
            lanes: const [
              ProxyLane(
                scene: LaneScene.ai,
                enable: true,
                target: BeginnerProxyTarget(
                  groupName: 'PROXY',
                  proxyName: 'JP-01',
                  countryCode: 'JP',
                ),
              ),
            ],
            aiShield: const AiShieldConfig(
              emergencyKillSwitch: true,
              killSwitchReason: '手动断流测试',
            ),
          ),
        );
        final brokenDns = (loadYaml(brokenPrepared.yaml) as YamlMap)['dns'] as YamlMap;
        expect((brokenDns['nameserver-policy'] as YamlMap)['+.chatgpt.com'], 'rcode://refused');
        expect((brokenDns['nameserver-policy'] as YamlMap)['+.openai.org'], 'rcode://refused');
        expect(List<String>.from(brokenDns['fake-ip-filter'] as List), isNot(contains('+.chatgpt.com')));
      },
    );

    test(
      'v0.9.21 Windows TUN promotes legacy mixed stack to gvisor and registers firewall allow rules',
      () {
        const legacyTun = Tun(enable: true, stack: TunStack.mixed);
        final winRealTun = legacyTun.getRealTun(
          RouteMode.config,
          isWindowsOverride: true,
        );
        expect(winRealTun.stack, TunStack.gvisor);
        expect(winRealTun.autoRoute, isTrue);
        expect(winRealTun.strictRoute, isTrue);

        // Explicit system stack chosen by an advanced user is preserved.
        const explicitSystemTun = Tun(enable: true, stack: TunStack.system);
        expect(
          explicitSystemTun
              .getRealTun(RouteMode.config, isWindowsOverride: true)
              .stack,
          TunStack.system,
        );

        final ps = Windows.buildWindowsServiceRegistrationPowerShell(
          serviceName: appHelperService,
          helperExePath: r'C:\Program Files\Mclash\MclashHelperService.exe',
          coreExePath: r'C:\Program Files\Mclash\FlClashCore.exe',
          serviceAlreadyPresent: false,
        );
        expect(ps, contains("netsh.exe advfirewall firewall add rule name='Mclash Core' dir=in action=allow"));
        expect(ps, contains("netsh.exe advfirewall firewall add rule name='Mclash Core' dir=out action=allow"));
      },
    );

    test(
      'v0.9.21 full Agent domain matrix routes Antigravity/OAuth/Turnstile/Codex/Cursor via Mclash-AI-Ingress even on MATCH,DIRECT bootstrap and strips parent fake-ip-filter wildcards',
      () async {
        final prepared = await makeRealProfileTask(
          MakeRealProfileState(
            profilesPath: '/tmp/profiles',
            profileId: 99,
            rawConfig: {
              'mixed-port': 7890,
              'mode': 'rule',
              'dns': {
                'enable': true,
                'enhanced-mode': 'fake-ip',
                'fake-ip-filter': [
                  '+.googleapis.com',
                  'geosite:google',
                  'geosite:openai',
                  '+.lan',
                ],
                'nameserver': ['https://doh.pub/dns-query'],
              },
              'proxies': [
                {
                  'name': 'US-Resi-01',
                  'type': 'socks5',
                  'server': '198.51.100.10',
                  'port': 1080,
                },
              ],
              'proxy-groups': [
                {
                  'name': 'PROXY',
                  'type': 'select',
                  'proxies': ['DIRECT'],
                },
              ],
              'rule-providers': {
                'gemini': {
                  'type': 'http',
                  'behavior': 'classical',
                  'url': 'https://example.com/ruleset/gemini.yaml',
                  'path': './ruleset/gemini.yaml',
                },
                'github': {
                  'type': 'http',
                  'behavior': 'classical',
                  'url': 'https://example.com/ruleset/github.yaml',
                  'path': './ruleset/github.yaml',
                },
              },
              'rules': ['RULE-SET,microsoft,DIRECT', 'MATCH,DIRECT'],
            },
            realPatchConfig: const PatchClashConfig(
              mode: Mode.rule,
              tun: Tun(enable: true),
            ),
            overrideDns: false,
            appendSystemDns: false,
            proxyGroups: const [],
            rules: const [],
            addedRules: [
              Rule.parse('DOMAIN-SUFFIX,cncf.io,PROXY'),
            ],
            defaultUA: 'FlClash',
            lanes: const [
              ProxyLane(
                scene: LaneScene.ai,
                enable: true,
                target: BeginnerProxyTarget(
                  groupName: 'Mclash-AI-Ingress',
                  proxyName: 'US-Resi-01',
                  countryCode: 'US',
                ),
              ),
            ],
            aiShield: const AiShieldConfig(),
          ),
        );

        final doc = loadYaml(prepared.yaml) as YamlMap;
        final rules = List<String>.from(doc['rules'] as List);
        for (final host in const [
          'daily-cloudcode-pa.googleapis.com',
          'cloudcode-pa.googleapis.com',
          'autopush-cloudcode-pa.googleapis.com',
          'antigravity-pa.googleapis.com',
          'cloudaicompanion.googleapis.com',
          'aiplatform.googleapis.com',
          'oauth2.googleapis.com',
          'accounts.google.com',
          'anthropic.auth0.com',
          'challenges.cloudflare.com',
          'chatgpt.site',
          'chatgpt-team.site',
          'chatgpt.livekit.cloud',
          'oaisidekickupdates.blob.core.windows.net',
          'openaiapi-site.azureedge.net',
          'cursorapi.com',
          'windsurf.com',
          'githubcopilot.com',
          'copilot-proxy.githubusercontent.com',
          'github.com',
          'githubusercontent.com',
          'githubassets.com',
          'ghcr.io',
          'github-cloud.s3.amazonaws.com',
          'awesome-dsh-plugin.com',
          'npmjs.org',
          'api.statsig.com',
          'events.statsigapi.net',
          'featuregates.org',
          'stripe.com',
        ]) {
          final aiIdx = rules.indexOf('DOMAIN-SUFFIX,$host,Mclash-AI-Ingress');
          final msIdx = rules.indexOf('RULE-SET,microsoft,DIRECT');
          expect(
            aiIdx,
            greaterThanOrEqualTo(0),
            reason: '$host must route to Mclash-AI-Ingress above MATCH,DIRECT',
          );
          expect(
            aiIdx,
            lessThan(msIdx),
            reason: '$host must precede RULE-SET,microsoft,DIRECT',
          );
        }
        // Subscription's existing gemini & github rule-providers are automatically elevated to Mclash-AI-Ingress
        expect(rules, contains('RULE-SET,gemini,Mclash-AI-Ingress'));
        expect(rules, contains('RULE-SET,github,Mclash-AI-Ingress'));
        // Broad non-AI Google & domestic DeepSeek LLM domains must NOT be sucked into metered residential AI proxy
        expect(rules, isNot(contains('DOMAIN-SUFFIX,youtube.com,Mclash-AI-Ingress')));
        expect(rules, isNot(contains('DOMAIN-SUFFIX,google.com,Mclash-AI-Ingress')));
        expect(rules, isNot(contains('DOMAIN-SUFFIX,deepseek.com,Mclash-AI-Ingress')));
        // Windows .exe telemetry process blocks must exist
        expect(
          rules,
          contains(
            'AND,((DOMAIN,play.googleapis.com),(PROCESS-NAME,language_server_windows_x64.exe)),REJECT',
          ),
        );
        expect(
          rules,
          contains(
            'AND,((DOMAIN,play.googleapis.com),(PROCESS-NAME,Antigravity.exe)),REJECT',
          ),
        );
        // cncf.io custom rule must NOT accidentally delete DOMAIN-SUFFIX,cn,DIRECT
        expect(rules, contains('DOMAIN-SUFFIX,cn,DIRECT'));

        // Parent wildcards +.googleapis.com and geosite:google must be stripped from fake-ip-filter
        final dns = doc['dns'] as YamlMap;
        final fakeFilter = List<String>.from(dns['fake-ip-filter'] as List);
        expect(fakeFilter, isNot(contains('+.googleapis.com')));
        expect(fakeFilter, isNot(contains('geosite:google')));
        expect(fakeFilter, isNot(contains('geosite:openai')));
        expect(fakeFilter, contains('+.lan'));
      },
    );

    test(
      'v0.9.21 residential same-IP sibling priority & grade isolation prevents 38.114.x.x datacenter drift',
      () {
        final container = ProviderContainer(
          overrides: [
            currentProfileIdProvider.overrideWithValue(1),
            smartProxyCandidatesProvider('US').overrideWith(
              (_) => const [
                SmartProxyCandidate(
                  profileId: '1',
                  groupName: '🇺🇸洛杉矶家宽 IP ①',
                  proxyName: '🇺🇸洛杉矶家宽 IP 108.241.85.47 ①',
                  countryCode: 'US',
                ),
                SmartProxyCandidate(
                  profileId: '1',
                  groupName: '🇺🇸洛杉矶家宽 IP ①',
                  proxyName: '🇺🇸洛杉矶家宽 IP 108.241.85.47 ②',
                  countryCode: 'US',
                ),
                SmartProxyCandidate(
                  profileId: '1',
                  groupName: '🇺🇸洛杉矶家宽 IP ②',
                  proxyName: '🇺🇸洛杉矶家宽 IP 108.241.85.47 ③',
                  countryCode: 'US',
                ),
                SmartProxyCandidate(
                  profileId: '1',
                  groupName: '🇺🇸洛杉矶原生 IP ①',
                  proxyName: '🇺🇸洛杉矶原生 IP 38.114.89.22 ①',
                  countryCode: 'US',
                ),
                SmartProxyCandidate(
                  profileId: '1',
                  groupName: '🇺🇸洛杉矶原生 IP ①',
                  proxyName: '🇺🇸洛杉矶原生 IP 38.114.90.122 ②',
                  countryCode: 'US',
                ),
              ],
            ),
            beginnerHomeProvider.overrideWithValue(
              const BeginnerHomeProps(
                aiShield: AiShieldConfig(allowSameCountryFailover: true),
                profiles: {
                  '1': BeginnerProfilePreset(
                    lanes: [
                      ProxyLane(
                        scene: LaneScene.ai,
                        enable: true,
                        target: BeginnerProxyTarget(
                          groupName: '🇺🇸洛杉矶家宽 IP ①',
                          proxyName: '🇺🇸洛杉矶家宽 IP 108.241.85.47 ①',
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

        final backups = container.read(aiShieldVerifiedBackupsProvider(1));
        expect(
          backups,
          equals([
            '🇺🇸洛杉矶家宽 IP 108.241.85.47 ②',
            '🇺🇸洛杉矶家宽 IP 108.241.85.47 ③',
          ]),
        );
        expect(backups, isNot(contains('🇺🇸洛杉矶原生 IP 38.114.89.22 ①')));
        expect(backups, isNot(contains('🇺🇸洛杉矶原生 IP 38.114.90.122 ②')));
      },
    );

    test(
      'v0.9.21 startup grace avoids false circuitBroken, 2-strike absorbs single probe blip, and kill-switch closes only AI sockets',
      () async {
        final selectiveCore = _SelectiveKillCore();
        final testCore = CoreController.test(selectiveCore);
        final fakeSetup = _FakeSetupAction();
        var auditCallCount = 0;

        final container = ProviderContainer(
          overrides: [
            aiShieldCoreProvider.overrideWithValue(testCore),
            currentProfileIdProvider.overrideWithValue(1),
            profilesProvider.overrideWith(_TestProfiles.new),
            runTimeProvider.overrideWithValue(1000),
            setupActionProvider.overrideWith(() => fakeSetup),
            groupsProvider.overrideWithValue(const []),
            aiShieldAuditServiceProvider.overrideWithValue(
              AiShieldAuditService(
                httpGet: (uri, {required proxyPort, required timeout}) async {
                  if (uri.host == 'api.ipapi.is') {
                    auditCallCount++;
                    // Probe #1 returns transient restricted HK; Probe #2 (retry) returns clean US!
                    final isTransientBlip = auditCallCount == 1;
                    return (
                      statusCode: 200,
                      body: isTransientBlip
                          ? '{"location": {"country_code": "HK"}, "is_datacenter": false}'
                          : '{"location": {"country_code": "US"}, "is_datacenter": false}',
                      latencyMs: 25,
                    );
                  }
                  return (
                    statusCode: 200,
                    body: 'ip=198.51.100.8\nloc=US\ncolo=LAX\n',
                    latencyMs: 20,
                  );
                },
              ),
            ),
          ],
        );
        addTearDown(() {
          CoreController.resetInstance();
          container.dispose();
        });

        container.read(beginnerHomeProvider.notifier).update(
          (s) => s.copyWith(
            profiles: const {
              '1': BeginnerProfilePreset(
                lanes: [
                  ProxyLane(
                    scene: LaneScene.ai,
                    enable: true,
                    target: BeginnerProxyTarget(
                      groupName: 'PROXY',
                      proxyName: 'US-Clean-01',
                      countryCode: 'US',
                    ),
                  ),
                ],
              ),
            },
          ),
        );

        // 1) During startup/reload grace window when groupsProvider is still empty, status stays starting (not circuitBroken)
        container.read(aiShieldRuntimeProvider.notifier).markTransitionGrace();
        expect(
          container.read(aiShieldLiveSummaryProvider).status,
          AiShieldChannelStatus.starting,
        );

        // 2) Single transient restricted-region probe blip is absorbed on 2nd confirmation probe
        await container.read(aiShieldControllerProvider).runAuditAndEnforceGate();
        expect(auditCallCount, 2);
        expect(container.read(aiShieldConfigProvider).emergencyKillSwitch, isFalse);

        // 3) Manual engageEmergencyKillSwitch surgically closes ONLY AI connections, sparing WeChat & SSH
        await container.read(aiShieldControllerProvider).engageEmergencyKillSwitch();
        expect(container.read(aiShieldConfigProvider).emergencyKillSwitch, isTrue);
        expect(selectiveCore.globalCloseAllCalls, 0);
        expect(
          selectiveCore.closedConnectionIds,
          unorderedEquals(['conn-ai-claude', 'conn-ai-antigravity']),
        );
        expect(selectiveCore.closedConnectionIds, isNot(contains('conn-wechat')));
        expect(selectiveCore.closedConnectionIds, isNot(contains('conn-ssh')));
      },
    );

    test(
      'v0.9.26 AnyTLS anti-zombie tuning, ad-reject rule sanitization, humanized profile error, and dormant profile silence',
      () async {
        // 1) AnyTLS zombie idle-session clamping + RULE-SET,ads,🚀 节点选择 -> REJECT in makeRealProfileTask
        final prepared = await makeRealProfileTask(
          MakeRealProfileState(
            profilesPath: '/tmp/mclash-v0926-test',
            profileId: 1,
            rawConfig: {
              'proxies': [
                {
                  'name': 'US-AnyTLS-Resi-01',
                  'type': 'anytls',
                  'server': '198.51.100.47',
                  'port': 21005,
                  'password': 'secret',
                  'min-idle-session': 1,
                  'idle-session-timeout': 300,
                  'idle-session-check-interval': 30,
                },
                {
                  'name': 'US-AnyTLS-Tight',
                  'type': 'anytls',
                  'server': '198.51.100.48',
                  'port': 21004,
                  'password': 'secret',
                  'min-idle-session': 0,
                  'idle-session-timeout': 45,
                  'idle-session-check-interval': 12,
                },
                {
                  'name': 'US-SS-Keep',
                  'type': 'ss',
                  'server': '198.51.100.49',
                  'port': 443,
                },
              ],
              'proxy-groups': [
                {
                  'name': '🚀 节点选择',
                  'type': 'select',
                  'proxies': ['US-AnyTLS-Resi-01', 'DIRECT'],
                },
                {
                  'name': '🛑 广告拦截',
                  'type': 'select',
                  'proxies': ['REJECT', 'DIRECT'],
                },
                {
                  'name': 'Download Group',
                  'type': 'select',
                  'proxies': ['US-AnyTLS-Resi-01'],
                },
              ],
              'rules': [
                'RULE-SET,ads,🚀 节点选择',
                'RULE-SET,advertising,Download Group',
                'RULE-SET,adblock,🛑 广告拦截',
                'RULE-SET,hijacking,🚀 节点选择',
                'GEOSITE,category-ads-all,🚀 节点选择',
                'MATCH,🚀 节点选择',
              ],
            },
            realPatchConfig: const PatchClashConfig(mode: Mode.rule),
            overrideDns: false,
            appendSystemDns: false,
            proxyGroups: const [],
            rules: const [],
            addedRules: [Rule.parse('RULE-SET,hijacking,🚀 节点选择')],
            defaultUA: 'FlClash',
            lanes: const [],
            aiShield: const AiShieldConfig(),
          ),
        );

        final doc = loadYaml(prepared.yaml) as YamlMap;
        final proxies = (doc['proxies'] as YamlList).cast<YamlMap>().toList();
        final resi01 = proxies.singleWhere(
          (p) => p['name'] == 'US-AnyTLS-Resi-01',
        );
        expect(resi01['min-idle-session'], 0);
        expect(resi01['idle-session-timeout'], 60);
        expect(resi01['idle-session-check-interval'], 15);

        final tight = proxies.singleWhere(
          (p) => p['name'] == 'US-AnyTLS-Tight',
        );
        expect(tight['min-idle-session'], 0);
        expect(tight['idle-session-timeout'], 45);
        expect(tight['idle-session-check-interval'], 12);

        final rules = List<String>.from(doc['rules'] as List);
        expect(rules, contains('RULE-SET,ads,REJECT'));
        expect(
          rules,
          contains('RULE-SET,advertising,REJECT'),
          reason: '"Download Group" contains substring "ad" in "download" and must NOT be mistaken for an ad group',
        );
        expect(
          rules,
          contains('RULE-SET,adblock,🛑 广告拦截'),
          reason: 'Dedicated ad policy selector group must stay user-toggleable',
        );
        expect(
          rules,
          contains('RULE-SET,hijacking,🚀 节点选择'),
          reason: 'Explicit user addedRules override must be respected',
        );
        expect(rules, contains('GEOSITE,category-ads-all,REJECT'));

        // 2) Humanized validation error replaces raw Go !!str mojibake dump while keeping real syntax errors
        expect(
          ProfileExtension.humanizeValidationMessage(
            'yaml: unmarshal errors:\n  line 1: cannot unmarshal !!str `檢測...` into config.RawConfig',
            'SSRDOG',
          ),
          '订阅「SSRDOG」返回了非 Clash 配置文本（可能已过期或链接失效）',
        );
        expect(
          ProfileExtension.humanizeValidationMessage(
            'yaml: line 12: mapping values are not allowed in this context',
            'Custom.yaml',
          ),
          'yaml: line 12: mapping values are not allowed in this context',
        );

        // 3) autoUpdateProfiles polls ONLY active profile (3) + failover backup profile (2), skipping dormant profile (1)
        final updatedIds = <int>[];
        final container = ProviderContainer(
          overrides: [
            currentProfileIdProvider.overrideWithBuild((_, _) => 3),
            profilesProvider.overrideWith(_ThreeProfilesFixture.new),
            profilesActionProvider.overrideWith(
              () => _TrackingProfilesAction(updatedIds),
            ),
          ],
        );
        addTearDown(container.dispose);
        container.read(beginnerHomeProvider.notifier).update(
          (s) => s.copyWith(
            profiles: const {
              '3': BeginnerProfilePreset(
                deep: BeginnerProxyTarget(
                  groupName: 'PROXY',
                  proxyName: 'US-01',
                  countryCode: 'US',
                  failoverTargets: [
                    BeginnerProxyTarget(
                      groupName: 'PROXY',
                      proxyName: 'US-Backup',
                      countryCode: 'US',
                      profileId: 2,
                    ),
                  ],
                ),
              ),
            },
          ),
        );
        await container.read(profilesActionProvider.notifier).autoUpdateProfiles();
        expect(updatedIds, unorderedEquals([2, 3]));
        expect(updatedIds, isNot(contains(1)));

        // 4) Wi-Fi drop leaves stale 0 delay on kAiShieldHealthUrl -> recoverPinnedNodeIfReachable reconnects
        //    the EXACT SAME pinned US residential IP without opening node picker or changing IP!
        final recoverCore = _RecoverableDelayCore(delayValue: 215);
        final testCore = CoreController.test(recoverCore);
        addTearDown(CoreController.resetInstance);
        final wifiContainer = ProviderContainer(
          overrides: [
            aiShieldCoreProvider.overrideWithValue(testCore),
            currentProfileIdProvider.overrideWithBuild((_, _) => 1),
            runTimeProvider.overrideWithBuild((_, _) => 5000),
            proxiesActionProvider.overrideWith(_NoopProxiesAction.new),
            delayDataSourceProvider.overrideWithBuild(
              (_, _) => {
                kAiShieldHealthUrl: {'US-Resi-108': -1},
              },
            ),
            groupsProvider.overrideWithBuild(
              (_, _) => const [
                Group(
                  name: 'Mclash-AI-Ingress',
                  type: GroupType.Fallback,
                  now: 'US-Resi-108',
                  all: [
                    Proxy(name: 'US-Resi-108', type: 'AnyTLS'),
                    Proxy(name: 'REJECT', type: 'Reject'),
                  ],
                ),
              ],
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
                          proxyName: 'US-Resi-108',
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
        addTearDown(wifiContainer.dispose);

        // Before recovery probe: confirmed negative (-1) delay makes status appear circuitBroken,
        // while in-flight speed-test spinner (0) must NEVER flash red circuitBroken!
        expect(
          wifiContainer.read(aiShieldLiveSummaryProvider).status,
          AiShieldChannelStatus.circuitBroken,
        );

        // Automatic Wi-Fi recovery probe succeeds (215 ms) -> immediately flips back to protecting on SAME US-Resi-108 IP!
        final recovered = await wifiContainer
            .read(aiShieldControllerProvider)
            .recoverPinnedNodeIfReachable(silent: true);
        expect(recovered, isTrue);
        final healedSummary = wifiContainer.read(aiShieldLiveSummaryProvider);
        expect(healedSummary.status, AiShieldChannelStatus.protecting);
        expect(healedSummary.pinnedNode, 'US-Resi-108');
        expect(healedSummary.activeExitNode, 'US-Resi-108');
        expect(healedSummary.exitDelay, 215);

        // Verify in-flight speed test spinner (value == 0) never flashes false circuitBroken
        wifiContainer
            .read(delayDataSourceProvider.notifier)
            .setDelay(
              const Delay(
                name: 'US-Resi-108',
                url: kAiShieldHealthUrl,
                value: 0,
              ),
            );
        wifiContainer
            .read(delayDataSourceProvider.notifier)
            .setDelay(
              const Delay(
                name: 'US-Resi-108',
                url: 'https://www.gstatic.com/generate_204',
                value: 0,
              ),
            );
        expect(
          wifiContainer.read(aiShieldLiveSummaryProvider).status,
          AiShieldChannelStatus.protecting,
        );
      },
    );
  });
}

class _RecoverableDelayCore extends CoreHandlerInterface {
  int delayValue;
  _RecoverableDelayCore({required this.delayValue});

  @override
  Future<String> asyncTestDelay(String url, String proxyName) async {
    return jsonEncode(
      Delay(name: proxyName, url: url, value: delayValue).toJson(),
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _NoopProxiesAction extends ProxiesAction {
  @override
  Future<void> updateGroups() async {}
}

class _ThreeProfilesFixture extends Profiles {
  @override
  List<Profile> build() {
    final stale = DateTime.now().subtract(const Duration(days: 3));
    return [
      Profile(
        id: 1,
        label: 'Dormant Old SSRDOG',
        url: 'https://example.com/dormant.yaml',
        autoUpdate: true,
        autoUpdateDuration: const Duration(hours: 24),
        lastUpdateDate: stale,
      ),
      Profile(
        id: 2,
        label: 'Failover Backup Sub',
        url: 'https://example.com/backup.yaml',
        autoUpdate: true,
        autoUpdateDuration: const Duration(hours: 24),
        lastUpdateDate: stale,
      ),
      Profile(
        id: 3,
        label: 'Active PPVPN',
        url: 'https://example.com/active.yaml',
        autoUpdate: true,
        autoUpdateDuration: const Duration(hours: 24),
        lastUpdateDate: stale,
      ),
    ];
  }
}

class _TrackingProfilesAction extends ProfilesAction {
  final List<int> updatedIds;
  _TrackingProfilesAction(this.updatedIds);

  @override
  Future<void> updateProfile(Profile profile, {bool showLoading = false}) async {
    updatedIds.add(profile.id);
  }
}

class _SelectiveKillCore extends CoreHandlerInterface {
  int globalCloseAllCalls = 0;
  final List<String> closedConnectionIds = <String>[];

  @override
  Future<String> getConnections() async {
    return jsonEncode({
      'connections': [
        {
          'id': 'conn-ai-claude',
          'upload': 100,
          'download': 200,
          'start': '2026-12-04T08:00:00Z',
          'chains': ['US-Clean-01', 'Mclash-AI-Ingress'],
          'rule': 'DomainSuffix',
          'rulePayload': 'claude.ai',
          'metadata': {
            'uid': 501,
            'network': 'tcp',
            'sourceIP': '127.0.0.1',
            'sourcePort': '51001',
            'destinationIP': '198.18.0.20',
            'destinationPort': '443',
            'host': 'claude.ai',
            'process': 'Claude',
            'remoteDestination': '',
          },
        },
        {
          'id': 'conn-ai-antigravity',
          'upload': 120,
          'download': 300,
          'start': '2026-12-04T08:00:01Z',
          'chains': ['DIRECT'],
          'rule': 'Match',
          'rulePayload': '',
          'metadata': {
            'uid': 501,
            'network': 'tcp',
            'sourceIP': '198.18.0.1',
            'sourcePort': '51002',
            'destinationIP': '198.18.0.76',
            'destinationPort': '443',
            'host': 'daily-cloudcode-pa.googleapis.com',
            'process': 'language_server_windows_x64.exe',
            'remoteDestination': '',
          },
        },
        {
          'id': 'conn-wechat',
          'upload': 50,
          'download': 500,
          'start': '2026-12-04T08:00:02Z',
          'chains': ['DIRECT'],
          'rule': 'DomainSuffix',
          'rulePayload': 'weixin.qq.com',
          'metadata': {
            'uid': 501,
            'network': 'tcp',
            'sourceIP': '198.18.0.1',
            'sourcePort': '51003',
            'destinationIP': '183.3.226.35',
            'destinationPort': '443',
            'host': 'mmsns.qpic.cn',
            'process': 'WeChat',
            'remoteDestination': '',
          },
        },
        {
          'id': 'conn-ssh',
          'upload': 40,
          'download': 40,
          'start': '2026-12-04T08:00:03Z',
          'chains': ['PROXY'],
          'rule': 'Match',
          'rulePayload': '',
          'metadata': {
            'uid': 501,
            'network': 'tcp',
            'sourceIP': '198.18.0.1',
            'sourcePort': '51004',
            'destinationIP': '203.0.113.99',
            'destinationPort': '22',
            'host': '',
            'process': 'ssh',
            'remoteDestination': '',
          },
        },
      ],
    });
  }

  @override
  Future<bool> closeConnection(String id) async {
    closedConnectionIds.add(id);
    return true;
  }

  @override
  Future<bool> closeConnections() async {
    globalCloseAllCalls++;
    return true;
  }

  @override
  Future<String> validateConfig(String path) async => '';

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _StubbornSandboxHostBridge extends Phase1HostProtectionBridge {
  final void Function() onSync;
  const _StubbornSandboxHostBridge({required this.onSync});

  @override
  bool get isSidecarAvailable => true;

  @override
  Future<AiHostActionOutcome> syncSandbox({
    required int port,
    int everydayPort = 7890,
    bool? enable,
    bool? allowLocalhostDev,
  }) async {
    onSync();
    return const AiHostActionOutcome(ok: true, title: 'synced', detail: 'ok');
  }

  @override
  Future<AiSandboxAuditSnapshot?> auditSandbox({
    required int port,
    int everydayPort = 7890,
  }) async {
    return AiSandboxAuditSnapshot(
      checkedAt: DateTime(2026, 12, 4),
      sandboxEnabled: true,
      sandboxInstalled: true,
      allowLocalhostDev: true,
      passCount: 3,
      warnCount: 0,
      failCount: 1,
      summary: '1 fail',
      checks: const [
        AiSandboxCheckItem(
          id: 'sandboxDNSBlock',
          title: '防本机 DNS 泄露',
          state: 'fail',
          headline: '本地 DNS 未封锁',
          detail: 'mDNSResponder allowed',
        ),
      ],
    );
  }
}

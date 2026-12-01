import 'dart:io';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/common/theme.dart';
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
      expect(aiGroup['type'], 'fallback');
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
      expect(container.read(networkSettingProvider).systemProxy, isTrue);
      expect(container.read(patchClashConfigProvider).tun.enable, isFalse);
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
      expect(find.text('驾驶舱总览'), findsOneWidget);
      expect(find.text('纯净度与 IP 体检'), findsOneWidget);
      expect(find.text('三层防线与选线'), findsOneWidget);
      expect(find.text('AI 应用与启动'), findsOneWidget);
      expect(find.text('四层遥测静默'), findsOneWidget);
      expect(find.text('动态日志与快照'), findsOneWidget);
      expect(find.byType(DropdownButton), findsNothing);

      // Navigate to Defense & Channels tab and verify zero-dropdown controls
      await tester.tap(find.text('三层防线与选线'));
      await tester.pumpAndSettle();
      expect(find.text('同国高洁净备线自动接替'), findsOneWidget);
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
    });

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
  });
}

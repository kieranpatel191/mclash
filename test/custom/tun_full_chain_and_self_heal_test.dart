import 'dart:io';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/controller.dart';
import 'package:fl_clash/core/interface.dart';
import 'package:fl_clash/custom/custom.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:yaml/yaml.dart';

class _MockNetworkInterface implements NetworkInterface {
  @override
  final String name;
  @override
  final int index;
  @override
  final List<InternetAddress> addresses;

  _MockNetworkInterface(this.name, this.index, this.addresses);
}

class _FakeCore extends Mock implements CoreHandlerInterface {}

class _RecordingSetup extends SetupAction {
  int startCalls = 0;
  int stopCalls = 0;
  int applyCalls = 0;

  @override
  void build() {}

  @override
  Future<bool> updateStatus(bool isStart, {bool isInit = false}) async {
    if (isStart) {
      startCalls++;
      final curPatch = ref.read(patchClashConfigProvider);
      final curNet = ref.read(networkSettingProvider);
      if (curPatch.mode == Mode.rule &&
          !curNet.systemProxy &&
          !curPatch.tun.enable &&
          ref.read(currentProfileProvider)?.label != 'AI 独立代理底座') {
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
      ref.read(runTimeProvider.notifier).value = 1000;
      ref.read(realTunEnableProvider.notifier).value =
          ref.read(patchClashConfigProvider).tun.enable;
      return true;
    } else {
      stopCalls++;
      ref.read(runTimeProvider.notifier).value = null;
      ref.read(realTunEnableProvider.notifier).value = false;
      return true;
    }
  }

  @override
  Future<void> applyProfile({
    bool silence = false,
    bool force = false,
    VoidCallback? preloadInvoke,
  }) async {
    applyCalls++;
  }

  @override
  Future<bool> applyProfileChecked({
    bool silence = false,
    bool force = false,
    VoidCallback? preloadInvoke,
  }) async {
    applyCalls++;
    return true;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('TUN compilation anti-leak, intranet bypass & DNS/Sniffer guards', () {
    test(
      'sanitizes dirty subscription tun fields, enables strict-route & intranet bypass, upgrades redir-host DNS to fake-ip, and merges QUIC sniffer',
      () async {
        final customDomainProxy = parseAiCustomProxyInput(
          'socks5://user1:pass1@isp-exit.claude.ai:1080#US-Home',
          countryCodeOverride: 'US',
          relayViaDailyOverride: false,
          hasSubscriptionRelayAvailable: true,
        ).entry!;

        final rawSubscription = <String, dynamic>{
          'proxies': [
            {
              'name': 'US-Daily-01',
              'type': 'ss',
              'server': '198.51.100.10',
              'port': 8388,
              'cipher': 'aes-128-gcm',
              'password': 'pw',
            },
          ],
          'proxy-groups': [
            {
              'name': 'Main',
              'type': 'select',
              'proxies': ['US-Daily-01'],
            },
          ],
          'tun': {
            'enable': false,
            'dns-mode': 'invalid-dirty-vendor-mode',
            'auto-redirect': true,
            'inet4-route-address': ['8.8.8.8/32'],
          },
          'dns': {
            'enable': true,
            'enhanced-mode': 'redir-host',
            'nameserver': ['223.5.5.5'],
            'fake-ip-filter': ['+.openai.com', 'corp.mycompany.internal'],
          },
          'sniffer': {
            'enable': true,
            'parse-pure-ip': false,
            'sniff': {
              'TLS': {
                'ports': [443],
              },
            },
          },
          'rules': ['MATCH,Main'],
        };

        final realPatch = defaultClashConfig.copyWith(
          tun: defaultTun
              .copyWith(enable: true)
              .getRealTun(RouteMode.config, bypassDesktopIntranet: true),
        );

        final prepared = await makeRealProfileTask(
          MakeRealProfileState(
            profilesPath: '/tmp',
            profileId: 1,
            rawConfig: rawSubscription,
            realPatchConfig: realPatch,
            overrideDns: false,
            appendSystemDns: false,
            proxyGroups: const [],
            rules: const [],
            addedRules: const [],
            defaultUA: 'clash-verge/v1.0',
            defaultTunDnsMode: 'native',
            lanes: [
              ProxyLane(
                scene: LaneScene.ai,
                enable: true,
                target: BeginnerProxyTarget(
                  groupName: kAiShieldBaseGroupName,
                  proxyName: customDomainProxy.name,
                  countryCode: 'US',
                ),
              ),
            ],
            aiShield: AiShieldConfig(
              dedicatedPort: 27890,
              customProxies: [customDomainProxy],
            ),
            preferredRelayProxy: 'US-Daily-01',
          ),
        );

        final compiled = loadYaml(prepared.yaml) as YamlMap;
        final tun = compiled['tun'] as YamlMap;

        // 1. Clean whitelist tun: dirty vendor keys wiped, native DNS & strict-route enforced
        expect(tun['enable'], isTrue);
        expect(tun['strict-route'], isTrue);
        expect(tun['auto-detect-interface'], isTrue);
        expect(tun['dns-mode'], 'native');
        expect(tun.containsKey('auto-redirect'), isFalse);
        expect(tun.containsKey('inet4-route-address'), isFalse);

        // 2. Intranet, Corporate VPN & Tailscale CGNAT excluded by default
        final routeExcludes = List<String>.from(tun['route-exclude-address'] as List);
        expect(routeExcludes, containsAll(['10.0.0.0/8', '100.64.0.0/10', '172.16.0.0/12', '192.168.0.0/16']));

        // 3. TUN DNS guard upgrades redir-host -> fake-ip, merges essential filters, strips AI domains, and pins custom proxy host
        final dns = compiled['dns'] as YamlMap;
        expect(dns['enhanced-mode'], 'fake-ip');
        final fakeIpFilter = List<String>.from(dns['fake-ip-filter'] as List);
        expect(fakeIpFilter, contains('dns.msftncsi.com'));
        expect(fakeIpFilter, contains('*.orb.local'));
        expect(fakeIpFilter, contains('+.ts.net'));
        expect(fakeIpFilter, contains('corp.mycompany.internal'));
        expect(fakeIpFilter, isNot(contains('+.openai.com')));

        final nsPolicy = dns['nameserver-policy'] as YamlMap;
        expect(
          List<String>.from(nsPolicy['isp-exit.claude.ai'] as List),
          contains('https://doh.pub/dns-query'),
          reason: 'Custom proxy domain must resolve via bootstrap DNS instead of looping into #Mclash-AI-Ingress',
        );

        // 4. Sniffer guard merges QUIC:443 and parse-pure-ip:true into partial subscription sniffer
        final sniffer = compiled['sniffer'] as YamlMap;
        expect(sniffer['enable'], isTrue);
        expect(sniffer['parse-pure-ip'], isTrue);
        final sniff = sniffer['sniff'] as YamlMap;
        expect(sniff.containsKey('QUIC'), isTrue);
        expect(sniff.containsKey('HTTP'), isTrue);
      },
    );
  });

  group('External Dual-TUN conflict & Multi-entry state machine unification', () {
    test('detects conflicting external 198.18.x TUN adapter (e.g. Clash Verge Meta)', () async {
      final conflict = await AiShieldConflictDetector.detectExternalTunConflict(
        mclashTunActive: false,
        interfaceLister: () async => [
          _MockNetworkInterface('en0', 1, [InternetAddress('192.168.1.20')]),
          _MockNetworkInterface('Meta', 9, [InternetAddress('198.18.0.1')]),
        ],
      );
      expect(conflict, 'Meta');

      final noConflict = await AiShieldConflictDetector.detectExternalTunConflict(
        mclashTunActive: false,
        interfaceLister: () async => [
          _MockNetworkInterface('en0', 1, [InternetAddress('192.168.1.20')]),
        ],
      );
      expect(noConflict, isNull);
    });

    test('closeProxy preserves preferredMode so Tray/HotKey/AutoRun restart never enters no-takeover limbo', () async {
      final core = CoreController.test(_FakeCore());
      addTearDown(CoreController.resetInstance);
      final setup = _RecordingSetup();
      const profile = Profile(
        id: 1,
        label: 'MainSub',
        autoUpdateDuration: Duration(days: 1),
        selectedMap: {'Auto': 'US-01'},
      );
      final container = ProviderContainer(
        overrides: [
          currentProfileIdProvider.overrideWithBuild((_, _) => 1),
          profilesProvider.overrideWithValue([profile]),
          setupActionProvider.overrideWith(() => setup),
          beginnerHomeControllerProvider.overrideWith(
            (ref) => BeginnerHomeController(ref, core: core),
          ),
        ],
      );
      addTearDown(container.dispose);

      final homeCtrl = container.read(beginnerHomeControllerProvider);
      await homeCtrl.configureMode(
        BeginnerHomeMode.deep,
        const BeginnerProxyTarget(groupName: 'Auto', proxyName: 'US-01'),
      );
      expect(container.read(beginnerHomeProvider).preferredMode, 'deep');

      // Simulate active deep session then clicking Stop on BeginnerHome
      await setup.updateStatus(true);
      expect(container.read(realTunEnableProvider), isTrue);

      await homeCtrl.closeProxy();
      expect(container.read(isStartProvider), isFalse);
      expect(container.read(realTunEnableProvider), isFalse);
      expect(container.read(beginnerHomeProvider).preferredMode, 'deep');

      // Simulate user later starting via Tray / HotKey (direct updateStatus(true))
      await setup.updateStatus(true);
      expect(container.read(isStartProvider), isTrue);
      expect(container.read(realTunEnableProvider), isTrue);

      // Even if a legacy config had both systemProxy=false and tun=false, updateStatus(true) restores takeover
      await setup.updateStatus(false);
      container
          .read(beginnerHomeProvider.notifier)
          .update((s) => s.copyWith(preferredMode: 'daily'));
      container
          .read(networkSettingProvider.notifier)
          .update((s) => s.copyWith(systemProxy: false));
      container
          .read(patchClashConfigProvider.notifier)
          .update((s) => s.copyWith.tun(enable: false));

      await setup.updateStatus(true);
      expect(
        container.read(networkSettingProvider).systemProxy,
        isTrue,
        reason: 'Must auto-recover daily systemProxy instead of starting with zero takeover',
      );
    });
  });

  group('5-Hop Self-Healing Center & Plain-Chinese Log Diagnosis', () {
    test('translates kernel, TUN conflict, auth, relay, and circuit-breaker logs into plain Chinese', () {
      expect(
        ServiceLogEntry(
          timestamp: DateTime(2026, 12, 2),
          level: LogLevel.warning,
          source: ServiceLogSource.tun,
          message: '[TUN] 检测到本机已有活动虚拟网卡 (Meta) 占用隧道网段',
        ).plainDiagnosis,
        contains('另一款代理软件'),
      );
      expect(
        ServiceLogEntry(
          timestamp: DateTime(2026, 12, 2),
          level: LogLevel.error,
          source: ServiceLogSource.privilege,
          message: '[PRIV-AUTH] client authorization failed exit=78',
        ).plainDiagnosis,
        contains('系统管理员授权未完成'),
      );
      expect(
        ServiceLogEntry(
          timestamp: DateTime(2026, 12, 2),
          level: LogLevel.warning,
          source: ServiceLogSource.aiShield,
          message: '[ai-shield] 前置日常梯子跳板不可用 — Mclash-AI-Relay dead',
        ).plainDiagnosis,
        contains('日常梯子节点'),
      );
      expect(
        ServiceLogEntry(
          timestamp: DateTime(2026, 12, 2),
          level: LogLevel.error,
          source: ServiceLogSource.aiShield,
          message: '[APP] [ai-shield] 锁定节点 "US-Old" 缺失或不可用，触发 Fail-Closed 熔断保护 (REJECT)',
        ).plainDiagnosis,
        contains('换新家宽'),
      );
    });

    testWidgets('renders all 5 hops on compact 600x600 viewport and toggles intranet bypass in 1 click', (tester) async {
      await tester.binding.setSurfaceSize(const Size(600, 600));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final setup = _RecordingSetup();
      final container = ProviderContainer(
        overrides: [
          coreStatusProvider.overrideWithBuild((_, _) => CoreStatus.connected),
          isStartProvider.overrideWith((_) => true),
          realTunEnableProvider.overrideWithBuild((_, _) => true),
          setupActionProvider.overrideWith(() => setup),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            localizationsDelegates: const [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            supportedLocales: AppLocalizations.delegate.supportedLocales,
            locale: const Locale('zh', 'CN'),
            home: const Scaffold(body: ServiceDiagnosticsBody()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('1 · 代理内核与订阅线路'), findsOneWidget);
      expect(find.textContaining('2 · 系统代理与虚拟网卡'), findsOneWidget);
      expect(find.textContaining('3 · 局域网与开发工具直连保护'), findsOneWidget);

      final bypassSwitch = find.byKey(
        const ValueKey('diag-tun-bypass-intranet-switch'),
      );
      expect(bypassSwitch, findsOneWidget);
      expect(container.read(beginnerHomeProvider).tunBypassIntranet, isTrue);

      await tester.tap(bypassSwitch);
      await tester.pumpAndSettle();
      expect(container.read(beginnerHomeProvider).tunBypassIntranet, isFalse);
      expect(setup.applyCalls, greaterThan(0));

      // Scroll down to verify Hops 4 & 5 also render cleanly without overflow
      await tester.drag(find.byType(ListView), const Offset(0, -260));
      await tester.pumpAndSettle();
      expect(find.textContaining('4 · AI 独立专口与前置中转'), findsOneWidget);
      expect(find.textContaining('5 · AI 出口地区与断网保护'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('HostProxyEnvironmentScanner & 1-Click Port Conflict Self-Heal', () {
    test(
      'detects Clash Verge + Tailscale processes, main/AI port conflicts, dead system proxy, and dead ~/.zshrc proxy port',
      () async {
        final openPorts = <int>{7890, 10808, 27890};
        final scanner = HostProxyEnvironmentScanner(
          platformOverride: 'macos',
          envOverride: const {'HOME': '/Users/mockuser'},
          portProbe: (port) async => openPorts.contains(port),
          canBindPort: (port) async => !openPorts.contains(port),
          interfaceLister: () async => [
            _MockNetworkInterface('en0', 1, [InternetAddress('192.168.1.8')]),
          ],
          fileReader: (path) async {
            if (path == '/Users/mockuser/.zshrc') {
              return '''
# user shell rc
export https_proxy="http://127.0.0.1:1087"
export no_proxy="internal.company.local"
''';
            }
            return null;
          },
          runner: (exe, args) async {
            if (exe == '/bin/ps') {
              return ProcessResult(
                1,
                0,
                '/Applications/Clash Verge.app/Contents/MacOS/verge-mihomo\n'
                '/Applications/Tailscale.app/Contents/MacOS/Tailscale\n'
                '/Applications/Mclash.app/Contents/MacOS/FlClashCore\n',
                '',
              );
            }
            if (exe == '/usr/sbin/lsof') {
              return ProcessResult(
                2,
                0,
                'p101\ncverge-mihomo\nn127.0.0.1:7890\n'
                'p102\ncxray\nn127.0.0.1:10808\n'
                'p103\ncai-exit-guard\nn127.0.0.1:27890\n',
                '',
              );
            }
            if (exe == '/usr/sbin/scutil' && args.contains('--proxy')) {
              return ProcessResult(
                3,
                0,
                '<\ndict>\n  HTTPEnable : 1\n  HTTPProxy : 127.0.0.1\n  HTTPPort : 7897\n}\n',
                '',
              );
            }
            return ProcessResult(4, 0, '', '');
          },
        );

        final report = await scanner.scan(
          mclashRunning: false,
          mclashSystemProxyExpected: false,
          mclashTunActive: false,
          aiShieldEnabled: true,
          configuredMixedPort: 7890,
          effectiveMixedPort: 7890,
          configuredAiPort: 27890,
        );

        expect(
          report.detectedClients.map((c) => c.id),
          containsAll(['clash_verge', 'tailscale']),
        );
        expect(report.mainPortConflict?.port, 7890);
        expect(report.mainPortConflict?.ownerLabel, 'Clash Verge');
        expect(report.aiPortConflict?.port, 27890);
        expect(report.suggestedFreeMixedPort, 7892);
        expect(report.suggestedFreeAiPort, 27891);
        expect(report.systemProxy.pointsToDeadLocalPort, isTrue);
        expect(report.systemProxy.primaryLocalPort, 7897);
        expect(report.shellEnv.pointsToDeadLocalPort, isTrue);
        expect(report.shellEnv.missingLoopbackNoProxy, isTrue);
        expect(report.shellEnv.targetPort, 1087);
        expect(report.actionableIssueCount, greaterThanOrEqualTo(4));
      },
    );

    test('parses Windows tasklist, netstat, and registry proxy settings accurately', () async {
      final openPorts = <int>{10809};
      final winScanner = HostProxyEnvironmentScanner(
        platformOverride: 'windows',
        envOverride: const {},
        portProbe: (p) async => openPorts.contains(p),
        canBindPort: (p) async => !openPorts.contains(p),
        interfaceLister: () async => const [],
        runner: (exe, args) async {
          if (exe == 'tasklist') {
            return ProcessResult(
              1,
              0,
              '"v2rayN.exe","4320","Console","1","42,000 K"\n',
              '',
            );
          }
          if (exe == 'netstat') {
            return ProcessResult(
              2,
              0,
              '  TCP    127.0.0.1:10809        0.0.0.0:0              LISTENING       4320\n',
              '',
            );
          }
          if (exe == 'reg') {
            return ProcessResult(
              3,
              0,
              '    ProxyEnable    REG_DWORD    0x1\n'
              '    ProxyServer    REG_SZ    http=127.0.0.1:10809;https=127.0.0.1:10809\n',
              '',
            );
          }
          return ProcessResult(4, 0, '', '');
        },
      );

      final report = await winScanner.scan(
        mclashRunning: false,
        mclashSystemProxyExpected: false,
        mclashTunActive: false,
        aiShieldEnabled: false,
        configuredMixedPort: 7890,
        effectiveMixedPort: 7890,
        configuredAiPort: 27890,
      );

      expect(report.detectedClients.single.id, 'v2ray');
      expect(report.mainPortConflict, isNull);
      expect(report.systemProxy.pointsToDeadLocalPort, isFalse);
      expect(report.systemProxy.primaryLocalPort, 10809);
      expect(report.externalActivePorts.single.port, 10809);
    });

    testWidgets(
      'Radar UI displays port conflict owner and switches Mclash mixedPort in 1 click',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(640, 620));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final openPorts = <int>{7890};
        final mockScanner = HostProxyEnvironmentScanner(
          platformOverride: 'macos',
          envOverride: const {},
          portProbe: (p) async => openPorts.contains(p),
          canBindPort: (p) async => !openPorts.contains(p),
          interfaceLister: () async => const [],
          runner: (exe, args) async {
            if (exe == '/bin/ps') {
              return ProcessResult(1, 0, 'verge-mihomo\n', '');
            }
            if (exe == '/usr/sbin/lsof') {
              return ProcessResult(2, 0, 'p99\ncverge-mihomo\nn127.0.0.1:7890\n', '');
            }
            return ProcessResult(3, 0, '', '');
          },
        );

        final setup = _RecordingSetup();
        final container = ProviderContainer(
          overrides: [
            coreStatusProvider.overrideWithBuild((_, _) => CoreStatus.connected),
            isStartProvider.overrideWith((_) => true),
            setupActionProvider.overrideWith(() => setup),
          ],
        );
        addTearDown(container.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              localizationsDelegates: const [
                AppLocalizations.delegate,
                GlobalMaterialLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
                GlobalCupertinoLocalizations.delegate,
              ],
              supportedLocales: AppLocalizations.delegate.supportedLocales,
              locale: const Locale('zh', 'CN'),
              home: Scaffold(
                body: ServiceDiagnosticsBody(
                  initialTab: 1,
                  radarScannerOverride: mockScanner,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.textContaining('检测 1 · 端口冲突检测'), findsOneWidget);
        expect(find.textContaining('Clash Verge'), findsWidgets);

        final fixPortBtn = find.byKey(
          const ValueKey('radar-fix-mixed-port-btn'),
        );
        expect(fixPortBtn, findsOneWidget);
        expect(container.read(patchClashConfigProvider).mixedPort, 7890);

        await tester.tap(fixPortBtn);
        await tester.pumpAndSettle();

        expect(container.read(patchClashConfigProvider).mixedPort, 7892);
        expect(setup.applyCalls, greaterThan(0));
        expect(tester.takeException(), isNull);
      },
    );
  });
}

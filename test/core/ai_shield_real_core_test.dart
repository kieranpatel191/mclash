import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:fl_clash/core/controller.dart';
import 'package:fl_clash/core/interface.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:riverpod/riverpod.dart';

class _AiShieldFixtureCore extends CoreHandlerInterface {
  final Process process;
  final StreamIterator<String> responses;
  @override
  final completer = Completer<void>()..complete();

  _AiShieldFixtureCore(this.process)
    : responses = StreamIterator(
        process.stdout.transform(utf8.decoder).transform(const LineSplitter()),
      );

  Future<Map<String, dynamic>> read() async {
    if (!await responses.moveNext()) {
      throw StateError('AI Shield fixture core closed stdout');
    }
    return jsonDecode(responses.current) as Map<String, dynamic>;
  }

  Future<dynamic> request(String method, [dynamic data]) async {
    process.stdin.writeln(jsonEncode({'method': method, 'data': data}));
    await process.stdin.flush();
    final response = await read();
    if (response.containsKey('error')) {
      throw StateError('${response['error']}');
    }
    return response['data'];
  }

  @override
  Future<T?> invoke<T>({
    required ActionMethod method,
    dynamic data,
    Duration? timeout,
  }) async {
    final result = await request(method.name, data);
    return (method == ActionMethod.getConfig ? Result.success(result) : result)
        as T?;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FixtureProfiles extends Profiles {
  @override
  List<Profile> build() => const [
    Profile(
      id: 1,
      autoUpdateDuration: Duration(days: 1),
      currentGroupName: 'Main',
      selectedMap: {'Main': 'General Proxy Node'},
    ),
  ];

  @override
  void put(Profile profile) => state = [profile];

  @override
  Future<bool> putChecked(Profile profile) async {
    put(profile);
    return true;
  }
}

class _QuietProxies extends ProxiesAction {
  @override
  Future<void> updateGroups() async {}
}

class _QuietProviders extends Providers {
  @override
  Future<void> syncProviders() async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final envCore = Platform.environment['MCLASH_TEST_CORE'];
  final defaultCore = '${Directory.current.path}/libclash/macos/FlClashCore';
  final resolvedCore = (envCore != null && envCore.isNotEmpty)
      ? envCore
      : (File(defaultCore).existsSync() ? defaultCore : null);

  test(
    'real FlClashCore enforces AI dedicated ingress, telemetry REJECT, non-rule hard-lock, and zero DIRECT leak on circuit break',
    () async {
      final process = await Process.start('python3', [
        'tools/mclash_ai_shield_smoke.py',
        resolvedCore!,
        '--stdio',
      ]);
      final stderrFuture = process.stderr.transform(utf8.decoder).join();
      final backend = _AiShieldFixtureCore(process);

      addTearDown(() async {
        try {
          await backend.request('shutdown');
        } catch (_) {}
        await process.stdin.close();
        try {
          await process.exitCode.timeout(const Duration(seconds: 5));
        } on TimeoutException {
          process.kill();
          await process.exitCode;
        }
        await backend.responses.cancel();
        CoreController.resetInstance();
        expect(await stderrFuture, isEmpty);
      });

      final ready = await backend.read();
      expect(ready['ready'], isTrue);
      final mixedPort = ready['mixed-port'] as int;
      final aiPort = ready['ai-port'] as int;
      final targetPort = ready['target-port'] as int;
      expect(aiPort, isNot(27890));
      expect(mixedPort, isNot(7890));

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('plugins.flutter.io/path_provider'),
            (_) async => ready['home'],
          );
      globalState.packageInfo = PackageInfo(
        appName: 'Mclash Test',
        packageName: 'test.mclash',
        version: '0.9.2',
        buildNumber: '2026113001',
      );

      final core = CoreController.test(backend);
      final setup = SetupAction(core: core);
      final container = ProviderContainer(
        overrides: [
          setupActionProvider.overrideWith(() => setup),
          profilesProvider.overrideWith(_FixtureProfiles.new),
          currentProfileIdProvider.overrideWithBuild((_, _) => 1),
          initProvider.overrideWithBuild((_, _) => true),
          proxiesActionProvider.overrideWith(_QuietProxies.new),
          providersProvider.overrideWith(_QuietProviders.new),
          setupStateProvider(1).overrideWith(
            (_) async => const SetupState(
              profileId: 1,
              profileLastUpdateDate: null,
              overwriteType: OverwriteType.standard,
              rules: [],
              proxyGroups: [],
              addedRules: [],
              script: null,
              overrideDns: false,
              dns: Dns(),
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      container.listen(appSettingProvider, (_, _) {});
      container.read(setupActionProvider);
      container
          .read(patchClashConfigProvider.notifier)
          .update(
            (cfg) => cfg.copyWith(
              mixedPort: mixedPort,
              findProcessMode: FindProcessMode.off,
              dns: const Dns(
                enable: false,
                listen: '127.0.0.1:0',
                nameserverPolicy: {},
                nameserver: ['system://'],
                proxyServerNameserver: [],
                fallback: [],
                fallbackFilter: FallbackFilter(geoip: false),
              ),
              tun: const Tun(enable: false),
            ),
          );

      // 1) Enable AI Shield with dedicated ephemeral port + healthy AI node
      container
          .read(beginnerHomeProvider.notifier)
          .update(
            (s) => s.copyWith(
              aiShield: AiShieldConfig(dedicatedPort: aiPort),
              profiles: const {
                '1': BeginnerProfilePreset(
                  lanes: [
                    ProxyLane(
                      scene: LaneScene.ai,
                      enable: true,
                      target: BeginnerProxyTarget(
                        groupName: 'Main',
                        proxyName: 'AI Fixture Node',
                        countryCode: 'US',
                      ),
                    ),
                  ],
                ),
              },
            ),
          );

      expect(await setup.applyProfileChecked(force: true, silence: true), isTrue);
      await backend.request('resetStats');

      Future<Map<String, dynamic>> probe(int proxyPort, String host) async {
        final raw = await backend.request('probeViaProxy', {
          'proxyPort': proxyPort,
          'host': host,
          'targetPort': targetPort,
        });
        return Map<String, dynamic>.from(raw as Map);
      }

      // Dedicated AI port routes AI traffic to AI_EXIT
      final aiRes = await probe(aiPort, 'api.anthropic.com');
      expect(aiRes['status'], 200);
      expect(aiRes['body'], 'AI_EXIT');

      // Browser auth domain on general mixedPort ALSO pins to AI_EXIT
      final authRes = await probe(mixedPort, 'auth.openai.com');
      expect(authRes['status'], 200);
      expect(authRes['body'], 'AI_EXIT');

      // General non-AI IP traffic on mixedPort hits IP-CIDR -> DIRECT
      final directRes = await probe(mixedPort, '127.0.0.1');
      expect(directRes['status'], 200);
      expect(directRes['body'], 'DIRECT');

      // 2) Telemetry domains on dedicated AI port are silently REJECTed (sub-rules)
      await backend.request('resetStats');
      for (final telemetryHost in [
        'play.googleapis.com',
        'dsh-otel-collector.deepseeksvc.com',
        'ingest.t3.codes',
      ]) {
        final blocked = await probe(aiPort, telemetryHost);
        expect(
          blocked['status'],
          isNot(200),
          reason: '$telemetryHost must be REJECTed on dedicated AI port',
        );
      }
      final telemetryStats = Map<String, dynamic>.from(
        (await backend.request('fixtureStats')) as Map,
      );
      expect(telemetryStats['directHits'], 0);
      expect(telemetryStats['mainHits'], 0);
      expect(telemetryStats['aiHits'], 0);

      // Browser Google Play on general mixedPort is NOT globally blocked when not from IDE process
      final browserPlay = await probe(mixedPort, 'play.googleapis.com');
      expect(browserPlay['status'], 200);
      expect(browserPlay['body'], 'MAIN_PROXY');

      // 3) Decision A2: Switching client to Mode.direct reloads listener to hard proxy Mclash-AI-Ingress
      expect(await setup.changeMode(Mode.direct), isTrue);
      await backend.request('resetStats');
      final nonRuleAi = await probe(aiPort, 'claude.ai');
      expect(nonRuleAi['status'], 200);
      expect(nonRuleAi['body'], 'AI_EXIT');
      final nonRuleStats = Map<String, dynamic>.from(
        (await backend.request('fixtureStats')) as Map,
      );
      expect(
        nonRuleStats['directHits'],
        0,
        reason: 'Dedicated AI port must NEVER leak DIRECT even in Mode.direct',
      );

      // Restore Mode.rule
      expect(await setup.changeMode(Mode.rule), isTrue);

      // 4) Redline #3 Fail-Closed Circuit Breaker: Missing/offline node MUST REJECT (zero DIRECT hits)
      container
          .read(beginnerHomeProvider.notifier)
          .update(
            (s) => s.copyWith(
              profiles: const {
                '1': BeginnerProfilePreset(
                  lanes: [
                    ProxyLane(
                      scene: LaneScene.ai,
                      enable: true,
                      target: BeginnerProxyTarget(
                        groupName: 'Main',
                        proxyName: 'NonExistent-Deleted-Node',
                        countryCode: 'US',
                      ),
                    ),
                  ],
                ),
              },
            ),
          );
      expect(await setup.applyProfileChecked(force: true, silence: true), isTrue);
      await backend.request('resetStats');

      final brokenDedicated = await probe(aiPort, 'chatgpt.com');
      expect(brokenDedicated['status'], isNot(200));
      final brokenBrowserAuth = await probe(mixedPort, 'claude.ai');
      expect(brokenBrowserAuth['status'], isNot(200));

      final circuitBreakStats = Map<String, dynamic>.from(
        (await backend.request('fixtureStats')) as Map,
      );
      expect(
        circuitBreakStats['directHits'],
        0,
        reason: 'Circuit-broken AI Shield must NEVER fall back to DIRECT',
      );
      expect(circuitBreakStats['aiHits'], 0);

      // 5) Real Mihomo trie.ValidAndSplitDomain validation when dns.enable == true
      // on both healthy (!isCircuitBroken) and circuit-broken states.
      container
          .read(beginnerHomeProvider.notifier)
          .update(
            (s) => s.copyWith(
              profiles: const {
                '1': BeginnerProfilePreset(
                  lanes: [
                    ProxyLane(
                      scene: LaneScene.ai,
                      enable: true,
                      target: BeginnerProxyTarget(
                        groupName: 'Main',
                        proxyName: 'AI Fixture Node',
                        countryCode: 'US',
                      ),
                    ),
                  ],
                ),
              },
            ),
          );
      container.read(overrideDnsProvider.notifier).value = true;
      container
          .read(patchClashConfigProvider.notifier)
          .update(
            (cfg) => cfg.copyWith(
              dns: const Dns(
                enable: true,
                listen: '127.0.0.1:0',
                nameserverPolicy: {},
                nameserver: ['https://cloudflare-dns.com/dns-query'],
                proxyServerNameserver: [],
                fallback: [],
                fallbackFilter: FallbackFilter(geoip: false),
              ),
            ),
          );
      expect(
        await setup.applyProfileChecked(force: true, silence: true),
        isTrue,
        reason: 'Real Mihomo core must accept AI Shield nameserver-policy when dns.enable == true',
      );
    },
    skip: resolvedCore == null
        ? 'FlClashCore binary not built; set MCLASH_TEST_CORE to run'
        : false,
  );
}

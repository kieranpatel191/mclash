import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:fl_clash/common/task.dart';
import 'package:fl_clash/core/controller.dart';
import 'package:fl_clash/core/interface.dart';
import 'package:fl_clash/custom/custom.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:riverpod/riverpod.dart';
import 'package:yaml/yaml.dart';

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
              logLevel: LogLevel.error,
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

      // v0.9.21: Antigravity Cloud Code, Google OAuth, Turnstile, Codex Desktop & Copilot domains
      // on general mixedPort MUST ALSO route to AI_EXIT (never MAIN_PROXY or DIRECT)
      for (final agentHost in const [
        'daily-cloudcode-pa.googleapis.com',
        'oauth2.googleapis.com',
        'anthropic.auth0.com',
        'challenges.cloudflare.com',
        'chatgpt.site',
        'api.githubcopilot.com',
        'github.com',
        'raw.githubusercontent.com',
        'codeload.github.com',
        'ghcr.io',
        'awesome-dsh-plugin.com',
        'registry.npmjs.org',
      ]) {
        final agentRes = await probe(mixedPort, agentHost);
        expect(agentRes['status'], 200, reason: '$agentHost failed');
        expect(
          agentRes['body'],
          'AI_EXIT',
          reason: '$agentHost must route through Mclash-AI-Ingress',
        );
      }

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
      final debugStats = await backend.request('fixtureStats');
      expect(browserPlay['status'], 200, reason: 'browserPlay=$browserPlay stats=$debugStats');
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

      // 6) Real Mihomo kernel hot-replacement + dialer-proxy chained residential SOCKS5 proof:
      // Spin up a local RFC-1928/1929 authenticated SOCKS5 residential proxy simulator,
      // replace the dead proxy with `ip:port:user:pass` (relayViaDailyProxy: true),
      // and prove real TCP traffic traverses :aiPort -> Mclash-AI-Ingress -> Custom SOCKS5 (via Mclash-AI-Relay -> General Proxy Node)!
      var residentialAuthCount = 0;
      final socksServer = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => socksServer.close());
      socksServer.listen((client) async {
        final chunks = <int>[];
        late StreamSubscription<Uint8List> sub;
        var stage = 0; // 0: greeting, 1: user/pass auth, 2: connect cmd, 3: http req
        sub = client.listen(
          (data) {
            chunks.addAll(data);
            while (true) {
              if (stage == 0) {
                if (chunks.length < 2) return;
                final nMethods = chunks[1];
                if (chunks.length < 2 + nMethods) return;
                chunks.removeRange(0, 2 + nMethods);
                // Require Username/Password auth (0x02)
                client.add(const [0x05, 0x02]);
                stage = 1;
              } else if (stage == 1) {
                if (chunks.length < 2) return;
                final uLen = chunks[1];
                if (chunks.length < 2 + uLen + 1) return;
                final pLen = chunks[2 + uLen];
                if (chunks.length < 3 + uLen + pLen) return;
                final user = utf8.decode(chunks.sublist(2, 2 + uLen));
                final pass = utf8.decode(
                  chunks.sublist(3 + uLen, 3 + uLen + pLen),
                );
                chunks.removeRange(0, 3 + uLen + pLen);
                if (user == 'isp_user' && pass == 'isp_pass') {
                  residentialAuthCount++;
                  client.add(const [0x01, 0x00]);
                  stage = 2;
                } else {
                  client.add(const [0x01, 0x01]);
                  client.destroy();
                  return;
                }
              } else if (stage == 2) {
                if (chunks.length < 5) return;
                final atyp = chunks[3];
                int reqLen;
                if (atyp == 0x01) {
                  reqLen = 4 + 4 + 2;
                } else if (atyp == 0x03) {
                  reqLen = 4 + 1 + chunks[4] + 2;
                } else {
                  reqLen = 4 + 16 + 2;
                }
                if (chunks.length < reqLen) return;
                chunks.removeRange(0, reqLen);
                client.add(const [0x05, 0x00, 0x00, 0x01, 0, 0, 0, 0, 0, 0]);
                stage = 3;
              } else {
                final reqStr = utf8.decode(chunks, allowMalformed: true);
                if (!reqStr.contains('\r\n\r\n')) return;
                const body = 'NEW_RESIDENTIAL_ISP_EXIT';
                client.write(
                  'HTTP/1.1 200 OK\r\n'
                  'Content-Type: text/plain\r\n'
                  'Content-Length: ${body.length}\r\n'
                  'Connection: close\r\n\r\n'
                  '$body',
                );
                client.flush().then((_) => client.close());
                sub.cancel();
                return;
              }
            }
          },
          onError: (_) => client.destroy(),
        );
      });

      // Disable DNS override again for local offline probing
      container.read(overrideDnsProvider.notifier).value = false;
      container
          .read(patchClashConfigProvider.notifier)
          .update(
            (cfg) => cfg.copyWith(
              dns: const Dns(
                enable: false,
                listen: '127.0.0.1:0',
                nameserverPolicy: {},
                nameserver: ['system://'],
                proxyServerNameserver: [],
                fallback: [],
                fallbackFilter: FallbackFilter(geoip: false),
              ),
            ),
          );

      // Parse residential shorthand + multi-protocol schema entries to prove real Mihomo accepts all of them!
      final newResidential = parseAiCustomProxyInput(
        '127.0.0.1:${socksServer.port}:isp_user:isp_pass',
        customNameOverride: '美西静态家宽顶替',
        relayViaDailyOverride: false,
        forbiddenLocalPort: aiPort,
        forbiddenMixedPort: mixedPort,
      ).entry!;
      final schemaCheckEntries = <AiCustomProxyEntry>[
        newResidential,
        parseAiCustomProxyInput(
          'anytls://secret@198.51.100.70:8443?sni=example.com#US-AnyTLS',
        ).entry!,
        parseAiCustomProxyInput(
          'vless://b831381d-6324-4d53-ad4f-8cda48b30811@198.51.100.71:443?security=reality&sni=www.microsoft.com&fp=chrome&pbk=cHVibGlja2V5MTIzNDU2Nzg5MDEyMzQ1Njc4OTAxMjM&sid=0123#US-VLESS',
        ).entry!,
        parseAiCustomProxyInput(
          'hy2://hypass@198.51.100.72:443?sni=example.com#US-Hy2',
        ).entry!,
        parseAiCustomProxyInput(
          'trojan://trpass@198.51.100.73:443?sni=example.com#US-Trojan',
        ).entry!,
      ];

      // 6a) Hot-replace circuit-broken node with direct authenticated residential SOCKS5
      //     (also enable allowSameCountryFailover + backup override so Mihomo parses all 5 protocol schemas!)
      container
          .read(beginnerHomeProvider.notifier)
          .update(
            (s) => s.copyWith(
              aiShield: AiShieldConfig(
                dedicatedPort: aiPort,
                allowSameCountryFailover: true,
                customProxies: schemaCheckEntries,
              ),
              profiles: {
                '1': BeginnerProfilePreset(
                  lanes: [
                    ProxyLane(
                      scene: LaneScene.ai,
                      enable: true,
                      target: BeginnerProxyTarget(
                        groupName: kAiShieldBaseGroupName,
                        proxyName: newResidential.name,
                        countryCode: 'US',
                      ),
                    ),
                  ],
                ),
              },
            ),
          );
      for (final extra in schemaCheckEntries.skip(1)) {
        container
            .read(delayDataSourceProvider.notifier)
            .setDelay(Delay(name: extra.name, url: kAiShieldHealthUrl, value: 95));
      }

      await backend.request('resetStats');
      expect(
        await setup.applyProfileChecked(force: true, silence: true),
        isTrue,
        reason: 'Real Mihomo core must load residential proxy + AnyTLS/VLESS/Hy2/Trojan schemas',
      );

      final directReplacedRes = await probe(aiPort, 'chatgpt.com');
      expect(directReplacedRes['status'], 200);
      expect(directReplacedRes['body'], 'NEW_RESIDENTIAL_ISP_EXIT');
      final beforeChainAuth = residentialAuthCount;
      expect(beforeChainAuth, greaterThan(0));

      // 6b) Chained Residential Relay Proof (`relayViaDailyProxy: true`):
      // Start a real TCP-forwarding SOCKS5 middle-mile relay (`Real-TCP-Relay-Node`),
      // inject into profile 1, flip `relayViaDailyProxy: true`, and prove physical 2-hop TCP chain!
      var relayForwardCount = 0;
      final relayServer = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => relayServer.close());
      relayServer.listen((client) {
        client.done.ignore();
        final buf = <int>[];
        Socket? upstream;
        var phase = 0;
        client.listen(
          (chunk) async {
            if (phase == 2 && upstream != null) {
              upstream!.add(chunk);
              return;
            }
            buf.addAll(chunk);
            if (phase == 0) {
              if (buf.length < 2) return;
              final nm = buf[1];
              if (buf.length < 2 + nm) return;
              buf.removeRange(0, 2 + nm);
              client.add(const [0x05, 0x00]);
              phase = 1;
            }
            if (phase == 1) {
              if (buf.length < 5) return;
              final atyp = buf[3];
              String dstHost;
              int dstPort;
              int hdrLen;
              if (atyp == 0x01) {
                if (buf.length < 10) return;
                dstHost = '${buf[4]}.${buf[5]}.${buf[6]}.${buf[7]}';
                dstPort = (buf[8] << 8) | buf[9];
                hdrLen = 10;
              } else if (atyp == 0x03) {
                final dLen = buf[4];
                if (buf.length < 5 + dLen + 2) return;
                dstHost = utf8.decode(buf.sublist(5, 5 + dLen));
                dstPort = (buf[5 + dLen] << 8) | buf[6 + dLen];
                hdrLen = 5 + dLen + 2;
              } else {
                client.destroy();
                return;
              }
              final tail = buf.sublist(hdrLen);
              buf.clear();
              relayForwardCount++;
              upstream = await Socket.connect(dstHost, dstPort);
              phase = 2;
              client.add(const [0x05, 0x00, 0x00, 0x01, 0, 0, 0, 0, 0, 0]);
              if (tail.isNotEmpty) upstream!.add(tail);
              upstream!.listen(
                client.add,
                onDone: () => client.close(),
                onError: (_) => client.destroy(),
              );
            }
          },
          onDone: () => upstream?.destroy(),
          onError: (_) => upstream?.destroy(),
        );
      }, onError: (_) {});

      final profileFile = File('${ready['home']}/profiles/1.yaml');
      final profileJson =
          jsonDecode(await profileFile.readAsString()) as Map<String, dynamic>;
      (profileJson['proxies'] as List).add({
        'name': 'Real-TCP-Relay-Node',
        'type': 'socks5',
        'server': '127.0.0.1',
        'port': relayServer.port,
      });
      await profileFile.writeAsString(jsonEncode(profileJson));

      final relayedResidential = newResidential.copyWith(
        relayViaDailyProxy: true,
      );
      container
          .read(beginnerHomeProvider.notifier)
          .update(
            (s) => s.copyWith(
              aiShield: AiShieldConfig(
                dedicatedPort: aiPort,
                customProxies: [relayedResidential, ...schemaCheckEntries.skip(1)],
              ),
              profiles: {
                '1': BeginnerProfilePreset(
                  daily: const BeginnerProxyTarget(
                    groupName: 'Main',
                    proxyName: 'Real-TCP-Relay-Node',
                    countryCode: 'US',
                  ),
                  lanes: [
                    ProxyLane(
                      scene: LaneScene.ai,
                      enable: true,
                      target: BeginnerProxyTarget(
                        groupName: kAiShieldBaseGroupName,
                        proxyName: relayedResidential.name,
                        countryCode: 'US',
                      ),
                    ),
                  ],
                ),
              },
            ),
          );

      expect(
        await setup.applyProfileChecked(force: true, silence: true),
        isTrue,
        reason: 'Real Mihomo core must load Mclash-AI-Relay dialer-proxy chain',
      );

      final chainedRes = await probe(aiPort, 'api.anthropic.com');
      expect(chainedRes['status'], 200);
      expect(chainedRes['body'], 'NEW_RESIDENTIAL_ISP_EXIT');
      expect(
        relayForwardCount,
        greaterThan(0),
        reason: 'Traffic must physically traverse Mclash-AI-Relay -> Real-TCP-Relay-Node',
      );
      expect(
        residentialAuthCount,
        greaterThan(beforeChainAuth),
        reason: 'Traffic must exit through the authenticated residential SOCKS5 server',
      );

      // 6c) Soft-open mode (`strictFailClosed: false`) with a subscription proxy-group (`🚀 节点选择`):
      // Verifies Mihomo outboundgroup/parser.go:81 accepts `empty-fallback` (leaf node, never proxy-group)
      // while keeping `🚀 节点选择` as the tail fallback inside `proxies`.
      final ppvpnJson =
          jsonDecode(await profileFile.readAsString()) as Map<String, dynamic>;
      (ppvpnJson['proxy-groups'] as List).insert(0, {
        'name': '🚀 节点选择',
        'type': 'select',
        'proxies': ['Real-TCP-Relay-Node'],
      });
      await profileFile.writeAsString(jsonEncode(ppvpnJson));
      container
          .read(beginnerHomeProvider.notifier)
          .update(
            (s) => s.copyWith(
              aiShield: s.aiShield.copyWith(strictFailClosed: false),
            ),
          );
      expect(
        await setup.applyProfileChecked(force: true, silence: true),
        isTrue,
        reason:
            'Real Mihomo core must load Mclash-AI-Ingress when strictFailClosed is false alongside 🚀 节点选择 group',
      );
      final softOpenRes = await probe(aiPort, 'chatgpt.com');
      expect(softOpenRes['status'], 200);
      expect(softOpenRes['body'], 'NEW_RESIDENTIAL_ISP_EXIT');

      // 6d) Issue #4 Real-Core DNS Policy Verification: proxied overseas DoH (`#🚀 节点选择`)
      // must NOT pull domestic resolvers into generic `dns.nameserver`, and all generated
      // domestic `nameserver-policy` entries must pass real Mihomo `validateConfig` without GEOSITE.dat!
      final issue4Prepared = await makeRealProfileTask(
        MakeRealProfileState(
          profilesPath: ready['home'] as String,
          profileId: 922,
          rawConfig: <String, dynamic>{
            'mixed-port': mixedPort,
            'mode': 'rule',
            'proxies': [
              {
                'name': '🇺🇸 US Residential',
                'type': 'socks5',
                'server': '127.0.0.1',
                'port': targetPort,
              },
            ],
            'proxy-groups': [
              {
                'name': '🚀 节点选择',
                'type': 'select',
                'proxies': ['🇺🇸 US Residential'],
              },
            ],
            'dns': {
              'enable': true,
              'listen': '127.0.0.1:0',
              'enhanced-mode': 'fake-ip',
              'respect-rules': false,
              'nameserver': ['https://dns.google/dns-query#🚀 节点选择'],
            },
            'rules': ['MATCH,🚀 节点选择'],
          },
          realPatchConfig: const PatchClashConfig(
            mode: Mode.rule,
            ipv6: false,
            tun: Tun(enable: false),
          ),
          overrideDns: false,
          appendSystemDns: false,
          proxyGroups: const [],
          rules: const [],
          addedRules: const [],
          defaultUA: 'clash.meta',
          lanes: const [
            ProxyLane(
              scene: LaneScene.ai,
              enable: true,
              target: BeginnerProxyTarget(
                groupName: '🚀 节点选择',
                proxyName: '🇺🇸 US Residential',
                countryCode: 'US',
              ),
            ),
          ],
          aiShield: AiShieldConfig(
            dedicatedIngressEnabled: true,
            dedicatedPort: aiPort,
            strictFailClosed: true,
          ),
        ),
      );
      final issue4TempDir = Directory('${ready['home']}/temp');
      await issue4TempDir.create(recursive: true);
      final issue4File = File('${issue4TempDir.path}/issue4-dns.yaml');
      await issue4File.writeAsString(issue4Prepared.yaml);
      expect(
        await backend.validateConfig(issue4File.path),
        isEmpty,
        reason:
            'Real Mihomo core must validate domestic nameserver-policy without GEOSITE.dat',
      );
      final issue4Dns =
          (loadYaml(issue4Prepared.yaml) as YamlMap)['dns'] as YamlMap;
      expect(
        List<String>.from(issue4Dns['nameserver'] as List),
        equals(const <String>['https://dns.google/dns-query#🚀 节点选择']),
      );
      expect(issue4Prepared.yaml, contains('+.weixin.qq.com'));

      // Long-running stop/restart listener hygiene check (verifies Go stopListeners()
      // closes inboundListeners so AI Shield dedicatedPort never leaks on Stop/Suspend).
      expect(await core.stopListener(), isTrue);
      final reboundCheck = await ServerSocket.bind(
        InternetAddress.loopbackIPv4,
        aiPort,
      );
      await reboundCheck.close();

      expect(await core.startListener(), isTrue);
      final resumedRes = await probe(aiPort, 'api.anthropic.com');
      expect(resumedRes['status'], 200);
      expect(resumedRes['body'], 'NEW_RESIDENTIAL_ISP_EXIT');
    },
    skip: resolvedCore == null
        ? 'FlClashCore binary not built; set MCLASH_TEST_CORE to run'
        : false,
  );
}

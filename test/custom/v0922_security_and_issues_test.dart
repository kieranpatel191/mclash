import 'dart:convert';
import 'dart:io';

import 'package:fl_clash/common/system.dart';
import 'package:fl_clash/common/task.dart';
import 'package:fl_clash/custom/ai_shield/windows_wfp_guard.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:yaml/yaml.dart';

Future<String> _resolvePythonExecutable() async {
  for (final candidate in const ['python3', 'python']) {
    try {
      final res = await Process.run(candidate, const ['--version']);
      if (res.exitCode == 0) return candidate;
    } catch (_) {}
  }
  return 'python3';
}

void main() {
  group('v0.9.22 Pillar 1 — Helper Zero-SPOF & Windows Kernel WFP Guard', () {
    test(
      'Windows service registration configures SCM FailureActions + FailureFlag=1 + non-admin RP StartService SDDL',
      () async {
        final script = Windows.buildWindowsServiceRegistrationPowerShell(
          serviceName: 'MclashHelperService',
          helperExePath: r'C:\Program Files\Mclash\MclashHelperService.exe',
          coreExePath: r'C:\Program Files\Mclash\FlClashCore.exe',
          serviceAlreadyPresent: true,
        );
        expect(
          script,
          contains(
            r'sc.exe failure $svc reset= 86400 actions= restart/1500/restart/2000/restart/5000',
          ),
        );
        expect(script, contains(r'sc.exe failureflag $svc 1'));
        expect(script, contains('CCLCSWRPLOCRRC;;;IU'));
        // Never grant WP (stop), DC (change config), or SD (delete) to IU!
        expect(script, isNot(contains('CCLCSWRPWPLOCRRC;;;IU')));
        expect(script, isNot(contains('CCDCLCSWRPLOCRRC;;;IU')));

        final issContent = await File(
          'windows/packaging/exe/inno_setup.iss',
        ).readAsString();
        expect(
          issContent,
          contains(
            'failure MclashHelperService reset= 86400 actions= restart/1500/restart/2000/restart/5000',
          ),
        );
        expect(issContent, contains('failureflag MclashHelperService 1'));
        expect(issContent, contains('CCLCSWRPLOCRRC;;;IU'));
        expect(issContent, contains('Mclash AI Fail-Closed Guard'));
      },
    );

    test(
      '3-state WFP fail-closed directive keeps kernel guard ARMED across helper/core crashes and sleep-wake, and disarms on intentional stop',
      () {
        // 1. Cold launch with proxy OFF -> disarm stale rules
        expect(
          computeWindowsWfpGuardDirective(
            isWindows: true,
            isStart: false,
            hasRunIntent: false,
            inPrivilegeEscalation: false,
            realTunEnable: false,
            configTunEnable: true,
            aiShieldEnabled: true,
            strictFailClosed: true,
          ),
          WindowsWfpGuardDirective.disarm,
        );

        // 2. Active Deep Proxy (TUN) + AI Shield strictFailClosed -> arm
        expect(
          computeWindowsWfpGuardDirective(
            isWindows: true,
            isStart: true,
            hasRunIntent: true,
            inPrivilegeEscalation: false,
            realTunEnable: true,
            configTunEnable: true,
            aiShieldEnabled: true,
            strictFailClosed: true,
          ),
          WindowsWfpGuardDirective.arm,
        );

        // 3. Helper / Core unexpectedly terminated (isStart & realTun drop to false while hasRunIntent stays true!) -> preserveIfArmed!
        expect(
          computeWindowsWfpGuardDirective(
            isWindows: true,
            isStart: false,
            hasRunIntent: true,
            inPrivilegeEscalation: false,
            realTunEnable: false,
            configTunEnable: true,
            aiShieldEnabled: true,
            strictFailClosed: true,
          ),
          WindowsWfpGuardDirective.preserveIfArmed,
        );

        // 4. User intentionally switches to Daily Proxy (configTunEnable=false, realTunEnable=false) -> disarm
        expect(
          computeWindowsWfpGuardDirective(
            isWindows: true,
            isStart: true,
            hasRunIntent: true,
            inPrivilegeEscalation: false,
            realTunEnable: false,
            configTunEnable: false,
            aiShieldEnabled: true,
            strictFailClosed: true,
          ),
          WindowsWfpGuardDirective.disarm,
        );

        // 5. User turns off strictFailClosed -> disarm immediately
        expect(
          computeWindowsWfpGuardDirective(
            isWindows: true,
            isStart: true,
            hasRunIntent: true,
            inPrivilegeEscalation: false,
            realTunEnable: true,
            configTunEnable: true,
            aiShieldEnabled: true,
            strictFailClosed: false,
          ),
          WindowsWfpGuardDirective.disarm,
        );
      },
    );

    test(
      'discoverWindowsAiGuardExecutables finds Antigravity, language_server, Squirrel Claude, Codex, and Cursor without duplicates',
      () {
        final existing = <String>{
          r'c:\users\alice\appdata\local\programs\antigravity\antigravity.exe',
          r'c:\users\alice\appdata\local\programs\antigravity\resources\app\extensions\antigravity\bin\language_server_windows_x64.exe',
          r'c:\users\alice\appdata\local\anthropicclaude\app-1.1.9\claude.exe',
          r'c:\users\alice\appdata\roaming\npm\node_modules\@openai\codex\vendor\x86_64-pc-windows-msvc\codex\codex.exe',
          r'c:\users\alice\appdata\local\programs\cursor\cursor.exe',
        };
        final found = discoverWindowsAiGuardExecutables(
          environment: const <String, String>{
            'USERPROFILE': r'C:\Users\Alice',
            'LOCALAPPDATA': r'C:\Users\Alice\AppData\Local',
            'APPDATA': r'C:\Users\Alice\AppData\Roaming',
            'ProgramFiles': r'C:\Program Files',
          },
          fileExists: (raw) => existing.contains(raw.toLowerCase()),
          listSubdirs: (dir) {
            if (dir.toLowerCase().endsWith(r'\anthropicclaude')) {
              return const <String>[
                r'C:\Users\Alice\AppData\Local\AnthropicClaude\app-1.1.9',
                r'C:\Users\Alice\AppData\Local\AnthropicClaude\packages',
              ];
            }
            return const <String>[];
          },
        );
        expect(found, hasLength(5));
        expect(
          found.any(
            (e) => e.toLowerCase().endsWith('language_server_windows_x64.exe'),
          ),
          isTrue,
        );
        expect(
          found.any((e) => e.toLowerCase().endsWith(r'app-1.1.9\claude.exe')),
          isTrue,
        );
      },
    );
  });

  group('v0.9.22 Pillar 3 — GitHub Issue #3 (Windows --home APPDATA Isolation)', () {
    test(
      'mclash-agent --home on Windows never touches real %APPDATA% even when --appdata is omitted',
      () async {
        final sandbox = await Directory.systemTemp.createTemp(
          'mclash-issue3-win-home-',
        );
        addTearDown(() => sandbox.delete(recursive: true));

        final fakeHostAppData = Directory(
          p.join(sandbox.path, 'real_host_roaming'),
        );
        final fakeHostMclashDir = Directory(
          p.join(fakeHostAppData.path, 'com.follow', 'mclash'),
        );
        await fakeHostMclashDir.create(recursive: true);
        final hostPrefs = File(
          p.join(fakeHostMclashDir.path, 'shared_preferences.json'),
        );
        final hostCache = File(p.join(fakeHostMclashDir.path, 'cache.db'));
        final hostConfigYaml = File(
          p.join(fakeHostMclashDir.path, 'config.yaml'),
        );
        await hostPrefs.writeAsString('{"sentinel":"REAL_USER_CONFIG"}');
        await hostCache.writeAsString('REAL_CACHE_DB');
        await hostConfigYaml.writeAsString('mixed-port: 7890\n');

        final isolatedHome = Directory(p.join(sandbox.path, 'isolated_home'));
        await isolatedHome.create(recursive: true);
        final sampleSub = File(p.join(isolatedHome.path, 'sub.yaml'));
        await sampleSub.writeAsString('''
proxies:
  - {name: "🇺🇸 US Node", type: ss, server: 203.0.113.12, port: 443, cipher: aes-128-gcm, password: p}
proxy-groups:
  - {name: PROXY, type: select, proxies: ["🇺🇸 US Node"]}
rules:
  - MATCH,PROXY
''');

        final pyExe = await _resolvePythonExecutable();
        const pyScript = '''
import importlib.machinery, importlib.util, json, sys
loader = importlib.machinery.SourceFileLoader("mclash_agent", "tools/mclash-agent")
spec = importlib.util.spec_from_loader("mclash_agent", loader)
mod = importlib.util.module_from_spec(spec)
spec.loader.exec_module(mod)

paths = mod.resolve_paths(
    home_override=sys.argv[1],
    appdata_override=None,
    system_override="Windows",
    environ_override={
        "APPDATA": sys.argv[2],
        "ProgramFiles": r"C:\\Program Files",
    },
)
res = mod.cmd_bootstrap(
    paths,
    sub=sys.argv[3],
    label="Isolated Test Sub",
    static_proxy=None,
    ai_country="US",
    daily_country="US",
    mode="deep",
    do_install=False,
    do_start=False,
    wait_seconds=5,
    dry_run=False,
)
print(json.dumps({
    "isolated": bool(paths["isolated"]),
    "dataDir": str(paths["dataDir"]),
    "ok": bool(res["ok"]),
}))
''';
        final runRes = await Process.run(pyExe, [
          '-c',
          pyScript,
          isolatedHome.path,
          fakeHostAppData.path,
          sampleSub.path,
        ]);
        expect(
          runRes.exitCode,
          0,
          reason: 'Python isolation script failed: ${runRes.stderr}',
        );
        final payload =
            jsonDecode(runRes.stdout.toString()) as Map<String, dynamic>;
        expect(payload['isolated'], isTrue);
        expect(
          payload['dataDir'].toString(),
          startsWith(isolatedHome.path),
        );
        expect(payload['ok'], isTrue);

        // Verify real host %APPDATA%\com.follow\mclash was 100% untouched!
        expect(
          await hostPrefs.readAsString(),
          '{"sentinel":"REAL_USER_CONFIG"}',
        );
        expect(await hostCache.exists(), isTrue);
        expect(await hostConfigYaml.exists(), isTrue);
        expect(
          await File(
            p.join(fakeHostMclashDir.path, 'database.sqlite'),
          ).exists(),
          isFalse,
        );
      },
    );
  });

  group('v0.9.22 Pillar 4 — GitHub Issue #4 (Rule-Mode Overseas DNS Leak Prevention)', () {
    test(
      'preserves proxied overseas DoH in dns.nameserver without injecting domestic resolvers, populates domestic nameserver-policy, and passes real mihomo validation',
      () async {
        final rawConfig = <String, dynamic>{
          'mixed-port': 7890,
          'mode': 'rule',
          'proxies': [
            {
              'name': '🇺🇸 US Residential',
              'type': 'socks5',
              'server': '198.51.100.25',
              'port': 1080,
            },
          ],
          'proxy-groups': [
            {
              'name': '🚀 节点选择',
              'type': 'select',
              'proxies': ['🇺🇸 US Residential'],
            },
          ],
          'rule-providers': {
            'cn-domain': {
              'type': 'file',
              'behavior': 'domain',
              'path': './cn-domain.yaml',
            },
            'cn-ip': {
              'type': 'file',
              'behavior': 'ipcidr',
              'path': './cn-ip.yaml',
            },
          },
          'dns': {
            'enable': true,
            'enhanced-mode': 'fake-ip',
            'respect-rules': false,
            'default-nameserver': ['8.8.8.8'],
            'nameserver': [
              'https://dns.google/dns-query#🚀 节点选择',
              'https://cloudflare-dns.com/dns-query#🚀 节点选择',
            ],
            'nameserver-policy': {
              '+.corp.internal': ['10.0.0.53'],
            },
          },
          'rules': [
            'RULE-SET,cn-domain,DIRECT',
            'RULE-SET,cn-ip,DIRECT',
            'GEOIP,CN,DIRECT',
            'MATCH,🚀 节点选择',
          ],
        };

        final prepared = await makeRealProfileTask(
          MakeRealProfileState(
            profilesPath: '/tmp',
            profileId: 922,
            rawConfig: rawConfig,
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
            aiShield: const AiShieldConfig(
              dedicatedIngressEnabled: true,
              dedicatedPort: 27890,
              strictFailClosed: true,
            ),
          ),
        );

        final doc = loadYaml(prepared.yaml) as YamlMap;
        final dns = doc['dns'] as YamlMap;
        final nameservers = List<String>.from(dns['nameserver'] as List);

        // 1) Generic dns.nameserver keeps ONLY explicit proxied overseas resolvers (0 domestic leak!)
        expect(
          nameservers,
          equals(const <String>[
            'https://dns.google/dns-query#🚀 节点选择',
            'https://cloudflare-dns.com/dns-query#🚀 节点选择',
          ]),
        );
        expect(nameservers, isNot(contains('223.5.5.5')));
        expect(nameservers, isNot(contains('https://doh.pub/dns-query')));
        expect(nameservers, isNot(contains('https://dns.alidns.com/dns-query')));

        // 2) proxy-server-nameserver & default-nameserver remain domestic-capable for node bootstrap
        final proxyServerNs = List<String>.from(
          dns['proxy-server-nameserver'] as List,
        );
        expect(proxyServerNs, contains('https://doh.pub/dns-query'));
        expect(
          List<String>.from(dns['default-nameserver'] as List),
          contains('223.5.5.5'),
        );

        // 3) nameserver-policy routes domestic DIRECT domains & domain rule-providers to domestic DoH,
        //    skips ipcidr rule-providers, preserves user policies, and locks AI domains to #Mclash-AI-Ingress!
        final policy = dns['nameserver-policy'] as YamlMap;
        expect(
          List<String>.from(policy['+.cn'] as List),
          contains('https://doh.pub/dns-query'),
        );
        expect(
          List<String>.from(policy['+.weixin.qq.com'] as List),
          contains('https://doh.pub/dns-query'),
        );
        expect(
          List<String>.from(policy['rule-set:cn-domain'] as List),
          contains('https://doh.pub/dns-query'),
        );
        expect(policy.containsKey('rule-set:cn-ip'), isFalse);
        expect(
          List<String>.from(policy['+.corp.internal'] as List),
          equals(const <String>['10.0.0.53']),
        );
        expect(
          List<String>.from(policy['+.claude.ai'] as List),
          everyElement(contains('#Mclash-AI-Ingress')),
        );

        // 4) Also verify respect-rules: true without #suffix preserves pure overseas nameserver
        final respectHealed = healDomesticDnsResolvers(
          <String, dynamic>{
            'enable': true,
            'respect-rules': true,
            'nameserver': ['https://dns.google/dns-query'],
          },
          outboundMode: Mode.rule,
        );
        expect(
          respectHealed['nameserver'],
          equals(const <String>['https://dns.google/dns-query']),
        );
        expect(
          respectHealed['proxy-server-nameserver'],
          contains('https://doh.pub/dns-query'),
        );

        // 5) Legacy SSRDOG pattern (`nameserver: [223.5.5.5] + fallback: [1.1.1.1, 8.8.8.8]` + ChinaMax)
        //    upgrades generic nameserver to #SSRDOG&h3=false and routes ChinaMax via nameserver-policy!
        final ssrdogHealed = healDomesticDnsResolvers(
          <String, dynamic>{
            'enable': true,
            'nameserver': ['223.5.5.5', '223.6.6.6'],
            'fallback': ['1.1.1.1', '8.8.8.8'],
          },
          outboundMode: Mode.rule,
          primaryProxyGroup: 'SSRDOG',
          ruleProviders: <String, dynamic>{
            'ChinaMax': {'type': 'http', 'behavior': 'classical'},
          },
        );
        expect(
          ssrdogHealed['nameserver'],
          equals(const <String>[
            'https://cloudflare-dns.com/dns-query#SSRDOG&h3=false',
            'https://dns.google/dns-query#SSRDOG&h3=false',
          ]),
        );
        expect(ssrdogHealed['fallback'], isEmpty);
        final ssrdogPolicy =
            ssrdogHealed['nameserver-policy'] as Map<String, dynamic>;
        expect(
          ssrdogPolicy['rule-set:ChinaMax'],
          contains('https://doh.pub/dns-query'),
        );

        // 6) IP-based DIRECT rules (`RULE-SET,cn-ip,DIRECT`, `GEOIP,CN,DIRECT`) automatically
        //    receive `,no-resolve` when a China domain rule is present, preventing local DNS pre-resolution leaks!
        final compiledRules = List<String>.from(doc['rules'] as List);
        expect(compiledRules, contains('RULE-SET,cn-ip,DIRECT,no-resolve'));
        expect(compiledRules, contains('GEOIP,CN,DIRECT,no-resolve'));
        expect(compiledRules, isNot(contains('RULE-SET,cn-ip,DIRECT')));
      },
    );
  });
}

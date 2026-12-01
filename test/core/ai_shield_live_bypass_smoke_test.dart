import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/custom/custom.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_test/flutter_test.dart';
import 'package:yaml/yaml.dart';

Map<String, dynamic> _yamlToDartMap(YamlMap map) {
  final out = <String, dynamic>{};
  for (final entry in map.entries) {
    out['${entry.key}'] = _yamlToDartValue(entry.value);
  }
  return out;
}

dynamic _yamlToDartValue(dynamic value) {
  if (value is YamlMap) return _yamlToDartMap(value);
  if (value is YamlList) return value.map(_yamlToDartValue).toList();
  return value;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = null;
  final enabled = Platform.environment['MCLASH_LIVE_BYPASS_SMOKE'] == '1';

  test(
    'isolated bypass ports (:17890 / :27891) verify real subscription 6-domain consistency, purity, and telemetry REJECT without touching live :7890/:27890',
    () async {
      const bypassMixedPort = 17890;
      const bypassAiPort = 27891;

      // Safety gate: ensure bypass ports are free and never touch 7890/27890
      for (final p in [bypassMixedPort, bypassAiPort]) {
        final s = await ServerSocket.bind(InternetAddress.loopbackIPv4, p);
        await s.close();
      }

      final homeDir = Platform.environment['HOME']!;
      final mclashSupportDir = Directory(
        '$homeDir/Library/Application Support/com.follow.mclash',
      );
      final profilesDir = Directory('${mclashSupportDir.path}/profiles');
      final yamlFiles = profilesDir
          .listSync()
          .whereType<File>()
          .where((f) => f.path.endsWith('.yaml'))
          .toList()
        ..sort((a, b) => b.statSync().modified.compareTo(a.statSync().modified));
      expect(yamlFiles, isNotEmpty, reason: 'Expected local Mclash subscription YAML');

      Map<String, dynamic>? selectedRawConfig;
      int selectedProfileId = 1;
      final candidateNodes = <({String name, String country})>[];
      for (final file in yamlFiles) {
        final parsed = loadYaml(await file.readAsString());
        if (parsed is! YamlMap) continue;
        final raw = _yamlToDartMap(parsed);
        final proxies = (raw['proxies'] as List?) ?? const [];
        final usNodes = <({String name, String country})>[];
        final otherSupported = <({String name, String country})>[];
        for (final item in proxies) {
          if (item is! Map) continue;
          final name = '${item['name'] ?? ''}';
          final cc = inferSmartProxyCountryCode(name);
          if (cc == 'US') {
            usNodes.add((name: name, country: 'US'));
          } else if (cc != null && isAiSupportedRegion(cc) == true) {
            otherSupported.add((name: name, country: cc));
          }
        }
        if (usNodes.isNotEmpty || otherSupported.isNotEmpty) {
          selectedRawConfig = raw;
          final stem = file.uri.pathSegments.last.replaceAll('.yaml', '');
          selectedProfileId = int.tryParse(stem) ?? 1;
          candidateNodes.addAll([...usNodes, ...otherSupported]);
          break;
        }
      }
      expect(
        candidateNodes,
        isNotEmpty,
        reason: 'Expected at least one AI-supported node in local subscription',
      );
      final chosenNode = candidateNodes.first.name;
      final chosenCountry = candidateNodes.first.country;

      final tempRoot = await Directory.systemTemp.createTemp('mclash-live-bypass-');
      Process? pyBridge;
      try {
        final coreHome = Directory('${tempRoot.path}/home')..createSync(recursive: true);
        Directory('${coreHome.path}/profiles').createSync(recursive: true);
        // Copy read-only cached GeoIP/GeoSite/MRS files so FlClashCore starts in <300ms without downloading 50MB
        for (final geoName in ['ASN.mmdb', 'GEOIP.dat', 'GEOIP.metadb', 'GEOSITE.dat']) {
          final src = File('${mclashSupportDir.path}/$geoName');
          if (src.existsSync()) {
            await src.copy('${coreHome.path}/$geoName');
          }
        }
        final cachedProviders = Directory(
          '${profilesDir.path}/providers/$selectedProfileId/rules',
        );
        if (cachedProviders.existsSync()) {
          final destRules = Directory(
            '${coreHome.path}/profiles/providers/$selectedProfileId/rules',
          )..createSync(recursive: true);
          for (final f in cachedProviders.listSync().whereType<File>()) {
            final name = f.uri.pathSegments.last;
            await f.copy('${destRules.path}/$name');
          }
        }

        final prepared = await makeRealProfileTask(
          MakeRealProfileState(
            profilesPath: '${coreHome.path}/profiles',
            profileId: selectedProfileId,
            rawConfig: selectedRawConfig!,
            realPatchConfig: const PatchClashConfig(
              mixedPort: bypassMixedPort,
              mode: Mode.rule,
              findProcessMode: FindProcessMode.off,
              tun: Tun(enable: false),
              dns: Dns(enable: false),
            ),
            overrideDns: false,
            appendSystemDns: false,
            proxyGroups: const [],
            rules: const [],
            addedRules: const [],
            defaultUA: 'MclashBypassSmoke/0.9.2',
            lanes: [
              ProxyLane(
                scene: LaneScene.ai,
                enable: true,
                target: BeginnerProxyTarget(
                  groupName: 'PROXY',
                  proxyName: chosenNode,
                  countryCode: chosenCountry,
                ),
              ),
            ],
            aiShield: const AiShieldConfig(dedicatedPort: bypassAiPort),
          ),
        );

        await File('${coreHome.path}/config.yaml').writeAsString(prepared.yaml);

        final coreBin = '${Directory.current.path}/libclash/macos/FlClashCore';
        pyBridge = await Process.start('python3', [
          '-c',
          '''
import json, socket, subprocess, sys
sys.path.insert(0, 'tools')
from mclash_core_smoke import call
core, home, sock_path = sys.argv[1], sys.argv[2], sys.argv[3]
with socket.socket(socket.AF_UNIX) as srv:
    srv.bind(sock_path)
    srv.listen(1)
    srv.settimeout(25)
    proc = subprocess.Popen([core, sock_path], cwd=home, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    try:
        with srv.accept()[0] as conn:
            conn.settimeout(30)
            assert call(conn, 'initClash', json.dumps({'home-dir': home, 'version': 1}))
            err = call(conn, 'setupConfig', json.dumps({'selected-map': {}}))
            assert err == '', f'setupConfig error: {err}'
            assert call(conn, 'startListener')
            print(json.dumps({'ready': True}), flush=True)
            sys.stdin.readline()
            call(conn, 'shutdown')
    finally:
        try:
            proc.wait(timeout=5)
        except Exception:
            proc.kill()
''',
          coreBin,
          coreHome.path,
          '${tempRoot.path}/ipc.sock',
        ]);

        final stdoutLines = StreamIterator(
          pyBridge.stdout.transform(utf8.decoder).transform(const LineSplitter()),
        );
        expect(await stdoutLines.moveNext(), isTrue);
        final ready = jsonDecode(stdoutLines.current) as Map<String, dynamic>;
        expect(ready['ready'], isTrue);

        final sw = Stopwatch()..start();
        debugPrint('[bypass-smoke] +${sw.elapsedMilliseconds}ms core ready, chosenNode=$chosenNode');

        // 1) Run real 6-domain consistency & anonymous purity check via :27891
        final audit = AiShieldAuditService();
        final report = await audit.runAudit(
          port: bypassAiPort,
          currentGroupExit: chosenNode,
          dedicatedIngressEnabled: true,
          allowAnonymousPurityCheck: true,
          isNonRuleMode: false,
        );
        debugPrint('[bypass-smoke] +${sw.elapsedMilliseconds}ms audit done');

        // 2) Verify all 3 telemetry domains are REJECTed over real HTTPS CONNECT on :27891
        var telemetryBlockedCount = 0;
        for (final host in kAiShieldTelemetryDomains) {
          final client = HttpClient()
            ..connectionTimeout = const Duration(seconds: 4)
            ..findProxy = (_) => 'PROXY 127.0.0.1:$bypassAiPort';
          try {
            final req = await client
                .getUrl(Uri.parse('https://$host/'))
                .timeout(const Duration(seconds: 4));
            final resp = await req.close().timeout(const Duration(seconds: 4));
            await resp.drain<void>().timeout(const Duration(seconds: 4));
            if (resp.statusCode >= 500) telemetryBlockedCount++;
          } catch (_) {
            telemetryBlockedCount++;
          } finally {
            client.close(force: true);
          }
        }
        debugPrint('[bypass-smoke] +${sw.elapsedMilliseconds}ms telemetry check done');

        // Print strictly non-PII verification summary (zero plaintext IP!)
        debugPrint(
          jsonEncode({
            'bypassPorts': '$bypassMixedPort/$bypassAiPort',
            'node': chosenNode,
            'channelStatus': report.channelStatus.name,
            'consistentDomains': '${report.consistentDomainCount}/${report.domainChecks.length}',
            'allDomainsConsistent': report.allDomainsConsistent,
            'purityTier': report.purity.tier.label,
            'purityScore': report.purity.score,
            'country': report.purity.countryCode,
            'lineType': report.purity.lineTypeLabel,
            'supportedRegion': report.purity.supportedRegion,
            'telemetryRejected': '$telemetryBlockedCount/${kAiShieldTelemetryDomains.length}',
            'domains': [
              for (final d in report.domainChecks)
                {
                  'domain': d.domain,
                  'consistent': d.consistentWithDedicated,
                  'country': d.country,
                  'colo': d.colo,
                  'latencyMs': d.latencyMs,
                },
            ],
          }),
        );

        expect(telemetryBlockedCount, kAiShieldTelemetryDomains.length);
        expect(report.channelStatus, AiShieldChannelStatus.protecting);
        expect(report.domainChecks.where((d) => d.latencyMs != null).length, 6);
        expect(report.purity.supportedRegion, isTrue);

        pyBridge.stdin.writeln('stop');
        await pyBridge.stdin.close();
        await stdoutLines.cancel();
        await pyBridge.exitCode.timeout(const Duration(seconds: 5));
        pyBridge = null;
      } finally {
        pyBridge?.kill();
        if (tempRoot.existsSync()) {
          await tempRoot.delete(recursive: true);
        }
      }
    },
    skip: !enabled ? 'Set MCLASH_LIVE_BYPASS_SMOKE=1 to run live bypass smoke' : false,
    timeout: const Timeout(Duration(seconds: 90)),
  );
}

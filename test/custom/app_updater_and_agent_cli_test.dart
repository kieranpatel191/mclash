import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:fl_clash/custom/app_updater.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/models/mclash_release.dart';
import 'package:fl_clash/views/about.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Mclash In-App Updater & SHA-256 Integrity Gate', () {
    test(
      'parses artifact SHA-256 & size, downloads with progress, verifies SHA-256, and blocks tampered binaries (TOCTOU)',
      () async {
        final isolatedRoot = await Directory.systemTemp.createTemp(
          'mclash-updater-root-',
        );
        addTearDown(() async {
          await isolatedRoot.delete(recursive: true);
        });

        final fakeDmgBytes = utf8.encode('notarized-mclash-dmg-payload-v0918');
        final validSha = sha256.convert(fakeDmgBytes).toString();

        final manifestJson = <String, dynamic>{
          'project': 'mclash',
          'channel': 'stable',
          'version': '0.9.19-2026120501',
          'notes': '1. 新增应用内一键校验更新\n2. 新增零依赖 mclash-agent CLI',
          'downloads': [
            {
              'url':
                  '/downloads/stable/0.9.19-2026120501/Mclash-0.9.19-2026120501-macos-arm64.dmg',
              'file': 'Mclash-0.9.19-2026120501-macos-arm64.dmg',
              'platform': 'macOS 13+ · Apple Silicon (M1–M4)',
              'size': fakeDmgBytes.length,
              'sha256': validSha,
            },
          ],
        };
        final release = MclashRelease.fromJson(manifestJson);
        expect(release.shortVersion, '0.9.19');
        expect(release.artifactForArch('arm64')?.sha256, validSha);

        // Invalid SHA-256 length in manifest must fail closed
        expect(
          () => MclashRelease.fromJson({
            ...manifestJson,
            'downloads': [
              {
                'url':
                    '/downloads/stable/0.9.19-2026120501/Mclash-0.9.19-2026120501-macos-arm64.dmg',
                'sha256': 'not-a-valid-sha256',
              },
            ],
          }),
          throwsFormatException,
        );

        final launchedPaths = <String>[];
        final progressSnapshots = <double>[];

        final container = ProviderContainer(
          overrides: [
            appUpdateInstalledVersionProvider.overrideWithValue(
              '0.9.18+2026120402',
            ),
            appUpdateHostArchProvider.overrideWithValue('arm64'),
            appUpdateHomeDirProvider.overrideWithValue(
              Future.value(isolatedRoot.path),
            ),
            appUpdateManifestFetcherProvider.overrideWithValue(
              () async => release,
            ),
            appUpdateArtifactDownloaderProvider.overrideWithValue(({
              required artifact,
              required destinationFile,
              cancelToken,
              onProgress,
            }) async {
              await destinationFile.parent.create(recursive: true);
              final half = fakeDmgBytes.length ~/ 2;
              onProgress?.call(half, fakeDmgBytes.length);
              await destinationFile.writeAsBytes(fakeDmgBytes);
              onProgress?.call(fakeDmgBytes.length, fakeDmgBytes.length);
              return destinationFile;
            }),
            appUpdateInstallerLauncherProvider.overrideWithValue((file) async {
              launchedPaths.add(file.path);
              return true;
            }),
          ],
        );
        addTearDown(container.dispose);

        container.listen<AppUpdateState>(appUpdateProvider, (_, next) {
          if (next.phase == AppUpdatePhase.downloading) {
            progressSnapshots.add(next.progress);
          }
        });

        final notifier = container.read(appUpdateProvider.notifier);
        final detected = await notifier.checkForUpdate();
        expect(detected?.version, '0.9.19+2026120501');
        expect(container.read(appUpdateProvider).hasUpdate, isTrue);
        expect(container.read(appUpdateProvider).canDirectDownload, isTrue);

        final ok = await notifier.downloadAndInstall(autoLaunch: true);
        expect(ok, isTrue);
        expect(progressSnapshots, isNotEmpty);
        expect(
          container.read(appUpdateProvider).phase,
          AppUpdatePhase.readyToInstall,
        );
        expect(launchedPaths, hasLength(1));

        // Simulate TOCTOU tampering on disk after verification -> launchVerifiedInstaller MUST block & delete!
        final savedPath = container.read(appUpdateProvider).verifiedFilePath!;
        await File(savedPath).writeAsString('tampered-evil-bytes');
        final tamperedLaunch = await notifier.launchVerifiedInstaller();
        expect(tamperedLaunch, isFalse);
        expect(container.read(appUpdateProvider).phase, AppUpdatePhase.error);
        expect(await File(savedPath).exists(), isFalse);
      },
    );

    testWidgets(
      'AboutView & AppUpdateCenterPanel render version, blue-dot status, manual check, download CTA, and auto-check switch cleanly even at 380x400',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(380, 400));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final release = MclashRelease.fromJson({
          'project': 'mclash',
          'channel': 'stable',
          'version': '0.9.19-2026120501',
          'notes': '支持应用内一键下载校验升级',
          'downloads': [
            {
              'url':
                  '/downloads/stable/0.9.19-2026120501/Mclash-0.9.19-2026120501-macos-arm64.dmg',
              'sha256': 'a' * 64,
              'size': 45000000,
            },
          ],
        });

        final container = ProviderContainer(
          overrides: [
            appUpdateInstalledVersionProvider.overrideWithValue(
              '0.9.18+2026120402',
            ),
            appUpdateHostArchProvider.overrideWithValue('arm64'),
            appUpdateManifestFetcherProvider.overrideWithValue(
              () async => release,
            ),
          ],
        );
        addTearDown(container.dispose);

        await container.read(appUpdateProvider.notifier).checkForUpdate();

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
              theme: ThemeData.dark(useMaterial3: true),
              home: const MediaQuery(
                data: MediaQueryData(
                  size: Size(380, 400),
                  disableAnimations: true,
                ),
                child: AboutView(),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.textContaining('v0.9.18'), findsWidgets);
        expect(find.byKey(const ValueKey('update-manual-check-btn')), findsOneWidget);
        expect(
          find.byKey(const ValueKey('update-download-install-btn')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('update-auto-check-switch')),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('Zero-Dependency mclash-agent Cross-Language Bootstrap E2E', () {
    test(
      'bootstraps Clash YAML + two-hop static residential proxy and Base64 URIs into Drift v3 SQLite + Dart-compatible Config',
      () async {
        final fakeHome = await Directory.systemTemp.createTemp(
          'mclash-agent-e2e-',
        );
        addTearDown(() => fakeHome.delete(recursive: true));

        // 1. Write sample Clash YAML subscription with HK, SG, and US nodes
        final sampleSub = File('${fakeHome.path}/sample-sub.yaml');
        await sampleSub.writeAsString('''
proxies:
  - {name: "🇭🇰 香港 IEPL 01", type: ss, server: 203.0.113.10, port: 443, cipher: aes-128-gcm, password: p1}
  - {name: "🇸🇬 新加坡 BGP 01", type: ss, server: 203.0.113.11, port: 443, cipher: aes-128-gcm, password: p2}
  - {name: "🇺🇸 美国 洛杉矶 01", type: ss, server: 203.0.113.12, port: 443, cipher: aes-128-gcm, password: p3}
proxy-groups:
  - name: PROXY
    type: select
    proxies:
      - "🇭🇰 香港 IEPL 01"
      - "🇸🇬 新加坡 BGP 01"
      - "🇺🇸 美国 洛杉矶 01"
rules:
  - MATCH,PROXY
''');

        Future<String> resolvePython() async {
          for (final candidate in const ['python3', 'python']) {
            try {
              final res = await Process.run(candidate, const ['--version']);
              if (res.exitCode == 0) return candidate;
            } catch (_) {}
          }
          return 'python3';
        }

        final pyExe = await resolvePython();
        final fakeAppData = Directory('${fakeHome.path}/AppData/Roaming');
        final fakeLocalAppData = Directory('${fakeHome.path}/AppData/Local');
        await fakeAppData.create(recursive: true);
        await fakeLocalAppData.create(recursive: true);
        final isolatedEnv = <String, String>{
          'HOME': fakeHome.path,
          'USERPROFILE': fakeHome.path,
          'APPDATA': fakeAppData.path,
          'LOCALAPPDATA': fakeLocalAppData.path,
        };

        // 2. Reject restricted AI country (HK)
        final badRes = await Process.run(
          pyExe,
          [
            'tools/mclash-agent',
            '--home',
            fakeHome.path,
            '--appdata',
            fakeAppData.path,
            'bootstrap',
            '--sub',
            sampleSub.path,
            '--ai-country',
            'HK',
            '--dry-run',
          ],
          environment: isolatedEnv,
        );
        expect(badRes.exitCode, 64);

        // 3. Full bootstrap with daily SG + two-hop US static residential proxy
        final bootRes = await Process.run(
          pyExe,
          [
            'tools/mclash-agent',
            '--home',
            fakeHome.path,
            '--appdata',
            fakeAppData.path,
            'bootstrap',
            '--sub',
            sampleSub.path,
            '--static-proxy',
            '154.23.45.67:5868:res_user:res_pass',
            '--ai-country',
            'US',
            '--daily-country',
            'SG',
            '--mode',
            'deep',
          ],
          environment: isolatedEnv,
        );
        // Isolated mode never touches or stops any host running Mclash instance.
        if (bootRes.exitCode != 0) {
          fail('mclash-agent bootstrap failed: ${bootRes.stderr}');
        }
        final bootJson =
            json.decode(bootRes.stdout as String) as Map<String, dynamic>;
        expect(bootJson['ok'], isTrue);
        expect(bootJson['twoHopRelayEnabled'], isTrue);
        final profileId = bootJson['profileId'] as int;

        // 4. Verify Python-written preferences deserialize 100% cleanly via Dart Config.realFromJson!
        final cfgGetRes = await Process.run(
          pyExe,
          [
            'tools/mclash-agent',
            '--home',
            fakeHome.path,
            '--appdata',
            fakeAppData.path,
            'config',
            'get',
          ],
          environment: isolatedEnv,
        );
        expect(cfgGetRes.exitCode, 0);
        final rawCfgMap =
            json.decode(cfgGetRes.stdout as String) as Map<String, dynamic>;
        final dartConfig = Config.realFromJson(rawCfgMap);
        expect(dartConfig.currentProfileId, profileId);
        expect(dartConfig.appSettingProps.autoRun, isTrue);
        expect(dartConfig.patchClashConfig.tun.enable, isTrue);
        expect(dartConfig.beginnerHomeProps.preferredMode, 'deep');
        expect(
          dartConfig.beginnerHomeProps.aiShield.customProxies.single.relayViaDailyProxy,
          isTrue,
        );
        expect(
          dartConfig.beginnerHomeProps.aiShield.customProxies.single.countryCode,
          'US',
        );
        final preset = dartConfig.beginnerHomeProps.profiles['$profileId']!;
        expect(preset.daily?.countryCode, 'SG');
        final aiLane = preset.lanes.singleWhere((l) => l.scene == LaneScene.ai);
        expect(aiLane.enable, isTrue);
        expect(aiLane.target?.countryCode, 'US');

        // 5. Verify Base64 VLESS + Hysteria2 URI subscription auto-converts and selects US (not HK!)
        const rawUris =
            'hysteria2://pass@198.51.100.10:8443/?sni=example.com#🇭🇰HK-Hy2\n'
            'vless://11111111-2222-3333-4444-555555555555@198.51.100.11:443?security=tls&type=ws#🇺🇸US-VLESS\n';
        final b64File = File('${fakeHome.path}/b64-sub.txt');
        await b64File.writeAsString(base64.encode(utf8.encode(rawUris)));
        final b64Dry = await Process.run(
          pyExe,
          [
            'tools/mclash-agent',
            '--home',
            fakeHome.path,
            '--appdata',
            fakeAppData.path,
            'bootstrap',
            '--sub',
            b64File.path,
            '--dry-run',
          ],
          environment: isolatedEnv,
        );
        expect(b64Dry.exitCode, 0);
        final b64Plan =
            json.decode(b64Dry.stdout as String) as Map<String, dynamic>;
        expect(b64Plan['totalParsedNodes'], 2);
        expect(
          (b64Plan['selectedAiTarget'] as Map<String, dynamic>)['countryCode'],
          'US',
        );
      },
    );
  });
}

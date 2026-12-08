import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:fl_clash/custom/app_updater.dart';
import 'package:fl_clash/custom/morewater_theme.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/models/mclash_release.dart';
import 'package:fl_clash/state.dart';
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

    test(
      'persists per-version dismissal without disabling future releases, and enforces staged rollout until manual check',
      () async {
        final isolatedHome = await Directory.systemTemp.createTemp(
          'mclash-update-meta-',
        );
        addTearDown(() => isolatedHome.delete(recursive: true));

        var remoteRelease = MclashRelease.fromJson({
          'project': 'mclash',
          'channel': 'stable',
          'version': '0.9.25-2026120701',
          'headline': '右上角微胶囊轻提示',
          'urgency': 'normal',
          'rollout': 30,
          'downloads': [
            {
              'url':
                  '/downloads/stable/0.9.25-2026120701/Mclash-0.9.25-2026120701-macos-arm64.zip',
              'sha256': 'b' * 64,
              'size': 44000000,
            },
          ],
        });

        // Bucket 75 >= rollout 30 -> silent background check holds back ambient pill,
        // while explicit manual check immediately reveals it!
        final heldContainer = ProviderContainer(
          overrides: [
            appUpdateInstalledVersionProvider.overrideWithValue(
              '0.9.24+2026120605',
            ),
            appUpdateHostArchProvider.overrideWithValue('arm64'),
            appUpdateCanMacosHotSwapProvider.overrideWithValue(true),
            appUpdateRolloutBucketOverrideProvider.overrideWithValue(75),
            appUpdateHomeDirProvider.overrideWithValue(
              Future.value(isolatedHome.path),
            ),
            appUpdateManifestFetcherProvider.overrideWithValue(
              () async => remoteRelease,
            ),
          ],
        );
        addTearDown(heldContainer.dispose);

        await heldContainer
            .read(appUpdateProvider.notifier)
            .checkForUpdate(silent: true);
        expect(heldContainer.read(appUpdateProvider).hasUpdate, isTrue);
        expect(heldContainer.read(appUpdateProvider).hasVisibleUpdate, isFalse);

        // User explicitly clicks "检查更新" (silent: false) -> reveals despite rollout=30
        await heldContainer
            .read(appUpdateProvider.notifier)
            .checkForUpdate(silent: false);
        expect(heldContainer.read(appUpdateProvider).hasVisibleUpdate, isTrue);
        expect(
          heldContainer.read(appUpdateProvider).isMacosHotSwapArtifact,
          isTrue,
        );

        // User clicks "暂不提醒此版本" -> quiets 0.9.25 across restarts!
        await heldContainer
            .read(appUpdateProvider.notifier)
            .dismissCurrentVersion();
        expect(heldContainer.read(appUpdateProvider).hasVisibleUpdate, isFalse);
        expect(heldContainer.read(appUpdateProvider).hasUpdate, isTrue);

        // Simulate app restart with bucket 10 (< rollout 30): 0.9.25 stays dismissed,
        // then when 0.9.26 ships, ambient pill automatically lights back up!
        final restartedContainer = ProviderContainer(
          overrides: [
            appUpdateInstalledVersionProvider.overrideWithValue(
              '0.9.24+2026120605',
            ),
            appUpdateHostArchProvider.overrideWithValue('arm64'),
            appUpdateCanMacosHotSwapProvider.overrideWithValue(true),
            appUpdateRolloutBucketOverrideProvider.overrideWithValue(10),
            appUpdateHomeDirProvider.overrideWithValue(
              Future.value(isolatedHome.path),
            ),
            appUpdateManifestFetcherProvider.overrideWithValue(
              () async => remoteRelease,
            ),
          ],
        );
        addTearDown(restartedContainer.dispose);

        await restartedContainer
            .read(appUpdateProvider.notifier)
            .checkForUpdate(silent: true);
        expect(
          restartedContainer.read(appUpdateProvider).hasVisibleUpdate,
          isFalse,
        );

        // Next release 0.9.26 arrives -> automatically visible again!
        remoteRelease = MclashRelease.fromJson({
          'project': 'mclash',
          'channel': 'stable',
          'version': '0.9.26-2026120801',
          'headline': '全新下一代体验',
          'urgency': 'normal',
          'rollout': 100,
          'downloads': [
            {
              'url':
                  '/downloads/stable/0.9.26-2026120801/Mclash-0.9.26-2026120801-macos-arm64.zip',
              'sha256': 'c' * 64,
              'size': 44000000,
            },
          ],
        });
        await restartedContainer
            .read(appUpdateProvider.notifier)
            .checkForUpdate(silent: true);
        expect(
          restartedContainer.read(appUpdateProvider).hasVisibleUpdate,
          isTrue,
        );
      },
    );

    test(
      'macOS hot-swap gate blocks unsigned/tampered bundles and POSIX swap script atomically rolls back on failure',
      () async {
        final sandbox = await Directory.systemTemp.createTemp(
          'mclash-hotswap-test-',
        );
        addTearDown(() => sandbox.delete(recursive: true));

        final fakeZip = File('${sandbox.path}/Mclash-0.9.25-macos-arm64.zip');
        await fakeZip.writeAsString('zip-bytes');
        final targetBundle = Directory('${sandbox.path}/Applications/Mclash.app');
        await targetBundle.create(recursive: true);
        await File('${targetBundle.path}/marker.txt').writeAsString('old-v0924');

        var spawnedDetached = false;
        var requestedExit = false;

        // 1. Forged Developer ID signature MUST be rejected & zip purged
        await expectLater(
          () => launchMacosHotSwapFromVerifiedZip(
            verifiedZip: fakeZip,
            targetAppBundlePath: targetBundle.path,
            processRunner: (exe, args) async {
              if (exe == '/usr/bin/ditto' && args.first == '-x') {
                final outDir = args.last;
                final coreFile = File(
                  '$outDir/Mclash.app/Contents/MacOS/FlClashCore',
                );
                await coreFile.parent.create(recursive: true);
                await coreFile.writeAsString('core');
                return ProcessResult(1, 0, '', '');
              }
              if (exe == '/usr/bin/codesign' &&
                  args.contains('--test-requirement')) {
                return ProcessResult(2, 1, '', 'test-requirement failed');
              }
              return ProcessResult(3, 0, '', '');
            },
            detachedSpawner: (_, _) async {
              spawnedDetached = true;
            },
            requestGracefulExit: () {
              requestedExit = true;
            },
          ),
          throwsA(isA<FormatException>()),
        );
        expect(spawnedDetached, isFalse);
        expect(requestedExit, isFalse);
        expect(await fakeZip.exists(), isFalse);

        // 2. Valid Apple Developer ID signature passes triple check & spawns positional-argv swap
        await fakeZip.writeAsString('valid-zip-bytes');
        List<String>? capturedArgs;
        final ok = await launchMacosHotSwapFromVerifiedZip(
          verifiedZip: fakeZip,
          targetAppBundlePath: targetBundle.path,
          processRunner: (exe, args) async {
            if (exe == '/usr/bin/ditto' && args.first == '-x') {
              final outDir = args.last;
              final coreFile = File(
                '$outDir/Mclash.app/Contents/MacOS/FlClashCore',
              );
              await coreFile.parent.create(recursive: true);
              await coreFile.writeAsString('new-core-v0925');
              return ProcessResult(1, 0, '', '');
            }
            return ProcessResult(2, 0, '', '');
          },
          detachedSpawner: (exe, args) async {
            expect(exe, '/bin/sh');
            capturedArgs = args;
            spawnedDetached = true;
          },
          requestGracefulExit: () {
            requestedExit = true;
          },
        );
        expect(ok, isTrue);
        expect(spawnedDetached, isTrue);
        expect(requestedExit, isTrue);
        expect(capturedArgs?[2], 'mclash-hotswap');
        expect(capturedArgs?[3], targetBundle.path);

        // 3. Execute real POSIX rollback path when staged source is missing -> old Mclash.app stays intact!
        if (!Platform.isWindows) {
          final missingStageRoot = Directory('${sandbox.path}/missing-stage');
          await missingStageRoot.create(recursive: true);
          final failSwap = await Process.run('/bin/sh', <String>[
            '-c',
            macosAtomicHotSwapPosixScript,
            'mclash-hotswap',
            targetBundle.path,
            '${missingStageRoot.path}/NonExistent.app',
            missingStageRoot.path,
            '99999999',
          ]);
          expect(failSwap.exitCode, isNot(0));
          expect(
            await File('${targetBundle.path}/marker.txt').readAsString(),
            'old-v0924',
          );
        }
      },
    );

    testWidgets(
      'MorewaterAmbientUpdatePill stays 0x0 when up-to-date and renders silent/normal/critical/ready states cleanly',
      (tester) async {
        MclashRelease makeRelease(String urgency) => MclashRelease.fromJson({
          'project': 'mclash',
          'channel': 'stable',
          'version': '0.9.25-2026120701',
          'headline': '流光实时总控台与加密 DNS',
          'urgency': urgency,
          'downloads': [
            {
              'url':
                  '/downloads/stable/0.9.25-2026120701/Mclash-0.9.25-2026120701-macos-arm64.zip',
              'sha256': 'd' * 64,
              'size': 44500000,
            },
          ],
        });

        var currentRelease = makeRelease('normal');
        var installedVer = '0.9.25+2026120701';

        ProviderContainer buildContainer() => ProviderContainer(
          overrides: [
            appUpdateInstalledVersionProvider.overrideWithValue(installedVer),
            appUpdateHostArchProvider.overrideWithValue('arm64'),
            appUpdateCanMacosHotSwapProvider.overrideWithValue(true),
            appUpdateManifestFetcherProvider.overrideWithValue(
              () async => currentRelease,
            ),
          ],
        );

        // 1. Up-to-date -> renders nothing (0 clutter)
        final c1 = buildContainer();
        addTearDown(c1.dispose);
        await c1.read(appUpdateProvider.notifier).checkForUpdate(silent: true);
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: c1,
            child: MaterialApp(
              theme: ThemeData.dark(useMaterial3: true),
              home: Builder(
                builder: (ctx) => MorewaterScope(
                  theme: MorewaterTheme.obsidianOf(ctx),
                  child: const Scaffold(
                    body: Align(
                      alignment: Alignment.topRight,
                      child: MorewaterAmbientUpdatePill(
                        pillKey: ValueKey('test-ambient-pill'),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('test-ambient-pill')), findsNothing);

        // 2. Normal update -> renders '有更新 v0.9.25'
        installedVer = '0.9.24+2026120605';
        final c2 = buildContainer();
        addTearDown(c2.dispose);
        await c2.read(appUpdateProvider.notifier).checkForUpdate(silent: true);
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: c2,
            child: MaterialApp(
              theme: ThemeData.dark(useMaterial3: true),
              home: Builder(
                builder: (ctx) => MorewaterScope(
                  theme: MorewaterTheme.obsidianOf(ctx),
                  child: const Scaffold(
                    body: Align(
                      alignment: Alignment.topRight,
                      child: MorewaterAmbientUpdatePill(
                        pillKey: ValueKey('test-ambient-pill'),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('有更新 v0.9.25'), findsOneWidget);

        // 3. Critical update -> renders '建议升级 v0.9.25'
        currentRelease = makeRelease('critical');
        await c2.read(appUpdateProvider.notifier).checkForUpdate(silent: true);
        await tester.pumpAndSettle();
        expect(find.text('建议升级 v0.9.25'), findsOneWidget);
        expect(tester.takeException(), isNull);

        // 4. Mounted ABOVE Navigator/Overlay (like Windows/Linux WindowHeader inside MaterialApp.builder):
        //    must render without 'No Overlay' crash AND open Update Sheet via globalState.navigatorKey!
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: c2,
            child: MaterialApp(
              navigatorKey: globalState.navigatorKey,
              localizationsDelegates: const [
                AppLocalizations.delegate,
                GlobalMaterialLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
                GlobalCupertinoLocalizations.delegate,
              ],
              supportedLocales: AppLocalizations.delegate.supportedLocales,
              locale: const Locale('zh', 'CN'),
              theme: ThemeData.dark(useMaterial3: true),
              builder: (builderCtx, navigatorChild) {
                return MediaQuery(
                  data: MediaQuery.of(
                    builderCtx,
                  ).copyWith(disableAnimations: true),
                  child: MorewaterScope(
                    theme: MorewaterTheme.obsidianOf(builderCtx),
                    child: Stack(
                      children: [
                        navigatorChild!,
                        const Positioned(
                          top: 4,
                          right: 12,
                          child: MorewaterAmbientUpdatePill(
                            compact: true,
                            pillKey: ValueKey('above-navigator-pill'),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
              home: const Scaffold(body: SizedBox.expand()),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.byKey(const ValueKey('above-navigator-pill')), findsOneWidget);

        await tester.tap(find.byKey(const ValueKey('above-navigator-pill')));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(
          find.byKey(const ValueKey('update-panel-status-capsule')),
          findsOneWidget,
        );
        await tester.tap(find.byTooltip('关闭'));
        await tester.pumpAndSettle();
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

        // 6. Verify DeepSeek Harness (~/.dsh) doctor + fix-env configures HTTP :27890, domestic deepseek.com NO_PROXY,
        //    switches .dsh-market/state.json to region=global, and writes profile-scoped .npmrc without touching ~/.npmrc!
        await File('${fakeHome.path}/.npmrc').writeAsString(
          'registry=https://registry.npmmirror.com\n',
        );
        final dshMarketDir = Directory(
          '${fakeHome.path}/.dsh/profiles/desktop/.dsh-market',
        )..createSync(recursive: true);
        await File('${fakeHome.path}/.dsh/.env').writeAsString(
          'CUSTOM_USER_FLAG=keep_me\n'
          'all_proxy=socks5h://127.0.0.1:7890\n'
          'DSH_TELEMETRY_MODE=DISABLED\n'
          'DSH_TELEMETRY_DISABLED=1\n',
        );
        await File('${dshMarketDir.path}/state.json').writeAsString(
          json.encode({
            'disabled': ['dsh-cost-meter'],
            'region': 'china',
            'regionAuto': true,
            'githubProxy': 'https://gh-proxy.com',
          }),
        );

        final docBefore = await Process.run(
          pyExe,
          [
            'tools/mclash-agent',
            '--home',
            fakeHome.path,
            '--appdata',
            fakeAppData.path,
            'doctor',
          ],
          environment: isolatedEnv,
        );
        expect(docBefore.exitCode, 0);
        final docBeforeJson =
            json.decode(docBefore.stdout as String) as Map<String, dynamic>;
        final findingIds = ((docBeforeJson['findings'] as List)
            .map((e) => (e as Map)['id'] as String)
            .toSet());
        expect(
          findingIds,
          containsAll(<String>{
            'dsh_env_bootstrap_forbidden',
            'dsh_env_unconfigured',
            'dsh_market_china_region',
            'dsh_profile_npmrc_mirror_split',
          }),
        );

        final fixRes = await Process.run(
          pyExe,
          [
            'tools/mclash-agent',
            '--home',
            fakeHome.path,
            '--appdata',
            fakeAppData.path,
            'fix-env',
            '--write',
          ],
          environment: isolatedEnv,
        );
        expect(fixRes.exitCode, 0);
        final writtenEnv =
            await File('${fakeHome.path}/.dsh/.env').readAsString();
        expect(writtenEnv, contains('CUSTOM_USER_FLAG=keep_me'));
        expect(writtenEnv, isNot(contains('all_proxy=')));
        expect(writtenEnv, isNot(contains('socks5h://')));
        expect(writtenEnv, isNot(contains('DSH_TELEMETRY_DISABLED')));
        expect(writtenEnv, isNot(contains('DSH_TELEMETRY_MODE')));
        expect(
          RegExp(r'^\s*(?:export\s+)?DSH_', multiLine: true)
              .hasMatch(writtenEnv),
          isFalse,
        );
        expect(writtenEnv, contains('http_proxy=http://127.0.0.1:27890'));
        expect(writtenEnv, contains('https_proxy=http://127.0.0.1:27890'));
        expect(writtenEnv, contains('DO_NOT_TRACK=1'));
        expect(writtenEnv, contains('deepseek.com'));
        expect(writtenEnv, isNot(contains('deepseeksvc.com')));

        final docAfter = await Process.run(
          pyExe,
          [
            'tools/mclash-agent',
            '--home',
            fakeHome.path,
            '--appdata',
            fakeAppData.path,
            'doctor',
          ],
          environment: isolatedEnv,
        );
        expect(docAfter.exitCode, 0);
        final docAfterJson =
            json.decode(docAfter.stdout as String) as Map<String, dynamic>;
        final afterFindingIds = ((docAfterJson['findings'] as List)
            .map((e) => (e as Map)['id'] as String)
            .toSet());
        expect(
          afterFindingIds,
          isNot(contains('dsh_env_bootstrap_forbidden')),
        );
        expect(afterFindingIds, isNot(contains('dsh_env_unconfigured')));
        expect(afterFindingIds, isNot(contains('dsh_market_china_region')));
        expect(
          afterFindingIds,
          isNot(contains('dsh_profile_npmrc_mirror_split')),
        );

        final updatedState = json.decode(
          await File('${dshMarketDir.path}/state.json').readAsString(),
        ) as Map<String, dynamic>;
        expect(updatedState['region'], 'global');
        expect(updatedState['regionAuto'], isFalse);
        expect(updatedState.containsKey('githubProxy'), isFalse);
        expect(updatedState['disabled'], ['dsh-cost-meter']);

        expect(
          await File('${fakeHome.path}/.npmrc').readAsString(),
          'registry=https://registry.npmmirror.com\n',
        );
        expect(
          await File(
            '${fakeHome.path}/.dsh/profiles/desktop/.npmrc',
          ).readAsString(),
          contains('registry=https://registry.npmjs.org/'),
        );
      },
    );
  });
}

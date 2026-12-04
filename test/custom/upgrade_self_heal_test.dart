import 'dart:io';

import 'package:fl_clash/core/controller.dart';
import 'package:fl_clash/core/interface.dart';
import 'package:fl_clash/custom/ai_shield/ai_shield_conflict.dart';
import 'package:fl_clash/custom/ai_shield/ai_shield_provider.dart';
import 'package:fl_clash/custom/ai_shield/ai_shield_sidecar_stub.dart';
import 'package:fl_clash/custom/upgrade_self_heal.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:path/path.dart' as p;

class _MockCoreHandler extends Mock implements CoreHandlerInterface {}

class _StubProfiles extends Profiles {
  @override
  List<Profile> build() => const [];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('UpgradeSelfHeal', () {
    late Directory tempRoot;

    setUp(() async {
      tempRoot = await Directory.systemTemp.createTemp('mclash_self_heal_');
    });

    tearDown(() async {
      if (await tempRoot.exists()) {
        await tempRoot.delete(recursive: true);
      }
    });

    test('parseBuildNumber handles raw build and semver+build formats', () {
      expect(UpgradeSelfHeal.parseBuildNumber('2026120406'), 2026120406);
      expect(
        UpgradeSelfHeal.parseBuildNumber('0.9.21+2026120406'),
        2026120406,
      );
      expect(UpgradeSelfHeal.parseBuildNumber(''), 0);
    });

    test(
      'fresh installation without persisted config skips mutation and records build',
      () async {
        const initial = Config(themeProps: defaultThemeProps);
        final res = await UpgradeSelfHeal.runIfNeeded(
          currentBuildNumber: 2026120406,
          lastSelfHealedBuild: 0,
          hasPersistedConfig: false,
          config: initial,
          homeDirPath: tempRoot.path,
        );

        expect(res.healed, isFalse);
        expect(res.configChanged, isFalse);
        expect(res.shouldPersistBuild, isTrue);
        expect(res.purgedFiles, 0);
      },
    );

    test(
      'upgrading from broken pre-v0.9.21 state purges stale Fake-IP cache.db, removes 0-byte .mrs, clears stuck kill-switch, and restores strictFailClosed + deep TUN',
      () async {
        final cacheDb = File(p.join(tempRoot.path, 'cache.db'))
          ..writeAsStringSync('stale-fakeip-198.18.0.76');
        final oldConfigYaml = File(p.join(tempRoot.path, 'config.yaml'))
          ..writeAsStringSync('old: true');
        final tempValidate = Directory(p.join(tempRoot.path, 'temp'))
          ..createSync(recursive: true);
        final staleTempYaml = File(p.join(tempValidate.path, 'validate_1.yaml'))
          ..writeAsStringSync('tmp');
        final updatesDir = Directory(p.join(tempValidate.path, 'updates'))
          ..createSync(recursive: true);
        final verifiedInstaller = File(
          p.join(updatesDir.path, 'Mclash-0.9.21.dmg'),
        )..writeAsStringSync('verified-dmg-payload');

        final providersDir = Directory(
          p.join(tempRoot.path, 'providers', 'shared', 'rules'),
        )..createSync(recursive: true);
        final corruptMrs = File(p.join(providersDir.path, 'openai.mrs'))
          ..writeAsBytesSync(const []);
        final validMrs = File(p.join(providersDir.path, 'cn-domain.mrs'))
          ..writeAsBytesSync(List<int>.filled(64, 0x42));

        final brokenOldConfig = const Config(themeProps: defaultThemeProps)
            .copyWith(
              patchClashConfig: defaultClashConfig.copyWith(
                tun: defaultTun.copyWith(enable: false, stack: TunStack.mixed),
              ),
              beginnerHomeProps: const BeginnerHomeProps(
                preferredMode: 'deep',
                aiShield: AiShieldConfig(
                  strictFailClosed: false,
                  emergencyKillSwitch: true,
                  killSwitchReason: 'stale transient alarm',
                  allowSameCountryFailover: true,
                ),
              ),
            );

        final res = await UpgradeSelfHeal.runIfNeeded(
          currentBuildNumber: 2026120406,
          lastSelfHealedBuild: 0,
          hasPersistedConfig: true,
          config: brokenOldConfig,
          homeDirPath: tempRoot.path,
          isWindows: true,
        );

        expect(res.healed, isTrue);
        expect(res.configChanged, isTrue);
        expect(res.shouldPersistBuild, isTrue);
        expect(await cacheDb.exists(), isFalse);
        expect(await oldConfigYaml.exists(), isFalse);
        expect(await staleTempYaml.exists(), isFalse);
        expect(await verifiedInstaller.exists(), isTrue);
        expect(await corruptMrs.exists(), isFalse);
        expect(await validMrs.exists(), isTrue);

        final healedShield = res.config.beginnerHomeProps.aiShield;
        expect(healedShield.emergencyKillSwitch, isFalse);
        expect(healedShield.killSwitchReason, isNull);
        expect(healedShield.strictFailClosed, isTrue);
        expect(healedShield.allowSameCountryFailover, isFalse);
        expect(res.config.patchClashConfig.tun.enable, isTrue);
        expect(res.config.patchClashConfig.tun.stack, TunStack.gvisor);

        // Subsequent restart on same build is a fast no-op and preserves user choices.
        final userAdjusted = res.config.copyWith(
          patchClashConfig: res.config.patchClashConfig.copyWith(
            tun: res.config.patchClashConfig.tun.copyWith(enable: false),
          ),
        );
        final secondBoot = await UpgradeSelfHeal.runIfNeeded(
          currentBuildNumber: 2026120406,
          lastSelfHealedBuild: 2026120406,
          hasPersistedConfig: true,
          config: userAdjusted,
          homeDirPath: tempRoot.path,
          isWindows: true,
        );
        expect(secondBoot.healed, isFalse);
        expect(secondBoot.config.patchClashConfig.tun.enable, isFalse);
      },
    );
  });

  group('SetupAction.reconcileStartupHostConflicts', () {
    late _MockCoreHandler mockHandler;
    late CoreController mockCore;

    setUp(() {
      mockHandler = _MockCoreHandler();
      when(() => mockHandler.isPrivilegedHelperActive).thenReturn(false);
      mockCore = CoreController.test(mockHandler);
    });

    tearDown(() {
      CoreController.resetInstance();
    });

    test(
      'auto-avoids :7890, :27890, and external TUN (Clash Verge running) while preserving preferredMode=deep',
      () async {
        const pid = 387219051354525696;
        final initialConfig = const Config(themeProps: defaultThemeProps)
            .copyWith(
              currentProfileId: pid,
              networkProps: defaultNetworkProps.copyWith(systemProxy: false),
              patchClashConfig: defaultClashConfig.copyWith(
                mixedPort: 7890,
                tun: defaultTun.copyWith(enable: true),
              ),
              beginnerHomeProps: const BeginnerHomeProps(
                preferredMode: 'deep',
                aiShield: AiShieldConfig(
                  dedicatedIngressEnabled: true,
                  dedicatedPort: 27890,
                ),
                profiles: {
                  '$pid': BeginnerProfilePreset(
                    lanes: [
                      ProxyLane(
                        scene: LaneScene.ai,
                        enable: true,
                        target: BeginnerProxyTarget(
                          groupName: '🚀 节点选择',
                          proxyName: '🇺🇸洛杉矶家宽 IP ①',
                          type: BeginnerProxyTargetType.manual,
                        ),
                      ),
                    ],
                  ),
                },
              ),
            );

        final container = ProviderContainer(
          overrides: [
            ...buildConfigOverrides(initialConfig),
            profilesProvider.overrideWith(_StubProfiles.new),
            aiShieldCoreProvider.overrideWithValue(mockCore),
            aiHostProtectionBridgeProvider.overrideWithValue(
              const Phase1HostProtectionBridge(),
            ),
            setupActionProvider.overrideWith(
              () => SetupAction(core: mockCore),
            ),
          ],
        );
        addTearDown(container.dispose);

        final fakeDetector = AiShieldConflictDetector(
          runner: (exe, args) async =>
              ProcessResult(1, 0, 'verge-mihomo\n', ''),
          tcpProbe: (host, port) async => port == 7890 || port == 27890,
          canBindPort: (port) async => port != 7890 && port != 27890,
        );

        await container
            .read(setupActionProvider.notifier)
            .reconcileStartupHostConflicts(
              detector: fakeDetector,
              externalTunDetector: ({required mclashTunActive}) async =>
                  'utun1024',
              cleanMixedPortFinder: ({required exclude}) async => 7892,
            );

        expect(container.read(transientMixedPortOverrideProvider), 7892);
        expect(container.read(transientAiPortOverrideProvider), 27891);
        expect(
          container.read(aiShieldRuntimeProvider).activeDedicatedPort,
          27891,
        );
        // External TUN caused session-level step-down to tun.enable=false,
        // WITHOUT overwriting preferredMode='deep' and WITHOUT hijacking Clash Verge's systemProxy!
        expect(container.read(patchClashConfigProvider).tun.enable, isFalse);
        expect(container.read(beginnerHomeProvider).preferredMode, 'deep');
        expect(container.read(networkSettingProvider).systemProxy, isFalse);
      },
    );

    test(
      'idle clash-verge-service LaunchDaemon does not trigger false Clash Verge conflict',
      () async {
        final detector = AiShieldConflictDetector(
          runner: (exe, args) async {
            if (exe.endsWith('pgrep')) {
              return ProcessResult(
                1,
                0,
                '39081 /Library/PrivilegedHelperTools/io.github.clash-verge-rev.clash-verge-rev.service.bundle/Contents/MacOS/clash-verge-service\n',
                '',
              );
            }
            return ProcessResult(1, 0, '', '');
          },
          tcpProbe: (host, port) async => port == 27890,
          canBindPort: (port) async => port != 27890,
        );
        final res = await detector.inspect(port: 27890, ownedByMclash: false);
        expect(res.hasClashVerge, isFalse);
      },
    );
  });
}

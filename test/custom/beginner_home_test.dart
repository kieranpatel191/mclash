import 'dart:convert';

import 'package:fl_clash/common/system.dart';
import 'package:fl_clash/core/controller.dart';
import 'package:fl_clash/core/interface.dart';
import 'package:fl_clash/custom/custom.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

void main() {
  group('BeginnerProxyTarget config compatibility', () {
    test('restores legacy target as manual node', () {
      final target = BeginnerProxyTarget.fromJson({
        'groupName': 'Auto',
        'proxyName': 'JP 01',
      });

      expect(target.type, BeginnerProxyTargetType.manual);
      expect(target.countryCode, isNull);
      expect(target.failoverTargets, isEmpty);
    });

    test('persists failover targets for current preset', () {
      const target = BeginnerProxyTarget(
        groupName: 'Auto',
        proxyName: 'JP 01',
        type: BeginnerProxyTargetType.autoCountry,
        countryCode: 'JP',
        failoverTargets: [
          BeginnerProxyTarget(
            groupName: 'TAG',
            proxyName: 'JP Backup',
            profileId: 2,
            countryCode: 'JP',
          ),
        ],
      );
      final restored = BeginnerProxyTarget.fromJson(target.toJson());

      expect(restored.type, BeginnerProxyTargetType.autoCountry);
      expect(restored.failoverTargets.single.profileId, 2);
      expect(restored.failoverTargets.single.countryCode, 'JP');
    });
  });

  group('BeginnerHomeController', () {
    test(
      'daily mode configures rule mode, system proxy, and selected proxy',
      () async {
        final profile = Profile.normal(label: 'daily');
        const target = BeginnerProxyTarget(
          groupName: 'Auto',
          proxyName: 'JP 01',
        );
        final container = _containerWithProfile(profile);
        addTearDown(container.dispose);

        final controller = container.read(beginnerHomeControllerProvider);

        final configured = await controller.configureMode(
          BeginnerHomeMode.daily,
          target,
        );

        expect(configured, true);
        expect(container.read(patchClashConfigProvider).mode, Mode.rule);
        expect(container.read(networkSettingProvider).systemProxy, true);
        expect(container.read(patchClashConfigProvider).tun.enable, false);
        expect(
          container.read(currentProfileProvider)?.selectedMap['Auto'],
          'JP 01',
        );
        expect(controller.targetFor(BeginnerHomeMode.daily), target);
      },
    );

    test('deep mode configures rule mode, TUN, and selected proxy', () async {
      final profile = Profile.normal(label: 'deep');
      const target = BeginnerProxyTarget(groupName: 'Auto', proxyName: 'SG 01');
      final container = _containerWithProfile(profile);
      addTearDown(container.dispose);

      final controller = container.read(beginnerHomeControllerProvider);

      final configured = await controller.configureMode(
        BeginnerHomeMode.deep,
        target,
      );

      expect(configured, true);
      expect(container.read(patchClashConfigProvider).mode, Mode.rule);
      expect(container.read(networkSettingProvider).systemProxy, false);
      expect(container.read(patchClashConfigProvider).tun.enable, true);
      expect(
        container.read(currentProfileProvider)?.selectedMap['Auto'],
        'SG 01',
      );
      expect(controller.targetFor(BeginnerHomeMode.deep), target);
    });

    test('stores presets per profile id', () {
      final first = Profile.normal(label: 'first');
      final second = Profile.normal(label: 'second');
      const firstTarget = BeginnerProxyTarget(
        groupName: 'Auto',
        proxyName: 'HK 01',
      );
      const secondTarget = BeginnerProxyTarget(
        groupName: 'Auto',
        proxyName: 'US 01',
      );
      final container = _containerWithProfile(first, profiles: [first, second]);
      addTearDown(container.dispose);

      final controller = container.read(beginnerHomeControllerProvider);
      controller.saveTarget(BeginnerHomeMode.daily, firstTarget);
      container.read(currentProfileIdProvider.notifier).value = second.id;
      controller.saveTarget(BeginnerHomeMode.daily, secondTarget);

      expect(controller.targetFor(BeginnerHomeMode.daily), secondTarget);
      container.read(currentProfileIdProvider.notifier).value = first.id;
      expect(controller.targetFor(BeginnerHomeMode.daily), firstTarget);
    });

    test(
      'configureMode with deferSystemProxyDisable keeps active systemProxy until TUN is confirmed',
      () async {
        final profile = Profile.normal(label: 'switch');
        const target = BeginnerProxyTarget(groupName: 'Auto', proxyName: 'SG 01');
        final container = _containerWithProfile(profile);
        addTearDown(container.dispose);

        final controller = container.read(beginnerHomeControllerProvider);
        expect(container.read(networkSettingProvider).systemProxy, isTrue);

        final configured = await controller.configureMode(
          BeginnerHomeMode.deep,
          target,
          deferSystemProxyDisable: true,
        );

        expect(configured, isTrue);
        expect(container.read(networkSettingProvider).systemProxy, isTrue);
        expect(container.read(patchClashConfigProvider).tun.enable, isTrue);
      },
    );

    testWidgets(
      'applyMode(deep) rolls back active daily proxy when TUN startup fails, and disables systemProxy only after TUN succeeds',
      (tester) async {
        final profile = Profile.normal(label: 'live').copyWith(
          selectedMap: const {'Auto': 'HK 01'},
        );
        const dailyTarget = BeginnerProxyTarget(
          groupName: 'Auto',
          proxyName: 'HK 01',
        );
        const deepTarget = BeginnerProxyTarget(
          groupName: 'Auto',
          proxyName: 'US 01',
        );
        final backend = _MockCoreBackend();
        when(() => backend.asyncTestDelay(any(), any())).thenAnswer(
          (invocation) async => jsonEncode(
            Delay(
              url: invocation.positionalArguments[0] as String,
              name: invocation.positionalArguments[1] as String,
              value: 42,
            ).toJson(),
          ),
        );
        final mockCore = CoreController.test(backend);
        final mockSystem = System.test(
          () async => AuthorizeCode.none,
          checkIsAdmin: () async => false,
        );
        final fakeSetup = _FakeModeSetupAction()..shouldSucceed = false;
        final container = ProviderContainer(
          overrides: [
            currentProfileIdProvider.overrideWithBuild((_, _) => profile.id),
            profilesProvider.overrideWith(() => _TestProfiles([profile])),
            setupActionProvider.overrideWith(() => fakeSetup),
            beginnerHomeControllerProvider.overrideWith(
              (ref) => BeginnerHomeController(
                ref,
                core: mockCore,
                systemOverride: mockSystem,
              ),
            ),
            smartProxyProbeControllerProvider.overrideWith(
              (ref) => SmartProxyProbeController(ref, core: mockCore),
            ),
            smartProxyProbeStoreProvider.overrideWith(_MemoryProbeStore.new),
            viewSizeProvider.overrideWithBuild((_, _) => const Size(800, 600)),
            initProvider.overrideWithBuild((_, _) => true),
            runTimeProvider.overrideWithBuild((_, _) => 1000),
          ],
        );
        addTearDown(container.dispose);
        container.listen(realTunEnableProvider, (_, _) {});

        BuildContext? capturedContext;
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              navigatorKey: globalState.navigatorKey,
              localizationsDelegates: const [
                AppLocalizations.delegate,
                GlobalMaterialLocalizations.delegate,
                GlobalCupertinoLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
              ],
              supportedLocales: AppLocalizations.delegate.supportedLocales,
              home: Builder(
                builder: (context) {
                  capturedContext = context;
                  return const SizedBox.shrink();
                },
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final controller = container.read(beginnerHomeControllerProvider);
        await controller.configureMode(BeginnerHomeMode.daily, dailyTarget);
        controller.saveTarget(BeginnerHomeMode.deep, deepTarget);
        expect(container.read(networkSettingProvider).systemProxy, isTrue);
        expect(container.read(patchClashConfigProvider).tun.enable, isFalse);

        // 1) Simulate failed/cancelled TUN authorization during deep mode switch.
        final failedFuture = controller.applyMode(
          capturedContext!,
          BeginnerHomeMode.deep,
        );
        await tester.pumpAndSettle();
        if (find.text('继续').evaluate().isNotEmpty) {
          await tester.tap(find.text('继续'));
          await tester.pumpAndSettle();
        }
        await failedFuture;
        await tester.pumpAndSettle();
        // Dismiss permission guide dialog ('知道了') if shown.
        if (find.text('知道了').evaluate().isNotEmpty) {
          await tester.tap(find.text('知道了'));
          await tester.pumpAndSettle();
        }

        expect(container.read(networkSettingProvider).systemProxy, isTrue);
        expect(container.read(patchClashConfigProvider).tun.enable, isFalse);
        expect(
          container.read(currentProfileProvider)?.selectedMap['Auto'],
          'HK 01',
        );
        expect(
          container.read(smartProxyProbeControllerProvider).captureOwnership()?.policy,
          SmartProxyPolicy.daily,
        );
        // Deep target preset remains saved so user does not have to re-pick node.
        expect(controller.targetFor(BeginnerHomeMode.deep), deepTarget);

        // 2) Simulate successful TUN activation: systemProxy turns off after realTunEnable=true.
        fakeSetup.shouldSucceed = true;
        final successFuture = controller.applyMode(
          capturedContext!,
          BeginnerHomeMode.deep,
        );
        await tester.pumpAndSettle();
        if (find.text('继续').evaluate().isNotEmpty) {
          await tester.tap(find.text('继续'));
          await tester.pumpAndSettle();
        }
        await successFuture;
        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();

        expect(container.read(realTunEnableProvider), isTrue);
        expect(container.read(patchClashConfigProvider).tun.enable, isTrue);
        expect(container.read(networkSettingProvider).systemProxy, isFalse);
        expect(
          container.read(currentProfileProvider)?.selectedMap['Auto'],
          'US 01',
        );
        expect(
          container.read(smartProxyProbeControllerProvider).captureOwnership()?.policy,
          SmartProxyPolicy.deep,
        );
      },
    );
  });
}

ProviderContainer _containerWithProfile(
  Profile current, {
  List<Profile>? profiles,
}) {
  return ProviderContainer(
    overrides: [
      currentProfileIdProvider.overrideWithBuild((_, _) => current.id),
      profilesProvider.overrideWith(() => _TestProfiles(profiles ?? [current])),
    ],
  );
}

class _TestProfiles extends Profiles {
  final List<Profile> initial;

  _TestProfiles(this.initial);

  @override
  List<Profile> build() => initial;

  @override
  void put(Profile profile) {
    final next = List<Profile>.from(state);
    final index = next.indexWhere((item) => item.id == profile.id);
    if (index == -1) {
      next.add(profile);
    } else {
      next[index] = profile;
    }
    state = next;
  }
}

class _MockCoreBackend extends Mock implements CoreHandlerInterface {}

class _MemoryProbeStore extends SmartProxyProbeStore {
  @override
  List<SmartProxyProbeSample> build() => const [];

  @override
  void add(SmartProxyProbeSample sample) {
    state = [...state, sample];
  }
}

class _FakeModeSetupAction extends SetupAction {
  bool shouldSucceed = false;

  @override
  void build() {}

  @override
  Future<bool> changeMode(Mode mode) async {
    ref
        .read(patchClashConfigProvider.notifier)
        .update((state) => state.copyWith(mode: mode));
    return true;
  }

  @override
  Future<bool> updateStatus(bool isStart, {bool isInit = false}) async {
    if (!shouldSucceed) {
      ref
          .read(patchClashConfigProvider.notifier)
          .update((state) => state.copyWith.tun(enable: false));
      ref.read(realTunEnableProvider.notifier).value = false;
      return false;
    }
    ref.read(realTunEnableProvider.notifier).value =
        isStart && ref.read(patchClashConfigProvider).tun.enable;
    return true;
  }
}

import 'dart:async';
import 'dart:io';

import 'package:fl_clash/common/system.dart';
import 'package:fl_clash/common/task.dart';
import 'package:fl_clash/common/function.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/action.dart';
import 'package:fl_clash/providers/app.dart';
import 'package:fl_clash/providers/config.dart';
import 'package:fl_clash/providers/database.dart';
import 'package:fl_clash/providers/state.dart';
import 'package:fl_clash/state.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riverpod/riverpod.dart';
import 'package:fl_clash/core/controller.dart';
import 'package:fl_clash/core/interface.dart';
import 'package:mocktail/mocktail.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('late start completion cannot undo a newer stop', () async {
    final backend = _CoreBackend();
    final started = Completer<bool>();
    final entered = Completer<void>();
    when(() => backend.startListener()).thenAnswer((_) {
      entered.complete();
      return started.future;
    });
    when(() => backend.stopListener()).thenAnswer((_) async => true);
    final setup = _AwaitingSetup(core: CoreController.test(backend));
    setup.resume.complete();
    final container = ProviderContainer(
      overrides: [
        setupActionProvider.overrideWith(() => setup),
        coreActionProvider.overrideWith(_StartedCore.new),
        commonActionProvider.overrideWith(_QuietCommon.new),
        suspendProvider.overrideWith((_) => false),
        initProvider.overrideWithBuild((_, _) => true),
      ],
    );
    addTearDown(container.dispose);
    container.read(setupActionProvider);
    final starting = setup.updateStatus(true);
    await entered.future;
    final stopping = setup.updateStatus(false);
    verifyNever(() => backend.stopListener());
    started.complete(true);
    expect(await starting, isFalse);
    expect(await stopping, isTrue);
    verify(() => backend.stopListener()).called(1);
    expect(setup.isStart, isFalse);
    expect(container.read(runTimeProvider), isNull);
  });

  test(
    'authorization inside restart can replace the process without self-waiting',
    () async {
      final backend = _CoreBackend();
      when(() => backend.shutdown(any())).thenAnswer((_) async => true);
      final core = _BlockingRestart(CoreController.test(backend));
      core.resume.complete();
      final setup = _RestartSetup();
      setup.beforeApply = () => core.restartAfterAuthorization();
      final container = ProviderContainer(
        overrides: [
          coreActionProvider.overrideWith(() => core),
          setupActionProvider.overrideWith(() => setup),
        ],
      );
      addTearDown(container.dispose);
      container.read(coreActionProvider);
      expect(
        await core.restartCore().timeout(const Duration(seconds: 2)),
        isTrue,
      );
      expect(core.connections, 2);
      expect(setup.applies, 2);
      verify(() => backend.shutdown(any())).called(2);
    },
  );
  test('failed profile application never marks the listener running', () async {
    final setup = _AwaitingSetup()..success = false;
    setup.resume.complete();
    final container = ProviderContainer(
      overrides: [
        setupActionProvider.overrideWith(() => setup),
        coreActionProvider.overrideWith(_StartedCore.new),
        initProvider.overrideWithBuild((_, _) => true),
      ],
    );
    addTearDown(container.dispose);
    container.read(setupActionProvider);
    expect(await setup.updateStatus(true), isFalse);
    expect(setup.isStart, isFalse);
    expect(container.read(runTimeProvider), isNull);
    expect(container.read(realTunEnableProvider), isFalse);
  });

  test(
    'cold-start TUN privilege escalation succeeds on first attempt when helper activates during restart',
    () async {
      registerFallbackValue(const SetupParams(selectedMap: {}, testUrl: ''));
      final tempHome = await Directory.systemTemp.createTemp(
        'mclash_cold_tun_test_',
      );
      addTearDown(() => tempHome.delete(recursive: true));
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('plugins.flutter.io/path_provider'),
            (_) async => tempHome.path,
          );
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
              const MethodChannel('plugins.flutter.io/path_provider'),
              null,
            );
      });
      globalState.lastConfigMd5 = null;

      var helperInstalled = false;
      var privilegedProcessActive = false;
      var authPrompts = 0;

      final completed = Completer<void>()..complete();
      final backend = _CoreBackend();
      when(() => backend.completer).thenReturn(completed);
      when(() => backend.preparePrivilegedAttempt()).thenReturn(null);
      when(
        () => backend.needsPrivilegedRestartForTun,
      ).thenAnswer((_) => !privilegedProcessActive);
      when(() => backend.lastPrivilegedStartError).thenReturn(null);
      when(() => backend.shutdown(any())).thenAnswer((_) async {
        if (helperInstalled) {
          privilegedProcessActive = true;
        }
        return true;
      });
      when(() => backend.preload()).thenAnswer((_) async => '');
      when(() => backend.isInit).thenAnswer((_) async => true);
      when(() => backend.setupConfig(any())).thenAnswer((_) async => '');
      when(() => backend.startListener()).thenAnswer((_) async => true);
      when(() => backend.stopListener()).thenAnswer((_) async => true);

      final core = CoreController.test(backend);
      addTearDown(CoreController.resetInstance);
      final mockSystem = System.test(
        () async {
          authPrompts++;
          helperInstalled = true;
          return AuthorizeCode.success;
        },
        checkIsAdmin: () async => helperInstalled,
      );
      final setup = _InMemoryTunSetup(
        core: core,
        systemOverride: mockSystem,
      );
      final coreAction = CoreAction(core: core);
      const profile = Profile(
        id: 1,
        label: 'PPVPN.yaml',
        autoUpdateDuration: Duration(days: 1),
      );
      final container = ProviderContainer(
        overrides: [
          setupActionProvider.overrideWith(() => setup),
          coreActionProvider.overrideWith(() => coreAction),
          commonActionProvider.overrideWith(_QuietCommon.new),
          proxiesActionProvider.overrideWith(_NoopProxiesAction.new),
          providersProvider.overrideWith(_NoopProviders.new),
          profilesProvider.overrideWith(() => _TestProfiles([profile])),
          currentProfileIdProvider.overrideWithBuild((_, _) => profile.id),
          setupStateProvider(profile.id).overrideWith(
            (_) async => const SetupState(
              profileId: 1,
              profileLastUpdateDate: null,
              overwriteType: OverwriteType.standard,
              addedRules: [],
              proxyGroups: [],
              rules: [],
              script: null,
              overrideDns: false,
              dns: Dns(),
            ),
          ),
          suspendProvider.overrideWith((_) => false),
          initProvider.overrideWithBuild((_, _) => true),
        ],
      );
      addTearDown(() {
        setup.clearRuntime();
        container.dispose();
      });
      globalState.container = container;
      container.read(setupActionProvider);
      container.read(coreActionProvider);
      container.listen(realTunEnableProvider, (_, _) {});
      container.listen(patchClashConfigProvider, (_, _) {});

      container
          .read(patchClashConfigProvider.notifier)
          .update((s) => s.copyWith.tun(enable: true));

      final started = await setup.updateStatus(true);
      expect(started, isTrue);
      expect(authPrompts, 1);
      expect(privilegedProcessActive, isTrue);
      expect(setup.isStart, isTrue);
      expect(container.read(patchClashConfigProvider).tun.enable, isTrue);
      expect(container.read(realTunEnableProvider), isTrue);
    },
  );

  for (final stopDuringRestart in [false, true]) {
    test(
      'concurrent restarts share shutdown and honor latest stop=$stopDuringRestart',
      () async {
        final backend = _CoreBackend();
        final stopped = Completer<bool>();
        when(() => backend.shutdown(any())).thenAnswer((_) => stopped.future);
        final core = _BlockingRestart(CoreController.test(backend));
        final setup = _RestartSetup();
        final container = ProviderContainer(
          overrides: [
            coreActionProvider.overrideWith(() => core),
            setupActionProvider.overrideWith(() => setup),
          ],
        );
        addTearDown(container.dispose);
        container.read(coreActionProvider);
        final first = core.restartCore(true);
        final second = core.restartCore();
        expect(identical(first, second), isTrue);
        verify(() => backend.shutdown(any())).called(1);
        stopped.complete(true);
        await core.connecting.future;
        if (stopDuringRestart) setup.setRunIntent(false);
        core.resume.complete();
        expect(await first, isTrue);
        expect(await second, isTrue);
        expect(core.connections, 1);
        expect(setup.starts, stopDuringRestart ? 0 : 1);
        expect(setup.applies, stopDuringRestart ? 1 : 0);
      },
    );
  }
  test(
    'starting waits for profile application before reporting completion',
    () async {
      final setup = _AwaitingSetup();
      final container = ProviderContainer(
        overrides: [
          setupActionProvider.overrideWith(() => setup),
          coreActionProvider.overrideWith(_StartedCore.new),
          commonActionProvider.overrideWith(_QuietCommon.new),
          suspendProvider.overrideWith((_) => true),
          initProvider.overrideWithBuild((_, _) => true),
        ],
      );
      addTearDown(() {
        setup.clearRuntime();
        debouncer.cancel(FunctionTag.applyProfile);
        container.dispose();
      });
      container.read(setupActionProvider);
      var complete = false;
      final start = setup.updateStatus(true).then((_) => complete = true);
      await Future<void>.delayed(Duration.zero);
      expect(setup.calls, 1);
      expect(complete, isFalse);
      setup.resume.complete();
      await start;
      expect(complete, isTrue);
    },
  );

  testWidgets(
    'TUN changes use full setup instead of a second authorization path',
    (tester) async {
      final setup = _AwaitingSetup();
      final container = ProviderContainer(
        overrides: [
          setupActionProvider.overrideWith(() => setup),
          realTunEnableProvider.overrideWithBuild((_, _) => false),
        ],
      );
      addTearDown(() {
        debouncer.cancel(FunctionTag.updateConfig);
        container.dispose();
      });
      container.read(setupActionProvider);
      container.listen(patchClashConfigProvider, (_, _) {});
      container
          .read(patchClashConfigProvider.notifier)
          .update((s) => s.copyWith.tun(enable: true));
      setup.updateConfigDebounce();
      await tester.pump(const Duration(milliseconds: 601));
      expect(setup.calls, 1);
      setup.resume.complete();
      await tester.pump();
    },
  );

  testWidgets(
    'updateConfigDebounce waits for updateStatus listener startup so TUN start does not double-reload',
    (tester) async {
      registerFallbackValue(
        const UpdateParams(
          tun: Tun(),
          mixedPort: 7890,
          allowLan: false,
          findProcessMode: FindProcessMode.always,
          mode: Mode.rule,
          logLevel: LogLevel.info,
          ipv6: false,
          tcpConcurrent: false,
          externalController: ExternalControllerStatus.close,
          unifiedDelay: true,
        ),
      );
      final backend = _CoreBackend();
      final listenerStarted = Completer<bool>();
      when(() => backend.startListener()).thenAnswer((_) => listenerStarted.future);
      when(() => backend.updateConfig(any())).thenAnswer((_) async => '');
      final setup = _TunActivatingSetup(core: CoreController.test(backend));
      final container = ProviderContainer(
        overrides: [
          setupActionProvider.overrideWith(() => setup),
          coreActionProvider.overrideWith(_StartedCore.new),
          commonActionProvider.overrideWith(_QuietCommon.new),
          suspendProvider.overrideWith((_) => false),
          initProvider.overrideWithBuild((_, _) => true),
        ],
      );
      addTearDown(() {
        setup.clearRuntime();
        debouncer.cancel(FunctionTag.updateConfig);
        container.dispose();
      });

      container.read(setupActionProvider);
      container.listen(patchClashConfigProvider, (_, _) {});
      container.listen(realTunEnableProvider, (_, _) {});
      container
          .read(patchClashConfigProvider.notifier)
          .update((s) => s.copyWith.tun(enable: true));
      final startFuture = setup.updateStatus(true);
      // Debounce fires while _handleStart is still awaiting startListener()
      // and before realTunEnableProvider has flipped to true.
      setup.updateConfigDebounce();
      await tester.pump(const Duration(milliseconds: 601));
      expect(setup.calls, 1);

      listenerStarted.complete(true);
      expect(await startFuture, isTrue);
      await tester.pump();

      expect(container.read(realTunEnableProvider), isTrue);
      expect(setup.calls, 1);

      setup.clearRuntime();
      await tester.pump(const Duration(milliseconds: 1));
    },
  );

  test(
    'duplicate profile setup shares pending work instead of cancelling it',
    () async {
      final setup = _BlockingSetup();
      final container = ProviderContainer(
        overrides: [
          currentProfileIdProvider.overrideWithBuild((_, _) => 1),
          currentProfileProvider.overrideWith((_) => null),
          profilesProvider.overrideWith(() => _TestProfiles([])),
          selectedMapProvider.overrideWith((_) => <String, String>{}),
          setupActionProvider.overrideWith(() => setup),
        ],
      );
      addTearDown(container.dispose);
      container.read(setupActionProvider);
      final first = setup.applyProfileChecked(force: true, silence: true);
      await setup.entered.future;
      final second = setup.applyProfileChecked(force: true, silence: true);
      await Future<void>.delayed(Duration.zero);
      expect(setup.preparations, 1);
      setup.cancelPendingSetup();
      final afterRestart = setup.applyProfileChecked(
        force: true,
        silence: true,
      );
      await Future<void>.delayed(Duration.zero);
      expect(setup.preparations, 2);
      // Cancel before any real disk/core commit; both callers observe cancellation.
      container.read(currentProfileIdProvider.notifier).value = 2;
      setup.resume.complete();
      expect(await first, isFalse);
      expect(await second, isFalse);
      expect(await afterRestart, isFalse);
    },
  );
  group('ProfilesAction', () {
    test('keeps edited profile data when remote update fails', () async {
      final original = Profile.normal(label: 'old label', url: 'bad-url');
      final edited = original.copyWith(
        label: 'new label',
        url: 'still-bad-url',
      );
      final container = ProviderContainer(
        overrides: [
          currentProfileIdProvider.overrideWithBuild((_, _) => null),
          profilesProvider.overrideWith(() => _TestProfiles([original])),
        ],
      );
      addTearDown(container.dispose);

      expect(
        container.read(profilesProvider).getProfile(original.id),
        original,
      );

      await expectLater(
        container.read(profilesActionProvider.notifier).updateProfile(edited),
        throwsA(anything),
      );

      final profile = container.read(profilesProvider).getProfile(original.id);
      expect(profile?.label, edited.label);
      expect(profile?.url, edited.url);
    });
  });
}

class _AwaitingSetup extends SetupAction {
  _AwaitingSetup({super.core});
  final resume = Completer<void>();
  int calls = 0;
  bool success = true;

  @override
  void build() {}

  @override
  Future<void> applyProfile({
    bool silence = false,
    bool force = false,
    void Function()? preloadInvoke,
  }) async {
    calls++;
    await resume.future;
  }

  @override
  Future<bool> applyProfileChecked({
    bool silence = false,
    bool force = false,
    void Function()? preloadInvoke,
  }) async {
    await applyProfile(
      silence: silence,
      force: force,
      preloadInvoke: preloadInvoke,
    );
    return success;
  }
}

class _CoreBackend extends Mock implements CoreHandlerInterface {}

class _TunActivatingSetup extends SetupAction {
  _TunActivatingSetup({super.core});
  int calls = 0;

  @override
  void build() {}

  @override
  Future<bool> applyProfileChecked({
    bool silence = false,
    bool force = false,
    void Function()? preloadInvoke,
  }) async {
    calls++;
    recordAppliedTunForTest(ref.read(patchClashConfigProvider).tun.enable);
    return true;
  }
}

class _BlockingRestart extends CoreAction {
  _BlockingRestart(CoreController core) : super(core: core);
  final connecting = Completer<void>();
  final resume = Completer<void>();
  int connections = 0;

  @override
  Future<bool> connectCore() async {
    connections++;
    if (!connecting.isCompleted) connecting.complete();
    await resume.future;
    return true;
  }

  @override
  Future<bool> initCore() async => true;
}

class _RestartSetup extends SetupAction {
  int starts = 0;
  int applies = 0;
  Future<bool> Function()? beforeApply;
  @override
  void build() {}
  @override
  Future<bool> updateStatus(bool isStart, {bool isInit = false}) async {
    setRunIntent(isStart);
    if (isStart) starts++;
    return true;
  }

  @override
  Future<bool> applyProfileChecked({
    bool silence = false,
    bool force = false,
    void Function()? preloadInvoke,
  }) async {
    applies++;
    final before = beforeApply;
    beforeApply = null;
    if (before != null) return before();
    return true;
  }
}

class _StartedCore extends CoreAction {
  @override
  void build() {}
  @override
  Future<bool?> tryStartCore([bool start = false]) async => null;
}

class _QuietCommon extends CommonAction {
  @override
  void build() {}
  @override
  void updateRunTime() {}
  @override
  Future<void> updateTraffic() async {}
}

class _BlockingSetup extends SetupAction {
  final entered = Completer<void>();
  final resume = Completer<void>();
  int preparations = 0;

  @override
  Future<PreparedProfile> getProfile({
    required SetupState setupState,
    required PatchClashConfig patchConfig,
  }) async {
    preparations++;
    if (!entered.isCompleted) entered.complete();
    await resume.future;
    return const PreparedProfile('', '');
  }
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

class _InMemoryTunSetup extends SetupAction {
  _InMemoryTunSetup({super.core, super.systemOverride});

  @override
  Future<PreparedProfile> getProfile({
    required SetupState setupState,
    required PatchClashConfig patchConfig,
  }) async {
    final yaml = 'tun:\n  enable: ${patchConfig.tun.enable}\n';
    return PreparedProfile(yaml, 'md5-${patchConfig.tun.enable}');
  }
}

class _NoopProxiesAction extends ProxiesAction {
  @override
  void build() {}
  @override
  Future<void> updateGroups() async {}
}

class _NoopProviders extends Providers {
  @override
  List<ExternalProvider> build() => const [];
  @override
  Future<void> syncProviders() async {}
}

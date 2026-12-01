import 'dart:async';

import 'package:fl_clash/common/function.dart';
import 'package:fl_clash/core/controller.dart';
import 'package:fl_clash/core/interface.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:riverpod/riverpod.dart';

class _Core extends Mock implements CoreHandlerInterface {}

class _Profiles extends Profiles {
  _Profiles(this.initial) {
    persisted[initial.id] = initial;
  }
  final Profile initial;
  Object? saveError;
  final persisted = <int, Profile>{};
  final saveErrors = <int, Object>{};
  int saves = 0;
  Completer<void>? saveGate;
  Completer<void>? saving;

  @override
  List<Profile> build() => [initial];

  @override
  void put(Profile profile) {
    persisted[profile.id] = profile;
    state = [
      for (final item in state)
        if (item.id != profile.id) item,
      profile,
    ];
  }

  @override
  Future<bool> putChecked(Profile profile) async {
    final attempt = ++saves;
    if (saving != null && !saving!.isCompleted) saving!.complete();
    await saveGate?.future;
    if (saveError != null) throw saveError!;
    if (saveErrors[attempt] != null) throw saveErrors[attempt]!;
    put(profile);
    return true;
  }
}

class _Harness {
  final backend = _Core();
  String globalTarget = 'DIRECT';
  String mainTarget = 'Fixture Node';
  String globalType = 'Selector';
  bool failConfirmation = false;
  String appliedSelectionError = '';
  int proxyReads = 0;
  String modeError = '';
  Mode effectiveMode = Mode.rule;
  Completer<void>? readGate;
  Completer<void>? reading;
  Completer<void>? modeGate;
  Completer<void>? changingMode;
  Completer<void>? ruleGate;
  late final SetupAction setup;
  late final ProviderContainer container;
  late final _Profiles profiles;

  _Harness() {
    when(() => backend.getProxies()).thenAnswer((_) async {
      if (++proxyReads == 2 && failConfirmation) {
        throw StateError('confirmation unavailable');
      }
      if (reading != null && !reading!.isCompleted) reading!.complete();
      await readGate?.future;
      return ProxiesData(
        all: ['GLOBAL', 'Main'],
        proxies: {
          'DIRECT': {'name': 'DIRECT', 'type': 'Direct'},
          'Fixture Node': {'name': 'Fixture Node', 'type': 'Shadowsocks'},
          'Other Node': {'name': 'Other Node', 'type': 'Shadowsocks'},
          'Main': {
            'name': 'Main',
            'type': 'Selector',
            'now': mainTarget,
            'all': ['Fixture Node', 'DIRECT'],
            'hidden': false,
          },
          'GLOBAL': {
            'name': 'GLOBAL',
            'type': globalType,
            'now': globalTarget,
            'all': ['DIRECT', 'Main', 'Fixture Node', 'Other Node'],
            'hidden': false,
          },
        },
      );
    });
    when(() => backend.changeProxy(any())).thenAnswer((call) async {
      final params = call.positionalArguments.single as ChangeProxyParams;
      if (params.groupName == 'GLOBAL') globalTarget = params.proxyName;
      if (params.proxyName == 'Main') return appliedSelectionError;
      return '';
    });
    when(() => backend.updateConfig(any())).thenAnswer((call) async {
      if (modeError.isNotEmpty) return modeError;
      final mode = (call.positionalArguments.single as UpdateParams).mode;
      if (mode == Mode.global) {
        if (changingMode != null && !changingMode!.isCompleted) {
          changingMode!.complete();
        }
        await modeGate?.future;
      } else if (mode == Mode.rule) {
        await ruleGate?.future;
      }
      effectiveMode = mode;
      return '';
    });
    when(() => backend.closeConnections()).thenAnswer((_) async => true);
    when(() => backend.resetConnections()).thenAnswer((_) async => true);
    const profile = Profile(
      id: 1,
      autoUpdateDuration: Duration(days: 1),
      currentGroupName: 'Main',
      selectedMap: {'Main': 'Fixture Node'},
    );
    setup = SetupAction(core: CoreController.test(backend));
    profiles = _Profiles(profile);
    container = ProviderContainer(
      overrides: [
        setupActionProvider.overrideWith(() => setup),
        profilesProvider.overrideWith(() => profiles),
        currentProfileIdProvider.overrideWithBuild((_, _) => 1),
        initProvider.overrideWithBuild((_, _) => true),
      ],
    );
    container.read(setupActionProvider);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() {
    registerFallbackValue(
      const ChangeProxyParams(groupName: 'GLOBAL', proxyName: 'Main'),
    );
    registerFallbackValue(
      const UpdateParams(
        tun: Tun(),
        mixedPort: 7890,
        allowLan: false,
        findProcessMode: FindProcessMode.off,
        mode: Mode.rule,
        logLevel: LogLevel.info,
        ipv6: false,
        tcpConcurrent: false,
        externalController: ExternalControllerStatus.close,
        unifiedDelay: false,
      ),
    );
  });

  test(
    'entering global uses the selected main group and preserves it for restart',
    () async {
      final h = _Harness();
      addTearDown(h.container.dispose);

      await h.setup.changeMode(Mode.global);

      expect(
        h.globalTarget,
        'Main',
        reason:
            'Changing the visible group does not select the core GLOBAL route',
      );
      expect(
        h.container.read(currentProfileProvider)?.selectedMap['GLOBAL'],
        'Main',
      );
      expect(h.container.read(patchClashConfigProvider).mode, Mode.global);
    },
  );

  test(
    'a rejected core mode update keeps the previous mode and saved selection',
    () async {
      final h = _Harness()..modeError = 'mode update rejected';
      addTearDown(h.container.dispose);

      await h.setup.changeMode(Mode.global);

      expect(h.container.read(patchClashConfigProvider).mode, Mode.rule);
      expect(
        h.container.read(currentProfileProvider)?.selectedMap['GLOBAL'],
        isNull,
      );
      expect(h.globalTarget, 'DIRECT');
    },
  );

  test(
    'changing profile while global is preparing cannot alter the new profile mode',
    () async {
      final h = _Harness()
        ..readGate = Completer<void>()
        ..reading = Completer<void>();
      addTearDown(h.container.dispose);
      final pending = h.setup.changeMode(Mode.global);
      await h.reading!.future;
      h.container.read(currentProfileIdProvider.notifier).value = 2;
      h.readGate!.complete();

      expect(await pending, isFalse);
      expect(h.container.read(patchClashConfigProvider).mode, Mode.rule);
      expect(h.globalTarget, 'DIRECT');
    },
  );

  test(
    'a newer rule request wins over an in-flight global mode acknowledgement',
    () async {
      final h = _Harness()
        ..modeGate = Completer<void>()
        ..changingMode = Completer<void>();
      addTearDown(h.container.dispose);
      final old = h.setup.changeMode(Mode.global);
      await h.changingMode!.future;
      final latest = h.setup.changeMode(Mode.rule);
      h.modeGate!.complete();

      expect(await old, isFalse);
      expect(await latest, isTrue);
      expect(h.effectiveMode, Mode.rule);
      expect(h.container.read(patchClashConfigProvider).mode, Mode.rule);
    },
  );

  test(
    'a home-selected group works without a previously opened proxy tab',
    () async {
      final h = _Harness();
      addTearDown(h.container.dispose);
      final profile = h.container.read(currentProfileProvider)!;
      h.container
          .read(profilesProvider.notifier)
          .put(profile.copyWith(currentGroupName: null));

      expect(await h.setup.changeMode(Mode.global), isTrue);
      expect(h.globalTarget, 'Main');
      expect(
        h.container.read(currentProfileProvider)?.selectedMap['GLOBAL'],
        'Main',
      );
    },
  );

  test(
    'a delayed settings update cannot overwrite the confirmed global mode',
    () async {
      final h = _Harness()
        ..modeGate = Completer<void>()
        ..changingMode = Completer<void>()
        ..ruleGate = Completer<void>();
      addTearDown(() {
        debouncer.cancel(FunctionTag.updateConfig);
        h.container.dispose();
      });
      final switching = h.setup.changeMode(Mode.global);
      await h.changingMode!.future;
      await h.setup.updateConfigDebounce();
      await Future<void>.delayed(const Duration(milliseconds: 700));
      h.modeGate!.complete();
      expect(await switching, isTrue);
      h.ruleGate!.complete();
      await Future<void>.delayed(const Duration(milliseconds: 30));

      expect(h.effectiveMode, Mode.global);
      expect(h.container.read(patchClashConfigProvider).mode, Mode.global);
    },
  );

  test(
    'a failed durable save cannot report a successful global switch',
    () async {
      final h = _Harness();
      addTearDown(h.container.dispose);
      h.profiles.saveError = StateError('disk write failed');

      expect(await h.setup.changeMode(Mode.global), isFalse);
      expect(h.container.read(patchClashConfigProvider).mode, Mode.rule);
      expect(
        h.container.read(currentProfileProvider)?.selectedMap['GLOBAL'],
        isNull,
      );
      expect(h.effectiveMode, Mode.rule);
      expect(h.globalTarget, 'DIRECT');
    },
  );

  test('a saved GLOBAL group cannot hide a nested direct fallback', () async {
    final h = _Harness()..mainTarget = 'DIRECT';
    addTearDown(h.container.dispose);
    final profile = h.container.read(currentProfileProvider)!;
    h.profiles.put(
      profile.copyWith(selectedMap: {'GLOBAL': 'Main', 'Main': 'Removed Node'}),
    );

    expect(await h.setup.changeMode(Mode.global), isFalse);
    expect(h.effectiveMode, Mode.rule);
    expect(h.container.read(patchClashConfigProvider).mode, Mode.rule);
  });

  for (final target in ['DIRECT', 'Fixture Node']) {
    test('an explicit valid GLOBAL choice $target remains selected', () async {
      final h = _Harness();
      addTearDown(h.container.dispose);
      final profile = h.container.read(currentProfileProvider)!;
      h.profiles.put(
        profile.copyWith(
          selectedMap: {...profile.selectedMap, 'GLOBAL': target},
        ),
      );

      expect(await h.setup.changeMode(Mode.global), isTrue);
      expect(h.globalTarget, target);
      expect(
        h.container.read(currentProfileProvider)?.selectedMap['GLOBAL'],
        target,
      );
    });
  }

  for (final failure in ['confirmation', 'acknowledgement']) {
    test('an applied selection is compensated after $failure fails', () async {
      final h = _Harness()
        ..globalTarget = 'Other Node'
        ..effectiveMode = Mode.global
        ..failConfirmation = failure == 'confirmation'
        ..appliedSelectionError = failure == 'acknowledgement'
            ? 'lost reply'
            : '';
      addTearDown(h.container.dispose);
      h.container
          .read(patchClashConfigProvider.notifier)
          .update((value) => value.copyWith(mode: Mode.global));
      final profile = h.container.read(currentProfileProvider)!;
      h.profiles.put(
        profile.copyWith(
          selectedMap: {...profile.selectedMap, 'GLOBAL': 'Main'},
        ),
      );

      expect(await h.setup.changeMode(Mode.global), isFalse);
      expect(h.globalTarget, 'Other Node');
      expect(h.effectiveMode, Mode.global);
    });
  }

  test(
    'canceling a repeated global transition restores its previous live exit',
    () async {
      final h = _Harness()
        ..globalTarget = 'Other Node'
        ..effectiveMode = Mode.global
        ..modeGate = Completer<void>()
        ..changingMode = Completer<void>();
      addTearDown(h.container.dispose);
      h.container
          .read(patchClashConfigProvider.notifier)
          .update((value) => value.copyWith(mode: Mode.global));
      final profile = h.container.read(currentProfileProvider)!;
      h.profiles.put(
        profile.copyWith(
          selectedMap: {...profile.selectedMap, 'GLOBAL': 'Main'},
        ),
      );
      final pending = h.setup.changeMode(Mode.global);
      await h.changingMode!.future;
      h.container
          .read(patchClashConfigProvider.notifier)
          .update((value) => value.copyWith(logLevel: LogLevel.warning));
      h.modeGate!.complete();

      expect(await pending, isFalse);
      expect(h.globalTarget, 'Other Node');
      expect(h.effectiveMode, Mode.global);
    },
  );

  test(
    'an engine-managed GLOBAL policy is not converted into a manual selection',
    () async {
      final h = _Harness()
        ..globalType = 'URLTest'
        ..globalTarget = 'Fixture Node';
      addTearDown(h.container.dispose);

      expect(await h.setup.changeMode(Mode.global), isTrue);
      expect(h.effectiveMode, Mode.global);
      expect(h.globalTarget, 'Fixture Node');
      expect(
        h.container
            .read(currentProfileProvider)
            ?.selectedMap
            .containsKey('GLOBAL'),
        isFalse,
      );
    },
  );

  test(
    'an explicitly reselected group can replace a removed global group',
    () async {
      final h = _Harness();
      addTearDown(h.container.dispose);
      final profile = h.container.read(currentProfileProvider)!;
      h.profiles.put(
        profile.copyWith(
          selectedMap: {...profile.selectedMap, 'GLOBAL': 'Removed Group'},
        ),
      );

      expect(await h.setup.changeMode(Mode.global), isTrue);
      expect(h.globalTarget, 'Main');
      expect(
        h.container.read(currentProfileProvider)?.selectedMap['GLOBAL'],
        'Main',
      );
    },
  );

  for (final event in ['profile', 'stop']) {
    test(
      'cancel during durable save restores the original profile after $event',
      () async {
        final h = _Harness();
        addTearDown(h.container.dispose);
        h.profiles.saveGate = Completer<void>();
        h.profiles.saving = Completer<void>();
        final pending = h.setup.changeMode(Mode.global);
        await h.profiles.saving!.future;
        if (event == 'profile') {
          h.container.read(currentProfileIdProvider.notifier).value = 2;
        } else {
          h.setup.setRunIntent(false);
        }
        h.profiles.saveGate!.complete();

        expect(await pending, isFalse);
        expect(h.profiles.persisted[1]?.selectedMap['GLOBAL'], isNull);
      },
    );
  }

  test(
    'a failed persistence compensation still restores the previous live exit',
    () async {
      final h = _Harness()
        ..globalTarget = 'Other Node'
        ..effectiveMode = Mode.global;
      addTearDown(h.container.dispose);
      h.container
          .read(patchClashConfigProvider.notifier)
          .update((value) => value.copyWith(mode: Mode.global));
      h.profiles.saveGate = Completer<void>();
      h.profiles.saving = Completer<void>();
      h.profiles.saveErrors[2] = StateError('rollback save failed');
      final pending = h.setup.changeMode(Mode.global);
      await h.profiles.saving!.future;
      h.container
          .read(patchClashConfigProvider.notifier)
          .update((value) => value.copyWith(logLevel: LogLevel.warning));
      h.profiles.saveGate!.complete();

      expect(await pending, isFalse);
      expect(h.globalTarget, 'Other Node');
    },
  );
}

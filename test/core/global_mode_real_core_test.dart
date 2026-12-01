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

class _FixtureCore extends CoreHandlerInterface {
  final Process process;
  final StreamIterator<String> responses;
  @override
  final completer = Completer<void>()..complete();

  _FixtureCore(this.process)
    : responses = StreamIterator(
        process.stdout.transform(utf8.decoder).transform(const LineSplitter()),
      );

  Future<Map<String, dynamic>> read() async {
    if (!await responses.moveNext()) {
      throw StateError('Fixture core closed stdout');
    }
    return jsonDecode(responses.current) as Map<String, dynamic>;
  }

  Future<dynamic> request(String method, [dynamic data]) async {
    process.stdin.writeln(jsonEncode({'method': method, 'data': data}));
    await process.stdin.flush();
    final response = await read();
    if (response.containsKey('error')) throw StateError(response['error']);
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

class _Profiles extends Profiles {
  @override
  List<Profile> build() => [
    const Profile(
      id: 1,
      autoUpdateDuration: Duration(days: 1),
      currentGroupName: 'Main',
      selectedMap: {'Main': 'Fixture Node'},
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
  final executable = Platform.environment['MCLASH_TEST_CORE'];
  test(
    'application mode action routes real HTTP through GLOBAL and survives a reload',
    () async {
      final process = await Process.start('python3', [
        'tools/mclash_global_mode_smoke.py',
        executable!,
        '--stdio',
        if (Platform.environment['MCLASH_TEST_PROVIDER_ONLY'] == '1')
          '--provider-only',
      ]);
      final errors = process.stderr.transform(utf8.decoder).join();
      final backend = _FixtureCore(process);
      addTearDown(() async {
        await process.stdin.close();
        try {
          await process.exitCode.timeout(const Duration(seconds: 5));
        } on TimeoutException {
          process.kill();
          await process.exitCode;
        }
        await backend.responses.cancel();
        final stderr = await errors;
        expect(stderr, isEmpty);
      });
      final ready = await backend.read();
      expect(ready['ready'], isTrue);
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('plugins.flutter.io/path_provider'),
            (_) async => ready['home'],
          );
      globalState.packageInfo = PackageInfo(
        appName: 'Mclash Test',
        packageName: 'test.mclash',
        version: '0.0.0',
        buildNumber: '1',
      );
      final core = CoreController.test(backend);
      final setup = SetupAction(core: core);
      final container = ProviderContainer(
        overrides: [
          setupActionProvider.overrideWith(() => setup),
          profilesProvider.overrideWith(_Profiles.new),
          currentProfileIdProvider.overrideWithBuild((_, _) => 1),
          initProvider.overrideWithBuild((_, _) => true),
          proxiesActionProvider.overrideWith(_QuietProxies.new),
          providersProvider.overrideWith(_QuietProviders.new),
          setupStateProvider(1).overrideWith(
            (ref) async => const SetupState(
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
            (config) => config.copyWith(
              mixedPort: ready['mixed-port'] as int,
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
            ),
          );
      expect(await backend.request('requestRoute'), 'PROXY');
      expect(await backend.request('requestRuleDirectRoute'), 'DIRECT');
      expect(await backend.request('openRuleDirectTunnel'), 'DIRECT');
      expect(await backend.request('heldTunnelState'), 'OPEN');

      expect(await setup.changeMode(Mode.global), isTrue);
      expect(
        await backend.request('heldTunnelState'),
        'CLOSED',
        reason:
            'The default closeConnections setting must retire old direct tunnels',
      );
      expect(await backend.request('requestRoute'), 'PROXY');
      expect(await backend.request('requestRuleDirectRoute'), 'PROXY');
      final profile = Profile.fromJson(
        jsonDecode(
          jsonEncode(container.read(currentProfileProvider)!.toJson()),
        ),
      );
      expect(profile.selectedMap['GLOBAL'], 'Main');

      final configFile = File('${ready['home']}/config.yaml');
      final config =
          jsonDecode(await configFile.readAsString()) as Map<String, dynamic>;
      config['mode'] = 'global';
      await configFile.writeAsString(jsonEncode(config));
      expect(
        await backend.setupConfig(
          SetupParams(
            selectedMap: profile.selectedMap,
            testUrl: 'http://example.invalid',
          ),
        ),
        isEmpty,
      );
      expect(await backend.request('requestRoute'), 'PROXY');
      // Simulate an older installation that saved global mode but no GLOBAL choice.
      container
          .read(profilesProvider.notifier)
          .put(
            profile.copyWith(
              currentGroupName: 'GLOBAL',
              selectedMap: {'Main': 'Fixture Node'},
            ),
          );
      expect(
        await setup.applyProfileChecked(force: true, silence: true),
        isTrue,
      );
      expect(
        await backend.request('requestRoute'),
        'PROXY',
        reason: 'A legacy global startup must not silently restore DIRECT',
      );
      expect(await backend.request('requestRuleDirectRoute'), 'PROXY');
      expect(await setup.changeMode(Mode.rule), isTrue);
      expect(await backend.request('requestRuleDirectRoute'), 'DIRECT');
      expect(await setup.changeMode(Mode.global), isTrue);
      expect(await backend.request('requestRuleDirectRoute'), 'PROXY');
      expect(
        await backend.changeProxy(
          const ChangeProxyParams(groupName: 'GLOBAL', proxyName: 'DIRECT'),
        ),
        isEmpty,
      );
      expect(await setup.applyProfileChecked(silence: true), isTrue);
      expect(
        await backend.request('requestRuleDirectRoute'),
        'PROXY',
        reason:
            'Equal YAML does not prove the live GLOBAL selection is restored',
      );
      expect(await setup.changeMode(Mode.rule), isTrue);
      container
          .read(appSettingProvider.notifier)
          .update((value) => value.copyWith(closeConnections: false));
      expect(await backend.request('openRuleDirectTunnel'), 'DIRECT');
      expect(await backend.request('heldTunnelState'), 'OPEN');
      expect(await setup.changeMode(Mode.global), isTrue);
      expect(await backend.request('heldTunnelState'), 'OPEN');
      expect(await backend.request('requestRuleDirectRoute'), 'PROXY');
      expect(await backend.request('shutdown'), isTrue);
    },
    skip: executable == null
        ? 'Set MCLASH_TEST_CORE to a non-setuid desktop core'
        : false,
  );
}

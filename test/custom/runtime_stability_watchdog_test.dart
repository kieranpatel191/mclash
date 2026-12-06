import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:fl_clash/common/macos_core_helper.dart';
import 'package:fl_clash/common/service_log_buffer.dart';
import 'package:fl_clash/common/task.dart'
    show healDomesticDnsResolvers, upgradeInsecureHealthCheckUrl;
import 'package:fl_clash/common/window.dart';
import 'package:fl_clash/core/controller.dart';
import 'package:fl_clash/core/interface.dart';
import 'package:fl_clash/core/service.dart';
import 'package:fl_clash/core/transport.dart';
import 'package:fl_clash/custom/ai_shield/ai_shield_audit.dart';
import 'package:fl_clash/custom/ai_shield/ai_shield_models.dart';
import 'package:fl_clash/custom/ai_shield/ai_shield_provider.dart';
import 'package:fl_clash/custom/morewater_theme.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/providers/action.dart';
import 'package:fl_clash/providers/app.dart';
import 'package:fl_clash/providers/config.dart';
import 'package:fl_clash/providers/state.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:riverpod/riverpod.dart';

class _MockProcess extends Mock implements Process {}

class _MockTransport extends Mock implements IPCCoreTransport {}

class _MockCoreBackend extends Mock implements CoreHandlerInterface {}

class _QuietCommon extends CommonAction {
  @override
  void build() {}

  @override
  void updateRunTime() {
    final st = ref.read(setupActionProvider.notifier).startTime;
    ref.read(runTimeProvider.notifier).value = st == null ? null : 0;
  }

  @override
  Future<void> updateTraffic() async {}
}

class _FlakyRecoverySetup extends SetupAction {
  _FlakyRecoverySetup({super.core});

  int applyAttempts = 0;
  int failFirstCount = 1;

  @override
  void build() {}

  @override
  Future<bool> applyProfileChecked({
    bool silence = false,
    bool force = false,
    void Function()? preloadInvoke,
  }) async {
    applyAttempts++;
    if (applyAttempts <= failFirstCount) {
      return false;
    }
    recordAppliedTunForTest(ref.read(patchClashConfigProvider).tun.enable);
    return true;
  }
}

class _WatchdogSetup extends SetupAction {
  _WatchdogSetup({super.core});

  int applyCount = 0;

  @override
  void build() {}

  @override
  Future<bool> applyProfileChecked({
    bool silence = false,
    bool force = false,
    void Function()? preloadInvoke,
  }) async {
    applyCount++;
    recordAppliedTunForTest(ref.read(patchClashConfigProvider).tun.enable);
    return true;
  }
}

class _TestableCoreAction extends CoreAction {
  _TestableCoreAction({super.core});

  int connectCalls = 0;
  int initCalls = 0;

  @override
  void build() {}

  @override
  Future<bool> connectCore() async {
    connectCalls++;
    ref.read(coreStatusProvider.notifier).value = CoreStatus.connected;
    return true;
  }

  @override
  Future<bool> initCore() async {
    initCalls++;
    ref.read(initProvider.notifier).value = true;
    return true;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => registerFallbackValue(ProcessSignal.sigterm));

  test(
    'privileged helper transient non-78 failure resets IPC listener and retries helper before falling back',
    () async {
      if (!Platform.isMacOS) return;
      const bundledPath = '/Applications/Mclash.app/Contents/MacOS/FlClashCore';
      final transport = _MockTransport();
      var currentCompleter = Completer<void>();

      when(() => transport.address).thenReturn('/tmp/test_mclash_retry.sock');
      when(() => transport.connectionCompleter).thenAnswer(
        (_) => currentCompleter,
      );
      when(() => transport.disconnected()).thenAnswer((_) {
        currentCompleter = Completer<void>();
      });
      when(() => transport.resetListener()).thenAnswer((_) async {
        currentCompleter = Completer<void>();
      });

      final transientFailHelper = _MockProcess();
      when(() => transientFailHelper.stdout).thenAnswer(
        (_) => const Stream<List<int>>.empty(),
      );
      when(() => transientFailHelper.stderr).thenAnswer(
        (_) => Stream<List<int>>.value(
          utf8.encode('panic: dial unix /tmp/test_mclash_retry.sock: no such file or directory\n'),
        ),
      );
      when(() => transientFailHelper.exitCode).thenAnswer((_) async => 2);
      when(() => transientFailHelper.kill(any())).thenReturn(false);

      final recoveredHelper = _MockProcess();
      final helperExit = Completer<int>();
      when(() => recoveredHelper.stdout).thenAnswer(
        (_) => const Stream<List<int>>.empty(),
      );
      when(() => recoveredHelper.stderr).thenAnswer(
        (_) => const Stream<List<int>>.empty(),
      );
      when(() => recoveredHelper.exitCode).thenAnswer((_) => helperExit.future);
      when(() => recoveredHelper.kill(any())).thenAnswer((_) {
        if (!helperExit.isCompleted) helperExit.complete(0);
        return true;
      });

      final spawnedPaths = <String>[];
      var helperAttempts = 0;
      var ensureReadyCalls = 0;
      final service = CoreService.test(
        transport,
        null,
        resolveBundledPath: () => bundledPath,
        resolveExecutable: ({bool preferPrivileged = true}) async =>
            preferPrivileged ? MacosCoreHelper.installedPath : bundledPath,
        ensureTransportReady: () async {
          ensureReadyCalls++;
        },
        processStarter: (executable, args) async {
          spawnedPaths.add(executable);
          if (executable == MacosCoreHelper.installedPath) {
            helperAttempts++;
            if (helperAttempts == 1) {
              return transientFailHelper;
            }
            scheduleMicrotask(() {
              if (!currentCompleter.isCompleted) {
                currentCompleter.complete();
              }
            });
            return recoveredHelper;
          }
          throw StateError('Should not downgrade to bundledPath when retry succeeds');
        },
      );

      await service.start();

      expect(
        spawnedPaths,
        equals([MacosCoreHelper.installedPath, MacosCoreHelper.installedPath]),
      );
      expect(ensureReadyCalls, greaterThanOrEqualTo(2));
      expect(service.isPrivilegedHelperActive, isTrue);
      expect(service.needsPrivilegedRestartForTun, isFalse);
      expect(service.lastPrivilegedStartError, isNull);

      await service.shutdown(false);
    },
  );

  test(
    'runPreservingIntent keeps hasRunIntent alive across transient crash recovery failure',
    () async {
      final backend = _MockCoreBackend();
      final readyCompleter = Completer<void>()..complete();
      when(() => backend.completer).thenReturn(readyCompleter);
      when(() => backend.startListener()).thenAnswer((_) async => true);
      when(() => backend.stopListener()).thenAnswer((_) async => true);

      final core = CoreController.test(backend);
      addTearDown(CoreController.resetInstance);
      final setup = _FlakyRecoverySetup(core: core)..failFirstCount = 1;

      final container = ProviderContainer(
        overrides: [
          setupActionProvider.overrideWith(() => setup),
          commonActionProvider.overrideWith(_QuietCommon.new),
          suspendProvider.overrideWith((_) => false),
          initProvider.overrideWithBuild((_, _) => true),
        ],
      );
      addTearDown(container.dispose);
      container.read(setupActionProvider);

      // Simulate post-crash state: startTime is null (isStart == false), but user run intent was active.
      setup.setRunIntent(true);
      expect(setup.isStart, isFalse);

      // Attempt #1 fails during profile setup: runPreservingIntent MUST keep hasRunIntent == true!
      final attempt1 = await setup.runPreservingIntent(
        () => setup.updateStatus(true, isInit: true),
      );
      expect(attempt1, isFalse);
      expect(setup.hasRunIntent, isTrue);
      expect(setup.isStart, isFalse);

      // Attempt #2 succeeds because hasRunIntent was not wiped out.
      final attempt2 = await setup.runPreservingIntent(
        () => setup.updateStatus(true, isInit: true),
      );
      expect(attempt2, isTrue);
      expect(setup.hasRunIntent, isTrue);
      expect(setup.isStart, isTrue);
      verify(() => backend.startListener()).called(1);
    },
  );

  test(
    'ensureRuntimeHealthy heals disconnected core, stalled IPC, dropped TUN utun, and dead AI Shield :27890 port',
    () async {
      final backend = _MockCoreBackend();
      final readyCompleter = Completer<void>()..complete();
      var ipcAlive = true;
      when(() => backend.completer).thenReturn(readyCompleter);
      when(() => backend.isInit).thenAnswer((_) async => ipcAlive);
      when(() => backend.preparePrivilegedAttempt()).thenReturn(null);
      when(() => backend.needsPrivilegedRestartForTun).thenReturn(false);
      when(() => backend.shutdown(any())).thenAnswer((_) async => true);
      when(() => backend.startListener()).thenAnswer((_) async => true);
      when(() => backend.stopListener()).thenAnswer((_) async => true);

      final controller = CoreController.test(backend);
      addTearDown(CoreController.resetInstance);
      final setup = _WatchdogSetup(core: controller);
      final coreAction = _TestableCoreAction(core: controller);

      var aiShieldSummary = const AiShieldLiveSummary(
        enabled: false,
        isRunning: false,
        isBusy: false,
        isAuditing: false,
        dedicatedPort: 27890,
        dedicatedIngressEnabled: true,
        status: AiShieldChannelStatus.disabled,
      );

      final container = ProviderContainer(
        overrides: [
          setupActionProvider.overrideWith(() => setup),
          coreActionProvider.overrideWith(() => coreAction),
          commonActionProvider.overrideWith(_QuietCommon.new),
          suspendProvider.overrideWith((_) => false),
          initProvider.overrideWithBuild((_, _) => true),
          aiShieldLiveSummaryProvider.overrideWithValue(aiShieldSummary),
        ],
      );
      addTearDown(container.dispose);
      container.read(setupActionProvider);
      container.read(coreActionProvider);

      // 1) Disconnected core while hasRunIntent == true -> auto-restarts and brings tunnel up
      setup.setRunIntent(true);
      container.read(coreStatusProvider.notifier).value = CoreStatus.disconnected;
      final healedDisconnect = await coreAction.ensureRuntimeHealthy(
        reason: 'unit-disconnected',
        allowInTest: true,
      );
      expect(healedDisconnect, isTrue);
      expect(container.read(coreStatusProvider), CoreStatus.connected);
      expect(container.read(isStartProvider), isTrue);
      verify(() => backend.preparePrivilegedAttempt()).called(1);

      // 2) Stalled IPC heartbeat (isInit == false) -> hot restart recovers
      ipcAlive = false;
      final prevConnects = coreAction.connectCalls;
      final healedIpc = await coreAction.ensureRuntimeHealthy(
        reason: 'unit-ipc-wedge',
        allowInTest: true,
      );
      ipcAlive = true;
      expect(healedIpc, isTrue);
      expect(coreAction.connectCalls, greaterThan(prevConnects));
      expect(container.read(isStartProvider), isTrue);

      // 3) Dropped TUN virtual interface (utun missing after sleep/wake) -> reapplies & restarts listener
      container
          .read(patchClashConfigProvider.notifier)
          .update((s) => s.copyWith.tun(enable: true));
      container.read(realTunEnableProvider.notifier).value = true;
      var tunChecks = 0;
      final prevApplies = setup.applyCount;
      final healedTun = await coreAction.ensureRuntimeHealthy(
        reason: 'unit-tun-dropped',
        allowInTest: true,
        tunInterfaceAliveChecker: () async {
          tunChecks++;
          return tunChecks > 1; // false first, true after listener rebuild
        },
      );
      expect(healedTun, isTrue);
      expect(setup.applyCount, greaterThan(prevApplies));
      expect(tunChecks, equals(2));

      // 4) Dead AI Shield :27890 local ingress port -> revives via listener rebuild
      aiShieldSummary = const AiShieldLiveSummary(
        enabled: true,
        isRunning: true,
        isBusy: false,
        isAuditing: false,
        dedicatedPort: 27890,
        dedicatedIngressEnabled: true,
        status: AiShieldChannelStatus.protecting,
        pinnedNode: 'US-Static-Residential',
      );
      container.updateOverrides([
        setupActionProvider.overrideWith(() => setup),
        coreActionProvider.overrideWith(() => coreAction),
        commonActionProvider.overrideWith(_QuietCommon.new),
        suspendProvider.overrideWith((_) => false),
        initProvider.overrideWithBuild((_, _) => true),
        aiShieldLiveSummaryProvider.overrideWithValue(aiShieldSummary),
      ]);
      final checkedPorts = <int>[];
      final healedAiPort = await coreAction.ensureRuntimeHealthy(
        reason: 'unit-ai-port-down',
        allowInTest: true,
        tunInterfaceAliveChecker: () async => true,
        localPortAliveChecker: (port) async {
          checkedPorts.add(port);
          return checkedPorts.length > 1;
        },
      );
      expect(healedAiPort, isTrue);
      expect(checkedPorts, equals([27890, 27890]));
    },
  );

  test(
    'ServiceLogBuffer persists redacted JSONL, rotates above 512KB, and hydrates last 150 entries',
    () async {
      final tempHome = await Directory.systemTemp.createTemp(
        'mclash_blackbox_log_test_',
      );
      addTearDown(() => tempHome.delete(recursive: true));

      final writer = ServiceLogBuffer(maxEntries: 400);
      await writer.attachDiskPersistence(tempHome.path, hydrateLimit: 0);

      writer.record(
        '[WATCHDOG] tunnel recovery token=super_secret_123 trojan://myPass99@198.51.100.42:443 Authorization: Bearer eyJhbGciOiJIUzI1NiJ9',
        level: LogLevel.warning,
      );
      await writer.flushDiskWritesForTest();

      final logFile = File('${tempHome.path}/logs/mclash-runtime.jsonl');
      expect(await logFile.exists(), isTrue);
      final firstRaw = await logFile.readAsString();
      expect(firstRaw, isNot(contains('super_secret_123')));
      expect(firstRaw, isNot(contains('myPass99')));
      expect(firstRaw, isNot(contains('eyJhbGciOiJIUzI1NiJ9')));
      expect(firstRaw, contains('[WATCHDOG]'));

      // Push >512KB to verify automatic .1 rotation and 150-entry hydration cap.
      final padding = 'x' * 2048;
      for (var i = 0; i < 310; i++) {
        writer.record(
          '[WATCHDOG] synthetic stability checkpoint #$i $padding',
          level: LogLevel.warning,
        );
      }
      await writer.flushDiskWritesForTest();

      final rotatedFile = File('${tempHome.path}/logs/mclash-runtime.jsonl.1');
      expect(await rotatedFile.exists(), isTrue);
      expect(await logFile.length(), lessThan(512 * 1024));

      // Ensure at least 160 entries in active file before hydrating
      for (var i = 0; i < 160; i++) {
        writer.record(
          '[SELF-HEAL] post-rotation event #$i',
          level: LogLevel.warning,
        );
      }
      await writer.flushDiskWritesForTest();

      final reader = ServiceLogBuffer(maxEntries: 400);
      await reader.attachDiskPersistence(tempHome.path, hydrateLimit: 150);
      expect(reader.length, equals(150));
      expect(reader.entries.last.message, contains('post-rotation event #159'));
    },
  );

  testWidgets(
    'Window blur/minimize pauses ambientMotionActiveNotifier and halts MorewaterPulseDot tickers',
    (tester) async {
      addTearDown(() {
        ambientMotionActiveNotifier.value = true;
      });
      ambientMotionActiveNotifier.value = true;

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Center(
              child: MorewaterPulseDot(
                color: Colors.cyan,
                pulsing: true,
              ),
            ),
          ),
        ),
      );
      expect(tester.hasRunningAnimations, isTrue);

      if (window != null) {
        window!.onBlurred();
      } else {
        ambientMotionActiveNotifier.value = false;
      }
      await tester.pump();
      expect(ambientMotionActiveNotifier.value, isFalse);
      expect(tester.hasRunningAnimations, isFalse);

      if (window != null) {
        window!.onFocused();
      } else {
        ambientMotionActiveNotifier.value = true;
      }
      await tester.pump();
      expect(ambientMotionActiveNotifier.value, isTrue);
      expect(tester.hasRunningAnimations, isTrue);
    },
  );

  test(
    'v0.9.24 stability guards: 6-domain probe timeout never false-trips restricted-region kill-switch, while real CN/HK leak still trips',
    () async {
      final timeoutAudit = AiShieldAuditService(
        portProbe: (_, _) async => true,
        httpGet: (_, {required proxyPort, required timeout}) async => null,
      );
      final timeoutReport = await timeoutAudit.runAudit(
        port: 27890,
        currentGroupExit: 'US-Residential-01',
        dedicatedIngressEnabled: true,
        allowAnonymousPurityCheck: true,
        isNonRuleMode: false,
      );
      expect(timeoutReport.purity.supportedRegion, isNull);
      expect(
        detectAutoLeakCutoffReason(report: timeoutReport),
        isNull,
        reason:
            'Pure network/uplink timeout must NEVER permanently lock emergencyKillSwitch',
      );

      final hkLeakAudit = AiShieldAuditService(
        portProbe: (_, _) async => true,
        httpGet: (uri, {required proxyPort, required timeout}) async {
          if (uri.path.contains('/cdn-cgi/trace')) {
            return (
              statusCode: 200,
              body: 'ip=203.0.113.8\nloc=HK\ncolo=HKG\nwarp=off\n',
              latencyMs: 32,
            );
          }
          return null;
        },
      );
      final hkReport = await hkLeakAudit.runAudit(
        port: 27890,
        currentGroupExit: 'US-Residential-01',
        dedicatedIngressEnabled: true,
        allowAnonymousPurityCheck: false,
        isNonRuleMode: false,
      );
      expect(
        detectAutoLeakCutoffReason(report: hkReport),
        contains('HK'),
      );
    },
  );

  test(
    'v0.9.24 DNS & health-check guards: proxy-server-nameserver adds encrypted IP DoH+DoT diversity without plain UDP, domestic policy adds fast UDP+IP-DoH, and http cp.cloudflare upgrades to https',
    () {
      final healed = healDomesticDnsResolvers(
        <String, dynamic>{
          'enable': true,
          'nameserver': [
            'https://dns.google/dns-query#🚀 节点选择',
            'https://1.1.1.1/dns-query#🚀 节点选择',
          ],
          'proxy-server-nameserver': [
            'https://223.5.5.5/dns-query',
            'https://1.12.12.12/dns-query',
          ],
        },
        outboundMode: Mode.rule,
        primaryProxyGroup: '🚀 节点选择',
        ruleProviders: <String, dynamic>{
          'cn-domain': {'type': 'http', 'behavior': 'domain'},
        },
      );

      expect(healed['prefer-h3'], isFalse);
      final proxyServerNs = List<String>.from(
        healed['proxy-server-nameserver'] as List,
      );
      expect(proxyServerNs, contains('https://223.5.5.5/dns-query#h3=false'));
      expect(proxyServerNs, contains('tls://223.5.5.5:853'));
      expect(proxyServerNs, contains('tls://1.12.12.12:853'));
      expect(proxyServerNs, isNot(contains('223.5.5.5')));

      final policy = healed['nameserver-policy'] as Map<String, dynamic>;
      final cnResolvers = List<String>.from(
        policy['rule-set:cn-domain'] as List,
      );
      expect(cnResolvers, contains('223.5.5.5'));
      expect(cnResolvers, contains('119.29.29.29'));
      expect(cnResolvers, contains('https://223.5.5.5/dns-query#h3=false'));

      expect(
        upgradeInsecureHealthCheckUrl('http://cp.cloudflare.com/generate_204'),
        equals('https://cp.cloudflare.com/generate_204'),
      );
      expect(
        upgradeInsecureHealthCheckUrl('https://www.gstatic.com/generate_204'),
        equals('https://www.gstatic.com/generate_204'),
      );
    },
  );
}

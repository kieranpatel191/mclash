import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:fl_clash/common/macos_core_helper.dart';
import 'package:fl_clash/core/service.dart';
import 'package:fl_clash/core/transport.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _MockProcess extends Mock implements Process {}

class _MockTransport extends Mock implements IPCCoreTransport {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => registerFallbackValue(ProcessSignal.sigterm));

  test(
    'privileged helper early exit captures stderr, resets IPC listener, and falls back to bundled core on macOS',
    () async {
      if (!Platform.isMacOS) return;
      const bundledPath = '/Applications/Mclash.app/Contents/MacOS/FlClashCore';
      final transport = _MockTransport();
      var currentCompleter = Completer<void>();

      when(() => transport.address).thenReturn('/tmp/test_mclash.sock');
      when(() => transport.connectionCompleter).thenAnswer((_) => currentCompleter);
      when(() => transport.disconnected()).thenAnswer((_) {
        currentCompleter = Completer<void>();
      });
      when(() => transport.resetListener()).thenAnswer((_) async {
        currentCompleter = Completer<void>();
      });

      final failingHelper = _MockProcess();
      when(() => failingHelper.stdout).thenAnswer(
        (_) => const Stream<List<int>>.empty(),
      );
      when(() => failingHelper.stderr).thenAnswer(
        (_) => Stream<List<int>>.value(
          utf8.encode('[CORE-ERR] [PRIV-AUTH] client authorization failed: flags=0x22011301\n'),
        ),
      );
      when(() => failingHelper.exitCode).thenAnswer((_) async => 78);
      when(() => failingHelper.kill(any())).thenReturn(false);

      final workingBundled = _MockProcess();
      final bundledExit = Completer<int>();
      when(() => workingBundled.stdout).thenAnswer(
        (_) => const Stream<List<int>>.empty(),
      );
      when(() => workingBundled.stderr).thenAnswer(
        (_) => const Stream<List<int>>.empty(),
      );
      when(() => workingBundled.exitCode).thenAnswer((_) => bundledExit.future);
      when(() => workingBundled.kill(any())).thenAnswer((_) {
        if (!bundledExit.isCompleted) bundledExit.complete(0);
        return true;
      });

      final spawnedPaths = <String>[];
      final service = CoreService.test(
        transport,
        null,
        resolveBundledPath: () => bundledPath,
        resolveExecutable: ({bool preferPrivileged = true}) async {
          return preferPrivileged ? MacosCoreHelper.installedPath : bundledPath;
        },
        processStarter: (executable, args) async {
          spawnedPaths.add(executable);
          if (executable == MacosCoreHelper.installedPath) {
            return failingHelper;
          }
          scheduleMicrotask(() {
            if (!currentCompleter.isCompleted) {
              currentCompleter.complete();
            }
          });
          return workingBundled;
        },
      );

      await service.start();

      expect(
        spawnedPaths,
        equals([MacosCoreHelper.installedPath, bundledPath]),
      );
      verify(() => transport.resetListener()).called(1);
      expect(service.activeCoreExecutablePath, bundledPath);
      expect(service.isPrivilegedHelperActive, isFalse);
      expect(service.needsPrivilegedRestartForTun, isTrue);
      expect(service.lastPrivilegedStartError, contains('78'));
      expect(service.lastPrivilegedStartError, contains('[PRIV-AUTH]'));

      // Subsequent non-TUN restart skips the broken helper until preparePrivilegedAttempt() is called
      await service.shutdown(false);
      spawnedPaths.clear();
      await service.start();
      expect(spawnedPaths, equals([bundledPath]));

      service.preparePrivilegedAttempt();
      await service.shutdown(false);
    },
  );

  test(
    'privileged helper clean connection marks isPrivilegedHelperActive true',
    () async {
      if (!Platform.isMacOS) return;
      const bundledPath = '/Applications/Mclash.app/Contents/MacOS/FlClashCore';
      final transport = _MockTransport();
      final completer = Completer<void>();

      when(() => transport.address).thenReturn('/tmp/test_mclash_ok.sock');
      when(() => transport.connectionCompleter).thenReturn(completer);
      when(() => transport.disconnected()).thenReturn(null);

      final workingHelper = _MockProcess();
      final helperExit = Completer<int>();
      when(() => workingHelper.stdout).thenAnswer(
        (_) => const Stream<List<int>>.empty(),
      );
      when(() => workingHelper.stderr).thenAnswer(
        (_) => const Stream<List<int>>.empty(),
      );
      when(() => workingHelper.exitCode).thenAnswer((_) => helperExit.future);
      when(() => workingHelper.kill(any())).thenAnswer((_) {
        if (!helperExit.isCompleted) helperExit.complete(0);
        return true;
      });

      final service = CoreService.test(
        transport,
        null,
        resolveBundledPath: () => bundledPath,
        resolveExecutable: ({bool preferPrivileged = true}) async =>
            MacosCoreHelper.installedPath,
        processStarter: (executable, args) async {
          scheduleMicrotask(completer.complete);
          return workingHelper;
        },
      );

      await service.start();
      expect(service.activeCoreExecutablePath, MacosCoreHelper.installedPath);
      expect(service.isPrivilegedHelperActive, isTrue);
      expect(service.needsPrivilegedRestartForTun, isFalse);
      expect(service.lastPrivilegedStartError, isNull);
      await service.shutdown(false);
    },
  );

  test(
    'post-connect handshake race: when socket connects before authorizePeer exits 78, verifyPrivilegedHandshake still triggers fallback',
    () async {
      if (!Platform.isMacOS) return;
      const bundledPath = '/Applications/Mclash.app/Contents/MacOS/FlClashCore';
      final transport = _MockTransport();
      var currentCompleter = Completer<void>();

      when(() => transport.address).thenReturn('/tmp/test_mclash_race.sock');
      when(() => transport.connectionCompleter).thenAnswer((_) => currentCompleter);
      when(() => transport.send(any())).thenAnswer((_) async {});
      when(() => transport.disconnected()).thenAnswer((_) {
        currentCompleter = Completer<void>();
      });
      when(() => transport.resetListener()).thenAnswer((_) async {
        currentCompleter = Completer<void>();
      });

      final delayedRejectHelper = _MockProcess();
      final helperExit = Completer<int>();
      when(() => delayedRejectHelper.stdout).thenAnswer(
        (_) => const Stream<List<int>>.empty(),
      );
      when(() => delayedRejectHelper.stderr).thenAnswer(
        (_) => Stream<List<int>>.value(
          utf8.encode('[CORE-ERR] [PRIV-AUTH] delayed codesign failure\n'),
        ),
      );
      when(() => delayedRejectHelper.exitCode).thenAnswer((_) => helperExit.future);
      when(() => delayedRejectHelper.kill(any())).thenReturn(false);

      final workingBundled = _MockProcess();
      final bundledExit = Completer<int>();
      when(() => workingBundled.stdout).thenAnswer(
        (_) => const Stream<List<int>>.empty(),
      );
      when(() => workingBundled.stderr).thenAnswer(
        (_) => const Stream<List<int>>.empty(),
      );
      when(() => workingBundled.exitCode).thenAnswer((_) => bundledExit.future);
      when(() => workingBundled.kill(any())).thenAnswer((_) {
        if (!bundledExit.isCompleted) bundledExit.complete(0);
        return true;
      });

      final spawned = <String>[];
      final service = CoreService.test(
        transport,
        null,
        verifyPrivilegedHandshake: true,
        resolveBundledPath: () => bundledPath,
        resolveExecutable: ({bool preferPrivileged = true}) async {
          return preferPrivileged ? MacosCoreHelper.installedPath : bundledPath;
        },
        processStarter: (executable, args) async {
          spawned.add(executable);
          if (executable == MacosCoreHelper.installedPath) {
            // Simulate Go's dial() completing TYPE_CONNECTED immediately at 1ms,
            // followed by authorizePeer() exiting 78 30ms later without answering getIsInit!
            scheduleMicrotask(() {
              if (!currentCompleter.isCompleted) currentCompleter.complete();
            });
            Future<void>.delayed(const Duration(milliseconds: 30), () {
              if (!helperExit.isCompleted) helperExit.complete(78);
            });
            return delayedRejectHelper;
          }
          scheduleMicrotask(() {
            if (!currentCompleter.isCompleted) currentCompleter.complete();
          });
          return workingBundled;
        },
      );

      await service.start();
      expect(spawned, equals([MacosCoreHelper.installedPath, bundledPath]));
      expect(service.isPrivilegedHelperActive, isFalse);
      expect(service.lastPrivilegedStartError, contains('privileged handshake: 78'));
      await service.shutdown(false);
    },
  );
}

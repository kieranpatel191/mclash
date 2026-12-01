import 'dart:async';
import 'dart:io';

import 'package:fl_clash/core/service.dart';
import 'package:fl_clash/core/transport.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _Process extends Mock implements Process {}

class _Transport extends Mock implements IPCCoreTransport {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => registerFallbackValue(ProcessSignal.sigterm));

  test(
    'concurrent shutdowns await the same process, not an IPC callback',
    () async {
      final process = _Process();
      final transport = _Transport();
      final exited = Completer<int>();
      when(() => process.kill(any())).thenReturn(true);
      when(() => process.exitCode).thenAnswer((_) => exited.future);
      final service = CoreService.test(transport, process);
      final first = service.shutdown(true);
      final second = service.shutdown(true);
      expect(identical(first, second), isTrue);
      verify(() => process.kill(ProcessSignal.sigterm)).called(1);
      exited.complete(0);
      expect(await first, isTrue);
      expect(await second, isTrue);
      expect(await service.shutdown(true), isTrue);
    },
  );

  test(
    'an already exited core cannot leave shutdown waiting forever',
    () async {
      final process = _Process();
      when(() => process.kill(any())).thenReturn(false);
      when(() => process.exitCode).thenAnswer((_) async => 0);
      final service = CoreService.test(_Transport(), process);
      expect(await service.shutdown(true), isTrue);
    },
  );

  testWidgets(
    'shutdown escalates only after the bounded graceful exit period',
    (tester) async {
      final process = _Process();
      final exited = Completer<int>();
      when(() => process.exitCode).thenAnswer((_) => exited.future);
      when(() => process.kill(any())).thenAnswer((invocation) {
        if (invocation.positionalArguments.single == ProcessSignal.sigkill) {
          exited.complete(137);
        }
        return true;
      });
      final service = CoreService.test(_Transport(), process);
      final stopping = service.shutdown(true);
      await tester.pump(const Duration(seconds: 3));
      expect(await stopping, isTrue);
      verify(() => process.kill(ProcessSignal.sigkill)).called(1);
    },
  );
}

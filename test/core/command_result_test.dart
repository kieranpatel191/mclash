import 'dart:async';

import 'package:fl_clash/core/interface.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter_test/flutter_test.dart';

class _NoReplyCore extends CoreHandlerInterface {
  @override
  final completer = Completer<void>()..complete();

  @override
  Future<T?> invoke<T>({
    required ActionMethod method,
    dynamic data,
    Duration? timeout,
  }) async => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'missing IPC replies cannot acknowledge mode, selection or setup commands',
    () async {
      final core = _NoReplyCore();
      const update = UpdateParams(
        tun: Tun(),
        mixedPort: 7890,
        allowLan: false,
        findProcessMode: FindProcessMode.off,
        mode: Mode.global,
        logLevel: LogLevel.info,
        ipv6: false,
        tcpConcurrent: false,
        externalController: ExternalControllerStatus.close,
        unifiedDelay: false,
      );
      expect(await core.updateConfig(update), isNotEmpty);
      expect(
        await core.changeProxy(
          const ChangeProxyParams(groupName: 'GLOBAL', proxyName: 'Main'),
        ),
        isNotEmpty,
      );
      expect(
        await core.setupConfig(
          const SetupParams(
            selectedMap: {'GLOBAL': 'Main'},
            testUrl: 'http://example.invalid',
          ),
        ),
        isNotEmpty,
      );
    },
  );
}

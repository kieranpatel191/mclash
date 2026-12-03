import 'dart:async';
import 'dart:io';

import 'package:fl_clash/common/system.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('concurrent authorization requests share one system prompt', () async {
    final pending = Completer<AuthorizeCode>();
    var calls = 0;
    final system = System.test(() {
      calls++;
      return pending.future;
    });
    final first = system.authorizeCore();
    final second = system.authorizeCore();
    expect(identical(first, second), isTrue);
    expect(calls, 1);
    pending.complete(AuthorizeCode.success);
    expect(await first, AuthorizeCode.success);
    expect(await second, AuthorizeCode.success);
    expect(await system.authorizeCore(), AuthorizeCode.success);
    expect(calls, 2);
  });

  test('failed authorization does not prevent a later retry', () async {
    var calls = 0;
    final system = System.test(() async {
      if (calls++ == 0) throw StateError('authorization failed');
      return AuthorizeCode.none;
    });
    await expectLater(system.authorizeCore(), throwsStateError);
    expect(await system.authorizeCore(), AuthorizeCode.none);
    expect(calls, 2);
  });

  group('macOS homeDir ACL & network service parsing', () {
    test('aclArguments builds recursive inherited user ACL rule', () {
      expect(
        System.aclArguments('/tmp/mclash-home', 'sky'),
        equals([
          '-R',
          '+a',
          'user:sky allow list,search,add_file,add_subdirectory,delete,delete_child,writeattr,file_inherit,directory_inherit',
          '/tmp/mclash-home',
        ]),
      );
    });

    test('grantHomeDirAccess invokes /bin/chmod on macOS and creates dir', () async {
      if (!Platform.isMacOS) return;
      final tempRoot = await Directory.systemTemp.createTemp('mclash-acl-test-');
      addTearDown(() => tempRoot.delete(recursive: true));
      final targetPath = '${tempRoot.path}/nested-home';

      String? capturedExe;
      List<String>? capturedArgs;
      final testSystem = System.test(
        () async => AuthorizeCode.none,
        runner: (exe, args) async {
          capturedExe = exe;
          capturedArgs = args;
          return ProcessResult(0, 0, '', '');
        },
      );

      await testSystem.grantHomeDirAccess(targetPath);
      expect(await Directory(targetPath).exists(), isTrue);
      expect(capturedExe, '/bin/chmod');
      expect(capturedArgs, isNotNull);
      expect(capturedArgs!.first, '-R');
      expect(capturedArgs![1], '+a');
      expect(capturedArgs!.last, targetPath);
    });

    test('grantHomeDirAccess applies idempotent APFS ACL on temp directory', () async {
      if (!Platform.isMacOS) return;
      final tempDir = await Directory.systemTemp.createTemp('mclash-real-acl-');
      addTearDown(() => tempDir.delete(recursive: true));
      final realSystem = System.test(() async => AuthorizeCode.none);

      await realSystem.grantHomeDirAccess(tempDir.path);
      await realSystem.grantHomeDirAccess(tempDir.path);

      final ls = await Process.run('/bin/ls', ['-lde', tempDir.path]);
      expect(ls.exitCode, 0);
      final aceLines = ls.stdout
          .toString()
          .split('\n')
          .where((line) => RegExp(r'^\s*\d+:\s+user:').hasMatch(line))
          .toList();
      expect(aceLines.length, 1);
      expect(aceLines.single, contains('file_inherit,directory_inherit'));
    });

    test(
      'parseServiceNameFromOrder preserves multi-word names and avoids en1/en10 prefix collision',
      () {
        const sample = '''
An asterisk (*) denotes that a network service is disabled.
(*) Thunderbolt Bridge
(Hardware Port: Thunderbolt Bridge, Device: bridge0)

(1) USB 10/100/1000 LAN
(Hardware Port: USB 10/100/1000 LAN, Device: en10)

(2) Wi-Fi
(Hardware Port: Wi-Fi, Device: en1)
''';
        expect(
          MacOS.parseServiceNameFromOrder(sample, 'en10'),
          'USB 10/100/1000 LAN',
        );
        expect(MacOS.parseServiceNameFromOrder(sample, 'en1'), 'Wi-Fi');
        expect(MacOS.parseServiceNameFromOrder(sample, 'bridge0'), isNull);
        expect(MacOS.parseServiceNameFromOrder(sample, 'utun4'), isNull);
      },
    );

    test('MacOS.updateDns(true) is a no-op when originDns was never captured', () async {
      final mac = MacOS()..originDns = null;
      await mac.updateDns(true);
      expect(mac.originDns, isNull);
    });
  });
}

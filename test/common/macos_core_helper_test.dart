import 'dart:convert';
import 'dart:io';

import 'package:fl_clash/common/macos_core_helper.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory root;
  late File bundled;
  late File helper;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('mclash-helper-test-');
    bundled = File(p.join(root.path, "Mclash ' source"));
    helper = File(p.join(root.path, 'protected', 'core'));
    await helper.parent.create();
    await bundled.writeAsString('signed core fixture');
    await helper.writeAsString('signed core fixture');
  });
  tearDown(() async => root.delete(recursive: true));

  MacosCoreHelper checker({
    String directoryStat = '0:41755',
    String helperStat = '0:104755',
    String directoryAcl = '',
    String helperAcl = '',
  }) => MacosCoreHelper(
    bundledPath: bundled.path,
    helperPath: helper.path,
    runner: (executable, args) async {
      if (executable == '/bin/ls') {
        final acl = args.last == helper.path ? helperAcl : directoryAcl;
        return ProcessResult(0, 0, 'permissions owner path\n$acl', '');
      }
      if (executable == '/usr/bin/stat') {
        return ProcessResult(
          0,
          0,
          args.last == helper.path ? helperStat : directoryStat,
          '',
        );
      }
      return Process.run(executable, args);
    },
  );

  test(
    'accepts exact core with protected directory and root setuid metadata',
    () async {
      expect(await checker().isReady(), isTrue);
    },
  );

  test('rejects helper from another build', () async {
    await helper.writeAsString('previous core');
    expect(await checker().isReady(), isFalse);
  });

  test(
    'accepts re-signed helper with newer timestamp when strict codesign and CDHash match, and rejects mismatched CDHash',
    () async {
      await bundled.writeAsString('signed core v1 (timestamp B)');
      await helper.writeAsString('signed core v1 (timestamp A)');

      MacosCoreHelper cdHashChecker({
        required String bundledCdHash,
        required String helperCdHash,
        int verifyExitCode = 0,
      }) => MacosCoreHelper(
        bundledPath: bundled.path,
        helperPath: helper.path,
        runner: (executable, args) async {
          if (executable == '/bin/ls') {
            return ProcessResult(0, 0, 'permissions owner path\n', '');
          }
          if (executable == '/usr/bin/stat') {
            return ProcessResult(
              0,
              0,
              args.last == helper.path ? '0:104755' : '0:41755',
              '',
            );
          }
          if (executable == '/usr/bin/cmp') {
            return ProcessResult(0, 1, '', '');
          }
          if (executable == '/usr/bin/codesign') {
            if (args.contains('--verify')) {
              return ProcessResult(0, verifyExitCode, '', '');
            }
            if (args.contains('-dvvv')) {
              final cdHash = args.last == helper.path
                  ? helperCdHash
                  : bundledCdHash;
              return ProcessResult(
                0,
                0,
                '',
                'Identifier=com.follow.mclash.core\nCDHash=$cdHash\nTeamIdentifier=42M7GZT4B7\n',
              );
            }
          }
          return Process.run(executable, args);
        },
      );

      expect(
        await cdHashChecker(
          bundledCdHash: '5c37cabcda68a94ab0f6e961d89aac94dfb16646',
          helperCdHash: '5c37cabcda68a94ab0f6e961d89aac94dfb16646',
        ).isReady(),
        isTrue,
      );
      expect(
        await cdHashChecker(
          bundledCdHash: '5c37cabcda68a94ab0f6e961d89aac94dfb16646',
          helperCdHash: '9999cabcda68a94ab0f6e961d89aac94dfb16646',
        ).isReady(),
        isFalse,
      );
      expect(
        await cdHashChecker(
          bundledCdHash: '5c37cabcda68a94ab0f6e961d89aac94dfb16646',
          helperCdHash: '5c37cabcda68a94ab0f6e961d89aac94dfb16646',
          verifyExitCode: 3,
        ).isReady(),
        isFalse,
      );
    },
  );

  test('rejects ACL permissions not represented by POSIX mode', () async {
    const acl = ' 0: user:someone allow add_file,delete_child\n';
    expect(await checker(directoryAcl: acl).isReady(), isFalse);
    expect(await checker(helperAcl: acl).isReady(), isFalse);
  });

  test('tolerates benign system/MDM deny-delete ACL on directory while rejecting any ACL on helper', () async {
    const benignDirAcl = ' 0: group:everyone deny delete\n';
    expect(await checker(directoryAcl: benignDirAcl).isReady(), isTrue);
    expect(await checker(helperAcl: benignDirAcl).isReady(), isFalse);
  });

  test(
    'rejects unprivileged, writable, non-setuid or nonexecutable copies',
    () async {
      for (final stat in ['502:104755', '0:104775', '0:100755', '0:104655']) {
        expect(
          await checker(helperStat: stat).isReady(),
          isFalse,
          reason: stat,
        );
      }
      for (final stat in ['502:40755', '0:40775', 'invalid']) {
        expect(
          await checker(directoryStat: stat).isReady(),
          isFalse,
          reason: stat,
        );
      }
    },
  );

  test('rejects symbolic-link helper even if its target matches', () async {
    await helper.delete();
    await Link(helper.path).create(bundled.path);
    expect(await checker().isReady(), isFalse);
  });

  test('rejects symbolic-link helper directory', () async {
    final original = helper.parent.path;
    final moved = '$original-original';
    await helper.parent.rename(moved);
    await Link(original).create(moved);
    expect(await checker().isReady(), isFalse);
  });

  test(
    'missing helper safely falls back to the bundled nonprivileged core',
    () async {
      await helper.delete();
      expect(await checker().isReady(), isFalse);
    },
  );

  test(
    'installer refuses a user-owned directory before writing any payload',
    () async {
      final uid = await Process.run('/usr/bin/id', ['-u']);
      if (uid.stdout.toString().trim() == '0') return;
      await helper.delete();
      final installer = MacosCoreHelper(
        bundledPath: bundled.path,
        helperPath: helper.path,
      );
      final result = await Process.run('/bin/sh', [
        '-c',
        installer.installCommand,
      ]);
      expect(result.exitCode, isNot(0));
      expect(await helper.exists(), isFalse);
      expect(await helper.parent.list().toList(), isEmpty);
      expect(await bundled.readAsString(), 'signed core fixture');
    },
  );

  test(
    'installer script and AppleScript literal handle spaces and quotes',
    () async {
      final installer = MacosCoreHelper(
        bundledPath: bundled.path,
        helperPath: helper.path,
      );
      final shell = await Process.run('/bin/sh', [
        '-n',
        '-c',
        installer.installCommand,
      ]);
      expect(shell.exitCode, 0, reason: shell.stderr.toString());
      if (!Platform.isMacOS) return;
      final script =
          'do shell script ${jsonEncode(installer.installCommand)} with administrator privileges';
      final compilation = await Process.run('/usr/bin/osacompile', [
        '-o',
        p.join(root.path, 'installer.scpt'),
        '-e',
        script,
      ]);
      expect(compilation.exitCode, 0, reason: compilation.stderr.toString());
    },
  );
}

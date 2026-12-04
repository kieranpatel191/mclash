import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';

import '../../tools/mclash_agent_config.dart';

void main() {
  group('mclash_agent_config CLI', () {
    test('schema includes Mclash bundle ID and lane configuration', () {
      final out = StringBuffer();
      final code = runAgentConfigCli(['schema'], out: out);
      expect(code, 0);
      final schema = json.decode(out.toString()) as Map<String, dynamic>;
      expect(schema['bundleId'], 'com.follow.mclash');
      expect(
        schema['commonPaths'],
        contains('beginnerHomeProps.profiles.<profileId>.lanes'),
      );
      expect(schema['laneScenes'], ['ai', 'streaming', 'direct']);
    });

    test('never resolves upstream com.follow.clash preferences by default', () {
      final fakeHome = Directory.systemTemp.createTempSync('mclash-agent-home');
      addTearDown(() => fakeHome.deleteSync(recursive: true));

      final upstream = File(
        '${fakeHome.path}/Library/Application Support/com.follow.clash/shared_preferences.json',
      )..createSync(recursive: true);
      upstream.writeAsStringSync('{"flutter.config":"{}"}');

      expect(
        () => resolveAgentConfigFile(homeOverride: fakeHome.path),
        throwsA(isA<FileSystemException>()),
      );

      final mclashJson = File(
        '${fakeHome.path}/Library/Application Support/com.follow.mclash/shared_preferences.json',
      )..createSync(recursive: true);
      mclashJson.writeAsStringSync('{"flutter.config":"{\\"currentProfileId\\":5}"}');

      final resolved = resolveAgentConfigFile(homeOverride: fakeHome.path);
      expect(resolved.path, mclashJson.absolute.path);
    });

    test(
      'reads and writes macOS binary plist while guarding running process',
      () {
        if (!Platform.isMacOS) return;
        final tempDir = Directory.systemTemp.createTempSync('mclash-plist');
        addTearDown(() => tempDir.deleteSync(recursive: true));

        final prefsDir = Directory('${tempDir.path}/Library/Preferences')
          ..createSync(recursive: true);
        final plistFile = File('${prefsDir.path}/com.follow.mclash.plist');
        final seedJson = File('${tempDir.path}/seed.json')
          ..writeAsStringSync(
            json.encode({
              'flutter.version': 1,
              'flutter.config': json.encode({
                'currentProfileId': 1,
                'networkProps': {'systemProxy': true},
              }),
            }),
          );
        final convert = Process.runSync('/usr/bin/plutil', [
          '-convert',
          'binary1',
          '-o',
          plistFile.path,
          seedJson.path,
        ]);
        expect(convert.exitCode, 0);

        // Refuses --write when Mclash is running.
        final errRunning = StringBuffer();
        final blockedCode = runAgentConfigCli(
          [
            'set',
            '--path',
            'currentProfileId',
            '--value',
            '2',
            '--write',
          ],
          err: errRunning,
          homeOverride: tempDir.path,
          isAppRunning: () => true,
        );
        expect(blockedCode, 64);
        expect(errRunning.toString(), contains('currently running'));

        // Writes binary plist and creates .bak when offline.
        final outWrite = StringBuffer();
        final errWrite = StringBuffer();
        final writeCode = runAgentConfigCli(
          [
            'set',
            '--path',
            'currentProfileId',
            '--value',
            '9',
            '--write',
          ],
          out: outWrite,
          err: errWrite,
          homeOverride: tempDir.path,
          isAppRunning: () => false,
        );
        expect(writeCode, 0);
        expect(
          prefsDir
              .listSync()
              .any((entity) => entity.path.endsWith('.plist') == false && entity.path.contains('.plist.')),
          isTrue,
        );

        final outExport = StringBuffer();
        final exportCode = runAgentConfigCli(
          ['export', '--path', 'currentProfileId'],
          out: outExport,
          homeOverride: tempDir.path,
        );
        expect(exportCode, 0);
        expect(json.decode(outExport.toString()), 9);
      },
    );

    test('validates dedicatedPort range, preferredMode, and restricted AI exit countries', () {
      final tempDir = Directory.systemTemp.createTempSync('mclash-agent-val');
      addTearDown(() => tempDir.deleteSync(recursive: true));
      final cfgFile = File('${tempDir.path}/shared_preferences.json')
        ..writeAsStringSync('{"flutter.config":"{}"}');

      final errPort = StringBuffer();
      expect(
        runAgentConfigCli(
          [
            'set',
            '--file',
            cfgFile.path,
            '--path',
            'beginnerHomeProps.aiShield.dedicatedPort',
            '--value',
            '80',
          ],
          err: errPort,
        ),
        64,
      );
      expect(errPort.toString(), contains('dedicatedPort'));

      final errRegion = StringBuffer();
      expect(
        runAgentConfigCli(
          [
            'patch',
            '--file',
            cfgFile.path,
            '--json',
            json.encode({
              'beginnerHomeProps': {
                'profiles': {
                  '1': {
                    'lanes': [
                      {
                        'scene': 'ai',
                        'enable': true,
                        'target': {
                          'groupName': 'PROXY',
                          'proxyName': 'HK-Node',
                          'countryCode': 'HK',
                        },
                      },
                    ],
                  },
                },
              },
            }),
          ],
          err: errRegion,
        ),
        64,
      );
      expect(errRegion.toString(), contains('Unsupported AI exit region "HK"'));

      final outOk = StringBuffer();
      expect(
        runAgentConfigCli(
          [
            'set',
            '--file',
            cfgFile.path,
            '--path',
            'beginnerHomeProps.aiShield.dedicatedPort',
            '--value',
            '27890',
          ],
          out: outOk,
          err: StringBuffer(),
        ),
        0,
      );
    });
  });
}

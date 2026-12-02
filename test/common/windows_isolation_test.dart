import 'dart:io';
import 'dart:typed_data';

import 'package:fl_clash/common/constant.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Mclash Windows x64 Architectural Isolation Contract', () {
    test('isolates Windows service name, loopback port, and named pipe from upstream FlClash', () {
      expect(appName, 'Mclash');
      expect(appHelperService, 'MclashHelperService');
      expect(appHelperService, isNot('FlClashHelperService'));
      expect(helperPort, 47895);
      expect(helperPort, isNot(47890));
      expect(windowsPipeName, startsWith(r'\\.\pipe\MclashCore_'));
      expect(windowsPipeName, isNot(contains('FlClashCore_')));
    });

    test('synchronizes Rust helper service constants with Dart client constants', () {
      final winRs = File('services/helper/src/service/windows.rs').readAsStringSync();
      final hubRs = File('services/helper/src/service/hub.rs').readAsStringSync();

      expect(winRs, contains('const SERVICE_NAME: &str = "$appHelperService";'));
      expect(hubRs, contains('const LISTEN_PORT: u16 = $helperPort;'));
      expect(hubRs, contains(r'const EXPECTED_PIPE_PREFIX: &str = r"\\.\pipe\MclashCore_";'));
      expect(hubRs, contains('FILE_SHARE_READ_ONLY'));
      expect(hubRs, contains('CREATE_NO_WINDOW'));
    });

    test('isolates Windows executable, AppData directory, and Inno Setup AppId GUID', () {
      final cmake = File('windows/CMakeLists.txt').readAsStringSync();
      expect(cmake, contains('project(Mclash LANGUAGES CXX)'));
      expect(cmake, contains('set(BINARY_NAME "Mclash")'));

      final runnerRc = File('windows/runner/Runner.rc').readAsStringSync();
      // CompanyName + ProductName drives path_provider %APPDATA%\com.follow\mclash
      expect(runnerRc, contains('VALUE "CompanyName", "com.follow"'));
      expect(runnerRc, contains('VALUE "ProductName", "mclash"'));
      expect(runnerRc, contains('VALUE "OriginalFilename", "Mclash.exe"'));
      expect(runnerRc, isNot(contains('VALUE "ProductName", "clash"')));

      final makeConfig = File('windows/packaging/exe/make_config.yaml').readAsStringSync();
      // Must never reuse upstream FlClash's Inno Setup AppId
      expect(makeConfig, isNot(contains('728B3532-C74B-4870-9068-BE70FE12A3E6')));
      expect(makeConfig, contains('app_id: 8E6A4C92-3F1D-5B7E-9A24-6C8D1E0F4B3A'));
      expect(makeConfig, contains('executable_name: Mclash.exe'));
      expect(makeConfig, contains('publisher_name: morewater.top'));

      final innoIss = File('windows/packaging/exe/inno_setup.iss').readAsStringSync();
      expect(innoIss, contains('MclashHelperService'));
      expect(innoIss, contains('Mclash.exe'));
      expect(innoIss, contains('InitializeUninstall'));
      expect(innoIss, contains('CurStepChanged'));
      expect(innoIss, contains('CurUninstallStepChanged'));
    });

    test('embeds multi-resolution PNG frames in Windows app and tray ICO assets', () {
      final icoPaths = <String>[
        'windows/runner/resources/app_icon.ico',
        'assets/images/icon.ico',
        'assets/images/icon/status_1.ico',
        'assets/images/icon/status_2.ico',
        'assets/images/icon/status_3.ico',
      ];
      for (final path in icoPaths) {
        final bytes = File(path).readAsBytesSync();
        expect(bytes.length, greaterThan(10000), reason: '$path looks truncated');
        final bd = ByteData.sublistView(bytes);
        expect(bd.getUint16(0, Endian.little), 0, reason: '$path reserved != 0');
        expect(bd.getUint16(2, Endian.little), 1, reason: '$path type != 1 (ICO)');
        final frameCount = bd.getUint16(4, Endian.little);
        expect(frameCount, greaterThanOrEqualTo(6), reason: '$path must be multi-resolution');
      }
      // Tray states 1 (idle), 2 (daily), 3 (deep TUN) must be visually distinct
      final s1 = File('assets/images/icon/status_1.ico').readAsBytesSync();
      final s2 = File('assets/images/icon/status_2.ico').readAsBytesSync();
      final s3 = File('assets/images/icon/status_3.ico').readAsBytesSync();
      expect(s1, isNot(equals(s2)));
      expect(s2, isNot(equals(s3)));
      expect(s1, isNot(equals(s3)));
    });
  });
}

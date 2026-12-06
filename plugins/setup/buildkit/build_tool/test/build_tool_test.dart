import 'dart:convert';

import 'package:build_tool/src/build_tool.dart';
import 'package:test/test.dart';

void main() {
  group('GitHub Issue #2 — Scoped Windows Debug Helper Termination', () {
    test(
      'selectWorkspaceHelperPidsToKill ignores Program Files, redacted SYSTEM processes, and sibling repos while targeting workspace debug helper',
      () {
        const workspace = r'C:\Users\Dev\Desktop\FlClash';
        final cimJson = jsonEncode(<Map<String, Object?>>[
          {
            'ProcessId': 165992,
            'ExecutablePath': r'C:\Program Files\Mclash\MclashHelperService.exe',
          },
          {
            'ProcessId': 165993,
            'ExecutablePath': null,
          },
          {
            'ProcessId': 165994,
            'ExecutablePath':
                r'C:\Users\Dev\Desktop\FlClash-other\build\MclashHelperService.exe',
          },
          {
            'ProcessId': 204800,
            'ExecutablePath':
                r'C:\Users\Dev\Desktop\FlClash\services\helper\target\debug\MclashHelperService.exe',
          },
        ]);

        expect(
          selectWorkspaceHelperPidsToKill(cimJson, workspace),
          equals(const <int>[204800]),
        );

        final singleInstalledJson = jsonEncode(<String, Object?>{
          'ProcessId': 165992,
          'ExecutablePath': r'C:\Program Files\Mclash\MclashHelperService.exe',
        });
        expect(
          selectWorkspaceHelperPidsToKill(singleInstalledJson, workspace),
          isEmpty,
        );
      },
    );
  });
}

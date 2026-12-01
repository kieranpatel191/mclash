import 'dart:io';

import 'package:fl_clash/common/macos_core_helper.dart';

Future<void> main(List<String> args) async {
  if (args.length != 1) {
    throw ArgumentError('Expected the signed embedded core path');
  }
  final result = await Process.run('/usr/bin/codesign', [
    '--verify',
    '--strict',
    '-R',
    MacosCoreHelper.signatureRequirement,
    args.single,
  ]);
  if (result.exitCode != 0) {
    stderr.write(result.stderr);
    exitCode = result.exitCode;
    return;
  }
  stdout.writeln('Privileged helper signature policy verified');
}

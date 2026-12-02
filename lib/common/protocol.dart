import 'dart:io';

import 'package:win32_registry/win32_registry.dart';

class Protocol {
  static Protocol? _instance;

  Protocol._internal();

  factory Protocol() {
    _instance ??= Protocol._internal();
    return _instance!;
  }

  void register(String scheme) {
    final String protocolRegKey = 'Software\\Classes\\$scheme';
    const RegistryValue protocolRegValue = RegistryValue.string(
      'URL Protocol',
      '',
    );
    const String protocolCmdRegKey = 'shell\\open\\command';
    final RegistryValue protocolCmdRegValue = RegistryValue.string(
      '',
      '"${Platform.resolvedExecutable}" "%1"',
    );
    final regKey = Registry.currentUser.createKey(protocolRegKey);
    regKey.createValue(protocolRegValue);
    regKey.createKey(protocolCmdRegKey).createValue(protocolCmdRegValue);
  }

  void registerIfUnclaimed(String scheme) {
    try {
      final cmdPath = 'Software\\Classes\\$scheme\\shell\\open\\command';
      final existingKey = Registry.openPath(
        RegistryHive.currentUser,
        path: cmdPath,
      );
      final existingCmd = existingKey.getStringValue('') ?? '';
      existingKey.close();
      if (existingCmd.isNotEmpty &&
          !existingCmd.toLowerCase().contains('mclash.exe')) {
        return;
      }
    } catch (_) {
      // Key does not exist yet — safe to claim.
    }
    register(scheme);
  }
}

final protocol = Protocol();

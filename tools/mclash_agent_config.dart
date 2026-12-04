import 'dart:convert';
import 'dart:io';

const _configKeys = ['flutter.config', 'config'];
const mclashBundleId = 'com.follow.mclash';
const _restrictedAiCountryCodes = {
  'CN',
  'HK',
  'MO',
  'RU',
  'BY',
  'IR',
  'KP',
  'SY',
  'CU',
};
const _supportedAiCustomProtocols = {
  'socks5',
  'http',
  'ssr',
  'hysteria',
  'wireguard',
  'ssh',
  'anytls',
  'vless',
  'vmess',
  'hysteria2',
  'trojan',
  'ss',
  'tuic',
};

void main(List<String> args) {
  exitCode = runAgentConfigCli(args);
}

int runAgentConfigCli(
  List<String> args, {
  StringSink? out,
  StringSink? err,
  String? homeOverride,
  bool Function()? isAppRunning,
}) {
  final stdoutSink = out ?? stdout;
  final stderrSink = err ?? stderr;
  try {
    final cli = _CliArgs(args);
    if (cli.command == 'help' || cli.has('help')) {
      _printHelp(stdoutSink);
      return 0;
    }
    if (cli.command == 'schema') {
      _writeJson(stdoutSink, buildAgentConfigSchema());
      return 0;
    }

    final file = resolveAgentConfigFile(
      explicitPath: cli.option('file'),
      homeOverride: homeOverride ?? cli.option('home'),
    );
    final document = _ConfigDocument.read(file);
    final config = document.config;

    switch (cli.command) {
      case 'export':
        final path = cli.option('path');
        final value = path == null ? config : _readPath(config, path);
        _writeJson(stdoutSink, value);
      case 'set':
        final path = cli.requiredOption('path');
        final value = _parseValue(cli.requiredOption('value'));
        _writePath(config, path, value);
        _finishWrite(
          document,
          cli,
          stdoutSink: stdoutSink,
          stderrSink: stderrSink,
          isAppRunning: isAppRunning,
        );
      case 'patch':
        final patch = _parseValue(cli.requiredOption('json'));
        if (patch is! Map<String, dynamic>) {
          throw const FormatException('--json must be a JSON object');
        }
        _deepMerge(config, patch);
        _finishWrite(
          document,
          cli,
          stdoutSink: stdoutSink,
          stderrSink: stderrSink,
          isAppRunning: isAppRunning,
        );
      default:
        throw FormatException('Unknown command: ${cli.command}');
    }
    return 0;
  } catch (error) {
    stderrSink.writeln('mclash_agent_config: $error');
    stderrSink.writeln('Run: dart run tools/mclash_agent_config.dart help');
    return 64;
  }
}

void _finishWrite(
  _ConfigDocument document,
  _CliArgs cli, {
  required StringSink stdoutSink,
  required StringSink stderrSink,
  bool Function()? isAppRunning,
}) {
  validateAgentConfigMap(document.config);
  if (!cli.has('write')) {
    stderrSink.writeln('dry-run: add --write to save changes');
    _writeJson(stdoutSink, document.config);
    return;
  }
  final checkRunning = isAppRunning ?? _defaultIsMclashRunning;
  if (!cli.has('allow-running') && checkRunning()) {
    throw StateError(
      'Mclash is currently running; quit Mclash before --write so in-memory preferences do not overwrite changes.',
    );
  }
  if (!cli.has('no-backup')) {
    document.backup();
  }
  document.write();
  stderrSink.writeln('saved: ${document.file.path}');
}

void validateAgentConfigMap(Map<String, dynamic> config) {
  final bh = config['beginnerHomeProps'];
  if (bh is! Map) return;
  final preferredMode = bh['preferredMode'];
  if (preferredMode != null &&
      preferredMode != 'daily' &&
      preferredMode != 'deep') {
    throw FormatException(
      'Invalid beginnerHomeProps.preferredMode "$preferredMode" (expected "daily" or "deep")',
    );
  }
  final aiShield = bh['aiShield'];
  if (aiShield is Map) {
    final port = aiShield['dedicatedPort'];
    if (port != null && (port is! int || port < 1024 || port > 65535)) {
      throw FormatException(
        'Invalid beginnerHomeProps.aiShield.dedicatedPort "$port" (expected int in 1024..65535)',
      );
    }
    final customProxies = aiShield['customProxies'];
    if (customProxies is List) {
      for (var i = 0; i < customProxies.length; i++) {
        final item = customProxies[i];
        if (item is! Map) continue;
        final cc = (item['countryCode'] as String?)?.trim().toUpperCase();
        if (cc != null &&
            cc.isNotEmpty &&
            _restrictedAiCountryCodes.contains(cc)) {
          throw FormatException(
            'Unsupported AI exit region "$cc" at beginnerHomeProps.aiShield.customProxies[$i].countryCode',
          );
        }
        final proto = (item['protocol'] as String?)?.trim().toLowerCase();
        if (proto != null &&
            proto.isNotEmpty &&
            !_supportedAiCustomProtocols.contains(proto)) {
          throw FormatException(
            'Unsupported protocol "$proto" at beginnerHomeProps.aiShield.customProxies[$i].protocol',
          );
        }
      }
    }
  }
  final profiles = bh['profiles'];
  if (profiles is Map) {
    for (final entry in profiles.entries) {
      final preset = entry.value;
      if (preset is! Map) continue;
      final lanes = preset['lanes'];
      if (lanes is! List) continue;
      for (final lane in lanes) {
        if (lane is! Map || lane['scene'] != 'ai') continue;
        final target = lane['target'];
        if (target is! Map) continue;
        final cc = (target['countryCode'] as String?)?.trim().toUpperCase();
        if (cc != null &&
            cc.isNotEmpty &&
            _restrictedAiCountryCodes.contains(cc)) {
          throw FormatException(
            'Unsupported AI exit region "$cc" at beginnerHomeProps.profiles.${entry.key}.lanes(ai).target.countryCode',
          );
        }
      }
    }
  }
}

bool _defaultIsMclashRunning() {
  if (Platform.isWindows) {
    try {
      final res = Process.runSync('tasklist', [
        '/FI',
        'IMAGENAME eq Mclash.exe',
        '/NH',
      ]);
      if (res.exitCode == 0 &&
          (res.stdout?.toString().toLowerCase().contains('mclash.exe') ??
              false)) {
        return true;
      }
    } catch (_) {}
    return false;
  }
  if (Platform.isMacOS || Platform.isLinux) {
    for (final candidate in ['mclash', 'Mclash', 'FlClash']) {
      try {
        final res = Process.runSync('pgrep', ['-x', candidate]);
        if (res.exitCode == 0) return true;
      } catch (_) {}
    }
  }
  return false;
}

File resolveAgentConfigFile({String? explicitPath, String? homeOverride}) {
  if (explicitPath != null) return File(explicitPath).absolute;
  final home =
      homeOverride ??
      Platform.environment['HOME'] ??
      Platform.environment['USERPROFILE'];
  final appData = Platform.environment['APPDATA'];
  final localAppData = Platform.environment['LOCALAPPDATA'];
  final candidates = <String>[
    if (home != null && Platform.isMacOS)
      '$home/Library/Preferences/$mclashBundleId.plist',
    if (home != null && Platform.isMacOS)
      '$home/Library/Containers/$mclashBundleId/Data/Library/Preferences/$mclashBundleId.plist',
    if (home != null)
      '$home/Library/Application Support/$mclashBundleId/shared_preferences.json',
    if (home != null)
      '$home/.local/share/$mclashBundleId/shared_preferences.json',
    if (appData != null) '$appData\\com.follow\\mclash\\shared_preferences.json',
    if (appData != null) '$appData\\$mclashBundleId\\shared_preferences.json',
    if (localAppData != null)
      '$localAppData\\com.follow\\mclash\\shared_preferences.json',
  ].map(File.new);
  for (final file in candidates) {
    if (file.existsSync()) return file.absolute;
  }
  throw const FileSystemException(
    'Mclash config file not found under com.follow.mclash. Pass --file /path/to/config',
  );
}

Object? _parseValue(String raw) {
  try {
    return json.decode(raw);
  } catch (_) {
    return raw;
  }
}

Object? _readPath(Map<String, dynamic> root, String path) {
  Object? current = root;
  for (final segment in _splitPath(path)) {
    if (current is Map<String, dynamic>) {
      current = current[segment];
    } else if (current is List) {
      current = current[int.parse(segment)];
    } else {
      throw FormatException('Path not found: $path');
    }
  }
  return current;
}

void _writePath(Map<String, dynamic> root, String path, Object? value) {
  final segments = _splitPath(path);
  Object? current = root;
  for (var index = 0; index < segments.length - 1; index++) {
    final segment = segments[index];
    final nextSegment = segments[index + 1];
    if (current is Map<String, dynamic>) {
      current = current.putIfAbsent(
        segment,
        () => int.tryParse(nextSegment) == null ? <String, dynamic>{} : [],
      );
    } else if (current is List) {
      current = current[int.parse(segment)];
    } else {
      throw FormatException('Cannot write through scalar at: $segment');
    }
  }
  final last = segments.last;
  if (current is Map<String, dynamic>) {
    current[last] = value;
    return;
  }
  if (current is List) {
    current[int.parse(last)] = value;
    return;
  }
  throw FormatException('Cannot write path: $path');
}

List<String> _splitPath(String path) =>
    path.split('.').where((segment) => segment.isNotEmpty).toList();

void _deepMerge(Map<String, dynamic> target, Map<String, dynamic> patch) {
  for (final entry in patch.entries) {
    final current = target[entry.key];
    final value = entry.value;
    if (current is Map<String, dynamic> && value is Map<String, dynamic>) {
      _deepMerge(current, value);
    } else {
      target[entry.key] = value;
    }
  }
}

void _writeJson(StringSink sink, Object? value) {
  const encoder = JsonEncoder.withIndent('  ');
  sink.writeln(encoder.convert(value));
}

void _printHelp(StringSink sink) {
  sink.writeln('''
mclash_agent_config - agent-readable config interface

Usage:
  dart run tools/mclash_agent_config.dart schema
  dart run tools/mclash_agent_config.dart export [--file path] [--path a.b]
  dart run tools/mclash_agent_config.dart set [--file path] --path a.b --value JSON [--write]
  dart run tools/mclash_agent_config.dart patch [--file path] --json '{"a":{"b":1}}' [--write]

Notes:
  - Defaults to com.follow.mclash preferences (.plist on macOS, shared_preferences.json on Linux/Windows); never touches com.follow.clash.
  - Without --write, set/patch are dry-run and print the resulting config.
  - Refuses --write while Mclash is running unless --allow-running is set.
  - A timestamped .bak file is created before writes unless --no-backup is set.
''');
}

Map<String, Object?> buildAgentConfigSchema() => {
  'bundleId': mclashBundleId,
  'configKeys': _configKeys,
  'commonPaths': [
    'currentProfileId',
    'appSettingProps.openLogs',
    'appSettingProps.showTrayTitle',
    'networkProps.systemProxy',
    'patchClashConfig.tun.enable',
    'beginnerHomeProps.profiles.<profileId>.daily',
    'beginnerHomeProps.profiles.<profileId>.deep',
    'beginnerHomeProps.profiles.<profileId>.lanes',
    'beginnerHomeProps.profiles.<profileId>.daily.type',
    'beginnerHomeProps.profiles.<profileId>.daily.countryCode',
    'beginnerHomeProps.profiles.<profileId>.daily.profileId',
    'beginnerHomeProps.profiles.<profileId>.daily.failoverTargets',
    'beginnerHomeProps.preferredMode',
    'beginnerHomeProps.tunBypassIntranet',
    'beginnerHomeProps.modules',
    'beginnerHomeProps.onboardingDismissed',
    'beginnerHomeProps.recommendations',
    'beginnerHomeProps.aiShield.dedicatedIngressEnabled',
    'beginnerHomeProps.aiShield.dedicatedPort',
    'beginnerHomeProps.aiShield.strictFailClosed',
    'beginnerHomeProps.aiShield.emergencyKillSwitch',
    'beginnerHomeProps.aiShield.killSwitchReason',
    'beginnerHomeProps.aiShield.pinBrowserAuthDomains',
    'beginnerHomeProps.aiShield.blockAgentTelemetryDomains',
    'beginnerHomeProps.aiShield.autoVerifyPurityOnSwitch',
    'beginnerHomeProps.aiShield.allowAnonymousPurityCheck',
    'beginnerHomeProps.aiShield.allowSameCountryFailover',
    'beginnerHomeProps.aiShield.autoHandoverOnProfileSwitch',
    'beginnerHomeProps.aiShield.standaloneBootstrapProfileId',
    'beginnerHomeProps.aiShield.startedStandaloneByAiShield',
    'beginnerHomeProps.aiShield.customProxies',
  ],
  'recommendationItem': {
    'name': 'string',
    'url': 'string',
    'remark': 'string',
  },
  'beginnerProxyTargetTypes': ['manual', 'autoCountry', 'failover'],
  'beginnerProxyTarget': {
    'groupName': 'string',
    'proxyName': 'string',
    'type': 'manual | autoCountry | failover',
    'countryCode': 'nullable ISO-3166 alpha-2 country code, e.g. JP',
    'profileId': 'nullable int, used for cross-profile failover targets',
    'failoverTargets': 'BeginnerProxyTarget[]',
  },
  'laneScenes': ['ai', 'streaming', 'direct'],
  'proxyLane': {
    'scene': 'ai | streaming | direct',
    'enable': 'bool',
    'target': 'nullable BeginnerProxyTarget',
    'extraDomains': 'string[]',
  },
  'aiShieldConfig': {
    'dedicatedIngressEnabled': 'bool (default true)',
    'dedicatedPort': 'int 1024..65535 (default 27890)',
    'strictFailClosed': 'bool (default true, auto cutoff on node loss or IP/DNS leak)',
    'emergencyKillSwitch': 'bool (default false, manual or auto-tripped hard REJECT + rcode://refused lock)',
    'killSwitchReason': 'nullable string (human-readable reason when emergencyKillSwitch is true)',
    'allowSameCountryFailover': 'bool (default false)',
    'pinBrowserAuthDomains': 'bool (default true)',
    'blockAgentTelemetryDomains': 'bool (default true)',
    'autoVerifyPurityOnSwitch': 'bool (default true)',
    'allowAnonymousPurityCheck': 'bool (default true)',
    'autoHandoverOnProfileSwitch': 'bool (default true)',
    'standaloneBootstrapProfileId': 'nullable int (managed bootstrap profile ID when running without airport subscription)',
    'startedStandaloneByAiShield': 'bool (default false, whether core session was initiated solely by standalone AI Shield)',
    'customProxies': 'AiCustomProxyEntry[]',
  },
  'aiCustomProxyEntry': {
    'id': 'string',
    'name': 'string (IP-free display name)',
    'protocol': 'socks5 | http | ssr | hysteria | wireguard | ssh | anytls | vless | vmess | hysteria2 | trojan | ss | tuic',
    'countryCode': '2-letter ISO code (e.g. US, JP, SG, GB)',
    'relayViaDailyProxy': 'bool (chain via Mclash-AI-Relay dialer-proxy)',
    'proxyConfig': 'Mihomo outbound map (server, port, username/password/uuid, etc.)',
    'endpointHint': 'masked endpoint hint',
    'createdAtMs': 'int epoch ms',
  },
  'notes': [
    'manual means user locked one node.',
    'autoCountry means same-country backup pool; it should not silently replace the manual node unless the current node fails.',
    'failoverTargets only auto-switch within the same country; other countries in the picker are excluded from automatic recovery.',
    'Quit Mclash before --write so SharedPreferences/NSUserDefaults does not overwrite disk edits on exit.',
  ],
};

class _CliArgs {
  final List<String> raw;
  late final String command;
  final Map<String, String?> _options = {};

  _CliArgs(this.raw) {
    command = raw.isEmpty ? 'help' : raw.first;
    for (var index = 1; index < raw.length; index++) {
      final token = raw[index];
      if (!token.startsWith('--')) continue;
      final key = token.substring(2);
      if (index + 1 < raw.length && !raw[index + 1].startsWith('--')) {
        _options[key] = raw[++index];
      } else {
        _options[key] = null;
      }
    }
  }

  bool has(String key) => _options.containsKey(key);

  String? option(String key) => _options[key];

  String requiredOption(String key) {
    final value = option(key);
    if (value == null || value.isEmpty) {
      throw FormatException('Missing --$key');
    }
    return value;
  }
}

class _ConfigDocument {
  final File file;
  final bool isPlist;
  final Map<String, dynamic> raw;
  final String? configKey;
  final Map<String, dynamic> config;

  _ConfigDocument({
    required this.file,
    required this.isPlist,
    required this.raw,
    required this.configKey,
    required this.config,
  });

  factory _ConfigDocument.read(File file) {
    if (!file.existsSync()) {
      throw FileSystemException('File does not exist', file.path);
    }
    final isPlist = file.path.toLowerCase().endsWith('.plist');
    final Map<String, dynamic> raw;
    if (isPlist) {
      if (!Platform.isMacOS) {
        throw const FormatException(
          'Binary .plist preferences are only supported on macOS (/usr/bin/plutil required).',
        );
      }
      final result = Process.runSync('/usr/bin/plutil', [
        '-convert',
        'json',
        '-o',
        '-',
        file.path,
      ]);
      if (result.exitCode != 0) {
        throw FormatException('Failed to read plist: ${result.stderr}');
      }
      raw = json.decode(result.stdout as String) as Map<String, dynamic>;
    } else {
      raw = json.decode(file.readAsStringSync()) as Map<String, dynamic>;
    }
    for (final key in _configKeys) {
      final value = raw[key];
      if (value is String) {
        return _ConfigDocument(
          file: file,
          isPlist: isPlist,
          raw: raw,
          configKey: key,
          config: json.decode(value) as Map<String, dynamic>,
        );
      }
    }
    if (isPlist) {
      return _ConfigDocument(
        file: file,
        isPlist: true,
        raw: raw,
        configKey: 'flutter.config',
        config: <String, dynamic>{},
      );
    }
    return _ConfigDocument(
      file: file,
      isPlist: false,
      raw: raw,
      configKey: null,
      config: raw,
    );
  }

  void backup() {
    final stamp = DateTime.now()
        .toIso8601String()
        .replaceAll(':', '')
        .replaceAll('.', '');
    file.copySync('${file.path}.$stamp.bak');
  }

  void write() {
    const encoder = JsonEncoder.withIndent('  ');
    if (isPlist) {
      raw[configKey ?? 'flutter.config'] = json.encode(config);
      final tmpJson = File('${file.path}.tmp.json');
      final tmpPlist = File('${file.path}.tmp.plist');
      try {
        tmpJson.writeAsStringSync('${encoder.convert(raw)}\n');
        final result = Process.runSync('/usr/bin/plutil', [
          '-convert',
          'binary1',
          '-o',
          tmpPlist.path,
          tmpJson.path,
        ]);
        if (result.exitCode != 0) {
          throw FormatException('Failed to encode plist: ${result.stderr}');
        }
        tmpPlist.renameSync(file.path);
      } finally {
        if (tmpJson.existsSync()) tmpJson.deleteSync();
        if (tmpPlist.existsSync()) tmpPlist.deleteSync();
      }
      return;
    }
    if (configKey == null) {
      file.writeAsStringSync('${encoder.convert(config)}\n');
      return;
    }
    raw[configKey!] = json.encode(config);
    file.writeAsStringSync('${encoder.convert(raw)}\n');
  }
}

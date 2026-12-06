import 'dart:convert';
import 'dart:io';

import 'package:args/command_runner.dart';
import 'package:logging/logging.dart';
import 'package:path/path.dart' as p;

import 'environment.dart';
import 'error.dart';
import 'go_builder.dart';
import 'logging.dart';
import 'options.dart';
import 'rust_builder.dart';
import 'target.dart';
import 'util.dart';

final _log = Logger('build_tool');

String _rootDir = '.';

String _findProjectRoot() {
  var dir = Directory.current;
  while (true) {
    if (File(p.join(dir.path, 'pubspec.yaml')).existsSync() &&
        File(p.join(dir.path, 'core')).existsSync()) {
      return dir.path;
    }
    final parent = dir.parent;
    if (parent.path == dir.path) break;
    dir = parent;
  }
  return Directory.current.path;
}

Future<String> _hostGoArch() async {
  if (Platform.isWindows) {
    final pa = Platform.environment['PROCESSOR_ARCHITECTURE'] ?? 'AMD64';
    return pa.toUpperCase() == 'ARM64' ? 'arm64' : 'amd64';
  }
  final result = await Process.run('uname', ['-m']);
  final machine = (result.stdout as String).trim();
  if (machine == 'aarch64') return 'arm64';
  if (machine == 'x86_64') return 'amd64';
  return machine;
}

String normalizeWindowsComparisonPath(String rawPath) {
  var cleaned = rawPath.trim();
  if (cleaned.startsWith('"') && cleaned.endsWith('"') && cleaned.length >= 2) {
    cleaned = cleaned.substring(1, cleaned.length - 1).trim();
  }
  if (cleaned.startsWith(r'\\?\')) {
    cleaned = cleaned.substring(4);
  }
  cleaned = cleaned.replaceAll('/', r'\');
  while (cleaned.length > 3 && cleaned.endsWith(r'\')) {
    cleaned = cleaned.substring(0, cleaned.length - 1);
  }
  return p.windows.normalize(cleaned).toLowerCase();
}

bool isWindowsPathInsideWorkspace(String executablePath, String workspaceRoot) {
  final normExe = normalizeWindowsComparisonPath(executablePath);
  final normRoot = normalizeWindowsComparisonPath(workspaceRoot);
  if (normExe.isEmpty || normRoot.isEmpty || normRoot == '.') {
    return false;
  }
  if (normExe == normRoot) {
    return true;
  }
  final prefix = normRoot.endsWith(r'\') ? normRoot : '$normRoot\\';
  return normExe.startsWith(prefix);
}

List<int> selectWorkspaceHelperPidsToKill(
  String cimJsonOutput,
  String workspaceRoot,
) {
  final trimmed = cimJsonOutput.trim();
  if (trimmed.isEmpty) return const <int>[];
  final Object? decoded;
  try {
    decoded = jsonDecode(trimmed);
  } catch (_) {
    return const <int>[];
  }
  final entries = switch (decoded) {
    final List<dynamic> list => list,
    final Map<String, dynamic> single => <dynamic>[single],
    _ => const <dynamic>[],
  };
  final pids = <int>[];
  for (final item in entries) {
    if (item is! Map) continue;
    final rawPid = item['ProcessId'];
    final rawPath = item['ExecutablePath'];
    final pid = switch (rawPid) {
      final int v => v,
      final num v => v.toInt(),
      final String s => int.tryParse(s.trim()),
      _ => null,
    };
    if (pid == null || pid <= 0) continue;
    if (rawPath is! String || rawPath.trim().isEmpty) {
      // Never kill SYSTEM/external services whose ExecutablePath is redacted or absent.
      continue;
    }
    if (isWindowsPathInsideWorkspace(rawPath, workspaceRoot)) {
      pids.add(pid);
    }
  }
  return pids;
}

Future<void> _terminateWorkspaceHelperProcesses({
  required String workspaceRoot,
  required String helperExecutableName,
}) async {
  if (!Platform.isWindows) return;
  final escapedName = helperExecutableName.replaceAll("'", "''");
  final psQuery =
      "Get-CimInstance Win32_Process -Filter \"Name = '$escapedName'\" "
      "-ErrorAction SilentlyContinue | "
      'Select-Object ProcessId, ExecutablePath | ConvertTo-Json -Compress';
  try {
    final res = await Process.run('powershell.exe', [
      '-NoProfile',
      '-NonInteractive',
      '-Command',
      psQuery,
    ]);
    if (res.exitCode != 0) return;
    final pids = selectWorkspaceHelperPidsToKill(
      res.stdout?.toString() ?? '',
      workspaceRoot,
    );
    for (final pid in pids) {
      _log.info(
        'Stopping workspace debug helper process PID $pid under $workspaceRoot',
      );
      await Process.run('taskkill', ['/F', '/PID', '$pid']);
    }
  } catch (e) {
    _log.warning('Scoped workspace helper cleanup skipped: $e');
  }
}

abstract class BuildCommand extends Command {
  Future<void> runBuildCommand();

  @override
  Future<void> run() async {
    await runBuildCommand();
  }
}

class BuildAndroidCommand extends BuildCommand {
  BuildAndroidCommand() {
    argParser.addOption(
      'arch',
      valueHelp: 'arm,arm64,amd64',
      help: 'Target architecture (omit to build all)',
    );
    argParser.addOption(
      'target-platform',
      valueHelp: 'android-arm,android-arm64,android-x64',
      help: 'Flutter target platform list (omit to build all)',
    );
  }

  @override
  final name = 'android';

  @override
  final description = 'Build Android Go core (c-shared library)';

  @override
  Future<void> runBuildCommand() async {
    final archName = argResults?['arch'] as String?;
    final flutterTargetPlatforms = argResults?['target-platform'] as String?;
    final config = BuildConfig.load(rootDir: _rootDir);

    final targets = Target.resolveAndroidTargets(
      archName: archName,
      flutterTargetPlatforms: flutterTargetPlatforms,
    );

    final builder = GoBuilder(rootDir: _rootDir, config: config);
    final corePaths = await builder.buildAll(targets);

    _log.info('Build complete: $corePaths');
  }
}

class BuildLinuxCommand extends BuildCommand {
  BuildLinuxCommand() {
    argParser.addOption(
      'arch',
      valueHelp: 'arm64,amd64',
      help: 'Target architecture (default: auto-detect)',
    );
  }

  @override
  final name = 'linux';

  @override
  final description = 'Build Linux Go core (executable)';

  @override
  Future<void> runBuildCommand() async {
    final archName = argResults?['arch'] as String?;
    final config = BuildConfig.load(rootDir: _rootDir);

    final arch = archName ?? await _hostGoArch();
    final targets =
        Target.forPlatform('linux').where((t) => t.goarch == arch).toList();

    if (targets.isEmpty) {
      throw BuildException('Invalid arch: $arch');
    }

    final builder = GoBuilder(rootDir: _rootDir, config: config);
    final corePaths = await builder.buildAll(targets);

    _log.info('Build complete: $corePaths');
  }
}

class BuildWindowsCommand extends BuildCommand {
  BuildWindowsCommand() {
    argParser.addOption(
      'arch',
      valueHelp: 'amd64,arm64',
      help: 'Target architecture (default: auto-detect)',
    );
  }

  @override
  final name = 'windows';

  @override
  final description = 'Build Windows Go core + Rust helper';

  @override
  Future<void> runBuildCommand() async {
    final archName = argResults?['arch'] as String?;
    final debug = Environment.isDebug;
    final config = BuildConfig.load(rootDir: _rootDir);

    final arch = archName ?? await _hostGoArch();
    final targets =
        Target.forPlatform('windows').where((t) => t.goarch == arch).toList();

    if (targets.isEmpty) {
      throw BuildException('Invalid arch: $arch');
    }

    final goBuilder = GoBuilder(rootDir: _rootDir, config: config);
    final corePaths = await goBuilder.buildAll(targets);

    _log.info('Build mode: ${debug ? 'debug' : 'release'}');

    if (debug) {
      await _terminateWorkspaceHelperProcesses(
        workspaceRoot: Directory(_rootDir).absolute.path,
        helperExecutableName:
            '${config.helperName}${targets.first.executableExtension}',
      );
      final rustBuilder = RustBuilder(rootDir: _rootDir, config: config);
      await rustBuilder.build(targets.first, '', release: false);
    } else {
      final coreSha256 = await calcSha256(corePaths.first);
      final rustBuilder = RustBuilder(rootDir: _rootDir, config: config);
      await rustBuilder.build(targets.first, coreSha256);
      await File(p.join(_rootDir, 'core_sha256.json'))
          .writeAsString(jsonEncode({'CORE_SHA256': coreSha256}));
    }

    _log.info('Build complete: $corePaths');
  }
}

class BuildMacosCommand extends BuildCommand {
  BuildMacosCommand() {
    argParser.addOption(
      'arch',
      valueHelp: 'arm64,amd64,x64,universal',
      help: 'Target architecture (default: auto-detect)',
    );
  }

  @override
  final name = 'macos';

  @override
  final description = 'Build macOS Go core (executable)';

  @override
  Future<void> runBuildCommand() async {
    final archName = argResults?['arch'] as String?;
    final config = BuildConfig.load(rootDir: _rootDir);
    final hostArch = await _hostGoArch();
    final arch = Target.normalizeMacosArch(archName, hostArch: hostArch);
    final builder = GoBuilder(rootDir: _rootDir, config: config);

    if (arch == 'universal') {
      final universalPath = await builder.buildMacosUniversal();
      _log.info('Build complete: [$universalPath]');
      return;
    }

    final targets =
        Target.forPlatform('darwin').where((t) => t.goarch == arch).toList();

    if (targets.isEmpty) {
      throw BuildException('Invalid arch: $arch');
    }

    final corePaths = await builder.buildAll(targets);
    final sliceCopy = p.join(
      _rootDir,
      config.outputDir,
      'macos',
      '${config.coreName}-$arch',
    );
    File(corePaths.first).copySync(sliceCopy);

    _log.info('Build complete: $corePaths');
  }
}

Future<void> runMain(List<String> args) async {
  try {
    initLogging();

    final runner = CommandRunner('build_tool', 'FlClash build tool')
      ..argParser.addOption(
        'root-dir',
        valueHelp: '<path>',
        help: 'Project root directory (default: auto-detect)',
      )
      ..addCommand(BuildAndroidCommand())
      ..addCommand(BuildLinuxCommand())
      ..addCommand(BuildWindowsCommand())
      ..addCommand(BuildMacosCommand());

    final topResults = runner.parse(args);
    _rootDir = (topResults['root-dir'] as String?) ?? _findProjectRoot();
    await runner.run(args);
  } on BuildException catch (e) {
    _log.severe(e.toString());
    exit(1);
  } on CommandFailedException catch (e) {
    _log.severe(e.toString());
    exit(1);
  } on UsageException catch (e) {
    stderr.writeln(e.toString());
    exit(1);
  } catch (e, s) {
    _log.severe(kDoubleSeparator);
    _log.severe('Build failed with unexpected error:');
    _log.severe(kSeparator);
    _log.severe('$e');
    _log.severe(kSeparator);
    _log.severe('$s');
    _log.severe(kDoubleSeparator);
    exit(1);
  }
}

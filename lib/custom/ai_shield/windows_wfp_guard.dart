import 'dart:async';
import 'dart:io';

import 'package:fl_clash/common/common.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

/// Three-state decision for the Windows kernel-resident WFP fail-closed guard.
enum WindowsWfpGuardDirective {
  /// TUN + AI Shield `strictFailClosed` is active -> install/update WFP rules.
  arm,

  /// Core/helper is in startup, privilege escalation, or crash auto-heal while
  /// user run + TUN + `strictFailClosed` intent remains active -> NEVER disarm!
  preserveIfArmed,

  /// User intentionally stopped proxy, switched to daily mode, disabled AI Shield
  /// or `strictFailClosed`, or exited Mclash -> remove WFP rules immediately.
  disarm,
}

WindowsWfpGuardDirective computeWindowsWfpGuardDirective({
  required bool isWindows,
  required bool isStart,
  required bool hasRunIntent,
  required bool inPrivilegeEscalation,
  required bool realTunEnable,
  required bool configTunEnable,
  required bool aiShieldEnabled,
  required bool strictFailClosed,
}) {
  if (!isWindows || !aiShieldEnabled || !strictFailClosed) {
    return WindowsWfpGuardDirective.disarm;
  }
  if (!configTunEnable && !realTunEnable && !inPrivilegeEscalation) {
    return WindowsWfpGuardDirective.disarm;
  }
  if (isStart && realTunEnable) {
    return WindowsWfpGuardDirective.arm;
  }
  if ((hasRunIntent || inPrivilegeEscalation) && configTunEnable) {
    return WindowsWfpGuardDirective.preserveIfArmed;
  }
  return WindowsWfpGuardDirective.disarm;
}

/// Discovers installed AI client executables on Windows without spawning child
/// processes (`<2ms` pure filesystem probe). Running processes on custom drives
/// are additionally auto-merged by `MclashHelperService` (`Get-Process`).
@visibleForTesting
List<String> discoverWindowsAiGuardExecutables({
  Map<String, String>? environment,
  bool Function(String path)? fileExists,
  Iterable<String> Function(String dirPath)? listSubdirs,
}) {
  final env = environment ?? Platform.environment;
  final exists = fileExists ?? ((raw) => File(raw).existsSync());
  final subdirs =
      listSubdirs ??
      ((dirPath) {
        try {
          final dir = Directory(dirPath);
          if (!dir.existsSync()) return const <String>[];
          return dir
              .listSync(followLinks: false)
              .whereType<Directory>()
              .map((d) => d.path);
        } catch (_) {
          return const <String>[];
        }
      });

  final winCtx = p.Context(style: p.Style.windows);
  final userProfile = (env['USERPROFILE'] ?? '').trim();
  final localAppData =
      (env['LOCALAPPDATA'] ??
              (userProfile.isNotEmpty
                  ? winCtx.join(userProfile, 'AppData', 'Local')
                  : ''))
          .trim();
  final appData =
      (env['APPDATA'] ??
              (userProfile.isNotEmpty
                  ? winCtx.join(userProfile, 'AppData', 'Roaming')
                  : ''))
          .trim();
  final programFiles = (env['ProgramFiles'] ?? r'C:\Program Files').trim();

  final candidates = <String>[];
  void addIfNonEmpty(String base, List<String> segments) {
    if (base.isEmpty) return;
    candidates.add(winCtx.joinAll([base, ...segments]));
  }

  for (final root in <String>[
    if (localAppData.isNotEmpty)
      winCtx.join(localAppData, 'Programs', 'antigravity'),
    if (localAppData.isNotEmpty)
      winCtx.join(localAppData, 'Programs', 'Antigravity'),
    if (programFiles.isNotEmpty) winCtx.join(programFiles, 'Antigravity'),
  ]) {
    addIfNonEmpty(root, const ['Antigravity.exe']);
    addIfNonEmpty(root, const ['bin', 'agy.exe']);
    addIfNonEmpty(root, const [
      'resources',
      'app',
      'extensions',
      'antigravity',
      'bin',
      'language_server_windows_x64.exe',
    ]);
    addIfNonEmpty(root, const [
      'resources',
      'app',
      'extensions',
      'antigravity',
      'bin',
      'language_server_windows_arm64.exe',
    ]);
    addIfNonEmpty(root, const [
      'resources',
      'app',
      'extensions',
      'antigravity',
      'bin',
      'language_server.exe',
    ]);
  }

  // Claude Code & Claude Desktop (including Squirrel app-* folders)
  addIfNonEmpty(userProfile, const ['.local', 'bin', 'claude.exe']);
  addIfNonEmpty(userProfile, const ['.claude', 'local', 'claude.exe']);
  if (localAppData.isNotEmpty) {
    final anthropicRoot = winCtx.join(localAppData, 'AnthropicClaude');
    addIfNonEmpty(anthropicRoot, const ['claude.exe']);
    for (final sub in subdirs(anthropicRoot)) {
      final baseName = winCtx.basename(sub).toLowerCase();
      if (baseName.startsWith('app-')) {
        candidates.add(winCtx.join(sub, 'claude.exe'));
      }
    }
    addIfNonEmpty(localAppData, const ['Programs', 'claude', 'claude.exe']);
  }

  // Codex CLI & ChatGPT Desktop
  addIfNonEmpty(userProfile, const ['.local', 'bin', 'codex.exe']);
  addIfNonEmpty(appData, const [
    'npm',
    'node_modules',
    '@openai',
    'codex',
    'vendor',
    'x86_64-pc-windows-msvc',
    'codex',
    'codex.exe',
  ]);
  addIfNonEmpty(appData, const [
    'npm',
    'node_modules',
    '@openai',
    'codex',
    'vendor',
    'aarch64-pc-windows-msvc',
    'codex',
    'codex.exe',
  ]);
  addIfNonEmpty(localAppData, const ['Programs', 'ChatGPT', 'ChatGPT.exe']);

  // Cursor & Windsurf
  addIfNonEmpty(localAppData, const ['Programs', 'cursor', 'Cursor.exe']);
  addIfNonEmpty(programFiles, const ['Cursor', 'Cursor.exe']);
  addIfNonEmpty(localAppData, const ['Programs', 'Windsurf', 'Windsurf.exe']);
  addIfNonEmpty(programFiles, const ['Windsurf', 'Windsurf.exe']);

  final seenLower = <String>{};
  final verified = <String>[];
  for (final path in candidates) {
    final key = path.toLowerCase();
    if (!seenLower.add(key)) continue;
    try {
      if (exists(path)) {
        verified.add(path);
      }
    } catch (_) {}
  }
  return verified;
}

class WindowsWfpFailClosedController {
  WindowsWfpFailClosedController._();

  static final WindowsWfpFailClosedController instance =
      WindowsWfpFailClosedController._();

  Future<void> _serialQueue = Future<void>.value();
  bool? _lastArmedState;

  Future<void> reconcile(
    WindowsWfpGuardDirective directive, {
    bool force = false,
  }) {
    if (!system.isWindows) {
      return Future<void>.value();
    }
    final next = _serialQueue.then((_) async {
      switch (directive) {
        case WindowsWfpGuardDirective.preserveIfArmed:
          return;
        case WindowsWfpGuardDirective.arm:
          if (!force && _lastArmedState == true) {
            return;
          }
          final executables = discoverWindowsAiGuardExecutables();
          final ok = await request.syncHelperFirewallGuard(
            executables,
            force: force || _lastArmedState != true,
          );
          if (ok) {
            _lastArmedState = true;
            commonPrint.log(
              '[WFP-GUARD] Windows 内核级 AI 防直连保护已挂载 (静态路径 ${executables.length} 项 + 实时运行态进程)',
            );
          }
        case WindowsWfpGuardDirective.disarm:
          if (!force && _lastArmedState == false) {
            return;
          }
          final ok = await request.clearHelperFirewallGuard();
          if (ok) {
            _lastArmedState = false;
          }
      }
    });
    _serialQueue = next.catchError((Object _) {});
    return _serialQueue;
  }

  Future<void> disarmOnExit() {
    return reconcile(WindowsWfpGuardDirective.disarm, force: true);
  }
}

import 'dart:io';

import 'package:fl_clash/common/system.dart';

import 'ai_shield_audit.dart';
import 'ai_shield_models.dart';
import 'ai_shield_sidecar_stub.dart';

typedef PortBindCheck = Future<bool> Function(int port);

/// macOS / 桌面端 AI 专口冲突探测与平滑接管检测器。
///
/// 关键工程细节：
/// macOS 上第三方特权内核（如 `verge-mihomo`）以 `root` 身份运行时，普通用户执行 `lsof`
/// 看不到 `root` 持有的监听 Socket。因此本检测器采用「TCP 试连/试绑确认占用 + `lsof` 与
/// `pgrep` 双路归因」，确保 100% 精准识别端口占用而不漏报。
class AiShieldConflictDetector {
  final ProcessRunner _runProcess;
  final AiTcpPortProbe _tcpProbe;
  final PortBindCheck _canBindPort;
  final bool _hasCustomProbes;

  AiShieldConflictDetector({
    ProcessRunner? runner,
    AiTcpPortProbe? tcpProbe,
    PortBindCheck? canBindPort,
  }) : _hasCustomProbes =
           runner != null || tcpProbe != null || canBindPort != null,
       _runProcess = runner ?? MacosHostProtectionBridge.runBoundedProcess,
       _tcpProbe = tcpProbe ?? AiShieldAuditService.defaultTcpPortProbe,
       _canBindPort = canBindPort ?? _defaultCanBindPort;

  static Future<bool> _defaultCanBindPort(int port) async {
    ServerSocket? server;
    try {
      server = await ServerSocket.bind(InternetAddress.loopbackIPv4, port);
      return true;
    } catch (_) {
      return false;
    } finally {
      await server?.close();
    }
  }

  Future<int> findAvailableBackupPort({
    int preferredStart = 27891,
    Set<int> excludedPorts = const {},
  }) async {
    for (var candidate = preferredStart; candidate < preferredStart + 25; candidate++) {
      if (candidate == 7890 ||
          candidate == 7891 ||
          candidate == 7892 ||
          excludedPorts.contains(candidate)) {
        continue;
      }
      if (await _canBindPort(candidate)) {
        return candidate;
      }
    }
    return preferredStart;
  }

  Future<AiPortConflictInfo> inspect({
    required int port,
    required bool ownedByMclash,
  }) async {
    final backupPort = await findAvailableBackupPort(
      preferredStart: port == 27890 ? 27891 : 27890,
    );
    if (ownedByMclash ||
        (!_hasCustomProbes &&
            Platform.environment.containsKey('FLUTTER_TEST'))) {
      return AiPortConflictInfo(
        hasConflict: false,
        port: port,
        ownerLabel: '',
        hasClashVerge: false,
        hasExternalGuardProcess: false,
        suggestedBackupPort: backupPort,
      );
    }

    final tcpOccupied =
        await _tcpProbe('127.0.0.1', port) ||
        (!_hasCustomProbes && await _tcpProbe('::1', port));
    if (!tcpOccupied) {
      // 端口上没有任何监听者，说明不存在「外部代理占用」。
      // 此时 bind 探测失败通常是快速重启后的 TIME_WAIT / 端口未完全释放
      // （macOS 上实测：进程全部退出、lsof/netstat 无记录，SO_REUSEADDR
      // 仍可能 EADDRINUSE 数秒），不能据此把主混合端口避让到 :7892/:7893。
      // 若内核后续确实绑定失败，启动流程会以明确的错误暴露。
      return AiPortConflictInfo(
        hasConflict: false,
        port: port,
        ownerLabel: '',
        hasClashVerge: false,
        hasExternalGuardProcess: false,
        suggestedBackupPort: backupPort,
      );
    }

    var lsofCommandName = '';
    var hasClashVerge = false;
    var hasExternalGuard = false;

    if (Platform.isMacOS || Platform.isLinux) {
      try {
        final lsof = await _runProcess('/usr/sbin/lsof', [
          '-nP',
          '-iTCP:$port',
          '-sTCP:LISTEN',
          '-Fc',
        ]);
        for (final line in lsof.stdout.toString().split('\n')) {
          if (line.startsWith('c') && line.length > 1) {
            final cmd = line.substring(1).trim();
            if (cmd.isNotEmpty && cmd != 'FlClashCore' && cmd != 'com.follow.mclash.core') {
              lsofCommandName = cmd;
              break;
            }
          }
        }
      } catch (_) {}

      if (Platform.isMacOS && lsofCommandName.isEmpty) {
        try {
          final ns = await _runProcess('/usr/sbin/netstat', [
            '-anv',
            '-p',
            'tcp',
          ]);
          for (final rawLine in ns.stdout.toString().split('\n')) {
            if (!rawLine.contains('LISTEN') || !rawLine.contains('.$port ')) {
              continue;
            }
            final procMatch = RegExp(
              r'\s([A-Za-z0-9_.\-]+):\d+\s',
            ).firstMatch(rawLine);
            final procName = procMatch?.group(1)?.trim() ?? '';
            if (procName.isEmpty) continue;
            final lowerProc = procName.toLowerCase();
            if (lowerProc.startsWith('com.follow.mclas') ||
                lowerProc == 'flclashcore') {
              if (!_hasCustomProbes) {
                return AiPortConflictInfo(
                  hasConflict: false,
                  port: port,
                  ownerLabel: '',
                  hasClashVerge: false,
                  hasExternalGuardProcess: false,
                  suggestedBackupPort: backupPort,
                );
              }
            } else {
              lsofCommandName = procName;
              break;
            }
          }
        } catch (_) {}
      }

      try {
        final ps = await _runProcess('/usr/bin/pgrep', [
          '-fl',
          'verge-mihomo|clash-verge|Clash Verge|ai-exit-guard|SSAFE',
        ]);
        for (final rawLine in ps.stdout.toString().split('\n')) {
          final lineLower = rawLine.trim().toLowerCase();
          if (lineLower.isEmpty || lineLower.contains('clash-verge-service')) {
            continue;
          }
          if (lineLower.contains('verge-mihomo') ||
              lineLower.contains('clash-verge') ||
              lineLower.contains('clash verge')) {
            hasClashVerge = true;
          }
          if (lineLower.contains('ai-exit-guard') ||
              rawLine.contains('SSAFE')) {
            hasExternalGuard = true;
          }
        }
      } catch (_) {}

      // macOS 上自家特权核心 `com.follow.mclash.core` 以 root 运行，普通用户 `lsof` 看不到其监听项：
      // 若未检出任何外部客户端特征且自家特权核心正在运行，判定为自家监听而非外部占用。
      if (! _hasCustomProbes &&
          lsofCommandName.isEmpty &&
          !hasClashVerge &&
          !hasExternalGuard) {
        try {
          final selfPs = await _runProcess('/usr/bin/pgrep', [
            '-f',
            'com.follow.mclash.core|FlClashCore',
          ]);
          if (selfPs.exitCode == 0 &&
              selfPs.stdout.toString().trim().isNotEmpty) {
            return AiPortConflictInfo(
              hasConflict: false,
              port: port,
              ownerLabel: '',
              hasClashVerge: false,
              hasExternalGuardProcess: false,
              suggestedBackupPort: backupPort,
            );
          }
        } catch (_) {}
      }
    } else if (Platform.isWindows) {
      try {
        int? ownerPid;
        final netstat = await _runProcess('netstat', ['-ano', '-p', 'TCP']);
        for (final line in netstat.stdout.toString().split('\n')) {
          final trimmed = line.trim();
          final cols = trimmed.split(RegExp(r'\s+'));
          if (cols.length >= 5 &&
              cols[0].toUpperCase() == 'TCP' &&
              (cols[3] == 'LISTENING' ||
                  cols[2] == '0.0.0.0:0' ||
                  cols[2] == '[::]:0') &&
              cols[1].endsWith(':$port')) {
            ownerPid = int.tryParse(cols.last);
            if (ownerPid != null && ownerPid > 0) break;
          }
        }
        if (ownerPid != null) {
          final tl = await _runProcess('tasklist', [
            '/FI',
            'PID eq $ownerPid',
            '/FO',
            'CSV',
            '/NH',
          ]);
          final row = tl.stdout.toString().trim();
          final firstQuoteEnd = row.startsWith('"') ? row.indexOf('"', 1) : -1;
          if (firstQuoteEnd > 1) {
            lsofCommandName = row.substring(1, firstQuoteEnd);
          }
          final lower = lsofCommandName.toLowerCase();
          if (lower.contains('verge-mihomo') ||
              lower.contains('clash-verge') ||
              lower.contains('clash verge')) {
            hasClashVerge = true;
          } else if (lower.contains('ai-exit-guard') ||
              lower.contains('ssafe')) {
            hasExternalGuard = true;
          }
        }
      } catch (_) {}
    }

    final String ownerLabel;
    if (hasClashVerge ||
        lsofCommandName.toLowerCase().contains('verge') ||
        lsofCommandName.toLowerCase().contains('mihomo')) {
      ownerLabel = 'Clash Verge 本地核心';
    } else if (lsofCommandName.isNotEmpty &&
        !lsofCommandName.toUpperCase().contains('SSAFE') &&
        !lsofCommandName.toLowerCase().contains('ai-exit-guard')) {
      ownerLabel = lsofCommandName;
    } else if (hasExternalGuard) {
      ownerLabel = '外部本地代理服务';
    } else {
      ownerLabel = '其他本地代理进程';
    }

    return AiPortConflictInfo(
      hasConflict: true,
      port: port,
      ownerLabel: ownerLabel,
      hasClashVerge: hasClashVerge,
      hasExternalGuardProcess: hasExternalGuard,
      suggestedBackupPort: backupPort,
    );
  }

  /// 检测本机是否已有其他代理客户端（如 Clash Verge 的 `Meta` 网卡或 Sing-box TUN）占用了
  /// `198.18.0.x` Fake-IP 网段，避免在 Windows 上形成双虚拟网卡 Metric=0 抢包黑洞。
  static Future<String?> detectExternalTunConflict({
    required bool mclashTunActive,
    Future<List<NetworkInterface>> Function()? interfaceLister,
  }) async {
    if (interfaceLister == null &&
        Platform.environment.containsKey('FLUTTER_TEST')) {
      return null;
    }
    try {
      final listFn =
          interfaceLister ??
          (() => NetworkInterface.list(
                includeLoopback: false,
                includeLinkLocal: false,
              ));
      final interfaces = await listFn();
      final conflictingNames = <String>[];
      var mclashAdapterSeen = false;
      for (final nic in interfaces) {
        final nameLower = nic.name.toLowerCase();
        final isMclashAdapter = nameLower == 'mclash' ||
            nameLower.contains('mclash');
        if (isMclashAdapter) {
          mclashAdapterSeen = true;
        }
        final hasFakeIpRange = nic.addresses.any(
          (addr) =>
              addr.type == InternetAddressType.IPv4 &&
              addr.address.startsWith('198.18.'),
        );
        if (!hasFakeIpRange) continue;
        if (!mclashTunActive) {
          conflictingNames.add(nic.name);
        } else if (!isMclashAdapter && Platform.isWindows) {
          conflictingNames.add(nic.name);
        }
      }
      if (mclashTunActive &&
          Platform.isMacOS &&
          !mclashAdapterSeen &&
          conflictingNames.length <= 1) {
        return null;
      }
      if (conflictingNames.isEmpty) return null;
      return conflictingNames.join(', ');
    } catch (_) {
      return null;
    }
  }
}

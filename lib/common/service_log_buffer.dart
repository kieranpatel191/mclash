import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';

import 'package:fl_clash/common/network_connectivity_guard.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

enum ServiceLogSource {
  app('客户端'),
  core('代理内核'),
  ipc('IPC通道'),
  privilege('特权守护'),
  tun('深度TUN'),
  aiShield('AI护航'),
  smartProxy('智能容灾');

  final String label;
  const ServiceLogSource(this.label);
}

class ServiceLogEntry {
  final DateTime timestamp;
  final LogLevel level;
  final ServiceLogSource source;
  final String message;

  const ServiceLogEntry({
    required this.timestamp,
    required this.level,
    required this.source,
    required this.message,
  });

  bool get isProblem => level == LogLevel.error || level == LogLevel.warning;

  /// 将底层技术报错自动翻译为小白用户一眼能看懂的「人话原因 + 自助修复指引」。
  String? get plainDiagnosis {
    if (!isProblem) return null;
    final lower = message.toLowerCase();
    if (message.contains('已有活动虚拟网卡') ||
        lower.contains('file exists') ||
        lower.contains('rtm_add') ||
        lower.contains('eexist')) {
      return '人话诊断：电脑上已有另一款代理软件（如 Clash Verge）开启了 TUN 虚拟网卡。直接用「日常代理」即可稳定并存，或先关闭另一款软件的 TUN 开关。';
    }
    if (message.contains('[PRIV-AUTH]') ||
        lower.contains('authorizecore') ||
        message.contains('提权') ||
        lower.contains('exit: 78') ||
        lower.contains('exit=78')) {
      return '人话诊断：深度代理所需的系统管理员授权未完成或被取消。若不想输入电脑密码，直接使用「日常代理」即可正常上网。';
    }
    if (message.contains('前置日常梯子') ||
        lower.contains('mclash-ai-relay')) {
      return '人话诊断：独立家宽本身未损坏，但负责前置中转的「日常梯子节点」不通。请换一条可用的日常节点，或在换代理面板一键切为「本机直连」。';
    }
    if (message.contains('熔断保护') ||
        lower.contains('fail-closed') ||
        (message.contains('[ai-shield]') && message.contains('不可用'))) {
      return '人话诊断：当前 AI 代理节点已失效，防漏闸门已自动拦截 AI 请求以保护账号不暴露真实 IP。点「换新家宽 / 换节点」即可一键恢复。';
    }
    if (lower.contains('bad cpu type') ||
        lower.contains('exec format error') ||
        lower.contains('os error 193') ||
        lower.contains('not a valid win32 application')) {
      return '人话诊断：当前安装的内核芯片架构与电脑不匹配，请下载对应芯片版本（Apple Silicon / Intel / Windows x64）覆盖安装。';
    }
    if (lower.contains('address already in use') ||
        message.contains('端口冲突') ||
        lower.contains('bind:')) {
      return '人话诊断：本地监听端口被其他程序占用，可在「体检与自愈」中一键切换并存端口自动避让。';
    }
    if (lower.contains('i/o timeout') ||
        lower.contains('connection refused') ||
        lower.contains('connection reset') ||
        lower.contains('socks5')) {
      return '人话诊断：目标代理节点连接超时或账密有误，建议测速换一条线路或核对家宽 IP/端口/账号密码。';
    }
    return null;
  }

  String formatLine({bool redact = true}) {
    final ts = _formatTimestamp(timestamp);
    final lvl = level.name.toUpperCase().padRight(7);
    final src = source.label;
    final body = redact ? ServiceLogBuffer.redactSensitiveText(message) : message;
    return '$ts [$lvl] [$src] $body';
  }

  static String _formatTimestamp(DateTime dt) {
    String two(int n) => n.toString().padLeft(2, '0');
    String three(int n) => n.toString().padLeft(3, '0');
    return '${dt.year}-${two(dt.month)}-${two(dt.day)} '
        '${two(dt.hour)}:${two(dt.minute)}:${two(dt.second)}.${three(dt.millisecond)}';
  }
}

class ServiceLogBuffer extends ChangeNotifier {
  static final ServiceLogBuffer instance = ServiceLogBuffer();

  final int maxEntries;
  final ListQueue<ServiceLogEntry> _queue = ListQueue<ServiceLogEntry>();
  bool _notifyScheduled = false;
  File? _persistentLogFile;
  Future<void> _diskWriteChain = Future<void>.value();
  static const int _maxDiskLogBytes = 512 * 1024;
  bool _tunNoEgressActive = false;
  DateTime? _tunNoEgressWindowStart;
  int _tunNoEgressSuppressed = 0;

  ServiceLogBuffer({this.maxEntries = 800});

  /// Attaches a rotating redacted JSONL black-box file (`logs/mclash-runtime.jsonl`)
  /// so pre-restart crashes, TUN drops, and auto-heal steps survive app restarts.
  Future<void> attachDiskPersistence(
    String homeDirPath, {
    int hydrateLimit = 150,
  }) async {
    final trimmedHome = homeDirPath.trim();
    if (trimmedHome.isEmpty) return;
    try {
      final logsDir = Directory(p.join(trimmedHome, 'logs'));
      if (!await logsDir.exists()) {
        await logsDir.create(recursive: true);
      }
      final file = File(p.join(logsDir.path, 'mclash-runtime.jsonl'));
      if (hydrateLimit > 0 && await file.exists()) {
        final rawLines = await file.readAsLines();
        final hydrated = <ServiceLogEntry>[];
        for (final line in rawLines.reversed) {
          if (hydrated.length >= hydrateLimit) break;
          final t = line.trim();
          if (t.isEmpty) continue;
          try {
            final map = jsonDecode(t);
            if (map is! Map) continue;
            final ts = DateTime.tryParse('${map['ts'] ?? ''}');
            final lvlName = '${map['level'] ?? 'info'}';
            final srcName = '${map['source'] ?? 'app'}';
            final msg = '${map['msg'] ?? ''}'.trim();
            if (ts == null || msg.isEmpty) continue;
            final lvl = LogLevel.values.firstWhere(
              (e) => e.name == lvlName,
              orElse: () => LogLevel.info,
            );
            final src = ServiceLogSource.values.firstWhere(
              (e) => e.name == srcName,
              orElse: () => classifySource(msg),
            );
            hydrated.add(
              ServiceLogEntry(
                timestamp: ts,
                level: lvl,
                source: src,
                message: msg,
              ),
            );
          } catch (_) {}
        }
        if (hydrated.isNotEmpty) {
          final current = _queue.toList();
          _queue.clear();
          for (final item in hydrated.reversed) {
            _queue.addLast(item);
          }
          for (final item in current) {
            _queue.addLast(item);
          }
          while (_queue.length > maxEntries) {
            _queue.removeFirst();
          }
          _scheduleNotify();
        }
      }
      _persistentLogFile = file;
    } catch (_) {}
  }

  bool _shouldPersistEntry(ServiceLogEntry entry) {
    if (entry.level == LogLevel.debug) return false;
    if (entry.isProblem) return true;
    final m = entry.message;
    return m.contains('[CORE-CRASH]') ||
        m.contains('[SELF-HEAL]') ||
        m.contains('[WATCHDOG]') ||
        m.contains('[PRIV-') ||
        m.contains('[TUN]') ||
        m.contains('[SETUP]') ||
        m.contains('[IPC]') ||
        m.contains('Core IPC connected') ||
        m.contains('Starting core process') ||
        m.contains('init status') ||
        m.contains('connectivityChanged') ||
        m == '[APP] exit';
  }

  void _enqueueDiskWrite(ServiceLogEntry entry) {
    final targetFile = _persistentLogFile;
    if (targetFile == null || !_shouldPersistEntry(entry)) return;
    final line = jsonEncode(<String, String>{
      'ts': entry.timestamp.toIso8601String(),
      'level': entry.level.name,
      'source': entry.source.name,
      'msg': redactSensitiveText(entry.message),
    });
    _diskWriteChain = _diskWriteChain.then((_) async {
      try {
        if (await targetFile.exists()) {
          final len = await targetFile.length();
          if (len >= _maxDiskLogBytes) {
            final rotated = File('${targetFile.path}.1');
            if (await rotated.exists()) {
              await rotated.delete();
            }
            await targetFile.rename(rotated.path);
          }
        }
        final shouldFsync =
            entry.isProblem &&
            !entry.message.startsWith('[TUN] Auto detect interface');
        await targetFile.writeAsString(
          '$line\n',
          mode: FileMode.append,
          flush: shouldFsync,
        );
      } catch (_) {}
    });
  }

  @visibleForTesting
  Future<void> flushDiskWritesForTest() => _diskWriteChain;

  List<ServiceLogEntry> get entries => List<ServiceLogEntry>.unmodifiable(_queue);

  int get length => _queue.length;

  int get problemCount => _queue.where((e) => e.isProblem).length;

  ServiceLogEntry? get latestProblem {
    for (final entry in _queue.toList().reversed) {
      if (entry.isProblem) return entry;
    }
    return null;
  }

  bool record(
    String message, {
    LogLevel level = LogLevel.info,
    ServiceLogSource? source,
    DateTime? timestamp,
  }) {
    final trimmed = message.trim();
    if (trimmed.isEmpty) return false;
    final nowTs = timestamp ?? DateTime.now();

    if (trimmed.startsWith('[TUN] default interface changed by monitor')) {
      NetworkConnectivityGuard.instance.markTunInterfaceRebound();
      if (_tunNoEgressActive && _tunNoEgressSuppressed > 0) {
        final suppressed = _tunNoEgressSuppressed;
        _tunNoEgressActive = false;
        _tunNoEgressSuppressed = 0;
        _tunNoEgressWindowStart = null;
        _appendEntry(
          ServiceLogEntry(
            timestamp: nowTs,
            level: LogLevel.info,
            source: ServiceLogSource.tun,
            message:
                '[TUN] Outbound interface recovered (suppressed $suppressed repeated auto-detect warnings)',
          ),
        );
      } else {
        _tunNoEgressActive = false;
        _tunNoEgressSuppressed = 0;
        _tunNoEgressWindowStart = null;
      }
    } else if (trimmed.startsWith('[TUN] Auto detect interface for ')) {
      final isNoEgress =
          trimmed.contains('get empty name') ||
          trimmed.contains('get same name with tun') ||
          trimmed.contains("return '<invalid>' to avoid lookback");
      if (isNoEgress) {
        if (!_tunNoEgressActive) {
          _tunNoEgressActive = true;
          _tunNoEgressWindowStart = nowTs;
          _tunNoEgressSuppressed = 0;
          _appendEntry(
            ServiceLogEntry(
              timestamp: nowTs,
              level: level,
              source: source ?? ServiceLogSource.tun,
              message: trimmed,
            ),
          );
          return true;
        }
        final windowStart = _tunNoEgressWindowStart ?? nowTs;
        if (nowTs.difference(windowStart) >= const Duration(seconds: 15) &&
            _tunNoEgressSuppressed > 0) {
          final suppressed = _tunNoEgressSuppressed;
          _tunNoEgressWindowStart = nowTs;
          _tunNoEgressSuppressed = 0;
          _appendEntry(
            ServiceLogEntry(
              timestamp: nowTs,
              level: LogLevel.warning,
              source: ServiceLogSource.tun,
              message:
                  '[TUN] Physical outbound interface still unavailable (suppressed $suppressed repeated auto-detect warnings)',
            ),
          );
          return true;
        }
        _tunNoEgressSuppressed++;
        return false;
      }
      if (trimmed.contains(' --> ')) {
        final iface = trimmed.split(' --> ').last.trim();
        if (_tunNoEgressActive) {
          final suppressed = _tunNoEgressSuppressed;
          _tunNoEgressActive = false;
          _tunNoEgressSuppressed = 0;
          _tunNoEgressWindowStart = null;
          if (suppressed > 0) {
            _appendEntry(
              ServiceLogEntry(
                timestamp: nowTs,
                level: LogLevel.info,
                source: ServiceLogSource.tun,
                message:
                    '[TUN] Outbound interface recovered --> $iface (suppressed $suppressed repeated auto-detect warnings)',
              ),
            );
            return true;
          }
        }
      }
      if (level == LogLevel.debug) {
        return false;
      }
    }

    final resolvedSource = source ?? classifySource(trimmed);
    _appendEntry(
      ServiceLogEntry(
        timestamp: nowTs,
        level: level,
        source: resolvedSource,
        message: trimmed,
      ),
    );
    return true;
  }

  void _appendEntry(ServiceLogEntry entry) {
    _queue.addLast(entry);
    while (_queue.length > maxEntries) {
      _queue.removeFirst();
    }
    _enqueueDiskWrite(entry);
    _scheduleNotify();
  }

  void clear() {
    _queue.clear();
    _tunNoEgressActive = false;
    _tunNoEgressWindowStart = null;
    _tunNoEgressSuppressed = 0;
    _scheduleNotify();
  }

  void _scheduleNotify() {
    if (_notifyScheduled || !hasListeners) return;
    _notifyScheduled = true;
    Future<void>.delayed(const Duration(milliseconds: 120), () {
      _notifyScheduled = false;
      if (hasListeners) {
        notifyListeners();
      }
    });
  }

  static ServiceLogSource classifySource(String text) {
    final lower = text.toLowerCase();
    if (text.contains('[PRIV-AUTH]') ||
        text.contains('[PRIV-FALLBACK]') ||
        lower.contains('authorizecore') ||
        lower.contains('privilegedhelpertools') ||
        lower.contains('com.follow.mclash.core')) {
      return ServiceLogSource.privilege;
    }
    if (text.contains('[TUN]') ||
        lower.contains('start tun') ||
        lower.contains('utun') ||
        lower.contains('realtun') ||
        text.contains('深度代理')) {
      return ServiceLogSource.tun;
    }
    if (lower.startsWith('[app] ipc') ||
        lower.startsWith('ipc ') ||
        lower.contains('before ipc connection') ||
        lower.contains('flclashsocket')) {
      return ServiceLogSource.ipc;
    }
    if (text.contains('[WATCHDOG]') || text.contains('[SELF-HEAL]')) {
      return ServiceLogSource.core;
    }
    if (text.contains('[ai-shield]') ||
        text.contains('AI 护航') ||
        text.contains('AI 专线') ||
        lower.contains('mclash-ai-')) {
      return ServiceLogSource.aiShield;
    }
    if (text.contains('智能护航') ||
        lower.contains('samecountryvendorfailover') ||
        lower.contains('smartproxy')) {
      return ServiceLogSource.smartProxy;
    }
    if (text.startsWith('[APP]')) {
      return ServiceLogSource.app;
    }
    return ServiceLogSource.core;
  }

  static final RegExp _urlRegex = RegExp(
    r'([a-z][a-z0-9+.-]{1,15})://(?:[^\s/@"\x27<>]+@)?([^\s/?#"\x27<>]+)([^\s"\x27<>]*)?',
    caseSensitive: false,
  );
  static final RegExp _secretKvRegex = RegExp(
    r'(?:^|(?<![A-Za-z0-9]))([A-Za-z0-9_-]*?(?:token|password|passwd|secret|uuid|auth|authorization|key|pbk|sid|sig|signature))\s*([=:]|%3D)\s*([^\s,&"\x27<>]+)',
    caseSensitive: false,
  );
  static final RegExp _authHeaderRegex = RegExp(
    r'\b(Authorization\s*:\s*(?:Bearer|Basic|Digest|Token)|Bearer)\s+[A-Za-z0-9._~+/=-]+',
    caseSensitive: false,
  );
  static final RegExp _uuidRegex = RegExp(
    r'\b[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\b',
    caseSensitive: false,
  );
  static final RegExp _winKnownSubdirHomeRegex = RegExp(
    r'([A-Za-z]:(?:\\\\|\\|/)Users(?:\\\\|\\|/))([^/\\\r\n"\x27]+?)((?:\\\\|\\|/)(?:AppData|Desktop|Documents|Downloads|Local Settings)\b)',
    caseSensitive: false,
  );
  static final RegExp _userHomeRegex = RegExp(
    r'(/Users/|/home/|[A-Za-z]:(?:\\\\|\\|/)Users(?:\\\\|\\|/))([^/\\\s\r\n"\x27<>]+)',
    caseSensitive: false,
  );
  static final RegExp _dnsOrCertHostRegex = RegExp(
    r'\b(lookup|certificate is valid for)\s+([A-Za-z0-9*._-]+\.[A-Za-z]{2,24})\b',
    caseSensitive: false,
  );
  static final RegExp _bareHostPortRegex = RegExp(
    r'(?<![A-Za-z0-9._/-])((?:[A-Za-z0-9-]+\.)+[A-Za-z]{2,24}):(\d{1,5})\b',
  );
  // Matches full, zero-compressed (::), and IPv4-mapped RFC 5952 IPv6 literals.
  static final RegExp _ipv6Regex = RegExp(
    r'(?<![0-9A-Za-z:])(?:(?:[0-9a-fA-F]{1,4}:){7}[0-9a-fA-F]{1,4}|(?:[0-9a-fA-F]{1,4}:){1,6}:[0-9a-fA-F]{1,4}|(?:[0-9a-fA-F]{1,4}:){1,5}(?::[0-9a-fA-F]{1,4}){1,2}|(?:[0-9a-fA-F]{1,4}:){1,4}(?::[0-9a-fA-F]{1,4}){1,3}|(?:[0-9a-fA-F]{1,4}:){1,3}(?::[0-9a-fA-F]{1,4}){1,4}|(?:[0-9a-fA-F]{1,4}:){1,2}(?::[0-9a-fA-F]{1,4}){1,5}|[0-9a-fA-F]{1,4}:(?:(?::[0-9a-fA-F]{1,4}){1,6})|:(?:(?::[0-9a-fA-F]{1,4}){1,7}|:)|(?:[0-9a-fA-F]{1,4}:){1,7}:)(?![0-9a-fA-F]|:([0-9a-fA-F]))',
  );

  static final RegExp _ipv4Regex = RegExp(
    r'\b((?:25[0-5]|2[0-4]\d|1?\d?\d)(?:\.(?:25[0-5]|2[0-4]\d|1?\d?\d)){3})\b',
  );

  static const Set<String> _safeIps = {
    '127.0.0.1',
    '0.0.0.0',
    '1.1.1.1',
    '1.0.0.1',
    '8.8.8.8',
    '8.8.4.4',
    '223.5.5.5',
    '223.6.6.6',
    '119.29.29.29',
  };

  static const Set<String> _safePublicHosts = {
    'www.gstatic.com',
    'connectivitycheck.gstatic.com',
    'cp.cloudflare.com',
    'challenges.cloudflare.com',
    'cloudflare-dns.com',
    'dns.google',
    'captive.apple.com',
    'mclash.morewater.top',
  };

  static bool _isSafeDiagnosticIp(String ip) {
    if (_safeIps.contains(ip)) return true;
    if (ip.startsWith('127.') ||
        ip.startsWith('198.18.') ||
        ip.startsWith('198.19.') ||
        ip.startsWith('172.19.') ||
        ip.startsWith('10.') ||
        ip.startsWith('192.168.')) {
      return true;
    }
    return false;
  }

  static String redactSensitiveText(String input) {
    if (input.isEmpty) return input;
    var out = input.replaceAllMapped(_urlRegex, (m) {
      final scheme = (m.group(1) ?? 'https').toLowerCase();
      final hostPort = m.group(2) ?? '';
      final rest = m.group(3) ?? '';
      final lowerHostPort = hostPort.toLowerCase();
      final bareHost = lowerHostPort.split(':').first;
      final isHttp = scheme == 'http' || scheme == 'https';
      if (!isHttp) {
        return '$scheme://<REDACTED_ENDPOINT>';
      }
      if (!m.group(0)!.contains('@') && _safePublicHosts.contains(bareHost)) {
        return m.group(0)!;
      }
      if (!m.group(0)!.contains('@') &&
          (bareHost == '127.0.0.1' || bareHost == 'localhost')) {
        if (rest.isEmpty || rest == '/') {
          return '$scheme://$hostPort$rest';
        }
        return '$scheme://$hostPort/<REDACTED_LOCAL_PATH>';
      }
      if (rest.isEmpty || rest == '/') {
        return '$scheme://<REDACTED_HOST>/';
      }
      return '$scheme://<REDACTED_HOST>/<REDACTED_SUBSCRIPTION_PATH>';
    });
    out = out.replaceAllMapped(_authHeaderRegex, (m) {
      return '${m.group(1)} <REDACTED>';
    });
    out = out.replaceAllMapped(_secretKvRegex, (m) {
      return '${m.group(1)}${m.group(2)}<REDACTED>';
    });
    out = out.replaceAll(_uuidRegex, '<REDACTED_UUID>');
    out = out.replaceAllMapped(
      _winKnownSubdirHomeRegex,
      (m) => '${m.group(1)}<USER>${m.group(3)}',
    );
    out = out.replaceAllMapped(_userHomeRegex, (m) {
      final userSeg = m.group(2) ?? '';
      if (userSeg == '<USER>') return m.group(0)!;
      return '${m.group(1)}<USER>';
    });
    out = out.replaceAllMapped(_dnsOrCertHostRegex, (m) {
      final host = (m.group(2) ?? '').toLowerCase();
      if (_safePublicHosts.contains(host) || host == 'localhost') {
        return m.group(0)!;
      }
      return '${m.group(1)} <REDACTED_HOST>';
    });
    out = out.replaceAllMapped(_bareHostPortRegex, (m) {
      final host = (m.group(1) ?? '').toLowerCase();
      final port = m.group(2) ?? '';
      if (_safePublicHosts.contains(host) || host == 'localhost') {
        return m.group(0)!;
      }
      return '<REDACTED_HOST>:$port';
    });
    out = out.replaceAllMapped(_ipv4Regex, (m) {
      final ip = m.group(1)!;
      return _isSafeDiagnosticIp(ip) ? ip : '<REDACTED_IP>';
    });
    out = out.replaceAllMapped(_ipv6Regex, (m) {
      final ip = m.group(0)!.toLowerCase();
      if (ip == '::' ||
          ip == '::1' ||
          ip.startsWith('fe80:') ||
          ip.startsWith('fc') ||
          ip.startsWith('fd')) {
        return m.group(0)!;
      }
      return '<REDACTED_IPV6>';
    });
    return out;
  }
}

final serviceLogBuffer = ServiceLogBuffer.instance;

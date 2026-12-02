import 'dart:collection';

import 'package:fl_clash/enum/enum.dart';
import 'package:flutter/foundation.dart';

enum ServiceLogSource {
  app('客户端'),
  core('代理内核'),
  ipc('IPC通道'),
  privilege('特权守护'),
  tun('深度TUN');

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

  ServiceLogBuffer({this.maxEntries = 800});

  List<ServiceLogEntry> get entries => List<ServiceLogEntry>.unmodifiable(_queue);

  int get length => _queue.length;

  int get problemCount => _queue.where((e) => e.isProblem).length;

  ServiceLogEntry? get latestProblem {
    for (final entry in _queue.toList().reversed) {
      if (entry.isProblem) return entry;
    }
    return null;
  }

  void record(
    String message, {
    LogLevel level = LogLevel.info,
    ServiceLogSource? source,
    DateTime? timestamp,
  }) {
    final trimmed = message.trim();
    if (trimmed.isEmpty) return;
    final resolvedSource = source ?? classifySource(trimmed);
    final entry = ServiceLogEntry(
      timestamp: timestamp ?? DateTime.now(),
      level: level,
      source: resolvedSource,
      message: trimmed,
    );
    _queue.addLast(entry);
    while (_queue.length > maxEntries) {
      _queue.removeFirst();
    }
    _scheduleNotify();
  }

  void clear() {
    _queue.clear();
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

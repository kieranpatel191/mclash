import 'dart:convert';
import 'dart:io' show InternetAddress;

import 'package:fl_clash/custom/ai_shield/ai_shield_models.dart';
import 'package:fl_clash/custom/smart_proxy/smart_proxy.dart';
import 'package:fl_clash/models/models.dart';

/// 输入内容智能分类结果：自动识别用户粘贴的是「独立家宽/单节点」还是「整份机场订阅链接」。
enum AiParsedInputKind {
  customProxy,
  subscriptionUrl,
  invalid,
}

class AiCustomProxyParseResult {
  final AiParsedInputKind kind;
  final AiCustomProxyEntry? entry;
  final String? subscriptionUrl;
  final String? errorMessage;
  final bool suggestedRelayViaDaily;
  final String? inferredCountryCode;

  const AiCustomProxyParseResult._({
    required this.kind,
    this.entry,
    this.subscriptionUrl,
    this.errorMessage,
    this.suggestedRelayViaDaily = false,
    this.inferredCountryCode,
  });

  factory AiCustomProxyParseResult.proxy(
    AiCustomProxyEntry entry, {
    required bool suggestedRelayViaDaily,
    String? inferredCountryCode,
  }) => AiCustomProxyParseResult._(
    kind: AiParsedInputKind.customProxy,
    entry: entry,
    suggestedRelayViaDaily: suggestedRelayViaDaily,
    inferredCountryCode: inferredCountryCode,
  );

  factory AiCustomProxyParseResult.subscription(String url) =>
      AiCustomProxyParseResult._(
        kind: AiParsedInputKind.subscriptionUrl,
        subscriptionUrl: url,
      );

  factory AiCustomProxyParseResult.error(String message) =>
      AiCustomProxyParseResult._(
        kind: AiParsedInputKind.invalid,
        errorMessage: message,
      );
}

const Set<String> _kReservedMihomoNames = {
  'DIRECT',
  'REJECT',
  'REJECT-DROP',
  'COMPATIBLE',
  'PASS',
  'PASS-RULE',
  'GLOBAL',
};

const Set<String> _kAllowedLeafTypes = {
  'socks5',
  'http',
  'ss',
  'ssr',
  'vmess',
  'vless',
  'trojan',
  'hysteria',
  'hysteria2',
  'tuic',
  'anytls',
  'wireguard',
  'ssh',
};

const Set<String> _kSupportedSsCiphers = {
  'aes-128-gcm',
  'aes-192-gcm',
  'aes-256-gcm',
  'aes-128-ccm',
  'aes-192-ccm',
  'aes-256-ccm',
  'aes-128-gcm-siv',
  'aes-256-gcm-siv',
  'chacha20-ietf-poly1305',
  'xchacha20-ietf-poly1305',
  '2022-blake3-aes-128-gcm',
  '2022-blake3-aes-256-gcm',
  '2022-blake3-chacha20-poly1305',
  'aes-128-ctr',
  'aes-192-ctr',
  'aes-256-ctr',
  'aes-128-cfb',
  'aes-192-cfb',
  'aes-256-cfb',
  'chacha20-ietf',
  'xchacha20',
  'rc4-md5',
};

const Map<String, String> kAiSupportedCountryLabels = {
  'US': '美国',
  'JP': '日本',
  'SG': '新加坡',
  'GB': '英国',
  'DE': '德国',
  'NL': '荷兰',
  'CA': '加拿大',
  'AU': '澳大利亚',
  'KR': '韩国',
  'TW': '台湾',
};

final RegExp _ipv4Pattern = RegExp(
  r'\b(?:\d{1,3}\.){3}\d{1,3}(?::\d{1,5})?\b',
);
final RegExp _ipv6BracketPattern = RegExp(r'\[[0-9a-fA-F:]+\](?::\d{1,5})?');
final RegExp _ipv6BarePattern = RegExp(
  r'(?<![0-9A-Za-z:])(?:(?:[0-9a-fA-F]{1,4}:){7}[0-9a-fA-F]{1,4}|(?:[0-9a-fA-F]{1,4}:){1,6}:[0-9a-fA-F]{1,4}|(?:[0-9a-fA-F]{1,4}:){1,5}(?::[0-9a-fA-F]{1,4}){1,2}|(?:[0-9a-fA-F]{1,4}:){1,4}(?::[0-9a-fA-F]{1,4}){1,3}|(?:[0-9a-fA-F]{1,4}:){1,3}(?::[0-9a-fA-F]{1,4}){1,4}|(?:[0-9a-fA-F]{1,4}:){1,2}(?::[0-9a-fA-F]{1,4}){1,5}|[0-9a-fA-F]{1,4}:(?:(?::[0-9a-fA-F]{1,4}){1,6})|:(?:(?::[0-9a-fA-F]{1,4}){1,7}|:)|(?:[0-9a-fA-F]{1,4}:){1,7}:)(?:%[0-9A-Za-z._-]+)?(?![0-9a-fA-F]|:)',
);
final RegExp _allEmojiPattern = RegExp(
  r'[\u{1F1E6}-\u{1F1FF}\u{1F300}-\u{1FAFF}\u{2600}-\u{27BF}\u{FE00}-\u{FE0F}\u{200D}]',
  unicode: true,
);

/// 剥离首尾可能的 IPv6 方括号，防止 Mihomo `net.JoinHostPort` 生成 `[[::1]]:port` 非法地址。
String normalizeProxyServerHost(String raw) {
  return raw.trim().replaceAll(RegExp(r'^\[+|\]+$'), '').trim();
}

/// 脱敏展示代理端点（绝不在 UI 上裸露完整 IP 或账密）。
String maskProxyEndpoint(String server, int port, {bool hasAuth = false}) {
  final host = normalizeProxyServerHost(server);
  String maskedHost;
  final ipv4Parts = host.split('.');
  if (ipv4Parts.length == 4 &&
      ipv4Parts.every((s) => int.tryParse(s) != null)) {
    maskedHost = '${ipv4Parts[0]}.${ipv4Parts[1]}.*.*';
  } else if (host.contains(':')) {
    final segs = host.split(':').where((s) => s.isNotEmpty).toList();
    maskedHost = segs.length >= 2 ? '${segs[0]}:${segs[1]}:*' : 'IPv6:*';
  } else {
    final labels = host.split('.').where((s) => s.isNotEmpty).toList();
    if (labels.length >= 2) {
      maskedHost = '*.${labels.sublist(labels.length - 2).join('.')}';
    } else {
      maskedHost = host;
    }
  }
  final authTag = hasAuth ? ' · 含认证' : '';
  return '$maskedHost:$port$authTag';
}

/// 协议人类可读短标签。
String protocolDisplayLabel(String protocol) {
  switch (protocol.toLowerCase()) {
    case 'socks5':
      return 'Socks5 家宽/代理';
    case 'http':
      return 'HTTP/HTTPS 代理';
    case 'anytls':
      return 'AnyTLS 专线';
    case 'vless':
      return 'VLESS 节点';
    case 'vmess':
      return 'VMess 节点';
    case 'hysteria2':
      return 'Hysteria2 节点';
    case 'trojan':
      return 'Trojan 节点';
    case 'ss':
      return 'Shadowsocks 节点';
    case 'tuic':
      return 'TUIC 节点';
    default:
      return protocol.toUpperCase();
  }
}

/// 净化节点显示名：剔除明文 IPv4/IPv6、全量 Emoji 与保留字，保证首页与仪表盘零 IP 裸露、零命名冲突。
String sanitizeCustomProxyDisplayName({
  required String? rawRemark,
  required String protocol,
  required String countryCode,
  Set<String> existingNames = const {},
}) {
  var cleaned = _safePercentDecode((rawRemark ?? '').trim());
  cleaned = cleaned
      .replaceAll(_ipv6BracketPattern, '')
      .replaceAll(_ipv6BarePattern, '')
      .replaceAll(_ipv4Pattern, '')
      .replaceAll(_allEmojiPattern, '')
      .replaceAll(RegExp(r'\s+'), ' ')
      .replaceAll(RegExp(r'^[\s\-_·|:]+|[\s\-_·|:]+$'), '')
      .trim();

  final upperCode = countryCode.trim().toUpperCase();
  final countryLabel = kAiSupportedCountryLabels[upperCode] ?? upperCode;
  final protoShort = switch (protocol.toLowerCase()) {
    'socks5' => 'Socks5',
    'http' => 'HTTP',
    'anytls' => 'AnyTLS',
    'hysteria2' => 'Hy2',
    'vless' => 'VLESS',
    'vmess' => 'VMess',
    'trojan' => 'Trojan',
    'ss' => 'SS',
    'tuic' => 'TUIC',
    _ => protocol.toUpperCase(),
  };

  if (cleaned.isEmpty ||
      _kReservedMihomoNames.contains(cleaned.toUpperCase())) {
    cleaned = '$countryLabel独立家宽 · $protoShort';
  }

  var candidate = cleaned;
  var suffix = 2;
  while (existingNames.contains(candidate) ||
      _kReservedMihomoNames.contains(candidate.toUpperCase())) {
    candidate = '$cleaned #$suffix';
    suffix++;
  }
  return candidate;
}

/// 判断一段输入是否明显是「机场订阅链接」而非单条 HTTP/HTTPS 代理。
bool looksLikeSubscriptionUrl(String raw) {
  final text = _stripShellWrapper(raw);
  if (!text.startsWith('http://') && !text.startsWith('https://')) {
    return false;
  }
  // 兼容商家面板导出的 `http://ip:port:user:pass` 四段混合串 -> 属于代理而非订阅
  final afterScheme = text.substring(text.indexOf('://') + 3);
  if (!afterScheme.contains('/') &&
      !afterScheme.contains('@') &&
      afterScheme.split(':').length >= 4) {
    return false;
  }
  final uri = Uri.tryParse(text);
  if (uri == null || uri.host.isEmpty) return false;
  if (uri.userInfo.isNotEmpty) {
    return false;
  }
  final lowerPath = uri.path.toLowerCase();
  final lowerQuery = uri.query.toLowerCase();
  if (lowerQuery.isNotEmpty || (lowerPath.isNotEmpty && lowerPath != '/')) {
    return true;
  }
  if (!uri.hasPort) return true;
  return false;
}

bool _isLocalLoopbackHost(String host) {
  final h = normalizeProxyServerHost(host).toLowerCase();
  if (h == 'localhost' ||
      h == '0.0.0.0' ||
      h == '::' ||
      h == '::1' ||
      h.startsWith('127.') ||
      h.startsWith('::ffff:127.')) {
    return true;
  }
  final parsedIp = InternetAddress.tryParse(h);
  return parsedIp?.isLoopback == true;
}

String _stripShellWrapper(String input) {
  var text = input.trim();
  final exportMatch = RegExp(
    r'^(?:export\s+)?(?:https?_proxy|all_proxy)\s*=\s*(.+)$',
    caseSensitive: false,
  ).firstMatch(text);
  if (exportMatch != null) {
    text = exportMatch.group(1)!.trim();
  } else {
    final curlProxyMatch = RegExp(
      r'(?:^|\s)(?:-x|--proxy)\s+([^\s]+)',
      caseSensitive: false,
    ).firstMatch(text);
    if (curlProxyMatch != null) {
      text = curlProxyMatch.group(1)!.trim();
    }
  }
  if ((text.startsWith('"') && text.endsWith('"')) ||
      (text.startsWith("'") && text.endsWith("'"))) {
    text = text.substring(1, text.length - 1).trim();
  }
  return text;
}

/// 供「分栏填 IP 账密」模式一键从剪贴板智能拆解填入 4 个输入框。
({
  String protocol,
  String server,
  String port,
  String username,
  String password,
  String remark,
})? extractCredentialsForForm(String rawInput) {
  final res = parseAiCustomProxyInput(
    rawInput,
    forbiddenLocalPort: -1,
    hasSubscriptionRelayAvailable: false,
  );
  final entry = res.entry;
  if (entry == null) return null;
  if (entry.protocol != 'socks5' && entry.protocol != 'http') return null;
  final cfg = entry.proxyConfig;
  final isHttps = entry.protocol == 'http' && cfg['tls'] == true;
  return (
    protocol: isHttps ? 'https' : entry.protocol,
    server: '${cfg['server'] ?? ''}',
    port: '${cfg['port'] ?? ''}',
    username: '${cfg['username'] ?? ''}',
    password: '${cfg['password'] ?? ''}',
    remark: entry.name,
  );
}

/// 解析用户粘贴的任意常见代理格式（静态家宽多行/单行账密 / Socks5 / HTTP / AnyTLS / VLESS / VMess / Hy2 / Trojan / SS / TUIC / Clash YAML/JSON）。
AiCustomProxyParseResult parseAiCustomProxyInput(
  String rawInput, {
  String defaultShorthandProtocol = 'socks5',
  String? customNameOverride,
  String? countryCodeOverride,
  bool? relayViaDailyOverride,
  bool hasSubscriptionRelayAvailable = true,
  int forbiddenLocalPort = 27890,
  int? forbiddenMixedPort,
  Set<int> extraForbiddenLocalPorts = const {},
  Set<String> existingNames = const {},
  String? stableIdOverride,
}) {
  final cleaned = _stripShellWrapper(rawInput);
  if (cleaned.isEmpty) {
    return AiCustomProxyParseResult.error('请粘贴家宽代理地址、单条节点链接，或填入 IP 与端口');
  }

  final lines = cleaned
      .split(RegExp(r'\r?\n'))
      .map((l) => l.trim())
      .where((l) => l.isNotEmpty && !l.startsWith('#') && !l.startsWith('//'))
      .toList();
  if (lines.isEmpty) {
    return AiCustomProxyParseResult.error('未识别到有效代理内容');
  }

  // 1) 若整体是单对象 JSON / Clash YAML 块（含缩进嵌套字典），优先走缩进感知结构化解析，避免嵌套 Host: 被误判为商家标签块
  final looksLikeClashYamlWithServer =
      lines.any(
        (l) => RegExp(r'^-?\s*type\s*:', caseSensitive: false).hasMatch(l),
      ) &&
      lines.any(
        (l) => RegExp(r'^-?\s*server\s*:', caseSensitive: false).hasMatch(l),
      );
  if (cleaned.startsWith('{') ||
      cleaned.startsWith('- {') ||
      looksLikeClashYamlWithServer) {
    return _parseStructuredMapInput(
      cleaned,
      customNameOverride: customNameOverride,
      countryCodeOverride: countryCodeOverride,
      relayViaDailyOverride: relayViaDailyOverride,
      hasSubscriptionRelayAvailable: hasSubscriptionRelayAvailable,
      forbiddenLocalPort: forbiddenLocalPort,
      forbiddenMixedPort: forbiddenMixedPort,
      extraForbiddenLocalPorts: extraForbiddenLocalPorts,
      existingNames: existingNames,
      stableIdOverride: stableIdOverride,
    );
  }

  // 2) 识别商家后台常见的多行中文/英文标签粘贴（如 `IP: 1.2.3.4\n端口: 5868\n账号: u\n密码: p`）
  final vendorKv = _tryParseVendorLabeledBlock(
    lines,
    defaultProtocol: defaultShorthandProtocol,
  );
  if (vendorKv != null) {
    return _finalizeParsedEntry(
      proxyMap: vendorKv.proxy!,
      rawRemark: vendorKv.remark,
      hasAuth: vendorKv.hasAuth,
      customNameOverride: customNameOverride,
      countryCodeOverride: countryCodeOverride,
      relayViaDailyOverride: relayViaDailyOverride,
      hasSubscriptionRelayAvailable: hasSubscriptionRelayAvailable,
      forbiddenLocalPort: forbiddenLocalPort,
      forbiddenMixedPort: forbiddenMixedPort,
      extraForbiddenLocalPorts: extraForbiddenLocalPorts,
      existingNames: existingNames,
      stableIdOverride: stableIdOverride,
    );
  }

  // 2b) 兜底不完整 Clash YAML 块（含 type: 但缺 server: 时走结构化报错）
  if (lines.any(
    (l) => RegExp(r'^-?\s*type\s*:', caseSensitive: false).hasMatch(l),
  )) {
    return _parseStructuredMapInput(
      cleaned,
      customNameOverride: customNameOverride,
      countryCodeOverride: countryCodeOverride,
      relayViaDailyOverride: relayViaDailyOverride,
      hasSubscriptionRelayAvailable: hasSubscriptionRelayAvailable,
      forbiddenLocalPort: forbiddenLocalPort,
      forbiddenMixedPort: forbiddenMixedPort,
      extraForbiddenLocalPorts: extraForbiddenLocalPorts,
      existingNames: existingNames,
      stableIdOverride: stableIdOverride,
    );
  }

  // 3) 逐行扫描（兼容第 1 行是「美国静态住宅：」说明文字、第 2 行才是代理地址的复制场景）
  String? headerRemarkHint;
  String? lastSpecificError;

  for (final rawLine in lines) {
    var candidateLine = _stripShellWrapper(rawLine);
    if (!candidateLine.contains('://') && !candidateLine.contains(':')) {
      final decoded = _tryDecodeBase64Utf8(candidateLine);
      if (decoded != null && decoded.contains('://')) {
        final decodedLines = decoded
            .split(RegExp(r'\r?\n'))
            .map((l) => l.trim())
            .where((l) => l.isNotEmpty)
            .toList();
        if (decodedLines.isNotEmpty) {
          candidateLine = decodedLines.first;
        }
      }
    }

    if (looksLikeSubscriptionUrl(candidateLine)) {
      return AiCustomProxyParseResult.subscription(candidateLine);
    }

    _InternalParseOut attempt;
    final sanitizedCandidate = candidateLine
        .replaceAll(RegExp(r'\s*://\s*'), '://')
        .replaceAll(RegExp(r'\s*@\s*'), '@');
    if (sanitizedCandidate.contains('://')) {
      attempt = _parseSchemeUri(sanitizedCandidate);
    } else {
      attempt = _parseResidentialShorthand(
        sanitizedCandidate,
        defaultProtocol: defaultShorthandProtocol,
      );
    }

    if (attempt.proxy != null) {
      final mergedRemark =
          (attempt.remark != null && attempt.remark!.trim().isNotEmpty)
          ? attempt.remark
          : headerRemarkHint;
      return _finalizeParsedEntry(
        proxyMap: attempt.proxy!,
        rawRemark: mergedRemark,
        hasAuth: attempt.hasAuth,
        customNameOverride: customNameOverride,
        countryCodeOverride: countryCodeOverride,
        relayViaDailyOverride: relayViaDailyOverride,
        hasSubscriptionRelayAvailable: hasSubscriptionRelayAvailable,
        forbiddenLocalPort: forbiddenLocalPort,
        forbiddenMixedPort: forbiddenMixedPort,
        extraForbiddenLocalPorts: extraForbiddenLocalPorts,
        existingNames: existingNames,
        stableIdOverride: stableIdOverride,
      );
    }

    if (attempt.error != null) {
      lastSpecificError = attempt.error;
    }
    headerRemarkHint ??= rawLine.replaceAll(RegExp(r'[:：]\s*$'), '').trim();
  }

  return AiCustomProxyParseResult.error(
    lastSpecificError ??
        '未能识别该格式。支持 IP:端口:账号:密码、socks5://、http://、anytls://、vless://、hy2://、vmess://、trojan://、ss://',
  );
}

/// 表单模式构建单条静态家宽代理（供不习惯拼 URI 的用户直接填 4 个框）。
AiCustomProxyParseResult buildAiCustomProxyFromFields({
  required String protocol,
  required String server,
  required String portText,
  String username = '',
  String password = '',
  String customName = '',
  String? countryCodeOverride,
  bool? relayViaDailyOverride,
  bool hasSubscriptionRelayAvailable = true,
  int forbiddenLocalPort = 27890,
  int? forbiddenMixedPort,
  Set<int> extraForbiddenLocalPorts = const {},
  Set<String> existingNames = const {},
  String? stableIdOverride,
}) {
  final cleanHost = normalizeProxyServerHost(server);
  if (cleanHost.isEmpty) {
    return AiCustomProxyParseResult.error('请填写代理服务器地址（IP 或域名）');
  }
  final port = int.tryParse(portText.trim());
  if (port == null || port < 1 || port > 65535) {
    return AiCustomProxyParseResult.error('端口号需在 1 ~ 65535 之间');
  }
  final normalizedProto = protocol.trim().toLowerCase();
  final isHttps = normalizedProto == 'https';
  final mihomoType = (normalizedProto == 'http' || isHttps) ? 'http' : 'socks5';
  final user = username.trim();
  final pass = password;
  final map = <String, dynamic>{
    'type': mihomoType,
    'server': cleanHost,
    'port': port,
    if (user.isNotEmpty) 'username': user,
    if (pass.isNotEmpty) 'password': pass,
    if (mihomoType == 'socks5') 'udp': false,
    if (isHttps) 'tls': true,
    'skip-cert-verify': true,
  };
  return _finalizeParsedEntry(
    proxyMap: map,
    rawRemark: customName,
    hasAuth: user.isNotEmpty || pass.isNotEmpty,
    customNameOverride: customName,
    countryCodeOverride: countryCodeOverride,
    relayViaDailyOverride: relayViaDailyOverride,
    hasSubscriptionRelayAvailable: hasSubscriptionRelayAvailable,
    forbiddenLocalPort: forbiddenLocalPort,
    forbiddenMixedPort: forbiddenMixedPort,
    extraForbiddenLocalPorts: extraForbiddenLocalPorts,
    existingNames: existingNames,
    stableIdOverride: stableIdOverride,
  );
}

AiCustomProxyParseResult _finalizeParsedEntry({
  required Map<String, dynamic> proxyMap,
  required String? rawRemark,
  required bool hasAuth,
  required String? customNameOverride,
  required String? countryCodeOverride,
  required bool? relayViaDailyOverride,
  required bool hasSubscriptionRelayAvailable,
  required int forbiddenLocalPort,
  required int? forbiddenMixedPort,
  required Set<int> extraForbiddenLocalPorts,
  required Set<String> existingNames,
  required String? stableIdOverride,
}) {
  final server = normalizeProxyServerHost('${proxyMap['server'] ?? ''}');
  final port = int.tryParse('${proxyMap['port'] ?? ''}');
  final type = proxyMap['type']?.toString().trim().toLowerCase() ?? '';
  if (server.isEmpty || port == null || port < 1 || port > 65535) {
    return AiCustomProxyParseResult.error('代理服务器地址或端口无效（端口范围 1~65535）');
  }
  if (!_kAllowedLeafTypes.contains(type)) {
    return AiCustomProxyParseResult.error('不支持将该类型（$type）作为独立出口节点');
  }

  // 协议关键字段预校验：防止非法加密算法或空 UUID 写入 Mihomo 导致整份配置加载失败。
  if (type == 'ss') {
    final cipher = '${proxyMap['cipher'] ?? ''}'.trim().toLowerCase();
    if (!_kSupportedSsCiphers.contains(cipher)) {
      return AiCustomProxyParseResult.error(
        '不支持的 Shadowsocks 加密方式（$cipher），请检查分享链接是否完整',
      );
    }
  } else if (type == 'vless' || type == 'vmess') {
    final uuid = '${proxyMap['uuid'] ?? ''}'.trim();
    if (uuid.length < 8) {
      return AiCustomProxyParseResult.error('${type.toUpperCase()} 节点缺少有效的 UUID');
    }
  }

  final blockedPorts = <int>{
    if (forbiddenLocalPort > 0) forbiddenLocalPort,
    if (forbiddenMixedPort != null && forbiddenMixedPort > 0) forbiddenMixedPort,
    for (final p in extraForbiddenLocalPorts)
      if (p > 0) p,
  };
  if (_isLocalLoopbackHost(server) && blockedPorts.contains(port)) {
    return AiCustomProxyParseResult.error(
      '该地址（$server:$port）是 Mclash 自身的本地监听端口，请填写外部家宽或节点地址',
    );
  }

  final decodedRemark = _safePercentDecode(rawRemark ?? '');
  final decodedCustomName = _safePercentDecode(customNameOverride ?? '');
  final inferredCountry =
      inferSmartProxyCountryCode(decodedRemark) ??
      inferSmartProxyCountryCode(decodedCustomName);

  // 安全红线：只要备注或原链接本身指向 HK/CN/RU 等受限地区，即使手动选了其它国家标签也一律拦截！
  if (inferredCountry != null && isAiSupportedRegion(inferredCountry) == false) {
    return AiCustomProxyParseResult.error(
      '检测到该节点属于受限地区（${inferredCountry.toUpperCase()}，如 HK/CN/RU），AI 护航仅允许绑定美/日/新/英等合规地区代理',
    );
  }

  final resolvedCountry =
      (countryCodeOverride?.trim().isNotEmpty == true
          ? countryCodeOverride!.trim().toUpperCase()
          : (inferredCountry?.toUpperCase() ?? 'US'));
  if (isAiSupportedRegion(resolvedCountry) == false) {
    return AiCustomProxyParseResult.error(
      'AI 护航严禁绑定受限地区（$resolvedCountry，如 HK/CN/RU），请更换美/日/新/英等合规地区代理',
    );
  }

  final effectiveRemark =
      customNameOverride != null && customNameOverride.trim().isNotEmpty
      ? customNameOverride.trim()
      : rawRemark;
  final displayName = sanitizeCustomProxyDisplayName(
    rawRemark: effectiveRemark,
    protocol: type,
    countryCode: resolvedCountry,
    existingNames: existingNames,
  );

  // 仅当本机已导入有效日常订阅时，才对纯 Socks5/HTTP 家宽默认推荐开启前置中转；0 订阅用户默认直连，绝不触发空 Relay 死锁。
  final suggestedRelay =
      hasSubscriptionRelayAvailable && (type == 'socks5' || type == 'http');
  final relayViaDaily = relayViaDailyOverride ?? suggestedRelay;

  final normalizedMap = Map<String, dynamic>.from(proxyMap)
    ..['name'] = displayName
    ..['server'] = server
    ..['port'] = port
    ..remove('dialer-proxy');

  final nowMs = DateTime.now().millisecondsSinceEpoch;
  final idSeed =
      '$type|$server|$port|${normalizedMap['username'] ?? normalizedMap['uuid'] ?? ''}|$nowMs';
  final id =
      (stableIdOverride != null && stableIdOverride.trim().isNotEmpty)
      ? stableIdOverride.trim()
      : 'ai-custom-${idSeed.hashCode.abs().toRadixString(36)}-$nowMs';

  return AiCustomProxyParseResult.proxy(
    AiCustomProxyEntry(
      id: id,
      name: displayName,
      protocol: type,
      countryCode: resolvedCountry,
      relayViaDailyProxy: relayViaDaily,
      proxyConfig: normalizedMap,
      endpointHint: maskProxyEndpoint(server, port, hasAuth: hasAuth),
      createdAtMs: nowMs,
    ),
    suggestedRelayViaDaily: suggestedRelay,
    inferredCountryCode: inferredCountry?.toUpperCase(),
  );
}

class _InternalParseOut {
  final Map<String, dynamic>? proxy;
  final String? remark;
  final bool hasAuth;
  final String? error;

  const _InternalParseOut({
    this.proxy,
    this.remark,
    this.hasAuth = false,
    this.error,
  });
}

/// 识别商家后台复制的多行键值文本，如：
/// `IP: 154.23.45.67\n端口: 5868\n账号: user\n密码: pass`
_InternalParseOut? _tryParseVendorLabeledBlock(
  List<String> lines, {
  required String defaultProtocol,
}) {
  if (lines.length < 2) return null;
  String? host;
  int? port;
  String username = '';
  String password = '';
  String? proto;
  String? remark;

  for (final line in lines) {
    final match = RegExp(r'^([^:：=]{1,18})\s*[:：=]\s*(.+)$').firstMatch(line);
    if (match == null) continue;
    final k = match.group(1)!.trim().toLowerCase();
    final v = match.group(2)!.trim();
    if (v.isEmpty) continue;

    if (const {
      'ip',
      'host',
      'server',
      'hostname',
      'address',
      '地址',
      '服务器',
      '主机',
      '代理地址',
      'ip地址',
    }.contains(k)) {
      final hp = _splitHostAndPort(v);
      if (hp != null) {
        host = hp.$1;
        port ??= hp.$2;
      } else {
        host = normalizeProxyServerHost(v);
      }
    } else if (const {'port', '端口', '端口号'}.contains(k)) {
      port = int.tryParse(v);
    } else if (const {
      'user',
      'username',
      'login',
      'account',
      '账号',
      '用户名',
      '账户',
      '帐号',
    }.contains(k)) {
      username = v;
    } else if (const {'pass', 'password', 'pwd', '密码', '密钥'}.contains(k)) {
      password = v;
    } else if (const {'protocol', 'proto', '协议', '类型'}.contains(k)) {
      final vl = v.toLowerCase();
      if (vl.contains('http') && vl.contains('s')) {
        proto = 'https';
      } else if (vl.contains('http')) {
        proto = 'http';
      } else if (vl.contains('socks')) {
        proto = 'socks5';
      }
    } else if (const {'remark', 'remarks', 'name', '备注', '名称', '地区'}.contains(k)) {
      remark = v;
    }
  }

  if (host == null || host.isEmpty || port == null || port < 1 || port > 65535) {
    return null;
  }
  final resolvedProto = (proto ?? defaultProtocol).toLowerCase();
  final isHttps = resolvedProto == 'https';
  final mihomoType = (resolvedProto == 'http' || isHttps) ? 'http' : 'socks5';
  return _InternalParseOut(
    proxy: <String, dynamic>{
      'type': mihomoType,
      'server': host,
      'port': port,
      if (username.isNotEmpty) 'username': username,
      if (password.isNotEmpty) 'password': password,
      if (mihomoType == 'socks5') 'udp': false,
      if (isHttps) 'tls': true,
      'skip-cert-verify': true,
    },
    remark: remark,
    hasAuth: username.isNotEmpty || password.isNotEmpty,
  );
}

/// 处理密码中含有未转义 `@` 或 `/`（如 SS-2022 Base64 密钥）的分享链接：
/// 严格先剥离 `#` 与 `?`，再按最后一个 `@` 定位 userinfo，仅在 `lastAt` 之后查找路径 `/`！
Uri? _parseLenientProxyUri(String line) {
  final schemeIdx = line.indexOf('://');
  if (schemeIdx <= 0) return null;
  final scheme = line.substring(0, schemeIdx).toLowerCase();
  var rest = line.substring(schemeIdx + 3);

  String fragment = '';
  final hashIdx = rest.indexOf('#');
  if (hashIdx >= 0) {
    fragment = rest.substring(hashIdx + 1);
    rest = rest.substring(0, hashIdx);
  }

  String queryPart = '';
  final qIdx = rest.indexOf('?');
  if (qIdx >= 0) {
    queryPart = rest.substring(qIdx);
    rest = rest.substring(0, qIdx);
  }

  final lastAt = rest.lastIndexOf('@');
  String rawUserInfo = '';
  String hostAndPath = rest;
  if (lastAt > 0) {
    rawUserInfo = rest.substring(0, lastAt);
    hostAndPath = rest.substring(lastAt + 1);
  }

  String pathPart = '';
  String hostPort = hostAndPath;
  final slashIdx = hostAndPath.indexOf('/');
  if (slashIdx >= 0) {
    pathPart = hostAndPath.substring(slashIdx);
    hostPort = hostAndPath.substring(0, slashIdx);
  }

  String rebuiltAuthority;
  if (rawUserInfo.isNotEmpty) {
    final colonIdx = rawUserInfo.indexOf(':');
    if (colonIdx >= 0) {
      final u = Uri.encodeComponent(
        _safePercentDecode(rawUserInfo.substring(0, colonIdx)),
      );
      final p = Uri.encodeComponent(
        _safePercentDecode(rawUserInfo.substring(colonIdx + 1)),
      );
      rebuiltAuthority = '$u:$p@$hostPort';
    } else {
      final u = Uri.encodeComponent(_safePercentDecode(rawUserInfo));
      rebuiltAuthority = '$u@$hostPort';
    }
  } else {
    rebuiltAuthority = hostPort;
  }

  final fragPart = fragment.isNotEmpty
      ? '#${Uri.encodeComponent(_safePercentDecode(fragment))}'
      : '';
  return Uri.tryParse(
    '$scheme://$rebuiltAuthority$pathPart$queryPart$fragPart',
  );
}

String _safePercentDecode(String s) {
  try {
    return Uri.decodeComponent(s);
  } catch (_) {
    return s;
  }
}

String? _tryDecodeBase64Utf8(String raw) {
  var normalized = raw.trim().replaceAll('-', '+').replaceAll('_', '/');
  final mod = normalized.length % 4;
  if (mod == 2) {
    normalized += '==';
  } else if (mod == 3) {
    normalized += '=';
  } else if (mod == 1) {
    return null;
  }
  try {
    return utf8.decode(base64.decode(normalized));
  } catch (_) {
    return null;
  }
}

bool _parseBoolParam(String? v) {
  if (v == null) return false;
  final lower = v.trim().toLowerCase();
  return lower == '1' || lower == 'true' || lower == 'yes';
}

(String, String) _extractUserPass(Uri uri) {
  final rawUserInfo = uri.userInfo;
  if (rawUserInfo.isEmpty) return ('', '');
  final colonIdx = rawUserInfo.indexOf(':');
  if (colonIdx >= 0) {
    return (
      _safePercentDecode(rawUserInfo.substring(0, colonIdx)),
      _safePercentDecode(rawUserInfo.substring(colonIdx + 1)),
    );
  }
  final decodedSingle = _safePercentDecode(rawUserInfo);
  final b64 = _tryDecodeBase64Utf8(decodedSingle);
  if (b64 != null && b64.contains(':')) {
    final idx = b64.indexOf(':');
    return (b64.substring(0, idx), b64.substring(idx + 1));
  }
  return (decodedSingle, '');
}

_InternalParseOut _parseResidentialShorthand(
  String line, {
  required String defaultProtocol,
}) {
  String working = line.trim();
  String? remark;
  final hashIdx = working.indexOf('#');
  if (hashIdx >= 0) {
    remark = _safePercentDecode(working.substring(hashIdx + 1).trim());
    working = working.substring(0, hashIdx).trim();
  }

  final protoLower = defaultProtocol.trim().toLowerCase();
  final isHttps = protoLower == 'https';
  final mihomoType = (protoLower == 'http' || isHttps) ? 'http' : 'socks5';

  String? host;
  int? port;
  String username = '';
  String password = '';

  // 兼容商家客服常见混合格式：`154.23.45.67:5868 user pass`（冒号端口 + 空格账密）
  final mixedHostPortAuth = RegExp(
    r'^([^\s:@]+:\d{1,5})\s+(\S+)\s+(.+)$',
  ).firstMatch(working);

  // 兼容从表格/Excel 复制的 Tab 或多空格分隔 4 列：`154.23.45.67\t5868\tuser\tpass`
  if (mixedHostPortAuth != null) {
    final hp = _splitHostAndPort(mixedHostPortAuth.group(1)!);
    if (hp != null) {
      host = hp.$1;
      port = hp.$2;
      username = mixedHostPortAuth.group(2)!.trim();
      password = mixedHostPortAuth.group(3)!.trim();
    }
  } else if (!working.contains(':') && RegExp(r'\s+').hasMatch(working)) {
    final cols = working.split(RegExp(r'\s+')).where((s) => s.isNotEmpty).toList();
    if (cols.length == 2) {
      host = cols[0];
      port = int.tryParse(cols[1]);
    } else if (cols.length >= 4) {
      host = cols[0];
      port = int.tryParse(cols[1]);
      username = cols[2];
      password = cols.sublist(3).join(' ');
    }
  } else if (working.contains('@')) {
    final lastAt = working.lastIndexOf('@');
    final firstAt = working.indexOf('@');
    final rightHostPort = _splitHostAndPort(working.substring(lastAt + 1));
    if (rightHostPort != null) {
      host = rightHostPort.$1;
      port = rightHostPort.$2;
      final creds = working.substring(0, lastAt);
      final cIdx = creds.indexOf(':');
      if (cIdx >= 0) {
        username = creds.substring(0, cIdx);
        password = creds.substring(cIdx + 1);
      } else {
        username = creds;
      }
    } else {
      final leftHostPort = _splitHostAndPort(working.substring(0, firstAt));
      if (leftHostPort != null) {
        host = leftHostPort.$1;
        port = leftHostPort.$2;
        final creds = working.substring(firstAt + 1);
        final cIdx = creds.indexOf(':');
        if (cIdx >= 0) {
          username = creds.substring(0, cIdx);
          password = creds.substring(cIdx + 1);
        } else {
          username = creds;
        }
      }
    }
  } else if (working.startsWith('[')) {
    final closeBracket = working.indexOf(']');
    if (closeBracket > 1 &&
        closeBracket + 1 < working.length &&
        working[closeBracket + 1] == ':') {
      host = working.substring(1, closeBracket);
      final tailParts = working.substring(closeBracket + 2).split(':');
      port = int.tryParse(tailParts[0]);
      if (tailParts.length >= 2) username = tailParts[1].trim();
      if (tailParts.length >= 3) {
        password = tailParts.sublist(2).join(':').trim();
      }
    }
  } else {
    final parts = working.split(':');
    if (parts.length == 2) {
      host = parts[0].trim();
      port = int.tryParse(parts[1].trim());
    } else if (parts.length >= 4) {
      host = parts[0].trim();
      port = int.tryParse(parts[1].trim());
      username = parts[2].trim();
      password = parts.sublist(3).join(':').trim();
    } else if (parts.length == 3) {
      return const _InternalParseOut(
        error: '格式缺少密码段，请按 IP:端口:账号:密码 或 IP:端口 填写',
      );
    }
  }

  if (host == null ||
      host.isEmpty ||
      port == null ||
      port < 1 ||
      port > 65535) {
    return const _InternalParseOut(
      error: '无法解析该家宽地址，支持 IP:端口:账号:密码、账号:密码@IP:端口 或完整节点链接',
    );
  }

  final hasAuth = username.isNotEmpty || password.isNotEmpty;
  return _InternalParseOut(
    proxy: <String, dynamic>{
      'type': mihomoType,
      'server': host,
      'port': port,
      if (username.isNotEmpty) 'username': username,
      if (password.isNotEmpty) 'password': password,
      if (mihomoType == 'socks5') 'udp': false,
      if (isHttps) 'tls': true,
      'skip-cert-verify': true,
    },
    remark: remark,
    hasAuth: hasAuth,
  );
}

(String, int)? _splitHostAndPort(String input) {
  final s = input.trim();
  if (s.startsWith('[')) {
    final end = s.indexOf(']');
    if (end <= 1 || end + 2 > s.length || s[end + 1] != ':') return null;
    final p = int.tryParse(s.substring(end + 2));
    if (p == null || p < 1 || p > 65535) return null;
    return (s.substring(1, end), p);
  }
  final lastColon = s.lastIndexOf(':');
  if (lastColon <= 0) return null;
  final hostPart = s.substring(0, lastColon).trim();
  if (hostPart.contains(':')) return null;
  final p = int.tryParse(s.substring(lastColon + 1).trim());
  if (p == null || p < 1 || p > 65535) return null;
  return (hostPart, p);
}

_InternalParseOut _parseSchemeUri(String line) {
  final schemeIdx = line.indexOf('://');
  final scheme = line.substring(0, schemeIdx).trim().toLowerCase();
  final body = line.substring(schemeIdx + 3).trim();

  switch (scheme) {
    case 'socks':
    case 'socks5':
    case 'socks5h':
    case 'http':
    case 'https':
      // 兼容商家面板导出的混合写法：`socks5://ip:port:user:pass#备注`（无 `@`）
      final bodyNoFrag = body.contains('#')
          ? body.substring(0, body.indexOf('#'))
          : body;
      if (!bodyNoFrag.contains('@') &&
          !bodyNoFrag.contains('?') &&
          !bodyNoFrag.contains('/') &&
          !bodyNoFrag.startsWith('[') &&
          bodyNoFrag.split(':').length >= 4) {
        return _parseResidentialShorthand(
          body,
          defaultProtocol: scheme.startsWith('socks') ? 'socks5' : scheme,
        );
      }

      final uri = _parseLenientProxyUri(line);
      if (uri == null || uri.host.isEmpty) {
        return const _InternalParseOut(error: '代理链接缺少有效的服务器地址');
      }
      final port = uri.hasPort
          ? uri.port
          : (scheme == 'https' ? 443 : (scheme == 'http' ? 80 : 1080));
      final (user, pass) = _extractUserPass(uri);
      final q = uri.queryParameters;
      final isSocks = scheme.startsWith('socks');
      final useTls =
          scheme == 'https' ||
          _parseBoolParam(q['tls']) ||
          q['security']?.toLowerCase() == 'tls';
      return _InternalParseOut(
        proxy: <String, dynamic>{
          'type': isSocks ? 'socks5' : 'http',
          'server': uri.host,
          'port': port,
          if (user.isNotEmpty) 'username': user,
          if (pass.isNotEmpty) 'password': pass,
          if (isSocks) 'udp': false,
          if (useTls) 'tls': true,
          if (q['sni']?.isNotEmpty == true) 'sni': q['sni'],
          'skip-cert-verify': q.containsKey('insecure')
              ? _parseBoolParam(q['insecure'])
              : true,
        },
        remark: uri.fragment,
        hasAuth: user.isNotEmpty || pass.isNotEmpty,
      );

    case 'anytls':
      final uri = _parseLenientProxyUri(line);
      if (uri == null || uri.host.isEmpty || !uri.hasPort) {
        return const _InternalParseOut(error: 'AnyTLS 链接缺少服务器地址或端口');
      }
      final (user, pass) = _extractUserPass(uri);
      final hasTwoPart = uri.userInfo.contains(':');
      final q = uri.queryParameters;
      final alpn = q['alpn']
          ?.split(',')
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .toList();
      return _InternalParseOut(
        proxy: <String, dynamic>{
          'type': 'anytls',
          'server': uri.host,
          'port': uri.port,
          if (hasTwoPart && user.isNotEmpty) 'username': user,
          'password': hasTwoPart ? pass : user,
          if (q['sni']?.isNotEmpty == true) 'sni': q['sni'],
          if (q['hpkp']?.isNotEmpty == true) 'fingerprint': q['hpkp'],
          if (q['fp']?.isNotEmpty == true) 'client-fingerprint': q['fp'],
          if (alpn != null && alpn.isNotEmpty) 'alpn': alpn,
          'skip-cert-verify': _parseBoolParam(q['insecure']),
          'udp': true,
        },
        remark: uri.fragment,
        hasAuth: user.isNotEmpty || pass.isNotEmpty,
      );

    case 'vless':
      final uri = _parseLenientProxyUri(line);
      if (uri == null || uri.host.isEmpty || !uri.hasPort) {
        return const _InternalParseOut(error: 'VLESS 链接缺少服务器地址或端口');
      }
      final (uuid, _) = _extractUserPass(uri);
      if (uuid.isEmpty) {
        return const _InternalParseOut(error: 'VLESS 链接缺少 UUID');
      }
      final vMap = <String, dynamic>{};
      _populateVShareFields(uri, 'vless', uuid, vMap);
      final q = uri.queryParameters;
      if (q['flow']?.isNotEmpty == true) {
        vMap['flow'] = q['flow']!.toLowerCase();
      }
      if (q['encryption']?.isNotEmpty == true) {
        vMap['encryption'] = q['encryption'];
      }
      return _InternalParseOut(
        proxy: vMap,
        remark: uri.fragment,
        hasAuth: true,
      );

    case 'vmess':
      final decodedJsonStr = _tryDecodeBase64Utf8(
        body.contains('#') ? body.substring(0, body.indexOf('#')) : body,
      );
      if (decodedJsonStr != null && decodedJsonStr.trim().startsWith('{')) {
        try {
          final values = Map<String, dynamic>.from(
            jsonDecode(decodedJsonStr) as Map,
          );
          final server = '${values['add'] ?? ''}'.trim();
          final port = int.tryParse('${values['port'] ?? ''}');
          final uuid = '${values['id'] ?? ''}'.trim();
          if (server.isEmpty || port == null || uuid.isEmpty) {
            return const _InternalParseOut(error: 'VMess 链接缺少服务器、端口或 UUID');
          }
          final vmess = <String, dynamic>{
            'type': 'vmess',
            'server': server,
            'port': port,
            'uuid': uuid,
            'alterId': int.tryParse('${values['aid'] ?? 0}') ?? 0,
            'cipher':
                (values['scy'] is String && (values['scy'] as String).isNotEmpty)
                ? values['scy']
                : 'auto',
            'udp': true,
            'xudp': true,
            'tls': '${values['tls'] ?? ''}'.toLowerCase().endsWith('tls'),
            'skip-cert-verify': _parseBoolParam(
              '${values['allowInsecure'] ?? ''}',
            ),
          };
          if ('${values['sni'] ?? ''}'.isNotEmpty) {
            vmess['servername'] = '${values['sni']}';
          }
          if ('${values['fp'] ?? ''}'.isNotEmpty) {
            vmess['client-fingerprint'] = '${values['fp']}';
          }
          if ('${values['alpn'] ?? ''}'.isNotEmpty) {
            vmess['alpn'] = '${values['alpn']}'
                .split(',')
                .map((e) => e.trim())
                .where((e) => e.isNotEmpty)
                .toList();
          }
          var net = '${values['net'] ?? 'tcp'}'.toLowerCase();
          if (values['type'] == 'http') {
            net = 'http';
          } else if (net == 'http') {
            net = 'h2';
          }
          vmess['network'] = net == 'httpupgrade' ? 'ws' : net;
          final hostHdr = '${values['host'] ?? ''}'.trim();
          final pathVal = '${values['path'] ?? ''}'.trim();
          if (net == 'ws' || net == 'httpupgrade') {
            vmess['ws-opts'] = <String, dynamic>{
              'path': pathVal.isEmpty ? '/' : pathVal,
              if (hostHdr.isNotEmpty)
                'headers': <String, dynamic>{'Host': hostHdr},
              if (net == 'httpupgrade') 'v2ray-http-upgrade': true,
            };
          } else if (net == 'grpc') {
            vmess['grpc-opts'] = <String, dynamic>{
              'grpc-service-name': pathVal,
            };
          } else if (net == 'h2') {
            vmess['h2-opts'] = <String, dynamic>{
              'path': pathVal.isEmpty ? '/' : pathVal,
              if (hostHdr.isNotEmpty) 'host': <String>[hostHdr],
            };
          } else if (net == 'http') {
            vmess['http-opts'] = <String, dynamic>{
              'path': <String>[pathVal.isEmpty ? '/' : pathVal],
              if (hostHdr.isNotEmpty)
                'headers': <String, dynamic>{
                  'Host': <String>[hostHdr],
                },
            };
          }
          return _InternalParseOut(
            proxy: vmess,
            remark: '${values['ps'] ?? ''}',
            hasAuth: true,
          );
        } catch (_) {
          return const _InternalParseOut(error: 'VMess Base64 配置解析失败');
        }
      }
      final uri = _parseLenientProxyUri(line);
      if (uri == null || uri.host.isEmpty || !uri.hasPort) {
        return const _InternalParseOut(error: 'VMess 链接格式无效');
      }
      final (uuid, _) = _extractUserPass(uri);
      final vMap = <String, dynamic>{'alterId': 0, 'cipher': 'auto'};
      _populateVShareFields(uri, 'vmess', uuid, vMap);
      if (uri.queryParameters['encryption']?.isNotEmpty == true) {
        vMap['cipher'] = uri.queryParameters['encryption'];
      }
      return _InternalParseOut(
        proxy: vMap,
        remark: uri.fragment,
        hasAuth: true,
      );

    case 'trojan':
      final uri = _parseLenientProxyUri(line);
      if (uri == null || uri.host.isEmpty || !uri.hasPort) {
        return const _InternalParseOut(error: 'Trojan 链接缺少服务器地址或端口');
      }
      final (password, _) = _extractUserPass(uri);
      final q = uri.queryParameters;
      final trojan = <String, dynamic>{
        'type': 'trojan',
        'server': uri.host,
        'port': uri.port,
        'password': password,
        'udp': true,
        'skip-cert-verify':
            _parseBoolParam(q['allowInsecure']) ||
            _parseBoolParam(q['insecure']),
        'client-fingerprint': q['fp']?.isNotEmpty == true ? q['fp'] : 'chrome',
      };
      if (q['sni']?.isNotEmpty == true) trojan['sni'] = q['sni'];
      if (q['alpn']?.isNotEmpty == true) {
        trojan['alpn'] = q['alpn']!.split(',').map((s) => s.trim()).toList();
      }
      if (q['pbk']?.isNotEmpty == true) {
        trojan['reality-opts'] = <String, dynamic>{
          'public-key': q['pbk'],
          'short-id': q['sid'] ?? '',
        };
      }
      final net = (q['type'] ?? '').toLowerCase();
      if (net.isNotEmpty && net != 'tcp') {
        trojan['network'] = net == 'httpupgrade' ? 'ws' : net;
        if (net == 'ws' || net == 'httpupgrade') {
          trojan['ws-opts'] = <String, dynamic>{
            'path': q['path'] ?? '/',
            if (q['host']?.isNotEmpty == true)
              'headers': <String, dynamic>{'Host': q['host']},
            if (net == 'httpupgrade') 'v2ray-http-upgrade': true,
          };
        } else if (net == 'grpc') {
          trojan['grpc-opts'] = <String, dynamic>{
            'grpc-service-name': q['serviceName'] ?? '',
          };
        }
      }
      return _InternalParseOut(
        proxy: trojan,
        remark: uri.fragment,
        hasAuth: password.isNotEmpty,
      );

    case 'hysteria2':
    case 'hy2':
      final (normalizedLine, hopPorts) = _splitHy2PortHopping(line);
      final uri = _parseLenientProxyUri(normalizedLine);
      if (uri == null || uri.host.isEmpty) {
        return const _InternalParseOut(error: 'Hysteria2 链接缺少服务器地址');
      }
      final port = uri.hasPort ? uri.port : 443;
      final (user, pass) = _extractUserPass(uri);
      final auth = pass.isNotEmpty ? '$user:$pass' : user;
      final q = uri.queryParameters;
      final hy2 = <String, dynamic>{
        'type': 'hysteria2',
        'server': uri.host,
        'port': port,
        if (hopPorts != null && hopPorts.isNotEmpty) 'ports': hopPorts,
        if (auth.isNotEmpty) 'password': auth,
        if (q['sni']?.isNotEmpty == true) 'sni': q['sni'],
        if (q['obfs']?.isNotEmpty == true) 'obfs': q['obfs'],
        if (q['obfs-password']?.isNotEmpty == true)
          'obfs-password': q['obfs-password'],
        if (q['pinSHA256']?.isNotEmpty == true) 'fingerprint': q['pinSHA256'],
        if (q['up']?.isNotEmpty == true) 'up': q['up'],
        if (q['down']?.isNotEmpty == true) 'down': q['down'],
        'skip-cert-verify': _parseBoolParam(q['insecure']),
      };
      if (q['alpn']?.isNotEmpty == true) {
        hy2['alpn'] = q['alpn']!.split(',').map((s) => s.trim()).toList();
      }
      return _InternalParseOut(
        proxy: hy2,
        remark: uri.fragment,
        hasAuth: auth.isNotEmpty,
      );

    case 'ss':
      return _parseShadowsocksUri(line, body);

    case 'tuic':
      final uri = _parseLenientProxyUri(line);
      if (uri == null || uri.host.isEmpty || !uri.hasPort) {
        return const _InternalParseOut(error: 'TUIC 链接缺少服务器地址或端口');
      }
      final (user, pass) = _extractUserPass(uri);
      final hasTwo = uri.userInfo.contains(':');
      final q = uri.queryParameters;
      final tuic = <String, dynamic>{
        'type': 'tuic',
        'server': uri.host,
        'port': uri.port,
        'udp': true,
        if (hasTwo) ...{'uuid': user, 'password': pass} else 'token': user,
        if (q['sni']?.isNotEmpty == true) 'sni': q['sni'],
        if (q['congestion_control']?.isNotEmpty == true)
          'congestion-controller': q['congestion_control'],
        if (q['udp_relay_mode']?.isNotEmpty == true)
          'udp-relay-mode': q['udp_relay_mode'],
        if (_parseBoolParam(q['disable_sni'])) 'disable-sni': true,
        'skip-cert-verify':
            _parseBoolParam(q['allow_insecure']) ||
            _parseBoolParam(q['insecure']),
      };
      if (q['alpn']?.isNotEmpty == true) {
        tuic['alpn'] = q['alpn']!.split(',').map((s) => s.trim()).toList();
      }
      return _InternalParseOut(
        proxy: tuic,
        remark: uri.fragment,
        hasAuth: true,
      );

    default:
      return _InternalParseOut(
        error:
            '暂不支持 $scheme:// 协议链接，请使用 socks5/http/anytls/vless/vmess/hy2/trojan/ss/tuic',
      );
  }
}

void _populateVShareFields(
  Uri uri,
  String scheme,
  String uuid,
  Map<String, dynamic> proxy,
) {
  final q = uri.queryParameters;
  proxy['type'] = scheme;
  proxy['server'] = uri.host;
  proxy['port'] = uri.port;
  proxy['uuid'] = uuid;
  proxy['udp'] = true;

  final security = (q['security'] ?? '').toLowerCase();
  if (security.endsWith('tls') || security == 'reality') {
    proxy['tls'] = true;
    proxy['client-fingerprint'] =
        q['fp']?.isNotEmpty == true ? q['fp'] : 'chrome';
    if (q['alpn']?.isNotEmpty == true) {
      proxy['alpn'] = q['alpn']!.split(',').map((s) => s.trim()).toList();
    }
    if (q['pcs']?.isNotEmpty == true) {
      proxy['fingerprint'] = q['pcs'];
    }
  }
  if (_parseBoolParam(q['allowInsecure']) || _parseBoolParam(q['insecure'])) {
    proxy['skip-cert-verify'] = true;
  }
  if (q['sni']?.isNotEmpty == true) {
    proxy['servername'] = q['sni'];
  }
  if (q['pbk']?.isNotEmpty == true) {
    proxy['reality-opts'] = <String, dynamic>{
      'public-key': q['pbk'],
      'short-id': q['sid'] ?? '',
    };
  }
  switch (q['packetEncoding']) {
    case 'none':
      break;
    case 'packet':
      proxy['packet-addr'] = true;
      break;
    default:
      proxy['xudp'] = true;
  }

  var network = (q['type'] ?? 'tcp').toLowerCase();
  final headerType = (q['headerType'] ?? '').toLowerCase();
  if (network == 'tcp' && headerType == 'http') {
    network = 'http';
  } else if (network == 'http') {
    network = 'h2';
  }
  proxy['network'] = network == 'httpupgrade' ? 'ws' : network;

  if (network == 'ws' || network == 'httpupgrade') {
    proxy['ws-opts'] = <String, dynamic>{
      'path': q['path'] ?? '/',
      if (q['host']?.isNotEmpty == true)
        'headers': <String, dynamic>{'Host': q['host']},
      if (network == 'httpupgrade') 'v2ray-http-upgrade': true,
    };
  } else if (network == 'grpc') {
    proxy['grpc-opts'] = <String, dynamic>{
      'grpc-service-name': q['serviceName'] ?? '',
    };
  } else if (network == 'h2') {
    proxy['h2-opts'] = <String, dynamic>{
      'path': q['path'] ?? '/',
      if (q['host']?.isNotEmpty == true) 'host': <String>[q['host']!],
    };
  } else if (network == 'http') {
    proxy['http-opts'] = <String, dynamic>{
      'path': <String>[q['path']?.isNotEmpty == true ? q['path']! : '/'],
      if (q['host']?.isNotEmpty == true)
        'headers': <String, dynamic>{
          'Host': <String>[q['host']!],
        },
      if (q['method']?.isNotEmpty == true) 'method': q['method'],
    };
  } else if (network == 'xhttp') {
    proxy['xhttp-opts'] = <String, dynamic>{
      if (q['path']?.isNotEmpty == true) 'path': q['path'],
      if (q['host']?.isNotEmpty == true) 'host': q['host'],
      if (q['mode']?.isNotEmpty == true) 'mode': q['mode'],
    };
  }
}

(String, String?) _splitHy2PortHopping(String line) {
  final hopMatch = RegExp(
    r'^(hysteria2|hy2):\/\/([^/?#]+):(\d+),([0-9,\-]+)([/?#].*)?$',
    caseSensitive: false,
  ).firstMatch(line);
  if (hopMatch == null) return (line, null);
  final rebuilt =
      '${hopMatch.group(1)}://${hopMatch.group(2)}:${hopMatch.group(3)}${hopMatch.group(5) ?? ''}';
  return (rebuilt, hopMatch.group(4));
}

_InternalParseOut _parseShadowsocksUri(String fullLine, String body) {
  String remark = '';
  var workBody = body;
  final hashIdx = workBody.indexOf('#');
  if (hashIdx >= 0) {
    remark = _safePercentDecode(workBody.substring(hashIdx + 1));
    workBody = workBody.substring(0, hashIdx);
  }

  if (!workBody.contains('@')) {
    final qIdx = workBody.indexOf('?');
    final encodedPart = qIdx >= 0 ? workBody.substring(0, qIdx) : workBody;
    final queryPart = qIdx >= 0 ? workBody.substring(qIdx) : '';
    final decoded = _tryDecodeBase64Utf8(encodedPart);
    if (decoded == null || !decoded.contains('@')) {
      return const _InternalParseOut(error: 'Shadowsocks 链接解码失败');
    }
    workBody = '$decoded$queryPart';
  }

  final rebuilt =
      'ss://$workBody${remark.isNotEmpty ? '#${Uri.encodeComponent(remark)}' : ''}';
  final uri = _parseLenientProxyUri(rebuilt);
  if (uri == null || uri.host.isEmpty || !uri.hasPort) {
    return const _InternalParseOut(error: 'Shadowsocks 链接缺少服务器地址或端口');
  }
  var (cipher, password) = _extractUserPass(uri);
  if (password.isEmpty) {
    final decoded = _tryDecodeBase64Utf8(cipher);
    if (decoded != null && decoded.contains(':')) {
      final idx = decoded.indexOf(':');
      cipher = decoded.substring(0, idx);
      password = decoded.substring(idx + 1);
    }
  }
  if (cipher.isEmpty || password.isEmpty) {
    return const _InternalParseOut(error: 'Shadowsocks 链接缺少加密方式或密码');
  }
  final q = uri.queryParameters;
  final ssMap = <String, dynamic>{
    'type': 'ss',
    'server': uri.host,
    'port': uri.port,
    'cipher': cipher,
    'password': password,
    'udp': true,
    if (_parseBoolParam(q['udp-over-tcp']) || _parseBoolParam(q['uot']))
      'udp-over-tcp': true,
  };

  final rawPlugin = q['plugin']?.trim() ?? '';
  if (rawPlugin.isNotEmpty) {
    final pluginSegs = rawPlugin.split(';');
    final pluginName = pluginSegs.first.toLowerCase();
    final pluginParams = <String, String>{};
    for (final seg in pluginSegs.skip(1)) {
      final eq = seg.indexOf('=');
      if (eq > 0) {
        pluginParams[seg.substring(0, eq).trim()] = seg.substring(eq + 1).trim();
      } else if (seg.trim().isNotEmpty) {
        pluginParams[seg.trim()] = 'true';
      }
    }
    if (pluginName.contains('obfs')) {
      ssMap['plugin'] = 'obfs';
      ssMap['plugin-opts'] = <String, dynamic>{
        'mode': pluginParams['obfs'] ?? 'tls',
        if (pluginParams['obfs-host']?.isNotEmpty == true)
          'host': pluginParams['obfs-host'],
      };
    } else if (pluginName.contains('v2ray-plugin')) {
      ssMap['plugin'] = 'v2ray-plugin';
      ssMap['plugin-opts'] = <String, dynamic>{
        'mode': pluginParams['mode'] ?? pluginParams['obfs'] ?? 'websocket',
        if ((pluginParams['host'] ?? pluginParams['obfs-host']) != null)
          'host': pluginParams['host'] ?? pluginParams['obfs-host'],
        if (pluginParams['path'] != null) 'path': pluginParams['path'],
        'tls': pluginParams.containsKey('tls'),
      };
    } else {
      return _InternalParseOut(
        error: '暂不支持 Shadowsocks 插件「$pluginName」，请使用标准 SS / SS-2022 或导入订阅',
      );
    }
  }

  return _InternalParseOut(
    proxy: ssMap,
    remark: remark,
    hasAuth: true,
  );
}

AiCustomProxyParseResult _parseStructuredMapInput(
  String raw, {
  required String? customNameOverride,
  required String? countryCodeOverride,
  required bool? relayViaDailyOverride,
  required bool hasSubscriptionRelayAvailable,
  required int forbiddenLocalPort,
  required int? forbiddenMixedPort,
  required Set<int> extraForbiddenLocalPorts,
  required Set<String> existingNames,
  required String? stableIdOverride,
}) {
  var text = raw.trim();
  if (text.startsWith('- {')) {
    text = text.substring(1).trim();
  }
  Map<String, dynamic> parsed;
  if (text.startsWith('{') && text.endsWith('}')) {
    try {
      parsed = Map<String, dynamic>.from(jsonDecode(text) as Map);
    } catch (_) {
      final inner = text.substring(1, text.length - 1);
      parsed = _parseInlineFlowMap(inner);
    }
  } else {
    parsed = _parseIndentedYamlBlock(raw);
  }

  if (parsed.isEmpty) {
    return AiCustomProxyParseResult.error('结构化节点配置格式无法解析');
  }
  final remark = parsed['name']?.toString();
  final hasAuth =
      '${parsed['username'] ?? ''}'.isNotEmpty ||
      '${parsed['password'] ?? ''}'.isNotEmpty ||
      '${parsed['uuid'] ?? ''}'.isNotEmpty;
  return _finalizeParsedEntry(
    proxyMap: parsed,
    rawRemark: remark,
    hasAuth: hasAuth,
    customNameOverride: customNameOverride,
    countryCodeOverride: countryCodeOverride,
    relayViaDailyOverride: relayViaDailyOverride,
    hasSubscriptionRelayAvailable: hasSubscriptionRelayAvailable,
    forbiddenLocalPort: forbiddenLocalPort,
    forbiddenMixedPort: forbiddenMixedPort,
    extraForbiddenLocalPorts: extraForbiddenLocalPorts,
    existingNames: existingNames,
    stableIdOverride: stableIdOverride,
  );
}

dynamic _coerceScalar(String rawVal, {String? key}) {
  var val = rawVal.trim();
  if ((val.startsWith('"') && val.endsWith('"')) ||
      (val.startsWith("'") && val.endsWith("'"))) {
    val = val.substring(1, val.length - 1);
  }
  if (val == 'true') return true;
  if (val == 'false') return false;
  if (val.startsWith('[') && val.endsWith(']')) {
    return val
        .substring(1, val.length - 1)
        .split(',')
        .map((e) => _coerceScalar(e))
        .where((e) => '$e'.isNotEmpty)
        .toList();
  }
  if (val.startsWith('{') && val.endsWith('}')) {
    return _parseInlineFlowMap(val.substring(1, val.length - 1));
  }
  if (int.tryParse(val) != null &&
      (key == 'port' || key == 'alterId' || key == 'max-early-data')) {
    return int.parse(val);
  }
  return val;
}

Map<String, dynamic> _parseInlineFlowMap(String inner) {
  final out = <String, dynamic>{};
  var depth = 0;
  var start = 0;
  final parts = <String>[];
  for (var i = 0; i < inner.length; i++) {
    final ch = inner[i];
    if (ch == '{' || ch == '[') depth++;
    if (ch == '}' || ch == ']') depth--;
    if (ch == ',' && depth == 0) {
      parts.add(inner.substring(start, i));
      start = i + 1;
    }
  }
  parts.add(inner.substring(start));
  for (final seg in parts) {
    final line = seg.trim();
    final idx = line.indexOf(':');
    if (idx <= 0) continue;
    final key = line
        .substring(0, idx)
        .trim()
        .replaceAll(RegExp(r'^["\x27]|["\x27]$'), '');
    out[key] = _coerceScalar(line.substring(idx + 1), key: key);
  }
  return out;
}

/// 缩进感知的轻量 Clash YAML 单节点块解析（支持 `ws-opts:` / `headers:` / `reality-opts:` 嵌套字典与列表）。
Map<String, dynamic> _parseIndentedYamlBlock(String raw) {
  final rawLines = raw.split(RegExp(r'\r?\n'));
  final cleanedLines = <(int indent, String content)>[];
  for (final line in rawLines) {
    final trimmedRight = line.trimRight();
    if (trimmedRight.trim().isEmpty || trimmedRight.trimLeft().startsWith('#')) {
      continue;
    }
    var indent = line.length - line.trimLeft().length;
    var content = trimmedRight.trimLeft();
    if (cleanedLines.isEmpty && content.startsWith('- ')) {
      content = content.substring(2).trimLeft();
      indent += 2;
    }
    cleanedLines.add((indent, content));
  }
  if (cleanedLines.isEmpty) return const {};

  (Map<String, dynamic>, int) parseMap(int startIdx, int minIndent) {
    final map = <String, dynamic>{};
    var i = startIdx;
    while (i < cleanedLines.length) {
      final (indent, content) = cleanedLines[i];
      if (indent < minIndent) break;
      if (content.startsWith('- ')) break;
      final idx = content.indexOf(':');
      if (idx <= 0) {
        i++;
        continue;
      }
      final key = content
          .substring(0, idx)
          .trim()
          .replaceAll(RegExp(r'^["\x27]|["\x27]$'), '');
      final rest = content.substring(idx + 1).trim();
      if (rest.isEmpty) {
        if (i + 1 < cleanedLines.length && cleanedLines[i + 1].$1 > indent) {
          final nextContent = cleanedLines[i + 1].$2;
          final childIndent = cleanedLines[i + 1].$1;
          if (nextContent.startsWith('- ')) {
            final list = <dynamic>[];
            var j = i + 1;
            while (j < cleanedLines.length &&
                cleanedLines[j].$1 >= childIndent &&
                cleanedLines[j].$2.startsWith('- ')) {
              list.add(_coerceScalar(cleanedLines[j].$2.substring(2)));
              j++;
            }
            map[key] = list;
            i = j;
          } else {
            final (childMap, nextI) = parseMap(i + 1, childIndent);
            map[key] = childMap;
            i = nextI;
          }
          continue;
        }
        map[key] = '';
      } else {
        map[key] = _coerceScalar(rest, key: key);
      }
      i++;
    }
    return (map, i);
  }

  return parseMap(0, cleanedLines.first.$1).$1;
}

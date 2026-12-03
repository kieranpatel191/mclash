import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'ai_shield_models.dart';

typedef AiProxyHttpGet =
    Future<({int statusCode, String body, int latencyMs})?> Function(
      Uri uri, {
      required int proxyPort,
      required Duration timeout,
    });

typedef AiTcpPortProbe = Future<bool> Function(String host, int port);

/// 实时出口纯净度与 6 域同出口核验服务。
///
/// 隐私安全契约：
/// - 所有探测请求强制经本地专口 `127.0.0.1:<port>` 发出；
/// - `/cdn-cgi/trace` 返回的 `ip=` 仅在函数局部栈内存做相等性比对，立即丢弃；
/// - `https://api.ipapi.is/` 仅提取分类布尔标签（住宅/机房/VPN/Tor/滥用），绝不保留 IP/ASN/组织/城市；
/// - 任何错误摘要统一经过 IP 脱敏过滤。
class AiShieldAuditService {
  final AiProxyHttpGet _httpGet;
  final AiTcpPortProbe _portProbe;

  AiShieldAuditService({
    AiProxyHttpGet? httpGet,
    AiTcpPortProbe? portProbe,
  }) : _httpGet = httpGet ?? _defaultProxyHttpGet,
       _portProbe = portProbe ?? defaultTcpPortProbe;

  static final RegExp _ipv4Pattern = RegExp(r'\b(?:\d{1,3}\.){3}\d{1,3}\b');
  static final RegExp _ipv6Pattern = RegExp(
    r'(?<![0-9A-Za-z:])(?:(?:[0-9a-fA-F]{1,4}:){7}[0-9a-fA-F]{1,4}|(?:[0-9a-fA-F]{1,4}:){1,6}:[0-9a-fA-F]{1,4}|(?:[0-9a-fA-F]{1,4}:){1,5}(?::[0-9a-fA-F]{1,4}){1,2}|(?:[0-9a-fA-F]{1,4}:){1,4}(?::[0-9a-fA-F]{1,4}){1,3}|(?:[0-9a-fA-F]{1,4}:){1,3}(?::[0-9a-fA-F]{1,4}){1,4}|(?:[0-9a-fA-F]{1,4}:){1,2}(?::[0-9a-fA-F]{1,4}){1,5}|[0-9a-fA-F]{1,4}:(?:(?::[0-9a-fA-F]{1,4}){1,6})|:(?:(?::[0-9a-fA-F]{1,4}){1,7}|:)|(?:[0-9a-fA-F]{1,4}:){1,7}:)(?:%[0-9A-Za-z._-]+)?(?![0-9a-fA-F]|:)',
  );

  static String redactPlaintextIp(String input) {
    return input
        .replaceAll(_ipv4Pattern, '[redacted]')
        .replaceAll(_ipv6Pattern, '[redacted]');
  }

  static Future<bool> defaultTcpPortProbe(String host, int port) async {
    Socket? socket;
    try {
      socket = await Socket.connect(
        host,
        port,
        timeout: const Duration(milliseconds: 450),
      );
      return true;
    } catch (_) {
      return false;
    } finally {
      socket?.destroy();
    }
  }

  static Future<({int statusCode, String body, int latencyMs})?>
  _defaultProxyHttpGet(
    Uri uri, {
    required int proxyPort,
    required Duration timeout,
  }) async {
    final client = HttpClient()
      ..connectionTimeout = timeout
      ..idleTimeout = const Duration(seconds: 2)
      ..findProxy = (_) => 'PROXY 127.0.0.1:$proxyPort';
    final sw = Stopwatch()..start();
    try {
      final req = await client.getUrl(uri).timeout(timeout);
      req.headers.set(HttpHeaders.userAgentHeader, 'Mclash-Waterline/0.9.2');
      req.headers.set(HttpHeaders.acceptHeader, '*/*');
      final resp = await req.close().timeout(timeout);
      final bytes = await resp
          .fold<List<int>>(
            <int>[],
            (acc, chunk) => acc.length < 65536 ? (acc..addAll(chunk)) : acc,
          )
          .timeout(timeout);
      sw.stop();
      if (resp.statusCode < 200 || resp.statusCode >= 300) {
        return null;
      }
      return (
        statusCode: resp.statusCode,
        body: utf8.decode(bytes, allowMalformed: true),
        latencyMs: math.max(1, sw.elapsedMilliseconds),
      );
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  Future<AiShieldAuditReport> runAudit({
    required int port,
    required String? currentGroupExit,
    required bool dedicatedIngressEnabled,
    required bool allowAnonymousPurityCheck,
    required bool isNonRuleMode,
  }) async {
    final now = DateTime.now();

    if (currentGroupExit == 'REJECT') {
      return _buildCircuitBrokenReport(
        now: now,
        port: port,
        reason: '绑定节点不可用，已触发 Fail-Closed 熔断拦截（零直连泄漏）',
      );
    }

    final portOpen = dedicatedIngressEnabled
        ? await _portProbe('127.0.0.1', port)
        : false;
    if (!portOpen) {
      return _buildCircuitBrokenReport(
        now: now,
        port: port,
        proxyName: currentGroupExit,
        reason: dedicatedIngressEnabled
            ? '本地专口 :$port 未就绪，已阻断未受保护探测'
            : '独立专口未开启，无法执行专口隔离核验',
      );
    }

    // 并发探测 6 大核心 AI 域 `/cdn-cgi/trace`。
    final rawTraces = await Future.wait(
      kAiShieldAuditedDomains.map((target) async {
        final res = await _httpGet(
          Uri.parse(target.traceEndpoint),
          proxyPort: port,
          timeout: const Duration(seconds: 5),
        );
        if (res == null) {
          return (
            target: target,
            ip: null as String?,
            country: null as String?,
            colo: null as String?,
            warp: null as String?,
            latencyMs: null as int?,
          );
        }
        final parsed = _parseCloudflareTrace(res.body);
        return (
          target: target,
          ip: parsed?.ip,
          country: parsed?.country,
          colo: parsed?.colo,
          warp: parsed?.warp,
          latencyMs: parsed == null ? null : res.latencyMs,
        );
      }),
    );

    // 严格仅在当前局部栈帧按多数票（众数）比对同出口 IP，绝不将任何明文 IP 存入模型字段！
    final ipVoteCounts = <String, int>{};
    String? referenceIp;
    var bestVotes = 0;
    String? referenceCountry;
    bool? warpClean;
    var sawIpv4 = false;
    var sawIpv6 = false;
    for (final trace in rawTraces) {
      final ip = trace.ip;
      if (ip != null && ip.isNotEmpty) {
        if (ip.contains(':')) {
          sawIpv6 = true;
        } else {
          sawIpv4 = true;
        }
        final nextCount = (ipVoteCounts[ip] ?? 0) + 1;
        ipVoteCounts[ip] = nextCount;
        if (nextCount > bestVotes) {
          bestVotes = nextCount;
          referenceIp = ip;
        }
      }
      referenceCountry ??= trace.country;
      if (warpClean == null && trace.warp != null) {
        warpClean = trace.warp!.toLowerCase() == 'off';
      }
    }
    final distinctExitCount = ipVoteCounts.length;
    final dualStackDrift = sawIpv4 && sawIpv6;
    ipVoteCounts.clear();

    final domainChecks = <AiDomainCheck>[];
    for (final trace in rawTraces) {
      final supported = isAiSupportedRegion(trace.country);
      final bool? sameIp =
          (referenceIp != null && trace.ip != null)
          ? referenceIp == trace.ip
          : null;
      final String detail;
      if (sameIp == true && supported == true) {
        final loc = trace.country ?? 'US';
        final coloSuffix = trace.colo != null ? ' · ${trace.colo}' : '';
        detail = '经专口固定出口直达（$loc$coloSuffix）';
      } else if (sameIp == false) {
        final coloSuffix = trace.colo != null ? '（${trace.colo}）' : '';
        detail = dualStackDrift
            ? '检测到 IPv4/IPv6 双栈出口漂移$coloSuffix，建议更换单栈固定节点'
            : '节点后台存在多出口轮换$coloSuffix，建议更换独享固定节点';
      } else if (supported == false) {
        detail = '出口落入受限地区（${trace.country}），建议更换美/日/新节点';
      } else {
        detail = '暂未返回边缘回执，可稍后重新核验';
      }
      domainChecks.add(
        AiDomainCheck(
          domain: trace.target.domain,
          purpose: trace.target.purpose,
          country: trace.country,
          colo: trace.colo,
          latencyMs: trace.latencyMs,
          consistentWithDedicated: sameIp,
          supportedRegion: supported,
          detail: redactPlaintextIp(detail),
        ),
      );
    }
    // 显式清空局部引用，杜绝后续闭包意外捕获明文 IP。
    referenceIp = null;

    final purity = await _evaluateExitPurity(
      port: port,
      allowExternal: allowAnonymousPurityCheck,
      fallbackCountry: referenceCountry,
      warpClean: warpClean,
      anyTraceSucceeded: domainChecks.any((c) => c.latencyMs != null),
      distinctExitCount: distinctExitCount,
    );

    return AiShieldAuditReport(
      checkedAt: now,
      proxyName: currentGroupExit,
      port: port,
      channelStatus: isNonRuleMode
          ? AiShieldChannelStatus.nonRuleHardLocked
          : AiShieldChannelStatus.protecting,
      domainChecks: domainChecks,
      purity: purity,
    );
  }

  AiShieldAuditReport _buildCircuitBrokenReport({
    required DateTime now,
    required int port,
    String? proxyName,
    required String reason,
  }) {
    final safeReason = redactPlaintextIp(reason);
    return AiShieldAuditReport(
      checkedAt: now,
      proxyName: proxyName,
      port: port,
      channelStatus: AiShieldChannelStatus.circuitBroken,
      domainChecks: kAiShieldAuditedDomains
          .map(
            (t) => AiDomainCheck(
              domain: t.domain,
              purpose: t.purpose,
              consistentWithDedicated: false,
              supportedRegion: false,
              detail: safeReason,
            ),
          )
          .toList(),
      purity: AiPuritySummary(
        score: null,
        tier: AiPurityTier.f,
        lineTypeLabel: '通道已熔断保护',
        regionLabel: '已阻断直连回落',
        supportedRegion: false,
        sourceNote: safeReason,
      ),
    );
  }

  Future<AiPuritySummary> _evaluateExitPurity({
    required int port,
    required bool allowExternal,
    required String? fallbackCountry,
    required bool? warpClean,
    required bool anyTraceSucceeded,
    int distinctExitCount = 1,
  }) async {
    final fallbackSupported = isAiSupportedRegion(fallbackCountry);
    if (!anyTraceSucceeded) {
      return AiPuritySummary(
        score: 20,
        tier: AiPurityTier.f,
        lineTypeLabel: '出口无响应',
        regionLabel: _regionLabel(fallbackCountry),
        countryCode: fallbackCountry,
        supportedRegion: fallbackSupported ?? false,
        warpClean: warpClean,
        sourceNote: '6 域探测全部超时，节点可能已不可达',
      );
    }

    final poolPenalty = distinctExitCount >= 3
        ? 30
        : (distinctExitCount == 2 ? 22 : 0);

    if (!allowExternal) {
      final baseScore =
          ((fallbackSupported == true
                      ? 88
                      : (fallbackSupported == false ? 25 : 70)) -
                  poolPenalty)
              .clamp(10, 99);
      return AiPuritySummary(
        score: baseScore,
        tier: AiPurityTier.fromScore(baseScore),
        lineTypeLabel: distinctExitCount > 1 ? '动态多出口池（易风控）' : '已关闭外部属性查询',
        regionLabel: _regionLabel(fallbackCountry),
        countryCode: fallbackCountry,
        supportedRegion: fallbackSupported,
        warpClean: warpClean,
        sourceNote: '仅依据边缘地区与同出口回执评估（零第三方查询）',
      );
    }

    final res = await _httpGet(
      Uri.parse('https://api.ipapi.is/'),
      proxyPort: port,
      timeout: const Duration(seconds: 8),
    );
    if (res != null) {
      try {
        final decoded = jsonDecode(res.body);
        if (decoded is Map) {
          // 仅读取非 PII 分类布尔标记，立即丢弃 decoded Map（不留存 ip/asn/org/city）。
          final isDc = decoded['is_datacenter'] == true;
          final isVpn = decoded['is_vpn'] == true;
          final isProxy = decoded['is_proxy'] == true;
          final isTor = decoded['is_tor'] == true;
          final isAbuser = decoded['is_abuser'] == true;
          final isMobile = decoded['is_mobile'] == true;
          final company = decoded['company'];
          final companyType = company is Map
              ? (company['type'] as String?)?.toLowerCase()
              : null;
          final location = decoded['location'];
          final locCode =
              (location is Map
                      ? (location['country_code'] as String?)
                      : null)
                  ?.toUpperCase() ??
              fallbackCountry;
          final supported = isAiSupportedRegion(locCode);

          String lineType;
          if (distinctExitCount > 1) {
            lineType = '动态轮换多出口池（建议换固定节点）';
          } else if (companyType == 'isp' || isMobile) {
            lineType = '原生住宅 / 宽带 ISP';
          } else if (companyType == 'business' && !isDc) {
            lineType = '原生商业宽带';
          } else if (isDc) {
            lineType = '机房托管线路';
          } else {
            lineType = '常规海外线路';
          }

          var score = 96;
          if (isDc) score -= 14;
          if (isVpn || isProxy) score -= 18;
          if (isTor) score -= 35;
          if (isAbuser) score -= 24;
          if (supported == false) score -= 50;
          if (warpClean == false) score -= 8;
          score -= poolPenalty;
          score = score.clamp(10, 99);

          return AiPuritySummary(
            score: score,
            tier: AiPurityTier.fromScore(score),
            lineTypeLabel: lineType,
            regionLabel: _regionLabel(locCode),
            countryCode: locCode,
            supportedRegion: supported,
            datacenterFlag: isDc,
            vpnOrProxyFlag: isVpn || isProxy,
            torOrAbuseFlag: isTor || isAbuser,
            warpClean: warpClean ?? true,
            sourceNote: '经专口匿名核验线路属性 · 零明文 IP 留存',
          );
        }
      } catch (_) {}
    }

    final fallbackScore =
        ((fallbackSupported == true ? 84 : 30) - poolPenalty).clamp(10, 99);
    return AiPuritySummary(
      score: fallbackScore,
      tier: AiPurityTier.fromScore(fallbackScore),
      lineTypeLabel: distinctExitCount > 1
          ? '动态轮换多出口池（属性查询超时）'
          : '海外常规出口（属性查询超时）',
      regionLabel: _regionLabel(fallbackCountry),
      countryCode: fallbackCountry,
      supportedRegion: fallbackSupported,
      warpClean: warpClean,
      sourceNote: '匿名属性接口超时，已回退边缘地区回执',
    );
  }

  static String _regionLabel(String? code) {
    final upper = code?.trim().toUpperCase();
    if (upper == null || upper.isEmpty) return '待核验';
    return switch (upper) {
      'US' => '美国 · 合规地区',
      'JP' => '日本 · 合规地区',
      'SG' => '新加坡 · 合规地区',
      'GB' => '英国 · 合规地区',
      'DE' => '德国 · 合规地区',
      'KR' => '韩国 · 合规地区',
      'TW' => '中国台湾 · 合规地区',
      'CN' => '中国大陆 · 受限地区',
      'HK' => '中国香港 · 受限地区',
      'MO' => '中国澳门 · 受限地区',
      'RU' => '俄罗斯 · 受限地区',
      _ =>
        '$upper · ${isAiSupportedRegion(upper) == true ? '合规地区' : '受限地区'}',
    };
  }

  static ({String ip, String country, String? colo, String? warp})?
  _parseCloudflareTrace(String body) {
    String? ip;
    String? loc;
    String? colo;
    String? warp;
    for (final rawLine in body.split('\n')) {
      final line = rawLine.trim();
      if (line.startsWith('ip=')) {
        ip = line.substring(3).trim();
      } else if (line.startsWith('loc=')) {
        loc = line.substring(4).trim().toUpperCase();
      } else if (line.startsWith('colo=')) {
        colo = line.substring(5).trim();
      } else if (line.startsWith('warp=')) {
        warp = line.substring(5).trim();
      }
    }
    if (ip == null || ip.isEmpty || loc == null || loc.isEmpty) {
      return null;
    }
    return (ip: ip, country: loc, colo: colo, warp: warp);
  }
}

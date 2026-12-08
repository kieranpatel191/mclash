import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/custom/ai_shield/ai_shield_compiler.dart';
import 'package:fl_clash/database/database.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart';

import 'backup_archive.dart';

Future<T> decodeJSONTask<T>(String data) async {
  return compute<String, T>(_decodeJSON, data);
}

Future<T> _decodeJSON<T>(String content) async {
  return json.decode(content);
}

Future<String> encodeJSONTask<T>(T data) async {
  return compute<T, String>(_encodeJSON, data);
}

Future<String> _encodeJSON<T>(T content) async {
  return json.encode(content);
}

Future<String> encodeYamlTask<T>(T data) async {
  return compute<T, String>(_encodeYaml, data);
}

Future<String> _encodeYaml<T>(T content) async {
  return yaml.encode(content);
}

Future<String> encodeMD5Task(String data) async {
  return compute<String, String>(_encodeMD5, data);
}

Future<String> _encodeMD5<T>(String content) async {
  return content.toMd5();
}

Future<List<Group>> toGroupsTask(ComputeGroupsState data) async {
  return compute<ComputeGroupsState, List<Group>>(_toGroupsTask, data);
}

Future<List<Group>> _toGroupsTask(ComputeGroupsState state) async {
  final proxiesData = state.proxiesData;
  final all = proxiesData.all;
  final sortType = state.sortType;
  final delayMap = state.delayMap;
  final selectedMap = state.selectedMap;
  final defaultTestUrl = state.defaultTestUrl;
  final proxies = proxiesData.proxies;
  if (proxies.isEmpty) return [];
  final groupsRaw = all
      .where((name) {
        final proxy = proxies[name] ?? {};
        return GroupTypeExtension.valueList.contains(proxy['type']);
      })
      .map((groupName) {
        final group = proxies[groupName];
        group['all'] = ((group['all'] ?? []) as List)
            .map((name) => proxies[name])
            .where((proxy) => proxy != null)
            .toList();
        return group;
      })
      .toList();
  final groups = groupsRaw.map((e) => Group.fromJson(e)).toList();
  return computeSort(
    groups: groups,
    sortType: sortType,
    delayMap: delayMap,
    selectedMap: selectedMap,
    defaultTestUrl: defaultTestUrl,
  );
}

class PreparedProfile {
  final String yaml;
  final String md5;
  final Map<LaneScene, String> laneRoutes;

  const PreparedProfile(this.yaml, this.md5, [this.laneRoutes = const {}]);

  String get a => yaml;
  String get b => md5;
}

const List<String> _kReliableDomesticNameservers = [
  '223.5.5.5',
  '119.29.29.29',
  'https://doh.pub/dns-query',
  'https://dns.alidns.com/dns-query',
];

const List<String> _kReliableDomesticBootstrapIps = [
  '223.5.5.5',
  '119.29.29.29',
];

const Set<String> _kDirectBlockedOverseasDnsHosts = {
  '1.1.1.1',
  '1.0.0.1',
  '8.8.8.8',
  '8.8.4.4',
  '9.9.9.9',
  '149.112.112.112',
  '208.67.222.222',
  '208.67.220.220',
  'cloudflare-dns.com',
  'one.one.one.one',
  'dns.google',
  'dns.google.com',
  'dns.quad9.net',
  'dns.opendns.com',
};

const List<String> _kDomesticDirectDnsMarkers = [
  '223.5.5.5',
  '223.6.6.6',
  '119.29.29.29',
  '119.28.28.28',
  '114.114.114.114',
  '180.76.76.76',
  'doh.pub',
  'dns.pub',
  'alidns.com',
  'dnspod.cn',
  'rubyfish.cn',
  'system://',
  'dhcp://',
];

bool _isUnproxiedBlockedOverseasResolver(String rawResolver) {
  final trimmed = rawResolver.trim();
  if (trimmed.isEmpty) return true;
  // Resolvers explicitly pinned to a proxy group (e.g. `https://1.1.1.1/dns-query#Proxy`)
  // dial inside the tunnel and do not stall on direct GFW blackholes.
  if (trimmed.contains('#')) return false;
  final lower = trimmed.toLowerCase();
  if (lower == 'system://' || lower.startsWith('dhcp://')) return false;
  String hostCandidate = lower;
  final schemeIdx = hostCandidate.indexOf('://');
  if (schemeIdx >= 0) {
    hostCandidate = hostCandidate.substring(schemeIdx + 3);
  }
  final slashIdx = hostCandidate.indexOf('/');
  if (slashIdx >= 0) {
    hostCandidate = hostCandidate.substring(0, slashIdx);
  }
  final colonIdx = hostCandidate.indexOf(':');
  if (colonIdx >= 0 && !hostCandidate.startsWith('[')) {
    hostCandidate = hostCandidate.substring(0, colonIdx);
  }
  hostCandidate = hostCandidate.trim();
  if (_kDirectBlockedOverseasDnsHosts.contains(hostCandidate)) {
    return true;
  }
  return _kDirectBlockedOverseasDnsHosts.any(
    (blocked) => hostCandidate.endsWith('.$blocked'),
  );
}

bool _hasReliableDomesticResolver(Iterable<String> resolvers) {
  for (final r in resolvers) {
    final lower = r.trim().toLowerCase();
    if (lower.contains('#')) continue;
    if (_kDomesticDirectDnsMarkers.any(lower.contains)) {
      return true;
    }
    // Preserve private LAN / router DNS resolvers such as 192.168.x.x / 10.x.x.x.
    if (RegExp(
      r'^(?:udp://|tcp://)?(?:10\.|192\.168\.|172\.(?:1[6-9]|2\d|3[01])\.)',
    ).hasMatch(lower)) {
      return true;
    }
  }
  return false;
}

const List<String> _kDomesticDirectPolicyResolvers = <String>[
  '223.5.5.5',
  '119.29.29.29',
  'https://223.5.5.5/dns-query#h3=false',
  'https://1.12.12.12/dns-query#h3=false',
  'https://doh.pub/dns-query',
  'https://dns.alidns.com/dns-query',
];

const List<String> _kResilientEncryptedProxyServerResolvers = <String>[
  'https://223.5.5.5/dns-query#h3=false',
  'https://1.12.12.12/dns-query#h3=false',
  'tls://223.5.5.5:853',
  'tls://1.12.12.12:853',
  'https://doh.pub/dns-query',
  'https://dns.alidns.com/dns-query',
];

String upgradeInsecureHealthCheckUrl(String rawUrl) {
  final trimmed = rawUrl.trim();
  final lower = trimmed.toLowerCase();
  if (lower == 'http://cp.cloudflare.com/generate_204' ||
      lower == 'http://cp.cloudflare.com/') {
    return 'https://cp.cloudflare.com/generate_204';
  }
  return trimmed;
}

const List<String> _kDomesticPolicyWildcardDomains = <String>[
  '+.cn',
  '+.xn--fiqs8s',
  'localhost',
  '+.lan',
  '+.local',
  '+.qq.com',
  '+.weixin.qq.com',
  '+.qpic.cn',
  '+.gtimg.com',
  '+.wechat.com',
  '+.tenpay.com',
  '+.servicewechat.com',
  '+.taobao.com',
  '+.tmall.com',
  '+.alicdn.com',
  '+.alipay.com',
  '+.1688.com',
  '+.aliyun.com',
  '+.xiaohongshu.com',
  '+.xhscdn.com',
  '+.bilibili.com',
  '+.bilivideo.com',
  '+.hdslb.com',
  '+.jd.com',
  '+.360buyimg.com',
  '+.pinduoduo.com',
  '+.yangkeduo.com',
  '+.douyin.com',
  '+.bytedance.com',
  '+.snssdk.com',
  '+.volces.com',
  '+.volcengine.com',
  '+.baidu.com',
  '+.bdstatic.com',
  '+.163.com',
  '+.126.net',
  '+.meituan.com',
  '+.dianping.com',
  '+.weibo.com',
  '+.sinaimg.cn',
  '+.zhihu.com',
  '+.kuaishou.com',
  '+.mi.com',
  '+.xiaomi.com',
  '+.huawei.com',
];

const Set<String> _kDomesticRuleProviderCandidates = <String>{
  'cn',
  'cn-domain',
  'cn_domain',
  'china',
  'china-domain',
  'china_domain',
  'chinamax',
  'china-max',
  'china_max',
  'direct',
  'applications',
};

String? resolvePrimaryProxyGroupForSplitDns(Map<String, dynamic> rawConfig) {
  const reservedTargets = <String>{
    'DIRECT',
    'REJECT',
    'REJECT-DROP',
    'PASS',
    'COMPATIBLE',
    'GLOBAL',
  };
  final validGroupNames = <String>{};
  String? firstSelectorGroup;
  final rawGroups = rawConfig['proxy-groups'];
  if (rawGroups is List) {
    for (final item in rawGroups) {
      if (item is! Map) continue;
      final name = item['name']?.toString().trim() ?? '';
      if (name.isEmpty || reservedTargets.contains(name.toUpperCase())) {
        continue;
      }
      validGroupNames.add(name);
      final type = item['type']?.toString().trim().toLowerCase() ?? '';
      if (firstSelectorGroup == null &&
          (type == 'select' || type == 'url-test' || type == 'fallback')) {
        firstSelectorGroup = name;
      }
    }
  }
  final rawRules = rawConfig['rules'];
  if (rawRules is List) {
    for (var i = rawRules.length - 1; i >= 0; i--) {
      final line = rawRules[i]?.toString().trim() ?? '';
      if (!line.toUpperCase().startsWith('MATCH,')) continue;
      final parts = line.split(',');
      if (parts.length >= 2) {
        final target = parts[1].trim();
        if (validGroupNames.contains(target)) {
          return target;
        }
      }
    }
  }
  return firstSelectorGroup;
}

List<String> enforceNoResolveOnDirectIpRules(
  List<String> sourceRules, {
  Map<String, dynamic>? ruleProviders,
}) {
  if (sourceRules.isEmpty) return sourceRules;
  final ipcidrProviders = <String>{};
  final domainCnProviders = <String>{};
  if (ruleProviders != null) {
    for (final entry in ruleProviders.entries) {
      final keyLower = entry.key.trim().toLowerCase();
      final val = entry.value;
      if (val is! Map) continue;
      final behavior = (val['behavior'] ?? 'classical')
          .toString()
          .trim()
          .toLowerCase();
      if (behavior == 'ipcidr') {
        ipcidrProviders.add(keyLower);
      } else if (_kDomesticRuleProviderCandidates.contains(keyLower)) {
        domainCnProviders.add(keyLower);
      }
    }
  }

  final hasExplicitChinaDomainRule = sourceRules.any((raw) {
    final parts = raw.split(',').map((e) => e.trim()).toList();
    if (parts.length < 3) return false;
    final type = parts[0].toUpperCase();
    final payload = parts[1].toLowerCase();
    final target = parts[2].toUpperCase();
    if (target != 'DIRECT') return false;
    if (type == 'DOMAIN-SUFFIX' && payload == 'cn') return true;
    if (type == 'GEOSITE' && payload == 'cn') return true;
    if (type == 'RULE-SET' && domainCnProviders.contains(payload)) return true;
    return false;
  });

  if (!hasExplicitChinaDomainRule) {
    return sourceRules;
  }

  return sourceRules.map((raw) {
    final parts = raw.split(',').map((e) => e.trim()).toList();
    if (parts.length != 3) return raw;
    final type = parts[0].toUpperCase();
    final payloadLower = parts[1].toLowerCase();
    final target = parts[2].toUpperCase();
    if (target != 'DIRECT') return raw;
    if (type == 'GEOIP' || type == 'IP-CIDR' || type == 'IP-CIDR6') {
      return '$raw,no-resolve';
    }
    if (type == 'RULE-SET' && ipcidrProviders.contains(payloadLower)) {
      return '$raw,no-resolve';
    }
    return raw;
  }).toList();
}

const Set<String> _kAdRejectRuleProviders = <String>{
  'ads',
  'ad',
  'adblock',
  'advertising',
  'hijacking',
  'reject',
};

bool _isDedicatedAdPolicyGroupName(String target) {
  final lower = target.trim().toLowerCase();
  if (lower.isEmpty) return false;
  const tokens = <String>[
    '广告',
    '净化',
    '拦截',
    '隐私',
    'adblock',
    'adguard',
    'reject',
    'block',
  ];
  if (tokens.any(lower.contains)) return true;
  return RegExp(r'(?:^|[^a-z])ads?(?:$|[^a-z])').hasMatch(lower);
}

/// 纠偏部分机场订阅模板（如 PeakPass `RULE-SET,ads,🚀 节点选择`）误将纯广告/劫持规则集指向主代理组的缺陷：
/// - 杜绝网页后台广告追踪流量挤占美国家宽 / AnyTLS 多路复用会话并在 Wi-Fi 抖动时刷连接超时告警；
/// - 保留用户显式自定义规则（`userAddedRules`）以及订阅专门提供的「🛑 广告拦截 / 🍃 应用净化」可切换策略组。
List<String> sanitizeSubscriptionAdRejectRules(
  List<String> sourceRules, {
  Iterable<Rule> userAddedRules = const [],
}) {
  final userRawSet = <String>{
    for (final r in userAddedRules) r.rawValue.trim(),
  };
  return sourceRules.map((raw) {
    final trimmed = raw.trim();
    if (userRawSet.contains(trimmed)) return raw;
    final parts = trimmed.split(',').map((e) => e.trim()).toList();
    if (parts.length < 3) return raw;
    final type = parts[0].toUpperCase();
    final payloadLower = parts[1].toLowerCase();
    final isCanonicalAdRule =
        (type == 'RULE-SET' && _kAdRejectRuleProviders.contains(payloadLower)) ||
        (type == 'GEOSITE' &&
            (payloadLower == 'category-ads-all' ||
                payloadLower == 'category-ads'));
    if (!isCanonicalAdRule) return raw;

    final target = parts[2];
    final targetUpper = target.toUpperCase();
    if (targetUpper == 'REJECT' ||
        targetUpper == 'REJECT-DROP' ||
        targetUpper == 'PASS' ||
        targetUpper == 'DIRECT' ||
        _isDedicatedAdPolicyGroupName(target)) {
      return raw;
    }
    final rebuilt = <String>[
      parts[0],
      parts[1],
      'REJECT',
      ...parts.skip(3),
    ];
    return rebuilt.join(',');
  }).toList();
}

/// 消除 AnyTLS 节点「僵尸长空闲会话（NAT 半死黑洞）」导致的间歇性假死断联：
/// 部分订阅将 `min-idle-session` 设为 `>=1` 且 `idle-session-timeout` 设为 `300s`，
/// 导致 `anytls/session/client.go` 永不回收最后一条空闲 TCP 连接；当家庭路由或运营商 CGNAT 在 90~180s 静默丢弃映射后，
/// 下一次请求复用该半死会话会黑洞卡死 10~20 秒。收敛 `min-idle-session: 0` 且空闲超时 `<=60s`（巡检 `<=15s`），
/// 兼顾活跃期 0-RTT 多路复用与静默后干净重建连接。
List<dynamic> sanitizeAnyTlsIdleSessionParams(List<dynamic> rawProxies) {
  int? asPositiveInt(Object? value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value.trim());
    return null;
  }

  return rawProxies.map((item) {
    if (item is! Map) return item;
    final type = item['type']?.toString().trim().toLowerCase();
    if (type != 'anytls') return item;
    final copy = Map<String, dynamic>.from(item);
    final minIdle = asPositiveInt(copy['min-idle-session']);
    if (minIdle == null || minIdle > 0) {
      copy['min-idle-session'] = 0;
    }
    final idleTimeout = asPositiveInt(copy['idle-session-timeout']);
    if (idleTimeout == null || idleTimeout <= 5 || idleTimeout > 60) {
      copy['idle-session-timeout'] = 60;
    }
    final checkInterval = asPositiveInt(copy['idle-session-check-interval']);
    if (checkInterval == null || checkInterval <= 5 || checkInterval > 15) {
      copy['idle-session-check-interval'] = 15;
    }
    return copy;
  }).toList();
}

/// 修复机场订阅常见的「直连海外 DoH 死锁」与「通用海外 DNS/EDNS 国内递归泄露」双重缺陷：
/// 1. 若订阅已显式配置代理链海外解析器（如 `https://dns.google/dns-query#🚀 节点选择`）或开启了 `respect-rules: true`，
///    **绝不**向通用 `dns.nameserver` 混入国内 DNS；
/// 2. 若订阅写了未挂代理的被封海外解析器（如 `https://1.1.1.1/dns-query`）或旧式 `223.5.5.5` + 未挂代理 `fallback: [1.1.1.1, 8.8.8.8]`，
///    且规则模式下存在主代理策略组（`primaryProxyGroup`），自动将通用 `dns.nameserver` 升级为走主策略组的加密海外 DoH，
///    同时将国内直连域名与国内 `rule-providers` 定向收敛进 `nameserver-policy`（走国内高速 DoH），并补齐 `proxy-server-nameserver`，
///    兼顾海外零 DNS 泄露（`ip.net.coffee/dns` 全绿）与国内微信/淘宝/B 站满速 CDN 直连。
Map<String, dynamic> healDomesticDnsResolvers(
  Map<String, dynamic> sourceDns, {
  required Mode outboundMode,
  Map<String, dynamic>? ruleProviders,
  String? primaryProxyGroup,
}) {
  final dnsMap = Map<String, dynamic>.from(sourceDns);
  if (dnsMap['enable'] != true || outboundMode == Mode.global) {
    return dnsMap;
  }
  final respectRules = dnsMap['respect-rules'] == true;
  final cleanPrimaryGroup = primaryProxyGroup?.trim();
  final canRouteOverseasDnsViaGroup =
      outboundMode == Mode.rule &&
      cleanPrimaryGroup != null &&
      cleanPrimaryGroup.isNotEmpty;

  List<String> sanitizeBootstrapOrProxyServerList(
    Object? raw, {
    required List<String> fallback,
  }) {
    final items = raw is List
        ? raw
              .map((e) => e.toString().trim())
              .where((e) => e.isNotEmpty)
              .toList()
        : <String>[];
    final filtered = items
        .where((r) => !_isUnproxiedBlockedOverseasResolver(r))
        .toList();
    if (filtered.isEmpty) {
      return List<String>.from(fallback);
    }
    if (!_hasReliableDomesticResolver(filtered)) {
      return <String>{...fallback, ...filtered}.toList();
    }
    return filtered;
  }

  final rawNameservers = dnsMap['nameserver'] is List
      ? (dnsMap['nameserver'] as List)
            .map((e) => e.toString().trim())
            .where((e) => e.isNotEmpty)
            .toList()
      : <String>[];
  final hadBlockedUnproxiedNameserver =
      !respectRules && rawNameservers.any(_isUnproxiedBlockedOverseasResolver);
  final filteredNameservers = !respectRules
      ? rawNameservers
            .where((r) => !_isUnproxiedBlockedOverseasResolver(r))
            .toList()
      : rawNameservers;

  final rawFallback = dnsMap['fallback'] is List
      ? (dnsMap['fallback'] as List)
            .map((e) => e.toString().trim())
            .where((e) => e.isNotEmpty)
            .toList()
      : <String>[];
  final hadBlockedUnproxiedFallback =
      !respectRules && rawFallback.any(_isUnproxiedBlockedOverseasResolver);
  if (hadBlockedUnproxiedFallback) {
    dnsMap['fallback'] = rawFallback
        .where((r) => !_isUnproxiedBlockedOverseasResolver(r))
        .toList();
  }

  List<String> buildProxiedOverseasDoH(String groupName) => <String>[
    'https://cloudflare-dns.com/dns-query#$groupName&h3=false',
    'https://dns.google/dns-query#$groupName&h3=false',
  ];

  final List<String> finalNameservers;
  if (filteredNameservers.isEmpty) {
    finalNameservers = canRouteOverseasDnsViaGroup && hadBlockedUnproxiedNameserver
        ? buildProxiedOverseasDoH(cleanPrimaryGroup)
        : List<String>.from(_kReliableDomesticNameservers);
  } else if (canRouteOverseasDnsViaGroup &&
      hadBlockedUnproxiedFallback &&
      (dnsMap['fallback'] as List).isEmpty &&
      _hasReliableDomesticResolver(filteredNameservers) &&
      filteredNameservers.every((r) => !r.contains('#'))) {
    // Legacy Clash `nameserver: [223.5.5.5] + fallback: [1.1.1.1, 8.8.8.8]` pattern:
    // upgrade generic nameserver to proxied overseas DoH and move domestic to nameserver-policy!
    finalNameservers = buildProxiedOverseasDoH(cleanPrimaryGroup);
  } else if (outboundMode == Mode.direct &&
      !_hasReliableDomesticResolver(filteredNameservers)) {
    finalNameservers = <String>{
      ..._kReliableDomesticNameservers,
      ...filteredNameservers,
    }.toList();
  } else {
    finalNameservers = filteredNameservers;
  }

  dnsMap.putIfAbsent('prefer-h3', () => false);
  dnsMap['default-nameserver'] = sanitizeBootstrapOrProxyServerList(
    dnsMap['default-nameserver'],
    fallback: _kReliableDomesticBootstrapIps,
  );
  dnsMap['nameserver'] = finalNameservers;

  final rawProxyServerNs = dnsMap['proxy-server-nameserver'];
  final needsProxyServerNs =
      respectRules || finalNameservers.any((r) => r.contains('#'));
  if ((rawProxyServerNs is List && rawProxyServerNs.isNotEmpty) ||
      needsProxyServerNs) {
    final sanitizedProxyNs = sanitizeBootstrapOrProxyServerList(
      rawProxyServerNs,
      fallback: _kResilientEncryptedProxyServerResolvers,
    );
    // 始终并入纯 IP 加密 DoH (#h3=false) 与独立 TCP:853 DoT 双通道冗余：
    // 1) 全程加密防运营商 53 端口对机场节点域名的 UDP 抢答污染；
    // 2) 纯 IP 字面量零域名引导依赖，彻底消除网卡重绑或拥塞时的 DNS 鸡生蛋死锁。
    dnsMap['proxy-server-nameserver'] = <String>{
      ...sanitizedProxyNs,
      ..._kResilientEncryptedProxyServerResolvers,
    }.toList();
  }

  if (dnsMap['nameserver-policy'] is Map) {
    final cleanedPolicy = Map<String, dynamic>.from(
      dnsMap['nameserver-policy'] as Map,
    );
    // Avoid hard dependency on external GEOSITE.dat when defaultDns template was serialized.
    if (cleanedPolicy.containsKey('geosite:cn')) {
      final cnVal = cleanedPolicy.remove('geosite:cn');
      cleanedPolicy.putIfAbsent('+.cn', () => cnVal);
    }
    dnsMap['nameserver-policy'] = cleanedPolicy;
  }

  if (outboundMode == Mode.rule &&
      !_hasReliableDomesticResolver(finalNameservers)) {
    final policyMap = dnsMap['nameserver-policy'] is Map
        ? Map<String, dynamic>.from(dnsMap['nameserver-policy'] as Map)
        : <String, dynamic>{};
    for (final pattern in _kDomesticPolicyWildcardDomains) {
      policyMap.putIfAbsent(
        pattern,
        () => List<String>.from(_kDomesticDirectPolicyResolvers),
      );
    }
    if (ruleProviders != null) {
      for (final entry in ruleProviders.entries) {
        final key = entry.key.trim();
        if (!_kDomesticRuleProviderCandidates.contains(key.toLowerCase())) {
          continue;
        }
        final val = entry.value;
        if (val is! Map) continue;
        final behavior = (val['behavior'] ?? 'classical')
            .toString()
            .trim()
            .toLowerCase();
        if (behavior == 'domain' || behavior == 'classical') {
          policyMap.putIfAbsent(
            'rule-set:$key',
            () => List<String>.from(_kDomesticDirectPolicyResolvers),
          );
        }
      }
    }
    dnsMap['nameserver-policy'] = policyMap;
  }
  return dnsMap;
}

Future<PreparedProfile> makeRealProfileTask(MakeRealProfileState data) async {
  return compute<MakeRealProfileState, PreparedProfile>(
    _makeRealProfileTask,
    data,
  );
}

Future<PreparedProfile> _makeRealProfileTask(MakeRealProfileState data) async {
  final rawConfig = Map<String, dynamic>.from(data.rawConfig);
  final laneRoutes = <LaneScene, String>{};
  final realPatchConfig = data.realPatchConfig;
  final profilesPath = data.profilesPath;
  final profileId = data.profileId;
  final overrideDns = data.overrideDns;
  final addedRules = data.addedRules;
  final appendSystemDns = data.appendSystemDns;
  final defaultUA = data.defaultUA;
  String getProvidersFilePathInner(String type, String url) {
    // 官方静态规则集（如 MetaCubeX category-ai-!cn.mrs）跨订阅共享同一缓存路径，
    // 切换订阅或初始化「AI 独立代理底座」时 0 冷启动空窗、0 重复家宽流量消耗（仍在 homeDirPath 安全域内）。
    final isSharedOfficialRuleset =
        type == 'rules' &&
        url.startsWith(
          'https://raw.githubusercontent.com/MetaCubeX/meta-rules-dat/',
        );
    return join(
      profilesPath,
      'providers',
      isSharedOfficialRuleset ? 'shared' : profileId.toString(),
      type,
      url.toMd5(),
    );
  }

  rawConfig['external-controller'] = realPatchConfig.externalController.value;
  rawConfig.remove('external-controller-unix');
  rawConfig.remove('external-controller-pipe');
  rawConfig.remove('external-controller-tls');
  rawConfig.remove('external-doh-server');
  rawConfig.remove('external-ui-name');
  // 净化不可信订阅中的入站监听与内核级端口映射字段，严防绕过 allow-lan: false 在 0.0.0.0 开启后门
  rawConfig.remove('listeners');
  rawConfig.remove('tunnels');
  rawConfig.remove('tuic-server');
  rawConfig.remove('ss-config');
  rawConfig.remove('shadowsocks-config');
  rawConfig.remove('vmess-config');
  rawConfig.remove('iptables');
  if (rawConfig['dns'] is Map) {
    rawConfig['dns'] = Map<String, dynamic>.from(rawConfig['dns'] as Map)
      ..remove('listen');
  }
  rawConfig['external-ui'] = '';
  rawConfig['interface-name'] = '';
  rawConfig['external-ui-url'] = '';
  if (rawConfig['ntp'] is Map) {
    final ntpCopy = Map<String, dynamic>.from(rawConfig['ntp'] as Map);
    ntpCopy['write-to-system'] = false;
    rawConfig['ntp'] = ntpCopy;
  }
  final hasActiveAiLane = data.lanes.any(
    (lane) => lane.scene == LaneScene.ai && lane.enable,
  );
  final captureIpv6InTun =
      realPatchConfig.tun.enable && hasActiveAiLane && !realPatchConfig.ipv6;

  rawConfig['tcp-concurrent'] = realPatchConfig.tcpConcurrent;
  rawConfig['unified-delay'] = realPatchConfig.unifiedDelay;
  rawConfig['ipv6'] = realPatchConfig.ipv6 || captureIpv6InTun;
  rawConfig['log-level'] = realPatchConfig.logLevel.name;
  rawConfig['port'] = 0;
  rawConfig['socks-port'] = 0;
  rawConfig['keep-alive-interval'] = realPatchConfig.keepAliveInterval;
  rawConfig['mixed-port'] = realPatchConfig.mixedPort;
  rawConfig['port'] = realPatchConfig.port;
  rawConfig['socks-port'] = realPatchConfig.socksPort;
  rawConfig['redir-port'] = realPatchConfig.redirPort;
  rawConfig['tproxy-port'] = realPatchConfig.tproxyPort;
  rawConfig['find-process-mode'] = realPatchConfig.findProcessMode.name;
  rawConfig['allow-lan'] = realPatchConfig.allowLan;
  // Stage YAML in 'rule' mode whenever realPatchConfig.mode is non-rule so
  // AI Shield listeners (:27890) can safely compile into hard-locked 'proxy:'
  // mode BEFORE SetupAction commits Mode.global / Mode.direct live on the tunnel.
  rawConfig['mode'] = realPatchConfig.mode != Mode.rule
      ? Mode.rule.name
      : realPatchConfig.mode.name;
  // 采用干净白名单构造 tun 字典，杜绝订阅残留脏字段（如非法 dns-mode / auto-redirect / inet4-route-address）
  // 导致 sing-tun 启动报错；若订阅显式指定了合法 sing-tun dns-mode（disabled/native/hijack）且系统未强制关闭，予以兼容保留。
  final rawProfileDnsMode = rawConfig['tun'] is Map
      ? (rawConfig['tun'] as Map)['dns-mode']?.toString().trim()
      : null;
  const validSingTunDnsModes = {'disabled', 'native', 'hijack'};
  final String? resolvedTunDnsMode = switch (data.defaultTunDnsMode) {
    'disabled' => 'disabled',
    final String fallbackMode =>
      (rawProfileDnsMode != null &&
              validSingTunDnsModes.contains(rawProfileDnsMode))
          ? rawProfileDnsMode
          : fallbackMode,
    null =>
      (rawProfileDnsMode != null &&
              validSingTunDnsModes.contains(rawProfileDnsMode))
          ? rawProfileDnsMode
          : null,
  };
  rawConfig['tun'] = <String, dynamic>{
    'enable': realPatchConfig.tun.enable,
    'device': realPatchConfig.tun.device,
    'dns-hijack': realPatchConfig.tun.dnsHijack,
    'stack': realPatchConfig.tun.stack.name,
    'mtu': 1500,
    'route-address': realPatchConfig.tun.routeAddress,
    if (captureIpv6InTun) 'inet6-address': const ['fdfe:dcba:9876::1/126'],
    if (realPatchConfig.tun.routeExcludeAddress.isNotEmpty)
      'route-exclude-address': realPatchConfig.tun.routeExcludeAddress,
    'auto-route': realPatchConfig.tun.autoRoute,
    'strict-route': realPatchConfig.tun.strictRoute,
    // 显式写死自动探测出口网卡：桌面 auto-route 完全依赖核心选出口接口，
    // 网络切换(Wi-Fi/有线/休眠唤醒/换网段)后精准重绑物理出口。
    'auto-detect-interface': true,
    // macOS 下使用 sing-tun 原生 SCDynamicStore DNS 模式（进程退出时由 configd 自动回收）。
    'dns-mode': ?resolvedTunDnsMode,
  };
  rawConfig['geodata-loader'] = realPatchConfig.geodataLoader.name;
  if (rawConfig['sniffer'] is Map &&
      (rawConfig['sniffer'] as Map)['sniff'] is Map) {
    final snifferClone = Map<String, dynamic>.from(
      rawConfig['sniffer'] as Map,
    );
    final sniffClone = <String, dynamic>{};
    for (final entry in ((snifferClone['sniff']) as Map).entries) {
      if (entry.value is Map) {
        final itemMap = Map<String, dynamic>.from(entry.value as Map);
        if (itemMap['ports'] is List) {
          itemMap['ports'] = (itemMap['ports'] as List)
              .map((item) => item.toString())
              .toList();
        }
        sniffClone[entry.key.toString()] = itemMap;
      } else {
        sniffClone[entry.key.toString()] = entry.value;
      }
    }
    snifferClone['sniff'] = sniffClone;
    rawConfig['sniffer'] = snifferClone;
  }
  if (rawConfig['profile'] == null) {
    rawConfig['profile'] = {};
  }
  if (rawConfig['proxies'] is List) {
    rawConfig['proxies'] = sanitizeAnyTlsIdleSessionParams(
      List<dynamic>.from(rawConfig['proxies'] as List),
    );
  }
  if (rawConfig['proxy-providers'] is Map) {
    final proxyProviders = Map<String, dynamic>.from(
      rawConfig['proxy-providers'] as Map,
    );
    for (final key in proxyProviders.keys.toList()) {
      final rawProv = proxyProviders[key];
      if (rawProv is! Map) continue;
      final proxyProvider = Map<String, dynamic>.from(rawProv);
      final type = proxyProvider['type']?.toString().trim().toLowerCase();
      final url = proxyProvider['url']?.toString();
      if (type == 'http' && url != null && url.isNotEmpty) {
        proxyProvider['path'] = getProvidersFilePathInner('proxies', url);
      }
      if (proxyProvider['health-check'] is Map) {
        final hc = Map<String, dynamic>.from(
          proxyProvider['health-check'] as Map,
        );
        if (hc['url'] is String) {
          hc['url'] = upgradeInsecureHealthCheckUrl(hc['url'] as String);
        }
        proxyProvider['health-check'] = hc;
      }
      proxyProviders[key.toString()] = proxyProvider;
    }
    rawConfig['proxy-providers'] = proxyProviders;
  }
  if (rawConfig['rule-providers'] is Map) {
    final ruleProviders = Map<String, dynamic>.from(
      rawConfig['rule-providers'] as Map,
    );
    for (final key in ruleProviders.keys.toList()) {
      final rawProv = ruleProviders[key];
      if (rawProv is! Map) continue;
      final ruleProvider = Map<String, dynamic>.from(rawProv);
      final type = ruleProvider['type']?.toString().trim().toLowerCase();
      final url = ruleProvider['url']?.toString();
      if (type == 'http' && url != null && url.isNotEmpty) {
        ruleProvider['path'] = getProvidersFilePathInner('rules', url);
      }
      ruleProviders[key.toString()] = ruleProvider;
    }
    rawConfig['rule-providers'] = ruleProviders;
  }
  rawConfig['profile']['store-selected'] = false;
  rawConfig['geox-url'] = realPatchConfig.geoXUrl.toJson();
  rawConfig['global-ua'] = realPatchConfig.globalUa ?? defaultUA;
  if (rawConfig['hosts'] == null) {
    rawConfig['hosts'] = {};
  }
  for (final host in realPatchConfig.hosts.entries) {
    rawConfig['hosts'][host.key] = host.value.splitByMultipleSeparators;
  }
  if (rawConfig['dns'] == null || rawConfig['dns'] is! Map) {
    rawConfig['dns'] = <String, dynamic>{};
  } else {
    rawConfig['dns'] = Map<String, dynamic>.from(rawConfig['dns'] as Map);
  }
  final isEnableDns = rawConfig['dns']['enable'] == true;
  const systemDns = 'system://';
  if (overrideDns || !isEnableDns) {
    final dns = switch (!isEnableDns) {
      true => realPatchConfig.dns.copyWith(
        nameserver: [...realPatchConfig.dns.nameserver, systemDns],
      ),
      false => realPatchConfig.dns,
    };
    rawConfig['dns'] = dns.toJson();
    rawConfig['dns']['nameserver-policy'] = {};
    for (final entry in dns.nameserverPolicy.entries) {
      rawConfig['dns']['nameserver-policy'][entry.key] =
          entry.value.splitByMultipleSeparators;
    }
  }
  if (realPatchConfig.tun.enable) {
    // 深度代理(TUN)防污染兜底：即使未开启 overrideDns，若机场订阅漏写 enhanced-mode 或配成 redir-host，
    // 仍强制升级为 fake-ip 并补齐基础解析器与白名单，防止全机 DNS 抢答污染与 4096 映射表溢出断流。
    final dnsMap = Map<String, dynamic>.from(rawConfig['dns'] as Map);
    dnsMap['enable'] = true;
    final rawEnhanced = dnsMap['enhanced-mode']?.toString().trim().toLowerCase();
    if (rawEnhanced != 'fake-ip') {
      dnsMap['enhanced-mode'] = 'fake-ip';
    }
    if ((dnsMap['fake-ip-range']?.toString().trim() ?? '').isEmpty) {
      dnsMap['fake-ip-range'] = '198.18.0.1/16';
    }
    final existingDefaultNs = dnsMap['default-nameserver'];
    if (existingDefaultNs is! List || existingDefaultNs.isEmpty) {
      dnsMap['default-nameserver'] = const ['223.5.5.5', '119.29.29.29'];
    }
    final existingNs = dnsMap['nameserver'];
    if (existingNs is! List || existingNs.isEmpty) {
      dnsMap['nameserver'] = const [
        'https://doh.pub/dns-query',
        'https://dns.alidns.com/dns-query',
      ];
    }
    final existingProxyServerNs = dnsMap['proxy-server-nameserver'];
    if (existingProxyServerNs is! List || existingProxyServerNs.isEmpty) {
      dnsMap['proxy-server-nameserver'] = const [
        'https://doh.pub/dns-query',
        'https://dns.alidns.com/dns-query',
      ];
    }
    final existingFilter = dnsMap['fake-ip-filter'] is List
        ? List<String>.from(
            (dnsMap['fake-ip-filter'] as List).map((e) => e.toString()),
          )
        : <String>[];
    dnsMap['fake-ip-filter'] = <String>{
      ...defaultFakeIpFilter,
      ...existingFilter,
    }.toList();
    rawConfig['dns'] = dnsMap;
  }
  if (rawConfig['dns'] is Map) {
    rawConfig['dns'] = healDomesticDnsResolvers(
      Map<String, dynamic>.from(rawConfig['dns'] as Map),
      outboundMode: realPatchConfig.mode,
      ruleProviders: rawConfig['rule-providers'] is Map
          ? Map<String, dynamic>.from(rawConfig['rule-providers'] as Map)
          : null,
      primaryProxyGroup: resolvePrimaryProxyGroupForSplitDns(rawConfig),
    );
  }
  // 保障即使旧版持久化配置只存了 2 条 fake-ip-filter，在开启 Fake-IP 时仍合并关键内网/NCSI/OrbStack/Tailscale 豁免。
  if (rawConfig['dns'] is Map &&
      rawConfig['dns']['enhanced-mode']?.toString().toLowerCase() ==
          'fake-ip') {
    final dnsMap = Map<String, dynamic>.from(rawConfig['dns'] as Map);
    final curFilter = dnsMap['fake-ip-filter'] is List
        ? List<String>.from(
            (dnsMap['fake-ip-filter'] as List).map((e) => e.toString()),
          )
        : <String>[];
    dnsMap['fake-ip-filter'] = <String>{
      ...defaultFakeIpFilter,
      ...curFilter,
    }.toList();
    rawConfig['dns'] = dnsMap;
  }
  if (captureIpv6InTun && rawConfig['dns'] is Map) {
    final dnsCopy = Map<String, dynamic>.from(rawConfig['dns'] as Map);
    dnsCopy['ipv6'] = false;
    rawConfig['dns'] = dnsCopy;
  }
  if (appendSystemDns) {
    final List<String> nameserver = List<String>.from(
      rawConfig['dns']['nameserver'] ?? [],
    );
    if (!nameserver.contains(systemDns)) {
      rawConfig['dns']['nameserver'] = [...nameserver, systemDns];
    }
  }
  List<String> rules = [];
  if (data.rules.isEmpty) {
    if (rawConfig['rules'] != null) {
      rules = List<String>.from(rawConfig['rules']);
    }
    if (addedRules.isNotEmpty) {
      final hasMatchPlaceholder = addedRules.any(
        (item) => item.ruleTarget?.toUpperCase() == 'MATCH',
      );
      String? replacementTarget;

      if (hasMatchPlaceholder) {
        for (int i = rules.length - 1; i >= 0; i--) {
          final parsed = Rule.parse(rules[i]);
          if (parsed.ruleAction == RuleAction.MATCH) {
            final target = parsed.ruleTarget;
            if (target != null && target.isNotEmpty) {
              replacementTarget = target;
              break;
            }
          }
        }
      }
      final List<String> finalAddedRules;

      if (replacementTarget?.isNotEmpty == true) {
        finalAddedRules = [];
        for (int i = 0; i < addedRules.length; i++) {
          final parsed = addedRules[i];
          if (parsed.ruleTarget?.toUpperCase() == 'MATCH') {
            finalAddedRules.add(
              parsed.copyWith(ruleTarget: replacementTarget).rawValue,
            );
          } else {
            finalAddedRules.add(addedRules[i].rawValue);
          }
        }
      } else {
        finalAddedRules = addedRules.map((e) => e.rawValue).toList();
      }
      rules = [...finalAddedRules, ...rules];
    }
  } else {
    rules = data.rules.map((item) => item.rawValue).toList();
  }
  if (realPatchConfig.mode == Mode.rule) {
    rules = sanitizeSubscriptionAdRejectRules(
      rules,
      userAddedRules: data.rules.isEmpty ? addedRules : data.rules,
    );
    rules = enforceNoResolveOnDirectIpRules(
      rules,
      ruleProviders: rawConfig['rule-providers'] is Map
          ? Map<String, dynamic>.from(rawConfig['rule-providers'] as Map)
          : null,
    );
  }
  if (data.proxyGroups.isNotEmpty) {
    rawConfig['proxy-groups'] = data.proxyGroups;
  }
  if (rawConfig['proxy-groups'] is List) {
    rawConfig['proxy-groups'] = (rawConfig['proxy-groups'] as List).map((item) {
      if (item is! Map) return item;
      final groupMap = Map<String, dynamic>.from(item);
      if (groupMap['url'] is String) {
        groupMap['url'] = upgradeInsecureHealthCheckUrl(
          groupMap['url'] as String,
        );
      }
      return groupMap;
    }).toList();
  }
  // === 场景专线注入（AI 专线等）===
  // 注意必须在 proxy-groups 定稿后“追加”，绝不能覆盖（standard 模式下订阅自带组不在 data.proxyGroups 里）。
  final lanes = data.lanes.where((lane) {
    if (!lane.enable) return false;
    // AI 护航即使 target == null 也必须进入编译器触发 Fail-Closed REJECT 熔断组与 :27890 保护。
    return lane.scene == LaneScene.ai ||
        laneSceneInfoOf(lane.scene).toDirect ||
        lane.target != null;
  }).toList();
  if (lanes.isNotEmpty) {
    final ruleProviders = Map<String, dynamic>.from(
      rawConfig['rule-providers'] ?? {},
    );
    final groups = List<dynamic>.from(rawConfig['proxy-groups'] ?? []);
    // 收集当前配置里所有“合法代理名”，用于在注入前校验专线绑定的节点名是否仍存在。
    // 来源：proxies 里每个节点的 name ∪ proxy-groups 里每个组的 name ∪ 内置名(DIRECT/REJECT)。
    // 换订阅/节点改名/节点下线后，lane 持久化的旧 proxyName 可能已失效；
    // 若把失效名塞进 select 组，mihomo 会拒绝整份配置(连底座代理一起掉线)。
    final validProxyNames = <String>{'DIRECT', 'REJECT'};
    for (final proxy in List<dynamic>.from(rawConfig['proxies'] ?? [])) {
      final name = (proxy is Map) ? proxy['name'] : null;
      if (name is String && name.isNotEmpty) {
        validProxyNames.add(name);
      }
    }
    for (final group in groups) {
      final name = (group is Map) ? group['name'] : null;
      if (name is String && name.isNotEmpty) {
        validProxyNames.add(name);
      }
    }
    final aiTopRules = <String>[];
    final laneRules = <String>[];
    for (final lane in lanes) {
      if (lane.scene == LaneScene.ai) {
        final compiled = injectAiShieldConfig(
          aiLane: lane,
          shieldConfig: data.aiShield,
          outboundMode: realPatchConfig.mode,
          rawConfig: rawConfig,
          ruleProviders: ruleProviders,
          groups: groups,
          validProxyNames: validProxyNames,
          verifiedBackupProxies: data.aiShieldVerifiedBackupProxies,
          providerPathBuilder: getProvidersFilePathInner,
          preferredRelayProxy: data.preferredRelayProxy,
          blockTunIpv6Leak: captureIpv6InTun,
        );
        laneRoutes[LaneScene.ai] = compiled.groupName;
        aiTopRules.addAll(compiled.topRules);
        continue;
      }
      final info = laneSceneInfoOf(lane.scene);
      // toDirect(直连)：规则直接指向 DIRECT，无需节点/组；
      // 其余(AI/流媒体)：路由到本场景 select 组(默认选中绑定节点，附 DIRECT 兜底)。
      final String routeTo;
      if (info.toDirect) {
        routeTo = 'DIRECT';
      } else {
        var groupName = info.groupName;
        var suffix = 2;
        while (validProxyNames.contains(groupName)) {
          groupName = '${info.groupName} ($suffix)';
          suffix++;
        }
        routeTo = groupName;
        // 校验绑定节点名是否仍在当前配置中：失效则降级为纯直连([DIRECT])，
        // 绝不把失效名塞进组(否则核心拒绝整份配置)；有效则维持原行为([节点名, DIRECT])。
        final proxyName = lane.target!.proxyName;
        final providerNames =
            (rawConfig['proxy-providers'] as Map?)?.keys
                .whereType<String>()
                .toList() ??
            const <String>[];
        final laneGroup = <String, dynamic>{'name': routeTo, 'type': 'select'};
        if (validProxyNames.contains(proxyName)) {
          laneGroup['proxies'] = [
            proxyName,
            if (proxyName != 'DIRECT') 'DIRECT',
          ];
        } else if (providerNames.isNotEmpty) {
          // Provider members are loaded by mihomo, not present in raw proxies.
          final escapedName = RegExp.escape(proxyName).replaceAll('`', r'\x60');
          laneGroup['use'] = providerNames;
          laneGroup['filter'] = '^$escapedName\$';
        } else {
          commonPrint.log(
            '[lane] 专线节点 "$proxyName" 不在当前配置(换订阅/改名/下线?)，'
            '${info.groupName} 组降级直连',
          );
          laneGroup['proxies'] = ['DIRECT'];
        }
        groups.add(laneGroup);
        validProxyNames.add(routeTo);
      }
      laneRoutes[lane.scene] = routeTo;
      // 用户自定义域名最具体，放最前。
      for (final domain in lane.extraDomains) {
        final d = domain.trim();
        if (d.isEmpty) continue;
        laneRules.add('DOMAIN-SUFFIX,$d,$routeTo');
      }
      // 本场景的多个精确规则集：各自一个 rule-provider(自动更新) + RULE-SET。
      for (final src in info.ruleSets) {
        var providerName = info.providerNameOf(src.name);
        var suffix = 2;
        while (ruleProviders.containsKey(providerName)) {
          providerName = '${info.providerNameOf(src.name)}-$suffix';
          suffix++;
        }
        ruleProviders[providerName] = {
          'type': 'http',
          'behavior': info.ruleSetBehavior,
          'format': info.ruleSetFormat,
          'interval': info.ruleSetInterval,
          'url': src.url,
          'path': getProvidersFilePathInner('rules', src.url),
        };
        laneRules.add('RULE-SET,$providerName,$routeTo');
      }
    }
    rawConfig['rule-providers'] = ruleProviders;
    rawConfig['proxy-groups'] = groups;
    // 在规则分流模式下，确保微信图文/支付 MMTLS 与国内语音云输入法（火山方舟/豆包 ASR）高频域名稳定直连，
    // 除非用户已在自定义规则或 AI 自定义域中显式指定了该域名。
    final essentialDomesticRules = <String>[];
    if (realPatchConfig.mode == Mode.rule) {
      const essentialDomesticSuffixes = <String>[
        'cn',
        'weixin.qq.com',
        'qq.com',
        'qpic.cn',
        'gtimg.com',
        'wechat.com',
        'tenpay.com',
        'servicewechat.com',
        'taobao.com',
        'tmall.com',
        'alicdn.com',
        'alipay.com',
        'xiaohongshu.com',
        'xhscdn.com',
        'bilibili.com',
        'bilivideo.com',
        'bilivideo.cn',
        'hdslb.com',
        'baidu.com',
        'jd.com',
        'douyin.com',
        '163.com',
        '126.com',
        'aliyuncs.com',
        'volces.com',
        'volcengine.com',
      ];
      const essentialDomesticExact = <String>[
        'openspeech.bytedance.com',
      ];
      String normalizeRuleDomain(String raw) => raw
          .trim()
          .toLowerCase()
          .replaceFirst(RegExp(r'^(?:\+\.|\*\.|\.)+'), '')
          .replaceFirst(RegExp(r'\.+$'), '');
      final userExplicitDomains = <String>{
        for (final r in addedRules)
          if (r.content != null && r.content!.trim().isNotEmpty)
            normalizeRuleDomain(r.content!),
        for (final lane in lanes)
          for (final d in lane.extraDomains)
            if (d.trim().isNotEmpty) normalizeRuleDomain(d),
      }..remove('');
      bool isUserOverridden(String domain) {
        final target = normalizeRuleDomain(domain);
        if (target.isEmpty) return false;
        return userExplicitDomains.any(
          (host) =>
              host == target ||
              host.endsWith('.$target') ||
              target.endsWith('.$host'),
        );
      }
      for (final suffix in essentialDomesticSuffixes) {
        if (!isUserOverridden(suffix)) {
          essentialDomesticRules.add('DOMAIN-SUFFIX,$suffix,DIRECT');
        }
      }
      for (final exact in essentialDomesticExact) {
        if (!isUserOverridden(exact)) {
          essentialDomesticRules.add('DOMAIN,$exact,DIRECT');
        }
      }
    }
    // 专线规则必须在通用规则（GEOIP,CN / MATCH）之前，且 AI 安全防线规则居最顶层。
    rules = [...aiTopRules, ...laneRules, ...essentialDomesticRules, ...rules];
  }
  // TUN 深度代理下无论订阅是否已定义 sniffer，均合并补齐 parse-pure-ip 与 TLS/QUIC/HTTP 嗅探，
  // 杜绝订阅自带残缺 sniffer（如漏写 QUIC 443 或关闭 parse-pure-ip）导致浏览器内置 DoH + QUIC 流量漏过 AI 护航规则。
  if (realPatchConfig.tun.enable) {
    final existingSniffer = rawConfig['sniffer'] is Map
        ? Map<String, dynamic>.from(rawConfig['sniffer'] as Map)
        : <String, dynamic>{};
    final existingSniff = existingSniffer['sniff'] is Map
        ? Map<String, dynamic>.from(existingSniffer['sniff'] as Map)
        : <String, dynamic>{};
    existingSniff.putIfAbsent('TLS', () => {'ports': ['443', '8443']});
    existingSniff.putIfAbsent('QUIC', () => {'ports': ['443']});
    existingSniff.putIfAbsent('HTTP', () => {'ports': ['80', '8080']});
    existingSniffer['enable'] = true;
    existingSniffer['parse-pure-ip'] = true;
    existingSniffer['sniff'] = existingSniff;
    rawConfig['sniffer'] = existingSniffer;
  }
  rawConfig['rules'] = rules;
  final yaml = await _encodeYaml(Map<String, dynamic>.from(rawConfig));
  return PreparedProfile(yaml, yaml.toMd5(), laneRoutes);
}

Future<List<String>> shakingProfileTask(
  VM2<Iterable<int>, Iterable<int>> data,
) async {
  return compute<
    VM3<Iterable<int>, Iterable<int>, RootIsolateToken>,
    List<String>
  >(_shakingProfileTask, VM3(data.a, data.b, RootIsolateToken.instance!));
}

Future<List<String>> _shakingProfileTask(
  VM3<Iterable<int>, Iterable<int>, RootIsolateToken> data,
) async {
  final profileIds = data.a;
  final scriptIds = data.b;
  final token = data.c;
  BackgroundIsolateBinaryMessenger.ensureInitialized(token);
  final profilesDir = Directory(await appPath.profilesPath);
  final scriptsDir = Directory(await appPath.scriptsDirPath);
  final providersDir = Directory(await appPath.getProvidersRootPath());
  final List<String> targets = [];
  void scanDirectory(
    Directory dir,
    Iterable<int> baseNames, {
    bool skipProvidersFolder = false,
  }) {
    if (!dir.existsSync()) return;
    final entities = dir.listSync(recursive: false, followLinks: false);

    for (final entity in entities) {
      if (entity is File) {
        final id = basenameWithoutExtension(entity.path);
        if (!baseNames.contains(int.tryParse(id))) {
          targets.add(entity.path);
        }
      } else if (skipProvidersFolder && entity is Directory) {
        if (basename(entity.path) == 'providers') {
          continue;
        }
      }
    }
  }

  scanDirectory(profilesDir, profileIds, skipProvidersFolder: true);
  scanDirectory(providersDir, profileIds);
  scanDirectory(scriptsDir, scriptIds);
  return targets;
}

Future<String> encodeLogsTask(List<Log> data) async {
  return compute<List<Log>, String>(_encodeLogsTask, data);
}

Future<String> _encodeLogsTask(List<Log> data) async {
  final logsRaw = data.map((item) => item.toString());
  final logsRawString = logsRaw.join('\n');
  return logsRawString;
}

Future<MigrationData> oldToNowTask(Map<String, Object?> data) async {
  final homeDir = await appPath.homeDirPath;
  return compute<VM3<Map<String, Object?>, String, String>, MigrationData>(
    _oldToNowTask,
    VM3(data, homeDir, homeDir),
  );
}

Future<MigrationData> _oldToNowTask(
  VM3<Map<String, Object?>, String, String> data,
) async {
  final configMap = data.a;
  final sourcePath = data.b;
  final targetPath = data.c;

  final accessControlMap = configMap['accessControl'];
  final isAccessControl = configMap['isAccessControl'];
  if (accessControlMap != null) {
    (accessControlMap as Map)['enable'] = isAccessControl;
    if (configMap['vpnProps'] != null) {
      final vpnPropsRaw = configMap['vpnProps'] as Map;
      vpnPropsRaw['accessControl'] = accessControlMap;
    }
  }
  if (configMap['vpnProps'] != null) {
    final vpnPropsRaw = configMap['vpnProps'] as Map;
    vpnPropsRaw['accessControlProps'] = vpnPropsRaw['accessControl'];
  }
  configMap['davProps'] = configMap['dav'];
  final appSettingProps =
      configMap['appSetting'] as Map<String, dynamic>? ?? {};
  appSettingProps['restoreStrategy'] = appSettingProps['recoveryStrategy'];
  configMap['appSettingProps'] = appSettingProps;
  configMap['proxiesStyleProps'] = configMap['proxiesStyle'];
  configMap['proxiesStyleProps'] = configMap['proxiesStyle'];
  // final overwriteMap = configMap['overwrite'] as Map? ?? {};
  // configMap['overwriteType'] = overwriteMap['type'];
  // configMap['scriptId'] = overwriteMap['scriptOverwrite'];
  List rawScripts = configMap['scripts'] as List<dynamic>? ?? [];
  if (rawScripts.isEmpty) {
    final scriptPropsJson = configMap['scriptProps'] as Map<String, dynamic>?;
    if (scriptPropsJson != null) {
      rawScripts = scriptPropsJson['scripts'] as List<dynamic>? ?? [];
    }
  }
  final Map<String, int> idMap = {};
  final List<Script> scripts = [];
  for (final rawScript in rawScripts) {
    final id = rawScript['id'] as String?;
    final content = rawScript['content'] as String?;
    final label = rawScript['label'] as String?;
    if (id == null || content == null || label == null) {
      continue;
    }
    final newId = idMap.updateCacheValue(rawScript['id'], () => snowflake.id);
    final path = _getScriptPath(targetPath, newId.toString());
    final file = File(path);
    await file.safeWriteAsString(content);
    scripts.add(
      Script(id: newId, label: label, lastUpdateTime: DateTime.now()),
    );
  }
  final List rawRules = configMap['rules'] as List<dynamic>? ?? [];
  final List<Rule> rules = [];
  final List<ProfileRuleLink> links = [];
  for (final rawRule in rawRules) {
    final id = idMap.updateCacheValue(rawRule['id'], () => snowflake.id);
    rawRule['id'] = id;
    final value = rawRule['value'] ?? '';
    rules.add(Rule.parse(value, id: id));
    links.add(ProfileRuleLink(ruleId: id));
  }
  final List rawProfiles = configMap['profiles'] as List<dynamic>? ?? [];
  final List<Profile> profiles = [];
  for (final rawProfile in rawProfiles) {
    final rawId = rawProfile['id'] as String?;
    if (rawId == null) {
      continue;
    }
    final profileId = idMap.updateCacheValue(rawId, () => snowflake.id);
    rawProfile['id'] = profileId;
    final overwrite = rawProfile['overwrite'] as Map?;
    if (overwrite != null) {
      final standardOverwrite = overwrite['standardOverwrite'] as Map?;
      if (standardOverwrite != null) {
        final addedRules = standardOverwrite['addedRules'] as List? ?? [];
        for (final addRule in addedRules) {
          final id = idMap.updateCacheValue(addRule['id'], () => snowflake.id);
          final value = addRule['value'] ?? '';
          rules.add(Rule.parse(value, id: id));
          links.add(
            ProfileRuleLink(
              profileId: profileId,
              ruleId: id,
              scene: RuleScene.added,
            ),
          );
        }
        final disabledRuleIds = standardOverwrite['disabledRuleIds'] as List?;
        if (disabledRuleIds != null) {
          for (final disabledRuleId in disabledRuleIds) {
            final newDisabledRuleId = idMap[disabledRuleId];
            if (newDisabledRuleId != null) {
              links.add(
                ProfileRuleLink(
                  profileId: profileId,
                  ruleId: newDisabledRuleId,
                  scene: RuleScene.disabled,
                ),
              );
            }
          }
        }
      }
      final scriptOverwrite = overwrite['scriptOverwrite'] as Map?;
      if (scriptOverwrite != null) {
        final scriptId = scriptOverwrite['scriptId'] as String?;
        rawProfile['scriptId'] = scriptId != null ? idMap[scriptId] : null;
      }
      rawProfile['overwriteType'] = overwrite['type'];
    }

    final sourceFile = File(_getProfilePath(sourcePath, rawId));
    final targetFilePath = _getProfilePath(targetPath, profileId.toString());
    await sourceFile.safeCopy(targetFilePath);
    profiles.add(Profile.fromJson(rawProfile));
  }
  final currentProfileId = configMap['currentProfileId'];
  configMap['currentProfileId'] = currentProfileId != null
      ? idMap[currentProfileId]
      : null;
  return MigrationData(
    configMap: configMap,
    profiles: profiles,
    rules: rules,
    scripts: scripts,
    links: links,
  );
}

Future<String> backupTask(
  Map<String, dynamic> configMap,
  Iterable<String> fileNames,
) async {
  return compute<
    VM3<Map<String, dynamic>, Iterable<String>, RootIsolateToken>,
    String
  >(_backupTask, VM3(configMap, fileNames, RootIsolateToken.instance!));
}

Future<String> _backupTask<T>(
  VM3<Map<String, dynamic>, Iterable<String>, RootIsolateToken> args,
) async {
  final configMap = args.a;
  final fileNames = args.b;
  final token = args.c;
  BackgroundIsolateBinaryMessenger.ensureInitialized(token);
  final dbPath = await appPath.databasePath;
  final configStr = json.encode(configMap);
  final profilesDir = Directory(await appPath.profilesPath);
  final scriptsDir = Directory(await appPath.scriptsDirPath);
  final tempZipFilePath = await appPath.tempFilePath;
  final tempDBFile = File(await appPath.tempFilePath);
  final tempConfigFile = File(await appPath.tempFilePath);
  final dbFile = File(dbPath);
  if (await dbFile.exists()) {
    await dbFile.copy(tempDBFile.path);
  }
  final encoder = ZipFileEncoder();
  encoder.create(tempZipFilePath);
  await tempConfigFile.writeAsString(configStr);
  await encoder.addFile(tempDBFile, backupDatabaseName);
  await encoder.addFile(tempConfigFile, configJsonName);
  if (await profilesDir.exists()) {
    await encoder.addDirectory(
      profilesDir,
      filter: (file, _) {
        if (!fileNames.contains(basename(file.path))) {
          return ZipFileOperation.skip;
        }
        return ZipFileOperation.include;
      },
    );
  }
  if (await scriptsDir.exists()) {
    await encoder.addDirectory(
      scriptsDir,
      filter: (file, _) {
        if (!fileNames.contains(basename(file.path))) {
          return ZipFileOperation.skip;
        }
        return ZipFileOperation.include;
      },
    );
  }
  encoder.close();
  await tempConfigFile.safeDelete();
  await tempDBFile.safeDelete();
  return tempZipFilePath;
}

Future<MigrationData> restoreTask() async {
  return compute<RootIsolateToken, MigrationData>(
    _restoreTask,
    RootIsolateToken.instance!,
  );
}

Future<MigrationData> _restoreTask(RootIsolateToken token) async {
  BackgroundIsolateBinaryMessenger.ensureInitialized(token);
  final backupFilePath = await appPath.backupFilePath;
  final restoreDirPath = await appPath.restoreDirPath;
  final homeDirPath = await appPath.homeDirPath;
  final input = InputFileStream(backupFilePath);
  try {
    final archive = decodeBackupZip(input);
    await extractBackupArchive(archive, Directory(restoreDirPath));
  } finally {
    await input.close();
  }
  final restoreConfigFile = File(join(restoreDirPath, configJsonName));
  if (!await restoreConfigFile.exists()) {
    throw currentAppLocalizations.invalidBackupFile;
  }
  final restoreConfigMap =
      json.decode(await restoreConfigFile.readAsString())
          as Map<String, Object?>?;
  final version = restoreConfigMap?['version'] ?? 0;
  MigrationData migrationData = MigrationData(configMap: restoreConfigMap);
  if (version == 0 && restoreConfigMap != null) {
    migrationData = await _oldToNowTask(
      VM3(restoreConfigMap, restoreDirPath, homeDirPath),
    );
    return migrationData;
  }
  final backupDatabaseFile = File(join(restoreDirPath, backupDatabaseName));
  if (!await backupDatabaseFile.exists()) {
    return migrationData;
  }
  final database = Database(
    driftDatabase(
      name: 'database',
      native: DriftNativeOptions(
        databaseDirectory: () async => Directory(restoreDirPath),
      ),
    ),
  );
  final results = await Future.wait([
    database.profilesDao.query().get(),
    database.scriptsDao.query().get(),
    database.rules.all().map((item) => item.toRule()).get(),
    database.profileRuleLinks.all().map((item) => item.toLink()).get(),
    database.proxyGroups.all().map((item) => item.toProxyGroup()).get(),
  ]);
  final profiles = results[0].cast<Profile>();
  final scripts = results[1].cast<Script>();
  final profilesMigration = profiles.map(
    (item) => VM2(
      _getProfilePath(restoreDirPath, item.id.toString()),
      _getProfilePath(homeDirPath, item.id.toString()),
    ),
  );
  final scriptsMigration = scripts.map(
    (item) => VM2(
      _getScriptPath(restoreDirPath, item.id.toString()),
      _getScriptPath(homeDirPath, item.id.toString()),
    ),
  );
  await _copyWithMapList([...profilesMigration, ...scriptsMigration]);
  migrationData = migrationData.copyWith(
    profiles: profiles,
    scripts: scripts,
    rules: results[2].cast<Rule>(),
    links: results[3].cast<ProfileRuleLink>(),
    proxyGroups: results[4].cast<ProxyGroup>(),
  );
  await database.close();
  return migrationData;
}

Future<void> _copyWithMapList(List<VM2<String, String>> copyMapList) async {
  await Future.wait(
    copyMapList.map((item) => File(item.a).safeCopy(item.b)).toList(),
  );
}

String _getScriptPath(String root, String fileName) {
  return join(root, 'scripts', '$fileName.js');
}

String _getProfilePath(String root, String fileName) {
  return join(root, 'profiles', '$fileName.yaml');
}

Future<List<T>> mapListTask<T, S>(List<S> results, T Function(S) mapper) async {
  return compute<VM2<List<S>, T Function(S)>, List<T>>(
    _mapListTask,
    VM2(results, mapper),
  );
}

Future<List<T>> _mapListTask<T, S>(VM2<List<S>, T Function(S)> vm2) async {
  final results = vm2.a;
  final mapper = vm2.b;
  return results.map((item) => mapper(item)).toList();
}

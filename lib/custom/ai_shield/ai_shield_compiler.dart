import 'package:fl_clash/common/print.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';

const String kAiShieldBaseGroupName = 'Mclash-AI-Ingress';
const String kAiShieldListenerName = 'mclash-ai-ingress';
const String kAiShieldSubRuleName = 'mclash-ai-ingress';
const String kAiShieldHealthUrl = 'https://www.gstatic.com/generate_204';

const List<String> kAiShieldTelemetryDomains = [
  'play.googleapis.com',
  'dsh-otel-collector.deepseeksvc.com',
  'ingest.t3.codes',
];

const List<String> kAiShieldPlayGoogleProcesses = [
  'language_server',
  'language_server_macos_arm',
  'language_server_macos_x64',
  'agy',
  'Antigravity',
];

const List<String> kAiShieldBrowserAuthDomains = [
  'anthropic.com',
  'claude.ai',
  'claude.com',
  'claudeusercontent.com',
  'claude.gg',
  'auth.openai.com',
  'auth0.openai.com',
  'chatgpt.com',
  'openai.com',
];

const List<String> kAiShieldBootstrapDomains = [
  '+.openai.com',
  '+.chatgpt.com',
  '+.oaistatic.com',
  '+.oaiusercontent.com',
  '+.anthropic.com',
  '+.claude.ai',
  '+.claude.com',
  '+.gemini.google.com',
  '+.generativelanguage.googleapis.com',
  '+.aistudio.google.com',
  '+.perplexity.ai',
  '+.x.ai',
  '+.grok.com',
  '+.cursor.sh',
  '+.cursor.com',
];

class AiShieldCompileResult {
  final String groupName;
  final List<String> topRules;
  final bool isCircuitBroken;

  const AiShieldCompileResult({
    required this.groupName,
    required this.topRules,
    required this.isCircuitBroken,
  });
}

/// 将 AI 护航安全网络策略编译进 Mihomo 运行态配置（纯函数式转换 + Fail-Closed 强校验）。
///
/// 核心铁律：
/// 1. 策略组永远不含 `DIRECT` / `COMPATIBLE` / `include-all`，末端与 `empty-fallback` 必为 `REJECT`；
/// 2. `Mode.rule` 下若开启遥测拦截，专口挂 `rule: mclash-ai-ingress` 子规则（先拦遥测再进策略组）；
/// 3. `Mode.direct` / `Mode.global` 下专口自动切换为最高优先级硬绑定 `proxy: <groupName>`，
///    利用内核 `resolveMetadata` 先于模式分支的语义杜绝非规则模式下漏直连。
AiShieldCompileResult injectAiShieldConfig({
  required ProxyLane aiLane,
  required AiShieldConfig shieldConfig,
  required Mode outboundMode,
  required Map<String, dynamic> rawConfig,
  required Map<String, dynamic> ruleProviders,
  required List<dynamic> groups,
  required Set<String> validProxyNames,
  required List<String> verifiedBackupProxies,
  required String Function(String type, String url) providerPathBuilder,
}) {
  final info = laneSceneInfoOf(LaneScene.ai);
  var groupName = kAiShieldBaseGroupName;
  var suffix = 2;
  while (validProxyNames.contains(groupName)) {
    groupName = '$kAiShieldBaseGroupName ($suffix)';
    suffix++;
  }

  // AI 护航成员白名单：仅允许真实叶子代理节点（显式剔除 proxy-groups 子组及 DIRECT/REJECT/COMPATIBLE/PASS），
  // 杜绝嵌套子组（如“自动选择”指向 HK/DIRECT）绕过区域与防直连校验。
  final existingGroupNames = <String>{
    for (final g in groups)
      if (g is Map && g['name'] is String) g['name'] as String,
  };
  final leafProxyNames = <String>{
    for (final p in List<dynamic>.from(rawConfig['proxies'] ?? const []))
      if (p is Map && p['name'] is String && (p['name'] as String).isNotEmpty)
        p['name'] as String,
  };
  final selectableAiMembers =
      (leafProxyNames.isNotEmpty
              ? Set<String>.from(leafProxyNames)
              : Set<String>.from(validProxyNames))
          .difference(existingGroupNames)
        ..remove('DIRECT')
        ..remove('COMPATIBLE')
        ..remove('REJECT')
        ..remove('REJECT-DROP')
        ..remove('PASS')
        ..remove('GLOBAL');

  final rawPinned = aiLane.target?.proxyName.trim() ?? '';
  final pinnedValid =
      rawPinned.isNotEmpty && selectableAiMembers.contains(rawPinned);
  final providerNames =
      (rawConfig['proxy-providers'] as Map?)?.keys
          .whereType<String>()
          .where((k) => k.trim().isNotEmpty)
          .toList() ??
      const <String>[];

  final backupMembers = <String>[];
  if (shieldConfig.allowSameCountryFailover) {
    for (final candidate in verifiedBackupProxies) {
      final name = candidate.trim();
      if (name.isEmpty || name == rawPinned || backupMembers.contains(name)) {
        continue;
      }
      if (selectableAiMembers.contains(name) || providerNames.isNotEmpty) {
        backupMembers.add(name);
      }
    }
  }

  final Map<String, dynamic> aiGroup;
  var isCircuitBroken = false;

  if (pinnedValid) {
    final staticBackups = backupMembers
        .where(selectableAiMembers.contains)
        .toList();
    aiGroup = <String, dynamic>{
      'name': groupName,
      'type': 'fallback',
      'disable-udp': true,
      'empty-fallback': 'REJECT',
      'url': kAiShieldHealthUrl,
      'interval': 300,
      'lazy': false,
      'proxies': <String>[rawPinned, ...staticBackups, 'REJECT'],
    };
  } else if (rawPinned.isNotEmpty &&
      rawPinned != 'DIRECT' &&
      rawPinned != 'COMPATIBLE' &&
      providerNames.isNotEmpty) {
    final patternTokens = <String>[
      RegExp.escape(rawPinned).replaceAll('`', r'\`'),
      for (final b in backupMembers) RegExp.escape(b).replaceAll('`', r'\`'),
    ];
    final filter = patternTokens.length == 1
        ? '^${patternTokens.single}\$'
        : '^(?:${patternTokens.join('|')})\$';
    aiGroup = <String, dynamic>{
      'name': groupName,
      'type': 'fallback',
      'disable-udp': true,
      'empty-fallback': 'REJECT',
      'url': kAiShieldHealthUrl,
      'interval': 300,
      'lazy': false,
      'use': providerNames,
      'filter': filter,
    };
  } else {
    isCircuitBroken = true;
    commonPrint.log(
      '[ai-shield] 锁定节点 "$rawPinned" 缺失或不可用，触发 Fail-Closed 熔断保护 (REJECT)',
    );
    aiGroup = <String, dynamic>{
      'name': groupName,
      'type': 'select',
      'disable-udp': true,
      'empty-fallback': 'REJECT',
      'proxies': <String>['REJECT'],
    };
  }

  groups.add(aiGroup);
  validProxyNames.add(groupName);

  // 注入 AI 聚合规则集 provider（供全局防 QUIC UDP 443 与通用 AI 域名分流复用）。
  final aiRuleProviderNames = <String>[];
  for (final src in info.ruleSets) {
    var providerName = info.providerNameOf(src.name);
    var pSuffix = 2;
    while (ruleProviders.containsKey(providerName)) {
      providerName = '${info.providerNameOf(src.name)}-$pSuffix';
      pSuffix++;
    }
    ruleProviders[providerName] = <String, dynamic>{
      'type': 'http',
      'behavior': info.ruleSetBehavior,
      'format': info.ruleSetFormat,
      'interval': info.ruleSetInterval,
      'url': src.url,
      'path': providerPathBuilder('rules', src.url),
      if (!isCircuitBroken) 'proxy': groupName,
      'payload': kAiShieldBootstrapDomains,
    };
    aiRuleProviderNames.add(providerName);
  }

  // 防 TUN 模式下 AI 域名 DNS 泄露（redir-host / normal / fake-ip-filter 通配符旁路）：
  // 将核心 AI 域名与 AI 规则集统一绑定到走 AI 护航组隧道的加密 DoH，并从 fake-ip-filter 剔除 AI 域名。
  if (!isCircuitBroken && rawConfig['dns'] is Map) {
    final dnsMap = Map<String, dynamic>.from(rawConfig['dns'] as Map);
    if (dnsMap['enable'] == true ||
        (rawConfig['tun'] is Map && rawConfig['tun']['enable'] == true)) {
      final policy = dnsMap['nameserver-policy'] is Map
          ? Map<String, dynamic>.from(dnsMap['nameserver-policy'] as Map)
          : <String, dynamic>{};
      final encryptedAiResolver = <String>[
        'https://cloudflare-dns.com/dns-query#$groupName&h3=false',
        'https://dns.google/dns-query#$groupName&h3=false',
      ];
      for (final providerName in aiRuleProviderNames) {
        policy['rule-set:$providerName'] = encryptedAiResolver;
      }
      String bareDomain(String d) => d
          .trim()
          .toLowerCase()
          .replaceFirst(RegExp(r'^(?:\+\.|\*\.|\.)+'), '')
          .replaceFirst(RegExp(r'\.+$'), '');
      final normalizedAiDomains = <String>{
        ...kAiShieldBootstrapDomains.map(bareDomain),
        if (shieldConfig.pinBrowserAuthDomains)
          ...kAiShieldBrowserAuthDomains.map(bareDomain),
        ...aiLane.extraDomains.map(bareDomain),
      }..remove('');
      for (final bare in normalizedAiDomains) {
        policy['+.$bare'] = encryptedAiResolver;
      }
      dnsMap['nameserver-policy'] = policy;

      if (dnsMap['enhanced-mode']?.toString().toLowerCase() == 'fake-ip' &&
          dnsMap['fake-ip-filter'] is List) {
        final protectedSuffixes = <String>{
          ...kAiShieldBootstrapDomains.map(bareDomain),
          ...kAiShieldBrowserAuthDomains.map(bareDomain),
          ...aiLane.extraDomains.map(bareDomain),
        }..remove('');
        dnsMap['fake-ip-filter'] = (dnsMap['fake-ip-filter'] as List).where((
          item,
        ) {
          final stripped = bareDomain(item.toString());
          return !protectedSuffixes.contains(stripped);
        }).toList();
      }
      rawConfig['dns'] = dnsMap;
    }
  }

  // 注入独立禁 UDP 监听专口（127.0.0.1:<dedicatedPort>）及专属 sub-rules。
  final existingListeners = <Map<String, dynamic>>[];
  if (rawConfig['listeners'] is List) {
    for (final item in rawConfig['listeners'] as List) {
      if (item is! Map) continue;
      final copy = Map<String, dynamic>.from(item);
      if (copy['name'] == kAiShieldListenerName) continue;
      final existingPort = int.tryParse('${copy['port'] ?? ''}');
      if (shieldConfig.dedicatedIngressEnabled &&
          existingPort == shieldConfig.dedicatedPort) {
        continue;
      }
      existingListeners.add(copy);
    }
  }

  final subRules = rawConfig['sub-rules'] is Map
      ? Map<String, dynamic>.from(rawConfig['sub-rules'] as Map)
      : <String, dynamic>{};
  subRules.remove(kAiShieldSubRuleName);

  if (shieldConfig.dedicatedIngressEnabled) {
    final useSubRule =
        outboundMode == Mode.rule && shieldConfig.blockAgentTelemetryDomains;
    if (useSubRule) {
      subRules[kAiShieldSubRuleName] = <String>[
        for (final domain in kAiShieldTelemetryDomains) 'DOMAIN,$domain,REJECT',
        'MATCH,$groupName',
      ];
    }
    existingListeners.add(<String, dynamic>{
      'name': kAiShieldListenerName,
      'type': 'mixed',
      'listen': '127.0.0.1',
      'port': shieldConfig.dedicatedPort,
      'udp': false,
      if (useSubRule) 'rule': kAiShieldSubRuleName else 'proxy': groupName,
    });
  }

  if (existingListeners.isNotEmpty) {
    rawConfig['listeners'] = existingListeners;
  } else {
    rawConfig.remove('listeners');
  }
  if (subRules.isNotEmpty) {
    rawConfig['sub-rules'] = subRules;
  } else {
    rawConfig.remove('sub-rules');
  }

  // 全局顶部规则（去重保序）：进程级遥测阻断 -> 防 QUIC UDP 443 -> 登录域同出口 -> 自定义域 -> AI 规则集。
  final topRules = <String>[];
  void addRule(String rule) {
    if (!topRules.contains(rule)) {
      topRules.add(rule);
    }
  }

  if (shieldConfig.blockAgentTelemetryDomains) {
    for (final proc in kAiShieldPlayGoogleProcesses) {
      addRule('AND,((DOMAIN,play.googleapis.com),(PROCESS-NAME,$proc)),REJECT');
    }
    addRule('DOMAIN,dsh-otel-collector.deepseeksvc.com,REJECT');
    addRule('DOMAIN,ingest.t3.codes,REJECT');
  }

  // 无论专口是否开启，只要启用了 AI 护航（尤其在深度代理 TUN 全局接管下），
  // 一律显式 REJECT AI 核心域与规则集的 UDP 443 QUIC，促使客户端 0ms 回退受控 TCP 443，
  // 杜绝因策略组 disable-udp: true 导致 QUIC 握手超时卡顿或绕路。
  if (shieldConfig.pinBrowserAuthDomains) {
    for (final domain in kAiShieldBrowserAuthDomains) {
      addRule('AND,((NETWORK,UDP),(DST-PORT,443),(DOMAIN-SUFFIX,$domain)),REJECT');
    }
  }
  for (final domain in aiLane.extraDomains) {
    final trimmed = domain.trim();
    if (trimmed.isEmpty) continue;
    addRule('AND,((NETWORK,UDP),(DST-PORT,443),(DOMAIN-SUFFIX,$trimmed)),REJECT');
  }
  for (final providerName in aiRuleProviderNames) {
    addRule('AND,((NETWORK,UDP),(DST-PORT,443),(RULE-SET,$providerName)),REJECT');
  }

  if (shieldConfig.pinBrowserAuthDomains) {
    for (final domain in kAiShieldBrowserAuthDomains) {
      addRule('DOMAIN-SUFFIX,$domain,$groupName');
    }
  }

  for (final domain in aiLane.extraDomains) {
    final trimmed = domain.trim();
    if (trimmed.isEmpty) continue;
    addRule('DOMAIN-SUFFIX,$trimmed,$groupName');
  }

  for (final providerName in aiRuleProviderNames) {
    addRule('RULE-SET,$providerName,$groupName');
  }

  assertAiShieldInvariants(
    rawConfig: rawConfig,
    groups: groups,
    groupName: groupName,
    dedicatedIngressEnabled: shieldConfig.dedicatedIngressEnabled,
    expectedPort: shieldConfig.dedicatedPort,
  );

  return AiShieldCompileResult(
    groupName: groupName,
    topRules: topRules,
    isCircuitBroken: isCircuitBroken,
  );
}

/// 确定性安全断言闸门：任何包含 DIRECT / 放开 UDP / 非本地监听的异常配置一律拒绝生成。
void assertAiShieldInvariants({
  required Map<String, dynamic> rawConfig,
  required List<dynamic> groups,
  required String groupName,
  required bool dedicatedIngressEnabled,
  required int expectedPort,
}) {
  Map<dynamic, dynamic>? targetGroup;
  for (final item in groups) {
    if (item is Map && item['name'] == groupName) {
      targetGroup = item;
      break;
    }
  }
  if (targetGroup == null) {
    throw StateError('AI 护航安全校验失败：缺失策略组 $groupName');
  }
  if (targetGroup['disable-udp'] != true) {
    throw StateError('AI 护航安全校验失败：$groupName 未强制禁用 UDP');
  }
  if (targetGroup['empty-fallback'] != 'REJECT') {
    throw StateError('AI 护航安全校验失败：$groupName empty-fallback 必须为 REJECT');
  }
  if (targetGroup['include-all'] == true ||
      targetGroup['include-all-proxies'] == true) {
    throw StateError('AI 护航安全校验失败：$groupName 严禁启用 include-all');
  }
  final usesProviders = (targetGroup['use'] as List?)?.isNotEmpty == true;
  final proxies = (targetGroup['proxies'] as List?)?.cast<String>() ?? const [];
  if (!usesProviders && (proxies.isEmpty || proxies.last != 'REJECT')) {
    throw StateError('AI 护航安全校验失败：$groupName 末端兜底必须为 REJECT');
  }
  if (proxies.contains('DIRECT') || proxies.contains('COMPATIBLE')) {
    throw StateError('AI 护航安全校验失败：$groupName 严禁包含 DIRECT/COMPATIBLE');
  }

  if (!dedicatedIngressEnabled) return;

  final listeners = (rawConfig['listeners'] as List?) ?? const [];
  Map<dynamic, dynamic>? aiListener;
  for (final item in listeners) {
    if (item is Map && item['name'] == kAiShieldListenerName) {
      aiListener = item;
      break;
    }
  }
  if (aiListener == null) {
    throw StateError('AI 护航安全校验失败：缺失本地专口 listener');
  }
  if (aiListener['listen'] != '127.0.0.1') {
    throw StateError('AI 护航安全校验失败：专口必须仅监听 127.0.0.1');
  }
  if (aiListener['port'] != expectedPort) {
    throw StateError('AI 护航安全校验失败：专口端口不匹配');
  }
  if (aiListener['udp'] != false) {
    throw StateError('AI 护航安全校验失败：专口必须禁用 UDP');
  }
  final ruleName = aiListener['rule'];
  final proxyName = aiListener['proxy'];
  if ((ruleName == null || '$ruleName'.isEmpty) &&
      (proxyName == null || '$proxyName'.isEmpty)) {
    throw StateError('AI 护航安全校验失败：专口未绑定受控路由出口');
  }
}

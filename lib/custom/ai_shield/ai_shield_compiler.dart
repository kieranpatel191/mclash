import 'package:fl_clash/common/print.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';

const String kAiShieldBaseGroupName = 'Mclash-AI-Ingress';
const String kAiShieldRelayBaseGroupName = 'Mclash-AI-Relay';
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
  'language_server.exe',
  'language_server_macos_arm',
  'language_server_macos_x64',
  'language_server_windows_x64.exe',
  'language_server_windows_arm64.exe',
  'language_server_linux_x64',
  'language_server_linux_arm',
  'agy',
  'agy.exe',
  'Antigravity',
  'Antigravity.exe',
];

/// 开启 AI 护航后无条件进入 `Mclash-AI-Ingress` 的全系 AI 客户端核心 API 与流式控制面域名
///（即使关闭了浏览器登录同出口开关，或是处于 `MATCH,DIRECT` 独立家宽底座下，也 100% 受护不漏直连）。
const List<String> kAiShieldCoreAgentDomains = [
  // Anthropic / Claude Code / Claude Desktop / claude.ai
  'anthropic.com',
  'claude.ai',
  'claude.com',
  'claudeusercontent.com',
  'claude.gg',
  // OpenAI / Codex CLI / ChatGPT Desktop & Azure/LiveKit 专属存储（必须排在 RULE-SET,microsoft,DIRECT 之前！）
  'openai.com',
  'openai.org',
  'auth.api.openai.org',
  'api.openai.org',
  'chatgpt.com',
  'chatgpt.site',
  'chatgpt-team.site',
  'chatgpt.livekit.cloud',
  'oaistatic.com',
  'oaiusercontent.com',
  'oaisidekickupdates.blob.core.windows.net',
  'openaicomproductionae4b.blob.core.windows.net',
  'openaicom-api-bdcpf8c6d2e9atf6.z01.azurefd.net',
  'production-openaicom-storage.azureedge.net',
  'openaiapi-site.azureedge.net',
  'sora.com',
  // Google Antigravity / Cloud Code / Gemini CLI / AI Studio (不含泛 google.com / youtube.com)
  'antigravity.google',
  'antigravity-unleash.goog',
  'antigravity-pa.googleapis.com',
  'antigravity.googleapis.com',
  'cloudcode-pa.googleapis.com',
  'daily-cloudcode-pa.googleapis.com',
  'autopush-cloudcode-pa.googleapis.com',
  'cloudaicompanion.googleapis.com',
  'aisandbox-pa.googleapis.com',
  'aiplatform.googleapis.com',
  'oauth2.googleapis.com',
  'generativelanguage.googleapis.com',
  'alkalimakersuite-pa.clients6.google.com',
  'alkalicore-pa.clients6.google.com',
  'makersuite.google.com',
  'aistudio.google.com',
  'gemini.google.com',
  'ai.google.dev',
  'deepmind.google',
  'notebooklm.google.com',
  // Cursor / Windsurf / Codeium / GitHub Copilot
  'cursor.com',
  'cursor.sh',
  'cursorapi.com',
  'cursor-cdn.com',
  'windsurf.com',
  'windsurf.ai',
  'codeium.com',
  'codeiumdata.com',
  'exafunction.com',
  'githubcopilot.com',
  'copilot-proxy.githubusercontent.com',
  // GitHub / Git / Release Tarballs / Container Registry / AI Agent Plugin Catalogs
  // (NOTE: deepseek.com intentionally excluded so DeepSeek domestic LLM API stays fast DIRECT,
  //  while dsh-otel-collector.deepseeksvc.com stays REJECTed in kAiShieldTelemetryDomains.)
  'github.com',
  'githubusercontent.com',
  'githubassets.com',
  'github.io',
  'github.dev',
  'ghcr.io',
  'git.io',
  'githubstatus.com',
  'github-cloud.s3.amazonaws.com',
  'awesome-dsh-plugin.com',
  'npmjs.org',
  'npmjs.com',
  // Perplexity / xAI
  'perplexity.ai',
  'x.ai',
  'grok.com',
];

/// 浏览器 OAuth 登录鉴权、Turnstile/Arkose 人机验证与 Feature Flag 门控伴随域（仅收口 AI 专属租户，零误伤通用网站）。
const List<String> kAiShieldBrowserAuthDomains = [
  'anthropic.com',
  'claude.ai',
  'claude.com',
  'claudeusercontent.com',
  'claude.gg',
  'anthropic.auth0.com',
  'statsig.anthropic.com',
  'auth.openai.com',
  'auth0.openai.com',
  'openai.auth0.com',
  'auth0.com',
  'openai.org',
  'auth.api.openai.org',
  'api.openai.org',
  'chatgpt.com',
  'chatgpt.site',
  'chatgpt-team.site',
  'chatgpt.livekit.cloud',
  'openai.com',
  'accounts.google.com',
  'oauth2.googleapis.com',
  'cursor.us.auth0.com',
  'cdn.auth0.com',
  'challenges.cloudflare.com',
  'arkoselabs.com',
  'openai-api.arkoselabs.com',
  'client-api.arkoselabs.com',
  'statsigcdn.com',
  'api.statsig.com',
  'events.statsigapi.net',
  'statsigapi.net',
  'featuregates.org',
  'featureassets.org',
  'prodregistryv2.org',
  'cdn.usefathom.com',
  'sentry.io',
  'browser-intake-datadoghq.com',
  'stripe.com',
];

const List<String> kAiShieldBootstrapDomains = [
  '+.openai.com',
  '+.openai.org',
  '+.chatgpt.com',
  '+.chatgpt.site',
  '+.chatgpt-team.site',
  '+.chatgpt.livekit.cloud',
  '+.oaistatic.com',
  '+.oaiusercontent.com',
  '+.oaisidekickupdates.blob.core.windows.net',
  '+.openaicomproductionae4b.blob.core.windows.net',
  '+.openaicom-api-bdcpf8c6d2e9atf6.z01.azurefd.net',
  '+.production-openaicom-storage.azureedge.net',
  '+.openaiapi-site.azureedge.net',
  '+.sora.com',
  '+.anthropic.com',
  '+.claude.ai',
  '+.claude.com',
  '+.claudeusercontent.com',
  '+.claude.gg',
  '+.antigravity.google',
  '+.antigravity-unleash.goog',
  '+.antigravity-pa.googleapis.com',
  '+.antigravity.googleapis.com',
  '+.cloudcode-pa.googleapis.com',
  '+.daily-cloudcode-pa.googleapis.com',
  '+.autopush-cloudcode-pa.googleapis.com',
  '+.cloudaicompanion.googleapis.com',
  '+.aisandbox-pa.googleapis.com',
  '+.aiplatform.googleapis.com',
  '+.oauth2.googleapis.com',
  '+.accounts.google.com',
  '+.gemini.google.com',
  '+.generativelanguage.googleapis.com',
  '+.alkalimakersuite-pa.clients6.google.com',
  '+.alkalicore-pa.clients6.google.com',
  '+.makersuite.google.com',
  '+.aistudio.google.com',
  '+.ai.google.dev',
  '+.deepmind.google',
  '+.notebooklm.google.com',
  '+.perplexity.ai',
  '+.x.ai',
  '+.grok.com',
  '+.cursor.sh',
  '+.cursor.com',
  '+.cursorapi.com',
  '+.cursor-cdn.com',
  '+.windsurf.com',
  '+.windsurf.ai',
  '+.codeium.com',
  '+.codeiumdata.com',
  '+.exafunction.com',
  '+.githubcopilot.com',
  '+.copilot-proxy.githubusercontent.com',
  '+.github.com',
  '+.githubusercontent.com',
  '+.githubassets.com',
  '+.github.io',
  '+.github.dev',
  '+.ghcr.io',
  '+.git.io',
  '+.githubstatus.com',
  '+.github-cloud.s3.amazonaws.com',
  '+.awesome-dsh-plugin.com',
  '+.npmjs.org',
  '+.npmjs.com',
  '+.anthropic.auth0.com',
  '+.openai.auth0.com',
  '+.auth0.openai.com',
  '+.cursor.us.auth0.com',
  '+.challenges.cloudflare.com',
  '+.arkoselabs.com',
  '+.statsigcdn.com',
  '+.api.statsig.com',
  '+.featuregates.org',
];

class AiShieldCompileResult {
  final String groupName;
  final String? relayGroupName;
  final List<String> topRules;
  final bool isCircuitBroken;

  const AiShieldCompileResult({
    required this.groupName,
    this.relayGroupName,
    required this.topRules,
    required this.isCircuitBroken,
  });
}

const Set<String> _kCompilerReservedNames = {
  'DIRECT',
  'REJECT',
  'REJECT-DROP',
  'COMPATIBLE',
  'PASS',
  'PASS-RULE',
  'GLOBAL',
};

const Set<String> _kCompilerDisallowedLeafTypes = {
  'direct',
  'reject',
  'reject-drop',
  'compatible',
  'pass',
  'pass-rule',
  'rematch',
  'dns',
};

bool _isMetadataPseudoNodeName(String name) {
  final v = name.trim().toLowerCase();
  if (v.isEmpty) return true;
  const markers = [
    '剩余流量',
    '流量剩余',
    '距离下次',
    '套餐到期',
    '到期',
    '官网',
    '订阅',
    'traffic reset',
    'expire date',
  ];
  return markers.any(v.contains);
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
  String? preferredRelayProxy,
  bool blockTunIpv6Leak = false,
}) {
  final info = laneSceneInfoOf(LaneScene.ai);
  final preExistingGroupNames = <String>{
    for (final g in groups)
      if (g is Map && g['name'] is String) g['name'] as String,
  };
  final rawProxiesList = <dynamic>[
    ...List<dynamic>.from(rawConfig['proxies'] ?? const []),
  ];
  final customNamesSet = <String>{
    for (final entry in shieldConfig.customProxies) entry.name.trim(),
  }..remove('');

  // 收集订阅原生真实叶子节点（供独立家宽「前置梯子中转 dialer-proxy」安全选路，严禁混入自定义节点自身防环路）。
  final baseSubscriptionLeaves = <String>[];
  for (final p in rawProxiesList) {
    if (p is! Map) continue;
    final name = p['name']?.toString().trim() ?? '';
    final pType = p['type']?.toString().trim().toLowerCase() ?? '';
    if (name.isEmpty ||
        _kCompilerReservedNames.contains(name.toUpperCase()) ||
        _kCompilerDisallowedLeafTypes.contains(pType) ||
        preExistingGroupNames.contains(name) ||
        customNamesSet.contains(name) ||
        _isMetadataPseudoNodeName(name)) {
      continue;
    }
    if (!baseSubscriptionLeaves.contains(name)) {
      baseSubscriptionLeaves.add(name);
    }
  }

  final providerNames =
      (rawConfig['proxy-providers'] as Map?)?.keys
          .whereType<String>()
          .where((k) => k.trim().isNotEmpty)
          .toList() ??
      const <String>[];

  // 仅将当前实际被 AI 护航锁定或作为同国备线引用的自定义节点注入 Mihomo，
  // 彻底杜绝历史遗留/未引用条目因格式异常毒化整份配置，同时防止污染全局组。
  final rawPinnedCandidate = aiLane.target?.proxyName.trim() ?? '';
  final referencedCustomNames = <String>{
    if (rawPinnedCandidate.isNotEmpty) rawPinnedCandidate,
    if (shieldConfig.allowSameCountryFailover)
      for (final b in verifiedBackupProxies)
        if (b.trim().isNotEmpty) b.trim(),
  };
  final activeCustomEntries = shieldConfig.customProxies
      .where((e) => referencedCustomNames.contains(e.name.trim()))
      .toList();

  String? relayGroupName;
  final customServerDomains = <String>{};
  final injectedCustomNames = <String>[];

  if (activeCustomEntries.isNotEmpty) {
    final preferred = preferredRelayProxy?.trim() ?? '';
    final relayLeaves = <String>[
      if (preferred.isNotEmpty && baseSubscriptionLeaves.contains(preferred))
        preferred,
      for (final leaf in baseSubscriptionLeaves)
        if (leaf != preferred) leaf,
    ].take(8).toList();
    final hasRealRelaySource =
        relayLeaves.isNotEmpty || providerNames.isNotEmpty;

    final needsRelay =
        hasRealRelaySource &&
        activeCustomEntries.any((e) => e.relayViaDailyProxy);
    if (needsRelay) {
      var candidateRelay = kAiShieldRelayBaseGroupName;
      var rSuffix = 2;
      while (validProxyNames.contains(candidateRelay) ||
          preExistingGroupNames.contains(candidateRelay) ||
          customNamesSet.contains(candidateRelay)) {
        candidateRelay = '$kAiShieldRelayBaseGroupName ($rSuffix)';
        rSuffix++;
      }
      relayGroupName = candidateRelay;

      final Map<String, dynamic> relayGroup;
      if (relayLeaves.length == 1) {
        // 单跳板节点使用 select（不启后台探活定时器），彻底消除 Wi-Fi 1 秒闪断卡入 REJECT 长达 300s 的假死锁！
        relayGroup = <String, dynamic>{
          'name': relayGroupName,
          'type': 'select',
          'hidden': true,
          'empty-fallback': 'REJECT',
          'proxies': <String>[relayLeaves.first, 'REJECT'],
        };
      } else if (relayLeaves.isNotEmpty) {
        // 多跳板节点不把 REJECT 放进 fallback proxies 队尾：全断网空窗期退回首跳节点握手失败（零直连泄露），
        // Wi-Fi 恢复第 1 毫秒立即无感通车，绝不锁死在 REJECT 等待巡检周期！
        relayGroup = <String, dynamic>{
          'name': relayGroupName,
          'type': 'fallback',
          'hidden': true,
          'empty-fallback': 'REJECT',
          'url': kAiShieldHealthUrl,
          'interval': 60,
          'lazy': true,
          'proxies': <String>[...relayLeaves],
        };
      } else {
        relayGroup = <String, dynamic>{
          'name': relayGroupName,
          'type': 'fallback',
          'hidden': true,
          'empty-fallback': 'REJECT',
          'url': kAiShieldHealthUrl,
          'interval': 60,
          'lazy': true,
          'use': providerNames,
        };
      }
      groups.add(relayGroup);
      validProxyNames.add(relayGroupName);
    }

    for (final entry in activeCustomEntries) {
      final entryName = entry.name.trim();
      if (entryName.isEmpty ||
          _kCompilerReservedNames.contains(entryName.toUpperCase()) ||
          preExistingGroupNames.contains(entryName) ||
          entryName == relayGroupName) {
        continue;
      }
      final server =
          (entry.proxyConfig['server']?.toString() ?? '')
              .trim()
              .replaceAll(RegExp(r'^\[+|\]+$'), '')
              .trim();
      final port = int.tryParse('${entry.proxyConfig['port'] ?? ''}');
      final type = entry.proxyConfig['type']?.toString().trim() ?? '';
      if (server.isEmpty ||
          port == null ||
          port < 1 ||
          port > 65535 ||
          type.isEmpty ||
          _kCompilerDisallowedLeafTypes.contains(type.toLowerCase())) {
        continue;
      }
      if (!RegExp(r'^(?:\d{1,3}\.){3}\d{1,3}$').hasMatch(server) &&
          !server.contains(':')) {
        customServerDomains.add(server.toLowerCase());
      }
      rawProxiesList.removeWhere(
        (p) => p is Map && p['name']?.toString().trim() == entryName,
      );
      final injectedMap = <String, dynamic>{
        for (final kv in entry.proxyConfig.entries) kv.key: kv.value,
        'name': entryName,
        'server': server,
        'port': port,
      }
        ..remove('interface-name')
        ..remove('routing-mark');
      if (entry.relayViaDailyProxy && relayGroupName != null) {
        injectedMap['dialer-proxy'] = relayGroupName;
      } else {
        injectedMap.remove('dialer-proxy');
      }
      rawProxiesList.add(injectedMap);
      validProxyNames.add(entryName);
      injectedCustomNames.add(entryName);
    }
    rawConfig['proxies'] = rawProxiesList;

    // 隔离保护：为所有开启 `include-all` / `include-all-proxies` 的原订阅策略组追加 `exclude-filter`，
    // 防止日常「自动选择 / 美国节点」组把按流量计费的 AI 独立家宽吸进去跑日常视频与下载！
    if (injectedCustomNames.isNotEmpty) {
      final escapedTokens = [
        for (final n in injectedCustomNames)
          '^${RegExp.escape(n).replaceAll('`', r'\x60')}\$',
      ];
      final customExcludeExpr = escapedTokens.join('|');
      for (var i = 0; i < groups.length; i++) {
        final g = groups[i];
        if (g is! Map) continue;
        final gName = g['name']?.toString() ?? '';
        if (!preExistingGroupNames.contains(gName)) continue;
        if (g['include-all'] == true || g['include-all-proxies'] == true) {
          final copy = Map<String, dynamic>.from(g);
          final prevExclude = copy['exclude-filter']?.toString().trim() ?? '';
          copy['exclude-filter'] = prevExclude.isEmpty
              ? customExcludeExpr
              : '$prevExclude`$customExcludeExpr';
          groups[i] = copy;
        }
      }
    }
  }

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
      if (p is Map &&
          p['name'] is String &&
          (p['name'] as String).isNotEmpty &&
          !_kCompilerDisallowedLeafTypes.contains(
            p['type']?.toString().trim().toLowerCase() ?? '',
          ))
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
  final strictCutoff =
      shieldConfig.strictFailClosed || shieldConfig.emergencyKillSwitch;

  // 当用户手动关闭「自动断网保护」(strictFailClosed == false) 时，若绑定节点离线则平滑降级到主代理组而非断网 REJECT；
  // 但若候选组仅含 DIRECT/REJECT 等保留字（如纯独立家宽底座），仍回退 REJECT 严禁裸连本机真实网络。
  String resolveSoftOpenFallback() {
    for (final g in groups) {
      if (g is Map && g['name'] is String) {
        final n = (g['name'] as String).trim();
        final members =
            (g['proxies'] as List?)?.map((e) => e.toString().trim()).toList() ??
            const <String>[];
        final hasProvider = (g['use'] as List?)?.isNotEmpty == true;
        final onlyReserved =
            !hasProvider &&
            (members.isEmpty ||
                members.every(
                  (m) => _kCompilerReservedNames.contains(m.toUpperCase()),
                ));
        if (n.isNotEmpty &&
            n != groupName &&
            n != relayGroupName &&
            n != 'GLOBAL' &&
            !onlyReserved) {
          return n;
        }
      }
    }
    if (selectableAiMembers.isNotEmpty) {
      return selectableAiMembers.first;
    }
    return 'REJECT';
  }

  final fallbackTail = strictCutoff ? 'REJECT' : resolveSoftOpenFallback();
  // Mihomo outboundgroup/parser.go:81 严禁在 empty-fallback 中填写任何 proxy-group 名称
  //（仅允许 proxies 叶子节点或内置 REJECT）；策略组降级仅能放在 proxies 列表末尾，empty-fallback 必须锁定叶子或 REJECT。
  String resolveEmptyFallbackLeaf() {
    if (strictCutoff) return 'REJECT';
    if (leafProxyNames.contains(fallbackTail) &&
        !existingGroupNames.contains(fallbackTail) &&
        !_kCompilerReservedNames.contains(fallbackTail.toUpperCase())) {
      return fallbackTail;
    }
    for (final leaf in selectableAiMembers) {
      if (leafProxyNames.contains(leaf) &&
          !existingGroupNames.contains(leaf) &&
          !_isMetadataPseudoNodeName(leaf)) {
        return leaf;
      }
    }
    return 'REJECT';
  }

  final emptyFallbackLeaf = resolveEmptyFallbackLeaf();

  if (shieldConfig.emergencyKillSwitch) {
    isCircuitBroken = true;
    commonPrint.log(
      '[ai-shield] 紧急断网保护已激活 (${shieldConfig.killSwitchReason ?? "手动或防泄漏自动拉闸"})，强制锁死 REJECT + DNS rcode://refused',
    );
    aiGroup = <String, dynamic>{
      'name': groupName,
      'type': 'select',
      'disable-udp': true,
      'empty-fallback': 'REJECT',
      'proxies': <String>['REJECT'],
    };
  } else if (pinnedValid) {
    final staticBackups = backupMembers
        .where(selectableAiMembers.contains)
        .toList();
    final isSingleLockedStrict = staticBackups.isEmpty && strictCutoff;
    if (isSingleLockedStrict) {
      // 单节点硬锁（allowSameCountryFailover == false 或无热备候选）下编译为 select（不挂载 interval/url 后台探活）：
      // Selector 恒定锁定首项 rawPinned（绝不会因 1~2s Wi-Fi 闪断或单次拥塞超时自动滑落并卡死在 REJECT 60 秒），
      // 断网期间对 rawPinned 拨号直接失败（无 DIRECT、100% 物理防泄漏），Wi-Fi 恢复第 1 毫秒立即通车！
      aiGroup = <String, dynamic>{
        'name': groupName,
        'type': 'select',
        'disable-udp': true,
        'empty-fallback': emptyFallbackLeaf,
        'proxies': <String>[
          rawPinned,
          if (fallbackTail != rawPinned) fallbackTail,
        ],
      };
    } else {
      aiGroup = <String, dynamic>{
        'name': groupName,
        'type': 'fallback',
        'disable-udp': true,
        'empty-fallback': emptyFallbackLeaf,
        'url': kAiShieldHealthUrl,
        'interval': 60,
        'lazy': true,
        'proxies': <String>[
          rawPinned,
          ...staticBackups,
          if (fallbackTail != rawPinned &&
              !staticBackups.contains(fallbackTail))
            fallbackTail,
        ],
      };
    }
  } else if (rawPinned.isNotEmpty &&
      rawPinned != 'DIRECT' &&
      rawPinned != 'COMPATIBLE' &&
      providerNames.isNotEmpty) {
    final patternTokens = <String>[
      RegExp.escape(rawPinned).replaceAll('`', r'\x60'),
      for (final b in backupMembers) RegExp.escape(b).replaceAll('`', r'\x60'),
    ];
    final filter = patternTokens.length == 1
        ? '^${patternTokens.single}\$'
        : '^(?:${patternTokens.join('|')})\$';
    final isSingleLockedProviderStrict = backupMembers.isEmpty && strictCutoff;
    if (isSingleLockedProviderStrict) {
      aiGroup = <String, dynamic>{
        'name': groupName,
        'type': 'select',
        'disable-udp': true,
        'empty-fallback': emptyFallbackLeaf,
        'use': providerNames,
        'filter': filter,
      };
    } else {
      aiGroup = <String, dynamic>{
        'name': groupName,
        'type': 'fallback',
        'disable-udp': true,
        'empty-fallback': emptyFallbackLeaf,
        'url': kAiShieldHealthUrl,
        'interval': 60,
        'lazy': true,
        'use': providerNames,
        'filter': filter,
      };
    }
  } else if (strictCutoff) {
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
  } else {
    commonPrint.log(
      '[ai-shield] 自动断网保护已关闭，锁定节点 "$rawPinned" 不可用时降级至 "$fallbackTail"',
    );
    aiGroup = <String, dynamic>{
      'name': groupName,
      'type': 'select',
      'disable-udp': true,
      'empty-fallback': emptyFallbackLeaf,
      'proxies': <String>[fallbackTail],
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

  // 防 AI 域名 DNS 泄露与 OrderedMap 抢占修复：
  // Mihomo 将 nameserver-policy 解析为保序 OrderedMap（首条命中即返回），因此必须按：
  // [1. 独立家宽 Bootstrap 域 -> 2. 显式 AI 域 -> 3. AI 规则集 -> 4. 原订阅其余策略] 重建有序字典，
  // 防止机场前置 `geosite:geolocation-!cn` 抢先旁路 `#Mclash-AI-Ingress` DoH 与熔断态 `rcode://refused`！
  final tunEnabled =
      rawConfig['tun'] is Map && rawConfig['tun']['enable'] == true;
  if (rawConfig['dns'] is Map || isCircuitBroken || tunEnabled) {
    final dnsMap = rawConfig['dns'] is Map
        ? Map<String, dynamic>.from(rawConfig['dns'] as Map)
        : <String, dynamic>{};
    if (dnsMap['enable'] == true || isCircuitBroken || tunEnabled) {
      if ((isCircuitBroken || tunEnabled) && dnsMap['enable'] != true) {
        dnsMap['enable'] = true;
      }
      if (dnsMap['enable'] == true) {
        final ns = dnsMap['nameserver'];
        if (ns is! List || ns.isEmpty) {
          dnsMap['nameserver'] = const [
            '223.5.5.5',
            '119.29.29.29',
            'https://doh.pub/dns-query',
            'https://dns.alidns.com/dns-query',
          ];
        }
        final defaultNs = dnsMap['default-nameserver'];
        if (defaultNs is! List || defaultNs.isEmpty) {
          dnsMap['default-nameserver'] = const ['223.5.5.5', '119.29.29.29'];
        }
      }
      final existingPolicy = dnsMap['nameserver-policy'] is Map
          ? Map<String, dynamic>.from(dnsMap['nameserver-policy'] as Map)
          : const <String, dynamic>{};
      final Object aiDnsResolver = isCircuitBroken
          ? 'rcode://refused'
          : <String>[
              'https://cloudflare-dns.com/dns-query#$groupName&h3=false',
              'https://dns.google/dns-query#$groupName&h3=false',
            ];
      String bareDomain(String d) => d
          .trim()
          .toLowerCase()
          .replaceFirst(RegExp(r'^(?:\+\.|\*\.|\.)+'), '')
          .replaceFirst(RegExp(r'\.+$'), '');
      final normalizedCustomHosts = customServerDomains.map(bareDomain).toSet()
        ..remove('');
      final normalizedAiDomains = <String>{
        ...kAiShieldCoreAgentDomains.map(bareDomain),
        ...kAiShieldBootstrapDomains.map(bareDomain),
        if (shieldConfig.pinBrowserAuthDomains || isCircuitBroken)
          ...kAiShieldBrowserAuthDomains.map(bareDomain),
        ...aiLane.extraDomains.map(bareDomain),
      }
        ..remove('')
        ..removeAll(isCircuitBroken ? const <String>{} : normalizedCustomHosts);

      const bootstrapResolvers = <String>[
        '223.5.5.5',
        '119.29.29.29',
        'https://doh.pub/dns-query',
        'https://dns.alidns.com/dns-query',
      ];
      final orderedPolicy = <String, dynamic>{};
      if (!isCircuitBroken && normalizedCustomHosts.isNotEmpty) {
        for (final customHost in normalizedCustomHosts) {
          orderedPolicy[customHost] = bootstrapResolvers;
        }
        // 同步写入 proxy-server-nameserver-policy（Mihomo ProxyServerHostResolver 拨号直连节点服务器时读取该表），
        // 并保证 proxy-server-nameserver 非空以满足 Mihomo parseDNS 强校验。
        final existingProxyNs = dnsMap['proxy-server-nameserver'];
        if (existingProxyNs is! List || existingProxyNs.isEmpty) {
          dnsMap['proxy-server-nameserver'] = const [
            '223.5.5.5',
            '119.29.29.29',
            'https://doh.pub/dns-query',
            'https://dns.alidns.com/dns-query',
          ];
        }
        final existingProxyPolicy = dnsMap['proxy-server-nameserver-policy'] is Map
            ? Map<String, dynamic>.from(
                dnsMap['proxy-server-nameserver-policy'] as Map,
              )
            : const <String, dynamic>{};
        final orderedProxyPolicy = <String, dynamic>{
          for (final customHost in normalizedCustomHosts)
            customHost: bootstrapResolvers,
        };
        for (final entry in existingProxyPolicy.entries) {
          orderedProxyPolicy.putIfAbsent(entry.key, () => entry.value);
        }
        dnsMap['proxy-server-nameserver-policy'] = orderedProxyPolicy;
      }
      for (final bare in normalizedAiDomains) {
        if (!isCircuitBroken &&
            normalizedCustomHosts.any(
              (h) => h == bare || h.endsWith('.$bare'),
            )) {
          continue;
        }
        orderedPolicy['+.$bare'] = aiDnsResolver;
      }
      for (final providerName in aiRuleProviderNames) {
        orderedPolicy['rule-set:$providerName'] = aiDnsResolver;
      }
      for (final entry in existingPolicy.entries) {
        orderedPolicy.putIfAbsent(entry.key, () => entry.value);
      }
      dnsMap['nameserver-policy'] = orderedPolicy;

      if (dnsMap['enhanced-mode']?.toString().toLowerCase() == 'fake-ip' &&
          dnsMap['fake-ip-filter'] is List) {
        final protectedSuffixes = <String>{
          ...kAiShieldCoreAgentDomains.map(bareDomain),
          ...kAiShieldBootstrapDomains.map(bareDomain),
          ...kAiShieldBrowserAuthDomains.map(bareDomain),
          ...aiLane.extraDomains.map(bareDomain),
          'cloudflare-ech.com',
        }..remove('');
        const dangerousBroadWildcards = <String>{
          '*',
          '+.*',
          '*.*',
          'geosite:geolocation-!cn',
          'geosite:gfw',
          'geosite:google',
          'geosite:openai',
          'geosite:anthropic',
          'geosite:category-ai-!cn',
          '+.ai',
          '*.ai',
        };
        dnsMap['fake-ip-filter'] = (dnsMap['fake-ip-filter'] as List).where((
          item,
        ) {
          final rawLower = item.toString().trim().toLowerCase();
          if (dangerousBroadWildcards.contains(rawLower)) return false;
          if (rawLower.startsWith('geosite:') &&
              rawLower != 'geosite:cn' &&
              rawLower != 'geosite:private') {
            return false;
          }
          final stripped = bareDomain(rawLower);
          if (stripped.isEmpty) return true;
          return !protectedSuffixes.any(
            (prot) => prot == stripped || prot.endsWith('.$stripped'),
          );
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

  if (blockTunIpv6Leak) {
    // 双栈网络 TUN 智能防旁路：
    // 1. 放行本机回环/链路本地以及国内三大运营商公网 IPv6 段（联通 2408:8000::/20、移动 2409:8000::/20、电信 240e::/18），
    //    确保微信二进制 MMTLS 图文下载等国内原生双栈 CDN 直连零卡顿；
    // 2. 紧接 `IP-CIDR6,::/0,REJECT,no-resolve` 将所有海外/AI 公网 IPv6（2001::/2606::/2607:: 等）0ms 阻断，
    //    促使浏览器 Happy Eyeballs 瞬时回退受控 IPv4 加密隧道，杜绝公网海外 IPv6 裸奔泄露真实位置。
    addRule('IP-CIDR6,::1/128,DIRECT,no-resolve');
    addRule('IP-CIDR6,fc00::/7,DIRECT,no-resolve');
    addRule('IP-CIDR6,fe80::/10,DIRECT,no-resolve');
    addRule('IP-CIDR6,2408:8000::/20,DIRECT,no-resolve');
    addRule('IP-CIDR6,2409:8000::/20,DIRECT,no-resolve');
    addRule('IP-CIDR6,240e::/18,DIRECT,no-resolve');
    addRule('IP-CIDR6,::/0,REJECT,no-resolve');
  }

  if (strictCutoff) {
    // 阻断 WebRTC ICE/STUN 标准探测端口，杜绝 HTTP 家宽出口与 WebRTC 日常/本地出口指纹分裂。
    addRule(
      'AND,((NETWORK,UDP),(OR,((DST-PORT,3478),(DST-PORT,5349),(DST-PORT,19302)))),REJECT',
    );
  }

  if (shieldConfig.blockAgentTelemetryDomains) {
    for (final proc in kAiShieldPlayGoogleProcesses) {
      addRule('AND,((DOMAIN,play.googleapis.com),(PROCESS-NAME,$proc)),REJECT');
    }
    for (final domain in kAiShieldTelemetryDomains) {
      if (domain == 'play.googleapis.com') continue;
      addRule('DOMAIN,$domain,REJECT');
    }
  }

  // 无论专口是否开启，只要启用了 AI 护航（尤其在深度代理 TUN 全局接管下），
  // 一律显式 REJECT AI 核心域与规则集的 UDP 443 QUIC，促使客户端 0ms 回退受控 TCP 443，
  // 杜绝因策略组 disable-udp: true 导致 QUIC 握手超时卡顿或绕路。
  for (final domain in kAiShieldCoreAgentDomains) {
    addRule('AND,((NETWORK,UDP),(DST-PORT,443),(DOMAIN-SUFFIX,$domain)),REJECT');
  }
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
  // 若原订阅自身已定义 openai / claude / gemini / github 规则集（如 PeakPass / PPVPN 自带 classical 规则集），
  // 自动在顶层将其提权接管至 Mclash-AI-Ingress 并拦截其 UDP 443 QUIC，防止落回下方日常组发生劈叉。
  const preExistingAiProviderKeys = <String>[
    'openai',
    'claude',
    'gemini',
    'github',
  ];
  final elevatedExistingProviders = <String>[
    for (final key in preExistingAiProviderKeys)
      if (ruleProviders.containsKey(key)) key,
  ];
  for (final existingProv in elevatedExistingProviders) {
    addRule('AND,((NETWORK,UDP),(DST-PORT,443),(RULE-SET,$existingProv)),REJECT');
  }
  for (final providerName in aiRuleProviderNames) {
    addRule('AND,((NETWORK,UDP),(DST-PORT,443),(RULE-SET,$providerName)),REJECT');
  }

  for (final domain in kAiShieldCoreAgentDomains) {
    addRule('DOMAIN-SUFFIX,$domain,$groupName');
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

  for (final existingProv in elevatedExistingProviders) {
    addRule('RULE-SET,$existingProv,$groupName');
  }
  for (final providerName in aiRuleProviderNames) {
    addRule('RULE-SET,$providerName,$groupName');
  }

  assertAiShieldInvariants(
    rawConfig: rawConfig,
    groups: groups,
    groupName: groupName,
    relayGroupName: relayGroupName,
    dedicatedIngressEnabled: shieldConfig.dedicatedIngressEnabled,
    expectedPort: shieldConfig.dedicatedPort,
    strictFailClosed: strictCutoff,
  );

  return AiShieldCompileResult(
    groupName: groupName,
    relayGroupName: relayGroupName,
    topRules: topRules,
    isCircuitBroken: isCircuitBroken,
  );
}

/// 确定性安全断言闸门：当开启自动断网保护（strictFailClosed == true）时，任何包含 DIRECT / 放开 UDP / 非本地监听的异常配置一律拒绝生成。
void assertAiShieldInvariants({
  required Map<String, dynamic> rawConfig,
  required List<dynamic> groups,
  required String groupName,
  String? relayGroupName,
  required bool dedicatedIngressEnabled,
  required int expectedPort,
  bool strictFailClosed = true,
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
  final allGroupNames = <String>{
    for (final item in groups)
      if (item is Map && item['name'] is String)
        (item['name'] as String).trim(),
  };
  final emptyFallback = targetGroup['empty-fallback']?.toString().trim() ?? '';
  if (emptyFallback.isEmpty ||
      allGroupNames.contains(emptyFallback) ||
      emptyFallback == 'DIRECT' ||
      emptyFallback == 'COMPATIBLE') {
    throw StateError(
      'AI 护航安全校验失败：$groupName empty-fallback("$emptyFallback") 严禁为策略组或 DIRECT/COMPATIBLE',
    );
  }
  if (strictFailClosed && emptyFallback != 'REJECT') {
    throw StateError('AI 护航安全校验失败：$groupName empty-fallback 必须为 REJECT');
  }
  if (targetGroup['include-all'] == true ||
      targetGroup['include-all-proxies'] == true) {
    throw StateError('AI 护航安全校验失败：$groupName 严禁启用 include-all');
  }
  final usesProviders = (targetGroup['use'] as List?)?.isNotEmpty == true;
  final proxies = (targetGroup['proxies'] as List?)?.cast<String>() ?? const [];
  if (strictFailClosed &&
      !usesProviders &&
      (proxies.isEmpty || proxies.last != 'REJECT')) {
    throw StateError('AI 护航安全校验失败：$groupName 末端兜底必须为 REJECT');
  }
  if (strictFailClosed &&
      (proxies.contains('DIRECT') || proxies.contains('COMPATIBLE'))) {
    throw StateError('AI 护航安全校验失败：$groupName 严禁包含 DIRECT/COMPATIBLE');
  }

  if (relayGroupName != null) {
    Map<dynamic, dynamic>? relayGroup;
    for (final item in groups) {
      if (item is Map && item['name'] == relayGroupName) {
        relayGroup = item;
        break;
      }
    }
    if (relayGroup == null) {
      throw StateError('AI 护航安全校验失败：缺失前置中转组 $relayGroupName');
    }
    if (relayGroup['empty-fallback'] != 'REJECT') {
      throw StateError('AI 护航安全校验失败：$relayGroupName empty-fallback 必须为 REJECT');
    }
    final relayProxies =
        (relayGroup['proxies'] as List?)?.cast<String>() ?? const [];
    if (relayProxies.contains('DIRECT') || relayProxies.contains('COMPATIBLE')) {
      throw StateError('AI 护航安全校验失败：$relayGroupName 严禁包含 DIRECT/COMPATIBLE');
    }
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

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:flutter/material.dart';
import 'package:freezed_annotation/freezed_annotation.dart';

import 'models.dart';

part 'generated/config.freezed.dart';
part 'generated/config.g.dart';

const defaultBypassDomain = [
  '*zhihu.com',
  '*zhimg.com',
  '*jd.com',
  '100ime-iat-api.xfyun.cn',
  '*360buyimg.com',
  'localhost',
  '*.local',
  '127.*',
  '10.*',
  '172.16.*',
  '172.17.*',
  '172.18.*',
  '172.19.*',
  '172.20.*',
  '172.21.*',
  '172.22.*',
  '172.23.*',
  '172.24.*',
  '172.25.*',
  '172.26.*',
  '172.27.*',
  '172.28.*',
  '172.29.*',
  '172.30.*',
  '172.31.*',
  '192.168.*',
];

final _formerBypassDefaults = <String, List<String>>{
  '172.2*': [for (var i = 0; i < 10; i++) '172.2$i.*'],
};

const _formerFakeIpFilterDefaults = <String, List<String>>{
  'dns.msftnsci.com': ['dns.msftncsi.com'],
  'www.msftnsci.com': ['www.msftncsi.com'],
};

List<String> sanitizeLegacyHostList(
  List<String> hosts,
  Map<String, List<String>> replacements,
) {
  if (!hosts.any(replacements.containsKey)) {
    return hosts;
  }
  final existing = hosts.toSet();
  final added = <String>{};
  return [
    for (final host in hosts)
      if (replacements[host] case final next?)
        for (final item in next)
          if (!existing.contains(item) && added.add(item)) item else ...const []
      else
        host,
  ];
}

const defaultAppSettingProps = AppSettingProps();
const defaultVpnProps = VpnProps();
const defaultNetworkProps = NetworkProps();
const defaultProxiesStyleProps = ProxiesStyleProps();
const defaultWindowProps = WindowProps();
const defaultAccessControlProps = AccessControlProps();
const defaultThemeProps = ThemeProps(primaryColor: defaultPrimaryColor);
const defaultAiShieldConfig = AiShieldConfig();
const defaultBeginnerHomeProps = BeginnerHomeProps();
const defaultRecommendationItems = [
  RecommendationItem(
    name: 'ssrdog',
    url: 'https://dog.ssrdog.com/',
    remark: '速度极快的多节点机场',
  ),
  RecommendationItem(
    name: '影子',
    url: 'https://www.yingzi03.com/',
    remark: '有部分优化 IP，相对纯净',
  ),
  RecommendationItem(
    name: 'pp',
    url: 'https://www.peakpassvpn.com/',
    remark: '三网优化服务器，定制 1v1 家宽 IP，比较稳定（较贵）',
  ),
];

const Set<String> _retiredDefaultRecommendationHosts = {
  'dla.swywl.com',
  'tagss.pro',
  'wgetcloud.org',
  'ap.cdn.e-ix.com',
};

List<RecommendationItem> migrateRecommendationItems(
  List<RecommendationItem> items,
) {
  bool hadRetired = false;
  final customKept = <RecommendationItem>[];
  for (final item in items) {
    final raw = item.url.trim();
    final uri = Uri.tryParse(
      raw.contains('://') ? raw : 'https://$raw',
    );
    final host = uri?.host.toLowerCase() ?? '';
    if (_retiredDefaultRecommendationHosts.contains(host)) {
      hadRetired = true;
      continue;
    }
    customKept.add(item);
  }
  if (!hadRetired) return items;
  if (customKept.isEmpty) return defaultRecommendationItems;
  final seenUrls = <String>{
    for (final d in defaultRecommendationItems) d.url.trim().toLowerCase(),
  };
  return <RecommendationItem>[
    ...defaultRecommendationItems,
    for (final c in customKept)
      if (seenUrls.add(c.url.trim().toLowerCase())) c,
  ];
}

const List<DashboardWidget> defaultDashboardWidgets = [
  DashboardWidget.networkSpeed,
  DashboardWidget.systemProxyButton,
  DashboardWidget.tunButton,
  DashboardWidget.outboundMode,
  DashboardWidget.networkDetection,
  DashboardWidget.trafficUsage,
  DashboardWidget.intranetIp,
];

List<DashboardWidget> dashboardWidgetsSafeFormJson(
  List<dynamic>? dashboardWidgets,
) {
  try {
    return dashboardWidgets
            ?.map((e) => $enumDecode(_$DashboardWidgetEnumMap, e))
            .toList() ??
        defaultDashboardWidgets;
  } catch (_) {
    return defaultDashboardWidgets;
  }
}

enum BeginnerHomeModule {
  modePanel,
  dailyMode,
  deepMode,
  customMode,
  networkSpeed,
  networkDetection,
  trafficUsage,
}

const List<BeginnerHomeModule> defaultBeginnerHomeModules = [
  BeginnerHomeModule.dailyMode,
  BeginnerHomeModule.deepMode,
  // customMode 已从首页撤下(与左侧导航“仪表盘”重复)；枚举值保留以兼容旧数据。
  BeginnerHomeModule.networkSpeed,
  BeginnerHomeModule.networkDetection,
  BeginnerHomeModule.trafficUsage,
];

enum BeginnerProxyTargetType { manual, autoCountry, failover }

@freezed
abstract class BeginnerProxyTarget with _$BeginnerProxyTarget {
  @JsonSerializable(explicitToJson: true)
  const factory BeginnerProxyTarget({
    required String groupName,
    required String proxyName,
    @Default(BeginnerProxyTargetType.manual) BeginnerProxyTargetType type,
    String? countryCode,
    int? profileId,
    @Default([]) List<BeginnerProxyTarget> failoverTargets,
  }) = _BeginnerProxyTarget;

  factory BeginnerProxyTarget.fromJson(Map<String, Object?> json) =>
      _$BeginnerProxyTargetFromJson(json);
}

/// 场景专线类型。叠加在“当前代理之上”，把指定域名分流到独立线路。
/// 加新场景只需加枚举 + 场景字典(laneSceneInfoOf)，注入/控制器/UI 全数据驱动。
/// 注：曾有 gaming，因 geosite 游戏类目仅域名(不含对战UDP/IP)、名不副实且与流媒体类目
/// 重叠冲突，经多专家审查后移除。
enum LaneScene { ai, streaming, direct }

/// 首页“场景专线”区展示顺序。
const List<LaneScene> homeLaneScenes = [
  LaneScene.ai,
  LaneScene.streaming,
  LaneScene.direct,
];

/// 一条“场景专线”。规则集/默认国家/分组名等静态信息从场景字典派生（见 lib/custom/lane/），
/// 这里只存“是否启用 + 绑定的节点目标 + 用户自定义域名”。
@freezed
abstract class ProxyLane with _$ProxyLane {
  @JsonSerializable(explicitToJson: true)
  const factory ProxyLane({
    @Default(LaneScene.ai) LaneScene scene,
    @Default(false) bool enable,
    // 出口节点：复用 BeginnerProxyTarget（天然支持 manual/autoCountry 锁国家/failover）。
    BeginnerProxyTarget? target,
    // 用户在“高级”里加的自定义域名（如 poe.com），与预置规则集合并。
    @Default([]) List<String> extraDomains,
  }) = _ProxyLane;

  factory ProxyLane.fromJson(Map<String, Object?> json) =>
      _$ProxyLaneFromJson(json);
}

/// 场景静态字典：规则集 URL / 默认国家 / 派生分组名 / 可用性探测 URL。
/// 放在 base 层（而非 lib/custom），让 task.dart 注入配置时无需反向依赖魔改区。
class LaneSceneInfo {
  final String key; // 唯一键，派生 group/provider 名
  final String emoji;
  final String label;
  final String subtitle;
  // 一个场景可挂多个“精确”规则集(避免聚合类目过宽/重叠)。每项 (name, url)。
  final List<({String name, String url})> ruleSets;
  final String ruleSetBehavior; // domain
  final String ruleSetFormat; // mrs
  final int ruleSetInterval; // 秒
  // true：规则目标直接是 DIRECT（直连类，不需要节点/组）；
  // false：路由到本场景的 select 组（需选节点，如 AI/流媒体）。
  final bool toDirect;
  final String defaultCountryCode; // 节点场景默认锁定的出口国家（空=不自动挑、弹选择器）
  final String availabilityTestUrl; // 探测“该场景能不能用”的 URL（空=不探测，仅测节点速度）

  const LaneSceneInfo({
    required this.key,
    required this.emoji,
    required this.label,
    required this.subtitle,
    required this.ruleSets,
    this.ruleSetBehavior = 'domain',
    this.ruleSetFormat = 'mrs',
    this.ruleSetInterval = 86400,
    this.toDirect = false,
    this.defaultCountryCode = '',
    this.availabilityTestUrl = '',
  });

  bool get needsNode => !toDirect; // 是否需要选节点
  String get groupName => 'Mclash-$key'; // 如 Mclash-AI
  String providerNameOf(String sourceName) => 'mclash-$key-$sourceName';
}

const _geositeBase =
    'https://raw.githubusercontent.com/MetaCubeX/meta-rules-dat/meta/geo/geosite';

const _aiLaneSceneInfo = LaneSceneInfo(
  key: 'AI',
  emoji: '🤖',
  label: 'AI 专线',
  subtitle: 'ChatGPT·Claude 等更稳',
  // category-ai-!cn 一条聚合覆盖 130+ 主流 AI 平台域名（OpenAI/Claude/Gemini/xAI/Copilot…）。
  ruleSets: [(name: 'aicn', url: '$_geositeBase/category-ai-!cn.mrs')],
  defaultCountryCode: 'US',
  availabilityTestUrl: 'https://chatgpt.com/cdn-cgi/trace',
);

const _streamingLaneSceneInfo = LaneSceneInfo(
  key: 'Streaming',
  emoji: '🎬',
  label: '流媒体专线',
  subtitle: 'Netflix·油管 看片不卡区',
  // 用精确平台集，避免 category-entertainment 过宽(含游戏/动漫/网文，与其它场景冲突)。
  ruleSets: [
    (name: 'netflix', url: '$_geositeBase/netflix.mrs'),
    (name: 'youtube', url: '$_geositeBase/youtube.mrs'),
    (name: 'disney', url: '$_geositeBase/disney.mrs'),
    (name: 'primevideo', url: '$_geositeBase/primevideo.mrs'),
    (name: 'hbo', url: '$_geositeBase/hbo.mrs'),
    (name: 'spotify', url: '$_geositeBase/spotify.mrs'),
    (name: 'tiktok', url: '$_geositeBase/tiktok.mrs'),
  ],
  // 流媒体解锁地区因内容而异，不强制默认国家，开关时弹选择器让用户挑。
  defaultCountryCode: '',
  availabilityTestUrl: 'https://www.netflix.com',
);

const _directLaneSceneInfo = LaneSceneInfo(
  key: 'Direct',
  emoji: '🔗',
  label: '国内直连',
  subtitle: '国内站·网银 更快更稳',
  ruleSets: [(name: 'cn', url: '$_geositeBase/cn.mrs')],
  toDirect: true,
);

LaneSceneInfo laneSceneInfoOf(LaneScene scene) => switch (scene) {
  LaneScene.ai => _aiLaneSceneInfo,
  LaneScene.streaming => _streamingLaneSceneInfo,
  LaneScene.direct => _directLaneSceneInfo,
};

const Set<String> _kDisallowedPersistedProxyTypes = {
  'direct',
  'reject',
  'reject-drop',
  'compatible',
  'pass',
  'pass-rule',
  'rematch',
  'dns',
};

const Set<String> _kReservedPersistedProxyNames = {
  'DIRECT',
  'REJECT',
  'REJECT-DROP',
  'COMPATIBLE',
  'PASS',
  'PASS-RULE',
  'GLOBAL',
};

const Set<String> _kUnsupportedPersistedAiCountries = {
  'CN',
  'HK',
  'MO',
  'RU',
  'BY',
  'KP',
  'IR',
  'SY',
  'CU',
  'VE',
  'AF',
  'CF',
  'SD',
  'SS',
};

@freezed
abstract class BeginnerProfilePreset with _$BeginnerProfilePreset {
  @JsonSerializable(explicitToJson: true)
  const factory BeginnerProfilePreset({
    BeginnerProxyTarget? daily,
    BeginnerProxyTarget? deep,
    @Default([]) List<ProxyLane> lanes,
  }) = _BeginnerProfilePreset;

  factory BeginnerProfilePreset.fromJson(Map<String, Object?> json) =>
      _$BeginnerProfilePresetFromJson(json);
}

@freezed
abstract class AiCustomProxyEntry with _$AiCustomProxyEntry {
  @JsonSerializable(explicitToJson: true)
  const factory AiCustomProxyEntry({
    required String id,
    required String name,
    required String protocol,
    @Default('US') String countryCode,
    @Default(false) bool relayViaDailyProxy,
    @Default(<String, dynamic>{}) Map<String, dynamic> proxyConfig,
    @Default('') String endpointHint,
    @Default(0) int createdAtMs,
  }) = _AiCustomProxyEntry;

  factory AiCustomProxyEntry.fromJson(Map<String, Object?> json) =>
      _$AiCustomProxyEntryFromJson(json);

  factory AiCustomProxyEntry.safeFromJson(Map<String, Object?>? json) {
    if (json == null) {
      throw const FormatException('Null AiCustomProxyEntry');
    }
    final id = json['id']?.toString().trim() ?? '';
    final name = json['name']?.toString().trim() ?? '';
    final protocol = json['protocol']?.toString().trim().toLowerCase() ?? '';
    final rawProxy = json['proxyConfig'];
    if (id.isEmpty ||
        name.isEmpty ||
        protocol.isEmpty ||
        _kReservedPersistedProxyNames.contains(name.toUpperCase()) ||
        _kDisallowedPersistedProxyTypes.contains(protocol) ||
        rawProxy is! Map) {
      throw const FormatException('Invalid AiCustomProxyEntry');
    }
    final normalizedProxy = <String, dynamic>{
      for (final e in rawProxy.entries) e.key.toString(): e.value,
    }
      ..remove('interface-name')
      ..remove('routing-mark');
    final proxyType =
        normalizedProxy['type']?.toString().trim().toLowerCase() ?? protocol;
    if (proxyType.isEmpty || _kDisallowedPersistedProxyTypes.contains(proxyType)) {
      throw const FormatException('Disallowed AiCustomProxyEntry type');
    }
    final server = (normalizedProxy['server']?.toString() ?? '')
        .trim()
        .replaceAll(RegExp(r'^\[+|\]+$'), '')
        .trim();
    final port = int.tryParse('${normalizedProxy['port'] ?? ''}');
    if (server.isEmpty || port == null || port < 1 || port > 65535) {
      throw const FormatException('Invalid AiCustomProxyEntry endpoint');
    }
    normalizedProxy['server'] = server;
    normalizedProxy['port'] = port;
    normalizedProxy['name'] = name;
    final rawCountry = json['countryCode']?.toString().trim().toUpperCase();
    final countryCode = rawCountry != null && rawCountry.length == 2
        ? rawCountry
        : 'US';
    if (_kUnsupportedPersistedAiCountries.contains(countryCode)) {
      throw const FormatException('Restricted country in AiCustomProxyEntry');
    }
    final rawCreated = json['createdAtMs'];
    final createdAtMs = switch (rawCreated) {
      final int v => v,
      final num v => v.toInt(),
      final String v => int.tryParse(v) ?? 0,
      _ => 0,
    };
    return AiCustomProxyEntry(
      id: id,
      name: name,
      protocol: protocol,
      countryCode: countryCode,
      relayViaDailyProxy: json['relayViaDailyProxy'] == true,
      proxyConfig: normalizedProxy,
      endpointHint: json['endpointHint']?.toString() ?? '',
      createdAtMs: createdAtMs,
    );
  }
}

@freezed
abstract class AiShieldConfig with _$AiShieldConfig {
  @JsonSerializable(explicitToJson: true)
  const factory AiShieldConfig({
    @Default(true) bool dedicatedIngressEnabled,
    @Default(27890) int dedicatedPort,
    @Default(true) bool strictFailClosed,
    @Default(false) bool emergencyKillSwitch,
    String? killSwitchReason,
    @Default(false) bool allowSameCountryFailover,
    @Default(true) bool pinBrowserAuthDomains,
    @Default(true) bool blockAgentTelemetryDomains,
    @Default(true) bool autoVerifyPurityOnSwitch,
    @Default(true) bool allowAnonymousPurityCheck,
    @Default(true) bool autoHandoverOnProfileSwitch,
    int? standaloneBootstrapProfileId,
    @Default(false) bool startedStandaloneByAiShield,
    @Default(<AiCustomProxyEntry>[]) List<AiCustomProxyEntry> customProxies,
  }) = _AiShieldConfig;

  factory AiShieldConfig.fromJson(Map<String, Object?> json) =>
      _$AiShieldConfigFromJson(json);

  factory AiShieldConfig.safeFromJson(Map<String, Object?>? json) {
    if (json == null) {
      return defaultAiShieldConfig;
    }
    bool readBool(String key, bool fallback) {
      final raw = json[key];
      return raw is bool ? raw : fallback;
    }

    final rawPort = json['dedicatedPort'];
    final parsedPort = switch (rawPort) {
      final int v => v,
      final num v => v.toInt(),
      final String v => int.tryParse(v),
      _ => null,
    };
    final validPort =
        parsedPort != null && parsedPort >= 1024 && parsedPort <= 65535
        ? parsedPort
        : 27890;

    final customProxies = <AiCustomProxyEntry>[];
    final seenIds = <String>{};
    final seenNames = <String>{};
    final rawCustom = json['customProxies'];
    if (rawCustom is List) {
      for (final item in rawCustom) {
        if (item is! Map) continue;
        try {
          final parsed = AiCustomProxyEntry.safeFromJson(
            Map<String, Object?>.from(item),
          );
          if (seenIds.add(parsed.id) && seenNames.add(parsed.name)) {
            customProxies.add(parsed);
          }
        } catch (_) {
          // Malformed custom proxy entries are isolated without losing other settings.
        }
      }
    }

    final rawKillReason = json['killSwitchReason'];
    final killReason = rawKillReason is String && rawKillReason.trim().isNotEmpty
        ? rawKillReason.trim()
        : null;

    final rawBootstrapId = json['standaloneBootstrapProfileId'];
    final parsedBootstrapId = switch (rawBootstrapId) {
      final int v => v,
      final num v => v.toInt(),
      final String v => int.tryParse(v),
      _ => null,
    };

    return AiShieldConfig(
      dedicatedIngressEnabled: readBool('dedicatedIngressEnabled', true),
      dedicatedPort: validPort,
      strictFailClosed: readBool('strictFailClosed', true),
      emergencyKillSwitch: readBool('emergencyKillSwitch', false),
      killSwitchReason: killReason,
      allowSameCountryFailover: readBool('allowSameCountryFailover', false),
      pinBrowserAuthDomains: readBool('pinBrowserAuthDomains', true),
      blockAgentTelemetryDomains: readBool('blockAgentTelemetryDomains', true),
      autoVerifyPurityOnSwitch: readBool('autoVerifyPurityOnSwitch', true),
      allowAnonymousPurityCheck: readBool('allowAnonymousPurityCheck', true),
      autoHandoverOnProfileSwitch: readBool(
        'autoHandoverOnProfileSwitch',
        true,
      ),
      standaloneBootstrapProfileId: parsedBootstrapId,
      startedStandaloneByAiShield: readBool(
        'startedStandaloneByAiShield',
        false,
      ),
      customProxies: customProxies,
    );
  }
}

@freezed
abstract class BeginnerHomeProps with _$BeginnerHomeProps {
  @JsonSerializable(explicitToJson: true)
  const factory BeginnerHomeProps({
    @Default(defaultBeginnerHomeModules) List<BeginnerHomeModule> modules,
    @Default({}) Map<String, BeginnerProfilePreset> profiles,
    @Default(defaultRecommendationItems)
    List<RecommendationItem> recommendations,
    @Default(false) bool onboardingDismissed,
    @Default('daily') String preferredMode,
    @Default(true) bool tunBypassIntranet,
    @Default(AiShieldConfig()) AiShieldConfig aiShield,
  }) = _BeginnerHomeProps;

  factory BeginnerHomeProps.fromJson(Map<String, Object?> json) =>
      _$BeginnerHomePropsFromJson(json);

  factory BeginnerHomeProps.safeFromJson(Map<String, Object?>? json) {
    if (json == null) {
      return defaultBeginnerHomeProps;
    }
    final profiles = <String, BeginnerProfilePreset>{};
    final rawProfiles = json['profiles'];
    if (rawProfiles is Map) {
      BeginnerProxyTarget? parseTargetOrNull(Object? raw) {
        if (raw is! Map) return null;
        try {
          return BeginnerProxyTarget.fromJson(Map<String, dynamic>.from(raw));
        } catch (_) {
          return null;
        }
      }

      for (final entry in rawProfiles.entries) {
        if (entry.value is! Map) continue;
        try {
          final preset = Map<String, dynamic>.from(entry.value as Map);
          final parsedLanes = <ProxyLane>[];
          if (preset['lanes'] is List) {
            for (final rawLane in preset['lanes'] as List) {
              if (rawLane is! Map) continue;
              final laneMap = Map<String, dynamic>.from(rawLane);
              try {
                parsedLanes.add(ProxyLane.fromJson(laneMap));
              } catch (_) {
                // Fail-Closed 保底：若已启用的 AI 护航仅 target 损坏，保留 enable:true 触发编译期 REJECT 保护。
                if (laneMap['scene'] == 'ai' && laneMap['enable'] == true) {
                  parsedLanes.add(
                    const ProxyLane(scene: LaneScene.ai, enable: true),
                  );
                }
              }
            }
          }
          profiles[entry.key.toString()] = BeginnerProfilePreset(
            daily: parseTargetOrNull(preset['daily']),
            deep: parseTargetOrNull(preset['deep']),
            lanes: parsedLanes,
          );
        } catch (_) {
          // A malformed profile is isolated from the other profiles.
        }
      }
    }
    final recommendations = <RecommendationItem>[];
    final rawRecommendations = json['recommendations'];
    if (rawRecommendations is List) {
      for (final item in rawRecommendations) {
        if (item is! Map) continue;
        try {
          recommendations.add(
            RecommendationItem.fromJson(Map<String, dynamic>.from(item)),
          );
        } catch (_) {}
      }
    }
    final modules = <BeginnerHomeModule>[];
    final rawModules = json['modules'];
    if (rawModules is List) {
      for (final value in rawModules) {
        for (final module in BeginnerHomeModule.values) {
          if (module.name == value && !modules.contains(module)) {
            modules.add(module);
          }
        }
      }
    }
    final rawAiShield = json['aiShield'];
    final aiShield = AiShieldConfig.safeFromJson(
      rawAiShield is Map ? Map<String, Object?>.from(rawAiShield) : null,
    );
    final rawPreferredMode = json['preferredMode']?.toString().trim();
    final preferredMode = rawPreferredMode == 'deep' ? 'deep' : 'daily';
    final tunBypassIntranet = json['tunBypassIntranet'] is bool
        ? json['tunBypassIntranet'] as bool
        : true;
    return BeginnerHomeProps(
      profiles: profiles,
      modules: rawModules is List ? modules : defaultBeginnerHomeModules,
      recommendations: rawRecommendations is List
          ? migrateRecommendationItems(recommendations)
          : defaultRecommendationItems,
      onboardingDismissed: json['onboardingDismissed'] == true,
      preferredMode: preferredMode,
      tunBypassIntranet: tunBypassIntranet,
      aiShield: aiShield,
    );
  }
}

@freezed
abstract class RecommendationItem with _$RecommendationItem {
  const factory RecommendationItem({
    required String name,
    required String url,
    @Default('') String remark,
  }) = _RecommendationItem;

  factory RecommendationItem.fromJson(Map<String, Object?> json) =>
      _$RecommendationItemFromJson(json);
}

@freezed
abstract class AppSettingProps with _$AppSettingProps {
  const factory AppSettingProps({
    String? locale,
    @Default(defaultDashboardWidgets)
    @JsonKey(fromJson: dashboardWidgetsSafeFormJson)
    List<DashboardWidget> dashboardWidgets,
    @Default(false) bool onlyStatisticsProxy,
    @Default(false) bool autoLaunch,
    @Default(false) bool silentLaunch,
    @Default(false) bool autoRun,
    @Default(false) bool openLogs,
    @Default(true) bool closeConnections,
    @Default(defaultTestUrl) String testUrl,
    @Default(true) bool isAnimateToPage,
    @Default(true) bool autoCheckUpdate,
    @Default(false) bool showLabel,
    @Default(false) bool disclaimerAccepted,
    @Default(false) bool crashlyticsTip,
    @Default(false) bool crashlytics,
    @Default(true) bool minimizeOnExit,
    @Default(false) bool hidden,
    @Default(false) bool developerMode,
    @Default(RestoreStrategy.compatible) RestoreStrategy restoreStrategy,
    @Default(true) bool showTrayTitle,
  }) = _AppSettingProps;

  factory AppSettingProps.fromJson(Map<String, Object?> json) =>
      _$AppSettingPropsFromJson(json);

  factory AppSettingProps.safeFromJson(Map<String, Object?>? json) {
    try {
      return json == null
          ? defaultAppSettingProps
          : AppSettingProps.fromJson(json);
    } catch (_) {
      return defaultAppSettingProps;
    }
  }
}

@freezed
abstract class AccessControlProps with _$AccessControlProps {
  const factory AccessControlProps({
    @Default(false) bool enable,
    @Default(AccessControlMode.rejectSelected) AccessControlMode mode,
    @Default([]) List<String> acceptList,
    @Default([]) List<String> rejectList,
    @Default(AccessSortType.none) AccessSortType sort,
    @Default(true) bool isFilterSystemApp,
    @Default(true) bool isFilterNonInternetApp,
  }) = _AccessControlProps;

  factory AccessControlProps.fromJson(Map<String, Object?> json) =>
      _$AccessControlPropsFromJson(json);
}

extension AccessControlPropsExt on AccessControlProps {
  List<String> get currentList => switch (mode) {
    AccessControlMode.acceptSelected => acceptList,
    AccessControlMode.rejectSelected => rejectList,
  };

  AccessControlProps copyWithNewList(List<String> value) => switch (mode) {
    AccessControlMode.acceptSelected => copyWith(acceptList: value),
    AccessControlMode.rejectSelected => copyWith(rejectList: value),
  };
}

@freezed
abstract class WindowProps with _$WindowProps {
  const factory WindowProps({
    @Default(0) double width,
    @Default(0) double height,
    double? top,
    double? left,
  }) = _WindowProps;

  factory WindowProps.fromJson(Map<String, Object?>? json) =>
      json == null ? const WindowProps() : _$WindowPropsFromJson(json);
}

extension WindowPropsExt on WindowProps {
  Size get _size => Size(width, height);

  Size get size => _size.isEmpty ? const Size(680, 580) : _size;
}

@freezed
abstract class VpnProps with _$VpnProps {
  const factory VpnProps({
    @Default(true) bool enable,
    @Default(true) bool systemProxy,
    @Default(false) bool ipv6,
    @Default(true) bool allowBypass,
    @Default(false) bool dnsHijacking,
    @Default(defaultAccessControlProps) AccessControlProps accessControlProps,
  }) = _VpnProps;

  factory VpnProps.fromJson(Map<String, Object?>? json) =>
      json == null ? defaultVpnProps : _$VpnPropsFromJson(json);
}

@freezed
abstract class NetworkProps with _$NetworkProps {
  const factory NetworkProps({
    @Default(true) bool systemProxy,
    @Default(defaultBypassDomain) List<String> bypassDomain,
    @Default(RouteMode.config) RouteMode routeMode,
    @Default(true) bool autoSetSystemDns,
    @Default(false) bool appendSystemDns,
  }) = _NetworkProps;

  factory NetworkProps.fromJson(Map<String, Object?>? json) =>
      json == null ? const NetworkProps() : _$NetworkPropsFromJson(json);
}

@freezed
abstract class ProxiesStyleProps with _$ProxiesStyleProps {
  const factory ProxiesStyleProps({
    @Default(ProxiesType.tab) ProxiesType type,
    @Default(ProxiesSortType.none) ProxiesSortType sortType,
    @Default(ProxiesLayout.standard) ProxiesLayout layout,
    @Default(ProxiesIconStyle.standard) ProxiesIconStyle iconStyle,
    @Default(ProxyCardType.expand) ProxyCardType cardType,
  }) = _ProxiesStyleProps;

  factory ProxiesStyleProps.fromJson(Map<String, Object?>? json) => json == null
      ? defaultProxiesStyleProps
      : _$ProxiesStylePropsFromJson(json);
}

@freezed
abstract class TextScale with _$TextScale {
  const factory TextScale({
    @Default(false) bool enable,
    @Default(1.0) double scale,
  }) = _TextScale;

  factory TextScale.fromJson(Map<String, Object?> json) =>
      _$TextScaleFromJson(json);
}

@freezed
abstract class ThemeProps with _$ThemeProps {
  const factory ThemeProps({
    int? primaryColor,
    @Default(defaultPrimaryColors) List<int> primaryColors,
    @Default(ThemeMode.dark) ThemeMode themeMode,
    @Default(DynamicSchemeVariant.content) DynamicSchemeVariant schemeVariant,
    @Default(false) bool pureBlack,
    @Default(TextScale()) TextScale textScale,
  }) = _ThemeProps;

  factory ThemeProps.fromJson(Map<String, Object?> json) =>
      _$ThemePropsFromJson(json);

  factory ThemeProps.safeFromJson(Map<String, Object?>? json) {
    if (json == null) {
      return defaultThemeProps;
    }
    try {
      return ThemeProps.fromJson(json);
    } catch (_) {
      return defaultThemeProps;
    }
  }
}

@freezed
abstract class Config with _$Config {
  @JsonSerializable(explicitToJson: true)
  const factory Config({
    int? currentProfileId,
    @Default(false) bool overrideDns,
    @Default([]) List<HotKeyAction> hotKeyActions,
    @JsonKey(fromJson: AppSettingProps.safeFromJson)
    @Default(defaultAppSettingProps)
    AppSettingProps appSettingProps,
    DAVProps? davProps,
    @Default(defaultNetworkProps) NetworkProps networkProps,
    @Default(defaultVpnProps) VpnProps vpnProps,
    @JsonKey(fromJson: ThemeProps.safeFromJson) required ThemeProps themeProps,
    @Default(defaultProxiesStyleProps) ProxiesStyleProps proxiesStyleProps,
    @Default(defaultWindowProps) WindowProps windowProps,
    @Default(defaultClashConfig) PatchClashConfig patchClashConfig,
    @JsonKey(fromJson: BeginnerHomeProps.safeFromJson)
    @Default(defaultBeginnerHomeProps)
    BeginnerHomeProps beginnerHomeProps,
    @Default([]) List<String> excludeSSIDs,
  }) = _Config;

  factory Config.fromJson(Map<String, Object?> json) => _$ConfigFromJson(json);

  factory Config.realFromJson(Map<String, Object?>? json) {
    if (json == null) {
      return const Config(themeProps: defaultThemeProps);
    }
    Map<String, Object?>? asObjectMap(Object? raw) =>
        raw is Map ? Map<String, Object?>.from(raw) : null;

    T parseOr<T>(
      Object? raw,
      T Function(Map<String, Object?>) parser,
      T fallback,
    ) {
      final map = asObjectMap(raw);
      if (map == null) return fallback;
      try {
        return parser(map);
      } catch (_) {
        return fallback;
      }
    }

    final hotKeyActions = <HotKeyAction>[];
    final rawHotKeys = json['hotKeyActions'];
    if (rawHotKeys is List) {
      for (final item in rawHotKeys) {
        final map = asObjectMap(item);
        if (map == null) continue;
        try {
          hotKeyActions.add(HotKeyAction.fromJson(map));
        } catch (_) {}
      }
    }

    DAVProps? davProps;
    final rawDav = asObjectMap(json['davProps']);
    if (rawDav != null) {
      try {
        davProps = DAVProps.fromJson(rawDav);
      } catch (_) {}
    }

    final rawProfileId = json['currentProfileId'];
    final currentProfileId = switch (rawProfileId) {
      final num value => value.toInt(),
      final String value => int.tryParse(value),
      _ => null,
    };

    final rawExcludeSsids = json['excludeSSIDs'];
    final excludeSSIDs = rawExcludeSsids is List
        ? rawExcludeSsids.whereType<String>().toList()
        : const <String>[];

    final parsedNetworkProps = parseOr(
      json['networkProps'],
      NetworkProps.fromJson,
      defaultNetworkProps,
    );
    final sanitizedNetworkProps = parsedNetworkProps.copyWith(
      bypassDomain: sanitizeLegacyHostList(
        parsedNetworkProps.bypassDomain,
        _formerBypassDefaults,
      ),
    );
    final parsedClashConfig = PatchClashConfig.safeFormJson(
      asObjectMap(json['patchClashConfig']),
    );
    final sanitizedClashConfig = parsedClashConfig.copyWith(
      tun: (system.isWindows && parsedClashConfig.tun.stack == TunStack.mixed)
          ? parsedClashConfig.tun.copyWith(stack: TunStack.gvisor)
          : parsedClashConfig.tun,
      dns: parsedClashConfig.dns.copyWith(
        fakeIpFilter: sanitizeLegacyHostList(
          parsedClashConfig.dns.fakeIpFilter,
          _formerFakeIpFilterDefaults,
        ),
      ),
    );

    final parsedBeginnerHome = BeginnerHomeProps.safeFromJson(
      asObjectMap(json['beginnerHomeProps']),
    );
    // 单家宽唯一出口锁死：升级或冷启动加载持久化配置时强制归一化关闭跨节点自动接替，
    // 确保 Mclash-AI-Ingress 永远只锁定用户选定的唯一出口 + REJECT 兜底，杜绝静默漂移至机房备线。
    final sanitizedBeginnerHome = parsedBeginnerHome.aiShield.allowSameCountryFailover
        ? parsedBeginnerHome.copyWith(
            aiShield: parsedBeginnerHome.aiShield.copyWith(
              allowSameCountryFailover: false,
            ),
          )
        : parsedBeginnerHome;

    return Config(
      currentProfileId: currentProfileId,
      overrideDns: json['overrideDns'] == true,
      hotKeyActions: hotKeyActions,
      appSettingProps: AppSettingProps.safeFromJson(
        asObjectMap(json['appSettingProps']),
      ),
      davProps: davProps,
      networkProps: sanitizedNetworkProps,
      vpnProps: parseOr(json['vpnProps'], VpnProps.fromJson, defaultVpnProps),
      themeProps: ThemeProps.safeFromJson(asObjectMap(json['themeProps'])),
      proxiesStyleProps: parseOr(
        json['proxiesStyleProps'],
        ProxiesStyleProps.fromJson,
        defaultProxiesStyleProps,
      ),
      windowProps: parseOr(
        json['windowProps'],
        WindowProps.fromJson,
        defaultWindowProps,
      ),
      patchClashConfig: sanitizedClashConfig,
      beginnerHomeProps: sanitizedBeginnerHome,
      excludeSSIDs: excludeSSIDs,
    );
  }
}

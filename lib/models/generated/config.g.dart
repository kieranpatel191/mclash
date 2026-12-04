// GENERATED CODE - DO NOT MODIFY BY HAND

part of '../config.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

_BeginnerProxyTarget _$BeginnerProxyTargetFromJson(Map<String, dynamic> json) =>
    _BeginnerProxyTarget(
      groupName: json['groupName'] as String,
      proxyName: json['proxyName'] as String,
      type:
          $enumDecodeNullable(_$BeginnerProxyTargetTypeEnumMap, json['type']) ??
          BeginnerProxyTargetType.manual,
      countryCode: json['countryCode'] as String?,
      profileId: (json['profileId'] as num?)?.toInt(),
      failoverTargets:
          (json['failoverTargets'] as List<dynamic>?)
              ?.map(
                (e) => BeginnerProxyTarget.fromJson(e as Map<String, dynamic>),
              )
              .toList() ??
          const [],
    );

Map<String, dynamic> _$BeginnerProxyTargetToJson(
  _BeginnerProxyTarget instance,
) => <String, dynamic>{
  'groupName': instance.groupName,
  'proxyName': instance.proxyName,
  'type': _$BeginnerProxyTargetTypeEnumMap[instance.type]!,
  'countryCode': instance.countryCode,
  'profileId': instance.profileId,
  'failoverTargets': instance.failoverTargets.map((e) => e.toJson()).toList(),
};

const _$BeginnerProxyTargetTypeEnumMap = {
  BeginnerProxyTargetType.manual: 'manual',
  BeginnerProxyTargetType.autoCountry: 'autoCountry',
  BeginnerProxyTargetType.failover: 'failover',
};

_ProxyLane _$ProxyLaneFromJson(Map<String, dynamic> json) => _ProxyLane(
  scene: $enumDecodeNullable(_$LaneSceneEnumMap, json['scene']) ?? LaneScene.ai,
  enable: json['enable'] as bool? ?? false,
  target: json['target'] == null
      ? null
      : BeginnerProxyTarget.fromJson(json['target'] as Map<String, dynamic>),
  extraDomains:
      (json['extraDomains'] as List<dynamic>?)
          ?.map((e) => e as String)
          .toList() ??
      const [],
);

Map<String, dynamic> _$ProxyLaneToJson(_ProxyLane instance) =>
    <String, dynamic>{
      'scene': _$LaneSceneEnumMap[instance.scene]!,
      'enable': instance.enable,
      'target': instance.target?.toJson(),
      'extraDomains': instance.extraDomains,
    };

const _$LaneSceneEnumMap = {
  LaneScene.ai: 'ai',
  LaneScene.streaming: 'streaming',
  LaneScene.direct: 'direct',
};

_BeginnerProfilePreset _$BeginnerProfilePresetFromJson(
  Map<String, dynamic> json,
) => _BeginnerProfilePreset(
  daily: json['daily'] == null
      ? null
      : BeginnerProxyTarget.fromJson(json['daily'] as Map<String, dynamic>),
  deep: json['deep'] == null
      ? null
      : BeginnerProxyTarget.fromJson(json['deep'] as Map<String, dynamic>),
  lanes:
      (json['lanes'] as List<dynamic>?)
          ?.map((e) => ProxyLane.fromJson(e as Map<String, dynamic>))
          .toList() ??
      const [],
);

Map<String, dynamic> _$BeginnerProfilePresetToJson(
  _BeginnerProfilePreset instance,
) => <String, dynamic>{
  'daily': instance.daily?.toJson(),
  'deep': instance.deep?.toJson(),
  'lanes': instance.lanes.map((e) => e.toJson()).toList(),
};

_AiCustomProxyEntry _$AiCustomProxyEntryFromJson(Map<String, dynamic> json) =>
    _AiCustomProxyEntry(
      id: json['id'] as String,
      name: json['name'] as String,
      protocol: json['protocol'] as String,
      countryCode: json['countryCode'] as String? ?? 'US',
      relayViaDailyProxy: json['relayViaDailyProxy'] as bool? ?? false,
      proxyConfig:
          json['proxyConfig'] as Map<String, dynamic>? ??
          const <String, dynamic>{},
      endpointHint: json['endpointHint'] as String? ?? '',
      createdAtMs: (json['createdAtMs'] as num?)?.toInt() ?? 0,
    );

Map<String, dynamic> _$AiCustomProxyEntryToJson(_AiCustomProxyEntry instance) =>
    <String, dynamic>{
      'id': instance.id,
      'name': instance.name,
      'protocol': instance.protocol,
      'countryCode': instance.countryCode,
      'relayViaDailyProxy': instance.relayViaDailyProxy,
      'proxyConfig': instance.proxyConfig,
      'endpointHint': instance.endpointHint,
      'createdAtMs': instance.createdAtMs,
    };

_AiShieldConfig _$AiShieldConfigFromJson(
  Map<String, dynamic> json,
) => _AiShieldConfig(
  dedicatedIngressEnabled: json['dedicatedIngressEnabled'] as bool? ?? true,
  dedicatedPort: (json['dedicatedPort'] as num?)?.toInt() ?? 27890,
  strictFailClosed: json['strictFailClosed'] as bool? ?? true,
  emergencyKillSwitch: json['emergencyKillSwitch'] as bool? ?? false,
  killSwitchReason: json['killSwitchReason'] as String?,
  allowSameCountryFailover: json['allowSameCountryFailover'] as bool? ?? false,
  pinBrowserAuthDomains: json['pinBrowserAuthDomains'] as bool? ?? true,
  blockAgentTelemetryDomains:
      json['blockAgentTelemetryDomains'] as bool? ?? true,
  autoVerifyPurityOnSwitch: json['autoVerifyPurityOnSwitch'] as bool? ?? true,
  allowAnonymousPurityCheck: json['allowAnonymousPurityCheck'] as bool? ?? true,
  autoHandoverOnProfileSwitch:
      json['autoHandoverOnProfileSwitch'] as bool? ?? true,
  standaloneBootstrapProfileId: (json['standaloneBootstrapProfileId'] as num?)
      ?.toInt(),
  startedStandaloneByAiShield:
      json['startedStandaloneByAiShield'] as bool? ?? false,
  customProxies:
      (json['customProxies'] as List<dynamic>?)
          ?.map((e) => AiCustomProxyEntry.fromJson(e as Map<String, dynamic>))
          .toList() ??
      const <AiCustomProxyEntry>[],
);

Map<String, dynamic> _$AiShieldConfigToJson(_AiShieldConfig instance) =>
    <String, dynamic>{
      'dedicatedIngressEnabled': instance.dedicatedIngressEnabled,
      'dedicatedPort': instance.dedicatedPort,
      'strictFailClosed': instance.strictFailClosed,
      'emergencyKillSwitch': instance.emergencyKillSwitch,
      'killSwitchReason': instance.killSwitchReason,
      'allowSameCountryFailover': instance.allowSameCountryFailover,
      'pinBrowserAuthDomains': instance.pinBrowserAuthDomains,
      'blockAgentTelemetryDomains': instance.blockAgentTelemetryDomains,
      'autoVerifyPurityOnSwitch': instance.autoVerifyPurityOnSwitch,
      'allowAnonymousPurityCheck': instance.allowAnonymousPurityCheck,
      'autoHandoverOnProfileSwitch': instance.autoHandoverOnProfileSwitch,
      'standaloneBootstrapProfileId': instance.standaloneBootstrapProfileId,
      'startedStandaloneByAiShield': instance.startedStandaloneByAiShield,
      'customProxies': instance.customProxies.map((e) => e.toJson()).toList(),
    };

_BeginnerHomeProps _$BeginnerHomePropsFromJson(Map<String, dynamic> json) =>
    _BeginnerHomeProps(
      modules:
          (json['modules'] as List<dynamic>?)
              ?.map((e) => $enumDecode(_$BeginnerHomeModuleEnumMap, e))
              .toList() ??
          defaultBeginnerHomeModules,
      profiles:
          (json['profiles'] as Map<String, dynamic>?)?.map(
            (k, e) => MapEntry(
              k,
              BeginnerProfilePreset.fromJson(e as Map<String, dynamic>),
            ),
          ) ??
          const {},
      recommendations:
          (json['recommendations'] as List<dynamic>?)
              ?.map(
                (e) => RecommendationItem.fromJson(e as Map<String, dynamic>),
              )
              .toList() ??
          defaultRecommendationItems,
      onboardingDismissed: json['onboardingDismissed'] as bool? ?? false,
      preferredMode: json['preferredMode'] as String? ?? 'daily',
      tunBypassIntranet: json['tunBypassIntranet'] as bool? ?? true,
      aiShield: json['aiShield'] == null
          ? const AiShieldConfig()
          : AiShieldConfig.fromJson(json['aiShield'] as Map<String, dynamic>),
    );

Map<String, dynamic> _$BeginnerHomePropsToJson(
  _BeginnerHomeProps instance,
) => <String, dynamic>{
  'modules': instance.modules
      .map((e) => _$BeginnerHomeModuleEnumMap[e]!)
      .toList(),
  'profiles': instance.profiles.map((k, e) => MapEntry(k, e.toJson())),
  'recommendations': instance.recommendations.map((e) => e.toJson()).toList(),
  'onboardingDismissed': instance.onboardingDismissed,
  'preferredMode': instance.preferredMode,
  'tunBypassIntranet': instance.tunBypassIntranet,
  'aiShield': instance.aiShield.toJson(),
};

const _$BeginnerHomeModuleEnumMap = {
  BeginnerHomeModule.modePanel: 'modePanel',
  BeginnerHomeModule.dailyMode: 'dailyMode',
  BeginnerHomeModule.deepMode: 'deepMode',
  BeginnerHomeModule.customMode: 'customMode',
  BeginnerHomeModule.networkSpeed: 'networkSpeed',
  BeginnerHomeModule.networkDetection: 'networkDetection',
  BeginnerHomeModule.trafficUsage: 'trafficUsage',
};

_RecommendationItem _$RecommendationItemFromJson(Map<String, dynamic> json) =>
    _RecommendationItem(
      name: json['name'] as String,
      url: json['url'] as String,
      remark: json['remark'] as String? ?? '',
    );

Map<String, dynamic> _$RecommendationItemToJson(_RecommendationItem instance) =>
    <String, dynamic>{
      'name': instance.name,
      'url': instance.url,
      'remark': instance.remark,
    };

_AppSettingProps _$AppSettingPropsFromJson(Map<String, dynamic> json) =>
    _AppSettingProps(
      locale: json['locale'] as String?,
      dashboardWidgets: json['dashboardWidgets'] == null
          ? defaultDashboardWidgets
          : dashboardWidgetsSafeFormJson(json['dashboardWidgets'] as List?),
      onlyStatisticsProxy: json['onlyStatisticsProxy'] as bool? ?? false,
      autoLaunch: json['autoLaunch'] as bool? ?? false,
      silentLaunch: json['silentLaunch'] as bool? ?? false,
      autoRun: json['autoRun'] as bool? ?? false,
      openLogs: json['openLogs'] as bool? ?? false,
      closeConnections: json['closeConnections'] as bool? ?? true,
      testUrl: json['testUrl'] as String? ?? defaultTestUrl,
      isAnimateToPage: json['isAnimateToPage'] as bool? ?? true,
      autoCheckUpdate: json['autoCheckUpdate'] as bool? ?? true,
      showLabel: json['showLabel'] as bool? ?? false,
      disclaimerAccepted: json['disclaimerAccepted'] as bool? ?? false,
      crashlyticsTip: json['crashlyticsTip'] as bool? ?? false,
      crashlytics: json['crashlytics'] as bool? ?? false,
      minimizeOnExit: json['minimizeOnExit'] as bool? ?? true,
      hidden: json['hidden'] as bool? ?? false,
      developerMode: json['developerMode'] as bool? ?? false,
      restoreStrategy:
          $enumDecodeNullable(
            _$RestoreStrategyEnumMap,
            json['restoreStrategy'],
          ) ??
          RestoreStrategy.compatible,
      showTrayTitle: json['showTrayTitle'] as bool? ?? true,
    );

Map<String, dynamic> _$AppSettingPropsToJson(_AppSettingProps instance) =>
    <String, dynamic>{
      'locale': instance.locale,
      'dashboardWidgets': instance.dashboardWidgets
          .map((e) => _$DashboardWidgetEnumMap[e]!)
          .toList(),
      'onlyStatisticsProxy': instance.onlyStatisticsProxy,
      'autoLaunch': instance.autoLaunch,
      'silentLaunch': instance.silentLaunch,
      'autoRun': instance.autoRun,
      'openLogs': instance.openLogs,
      'closeConnections': instance.closeConnections,
      'testUrl': instance.testUrl,
      'isAnimateToPage': instance.isAnimateToPage,
      'autoCheckUpdate': instance.autoCheckUpdate,
      'showLabel': instance.showLabel,
      'disclaimerAccepted': instance.disclaimerAccepted,
      'crashlyticsTip': instance.crashlyticsTip,
      'crashlytics': instance.crashlytics,
      'minimizeOnExit': instance.minimizeOnExit,
      'hidden': instance.hidden,
      'developerMode': instance.developerMode,
      'restoreStrategy': _$RestoreStrategyEnumMap[instance.restoreStrategy]!,
      'showTrayTitle': instance.showTrayTitle,
    };

const _$RestoreStrategyEnumMap = {
  RestoreStrategy.compatible: 'compatible',
  RestoreStrategy.override: 'override',
};

const _$DashboardWidgetEnumMap = {
  DashboardWidget.networkSpeed: 'networkSpeed',
  DashboardWidget.outboundModeV2: 'outboundModeV2',
  DashboardWidget.outboundMode: 'outboundMode',
  DashboardWidget.trafficUsage: 'trafficUsage',
  DashboardWidget.networkDetection: 'networkDetection',
  DashboardWidget.tunButton: 'tunButton',
  DashboardWidget.vpnButton: 'vpnButton',
  DashboardWidget.systemProxyButton: 'systemProxyButton',
  DashboardWidget.intranetIp: 'intranetIp',
  DashboardWidget.memoryInfo: 'memoryInfo',
};

_AccessControlProps _$AccessControlPropsFromJson(Map<String, dynamic> json) =>
    _AccessControlProps(
      enable: json['enable'] as bool? ?? false,
      mode:
          $enumDecodeNullable(_$AccessControlModeEnumMap, json['mode']) ??
          AccessControlMode.rejectSelected,
      acceptList:
          (json['acceptList'] as List<dynamic>?)
              ?.map((e) => e as String)
              .toList() ??
          const [],
      rejectList:
          (json['rejectList'] as List<dynamic>?)
              ?.map((e) => e as String)
              .toList() ??
          const [],
      sort:
          $enumDecodeNullable(_$AccessSortTypeEnumMap, json['sort']) ??
          AccessSortType.none,
      isFilterSystemApp: json['isFilterSystemApp'] as bool? ?? true,
      isFilterNonInternetApp: json['isFilterNonInternetApp'] as bool? ?? true,
    );

Map<String, dynamic> _$AccessControlPropsToJson(_AccessControlProps instance) =>
    <String, dynamic>{
      'enable': instance.enable,
      'mode': _$AccessControlModeEnumMap[instance.mode]!,
      'acceptList': instance.acceptList,
      'rejectList': instance.rejectList,
      'sort': _$AccessSortTypeEnumMap[instance.sort]!,
      'isFilterSystemApp': instance.isFilterSystemApp,
      'isFilterNonInternetApp': instance.isFilterNonInternetApp,
    };

const _$AccessControlModeEnumMap = {
  AccessControlMode.acceptSelected: 'acceptSelected',
  AccessControlMode.rejectSelected: 'rejectSelected',
};

const _$AccessSortTypeEnumMap = {
  AccessSortType.none: 'none',
  AccessSortType.name: 'name',
  AccessSortType.time: 'time',
};

_WindowProps _$WindowPropsFromJson(Map<String, dynamic> json) => _WindowProps(
  width: (json['width'] as num?)?.toDouble() ?? 0,
  height: (json['height'] as num?)?.toDouble() ?? 0,
  top: (json['top'] as num?)?.toDouble(),
  left: (json['left'] as num?)?.toDouble(),
);

Map<String, dynamic> _$WindowPropsToJson(_WindowProps instance) =>
    <String, dynamic>{
      'width': instance.width,
      'height': instance.height,
      'top': instance.top,
      'left': instance.left,
    };

_VpnProps _$VpnPropsFromJson(Map<String, dynamic> json) => _VpnProps(
  enable: json['enable'] as bool? ?? true,
  systemProxy: json['systemProxy'] as bool? ?? true,
  ipv6: json['ipv6'] as bool? ?? false,
  allowBypass: json['allowBypass'] as bool? ?? true,
  dnsHijacking: json['dnsHijacking'] as bool? ?? false,
  accessControlProps: json['accessControlProps'] == null
      ? defaultAccessControlProps
      : AccessControlProps.fromJson(
          json['accessControlProps'] as Map<String, dynamic>,
        ),
);

Map<String, dynamic> _$VpnPropsToJson(_VpnProps instance) => <String, dynamic>{
  'enable': instance.enable,
  'systemProxy': instance.systemProxy,
  'ipv6': instance.ipv6,
  'allowBypass': instance.allowBypass,
  'dnsHijacking': instance.dnsHijacking,
  'accessControlProps': instance.accessControlProps,
};

_NetworkProps _$NetworkPropsFromJson(Map<String, dynamic> json) =>
    _NetworkProps(
      systemProxy: json['systemProxy'] as bool? ?? true,
      bypassDomain:
          (json['bypassDomain'] as List<dynamic>?)
              ?.map((e) => e as String)
              .toList() ??
          defaultBypassDomain,
      routeMode:
          $enumDecodeNullable(_$RouteModeEnumMap, json['routeMode']) ??
          RouteMode.config,
      autoSetSystemDns: json['autoSetSystemDns'] as bool? ?? true,
      appendSystemDns: json['appendSystemDns'] as bool? ?? false,
    );

Map<String, dynamic> _$NetworkPropsToJson(_NetworkProps instance) =>
    <String, dynamic>{
      'systemProxy': instance.systemProxy,
      'bypassDomain': instance.bypassDomain,
      'routeMode': _$RouteModeEnumMap[instance.routeMode]!,
      'autoSetSystemDns': instance.autoSetSystemDns,
      'appendSystemDns': instance.appendSystemDns,
    };

const _$RouteModeEnumMap = {
  RouteMode.bypassPrivate: 'bypassPrivate',
  RouteMode.config: 'config',
};

_ProxiesStyleProps _$ProxiesStylePropsFromJson(Map<String, dynamic> json) =>
    _ProxiesStyleProps(
      type:
          $enumDecodeNullable(_$ProxiesTypeEnumMap, json['type']) ??
          ProxiesType.tab,
      sortType:
          $enumDecodeNullable(_$ProxiesSortTypeEnumMap, json['sortType']) ??
          ProxiesSortType.none,
      layout:
          $enumDecodeNullable(_$ProxiesLayoutEnumMap, json['layout']) ??
          ProxiesLayout.standard,
      iconStyle:
          $enumDecodeNullable(_$ProxiesIconStyleEnumMap, json['iconStyle']) ??
          ProxiesIconStyle.standard,
      cardType:
          $enumDecodeNullable(_$ProxyCardTypeEnumMap, json['cardType']) ??
          ProxyCardType.expand,
    );

Map<String, dynamic> _$ProxiesStylePropsToJson(_ProxiesStyleProps instance) =>
    <String, dynamic>{
      'type': _$ProxiesTypeEnumMap[instance.type]!,
      'sortType': _$ProxiesSortTypeEnumMap[instance.sortType]!,
      'layout': _$ProxiesLayoutEnumMap[instance.layout]!,
      'iconStyle': _$ProxiesIconStyleEnumMap[instance.iconStyle]!,
      'cardType': _$ProxyCardTypeEnumMap[instance.cardType]!,
    };

const _$ProxiesTypeEnumMap = {ProxiesType.tab: 'tab', ProxiesType.list: 'list'};

const _$ProxiesSortTypeEnumMap = {
  ProxiesSortType.none: 'none',
  ProxiesSortType.delay: 'delay',
  ProxiesSortType.name: 'name',
};

const _$ProxiesLayoutEnumMap = {
  ProxiesLayout.loose: 'loose',
  ProxiesLayout.standard: 'standard',
  ProxiesLayout.tight: 'tight',
};

const _$ProxiesIconStyleEnumMap = {
  ProxiesIconStyle.none: 'none',
  ProxiesIconStyle.standard: 'standard',
  ProxiesIconStyle.icon: 'icon',
};

const _$ProxyCardTypeEnumMap = {
  ProxyCardType.expand: 'expand',
  ProxyCardType.shrink: 'shrink',
  ProxyCardType.min: 'min',
};

_TextScale _$TextScaleFromJson(Map<String, dynamic> json) => _TextScale(
  enable: json['enable'] as bool? ?? false,
  scale: (json['scale'] as num?)?.toDouble() ?? 1.0,
);

Map<String, dynamic> _$TextScaleToJson(_TextScale instance) =>
    <String, dynamic>{'enable': instance.enable, 'scale': instance.scale};

_ThemeProps _$ThemePropsFromJson(Map<String, dynamic> json) => _ThemeProps(
  primaryColor: (json['primaryColor'] as num?)?.toInt(),
  primaryColors:
      (json['primaryColors'] as List<dynamic>?)
          ?.map((e) => (e as num).toInt())
          .toList() ??
      defaultPrimaryColors,
  themeMode:
      $enumDecodeNullable(_$ThemeModeEnumMap, json['themeMode']) ??
      ThemeMode.dark,
  schemeVariant:
      $enumDecodeNullable(
        _$DynamicSchemeVariantEnumMap,
        json['schemeVariant'],
      ) ??
      DynamicSchemeVariant.content,
  pureBlack: json['pureBlack'] as bool? ?? false,
  textScale: json['textScale'] == null
      ? const TextScale()
      : TextScale.fromJson(json['textScale'] as Map<String, dynamic>),
);

Map<String, dynamic> _$ThemePropsToJson(_ThemeProps instance) =>
    <String, dynamic>{
      'primaryColor': instance.primaryColor,
      'primaryColors': instance.primaryColors,
      'themeMode': _$ThemeModeEnumMap[instance.themeMode]!,
      'schemeVariant': _$DynamicSchemeVariantEnumMap[instance.schemeVariant]!,
      'pureBlack': instance.pureBlack,
      'textScale': instance.textScale,
    };

const _$ThemeModeEnumMap = {
  ThemeMode.system: 'system',
  ThemeMode.light: 'light',
  ThemeMode.dark: 'dark',
};

const _$DynamicSchemeVariantEnumMap = {
  DynamicSchemeVariant.tonalSpot: 'tonalSpot',
  DynamicSchemeVariant.fidelity: 'fidelity',
  DynamicSchemeVariant.monochrome: 'monochrome',
  DynamicSchemeVariant.neutral: 'neutral',
  DynamicSchemeVariant.vibrant: 'vibrant',
  DynamicSchemeVariant.expressive: 'expressive',
  DynamicSchemeVariant.content: 'content',
  DynamicSchemeVariant.rainbow: 'rainbow',
  DynamicSchemeVariant.fruitSalad: 'fruitSalad',
};

_Config _$ConfigFromJson(Map<String, dynamic> json) => _Config(
  currentProfileId: (json['currentProfileId'] as num?)?.toInt(),
  overrideDns: json['overrideDns'] as bool? ?? false,
  hotKeyActions:
      (json['hotKeyActions'] as List<dynamic>?)
          ?.map((e) => HotKeyAction.fromJson(e as Map<String, dynamic>))
          .toList() ??
      const [],
  appSettingProps: json['appSettingProps'] == null
      ? defaultAppSettingProps
      : AppSettingProps.safeFromJson(
          json['appSettingProps'] as Map<String, Object?>?,
        ),
  davProps: json['davProps'] == null
      ? null
      : DAVProps.fromJson(json['davProps'] as Map<String, dynamic>),
  networkProps: json['networkProps'] == null
      ? defaultNetworkProps
      : NetworkProps.fromJson(json['networkProps'] as Map<String, dynamic>?),
  vpnProps: json['vpnProps'] == null
      ? defaultVpnProps
      : VpnProps.fromJson(json['vpnProps'] as Map<String, dynamic>?),
  themeProps: ThemeProps.safeFromJson(
    json['themeProps'] as Map<String, Object?>?,
  ),
  proxiesStyleProps: json['proxiesStyleProps'] == null
      ? defaultProxiesStyleProps
      : ProxiesStyleProps.fromJson(
          json['proxiesStyleProps'] as Map<String, dynamic>?,
        ),
  windowProps: json['windowProps'] == null
      ? defaultWindowProps
      : WindowProps.fromJson(json['windowProps'] as Map<String, dynamic>?),
  patchClashConfig: json['patchClashConfig'] == null
      ? defaultClashConfig
      : PatchClashConfig.fromJson(
          json['patchClashConfig'] as Map<String, dynamic>,
        ),
  beginnerHomeProps: json['beginnerHomeProps'] == null
      ? defaultBeginnerHomeProps
      : BeginnerHomeProps.safeFromJson(
          json['beginnerHomeProps'] as Map<String, Object?>?,
        ),
  excludeSSIDs:
      (json['excludeSSIDs'] as List<dynamic>?)
          ?.map((e) => e as String)
          .toList() ??
      const [],
);

Map<String, dynamic> _$ConfigToJson(_Config instance) => <String, dynamic>{
  'currentProfileId': instance.currentProfileId,
  'overrideDns': instance.overrideDns,
  'hotKeyActions': instance.hotKeyActions.map((e) => e.toJson()).toList(),
  'appSettingProps': instance.appSettingProps.toJson(),
  'davProps': instance.davProps?.toJson(),
  'networkProps': instance.networkProps.toJson(),
  'vpnProps': instance.vpnProps.toJson(),
  'themeProps': instance.themeProps.toJson(),
  'proxiesStyleProps': instance.proxiesStyleProps.toJson(),
  'windowProps': instance.windowProps.toJson(),
  'patchClashConfig': instance.patchClashConfig.toJson(),
  'beginnerHomeProps': instance.beginnerHomeProps.toJson(),
  'excludeSSIDs': instance.excludeSSIDs,
};

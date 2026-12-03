import 'dart:convert';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter/material.dart';
import 'package:test/test.dart';

/// Helper to round-trip a model through JSON encode/decode.
T roundTrip<T>(
  Object? Function() toJson,
  T Function(Map<String, Object?> json) fromJson,
) {
  final encoded = jsonEncode(toJson());
  final decoded = jsonDecode(encoded) as Map<String, Object?>;
  return fromJson(decoded);
}

void main() {
  group('AppSettingProps JSON round-trip', () {
    test('default values survive round-trip', () {
      const props = AppSettingProps();
      final restored = roundTrip(
        () => props.toJson(),
        AppSettingProps.fromJson,
      );
      expect(restored.onlyStatisticsProxy, false);
      expect(restored.autoLaunch, false);
      expect(restored.silentLaunch, false);
      expect(restored.autoRun, false);
      expect(restored.openLogs, false);
      expect(restored.closeConnections, true);
      expect(restored.isAnimateToPage, true);
      expect(restored.autoCheckUpdate, true);
      expect(restored.showLabel, false);
      expect(restored.minimizeOnExit, true);
      expect(restored.restoreStrategy, RestoreStrategy.compatible);
      expect(restored.testUrl, defaultTestUrl);
    });

    test('custom values survive round-trip', () {
      const props = AppSettingProps(
        locale: 'zh_CN',
        onlyStatisticsProxy: true,
        autoLaunch: true,
        closeConnections: false,
        testUrl: 'https://custom.test',
      );
      final restored = roundTrip(
        () => props.toJson(),
        AppSettingProps.fromJson,
      );
      expect(restored.locale, 'zh_CN');
      expect(restored.onlyStatisticsProxy, true);
      expect(restored.autoLaunch, true);
      expect(restored.closeConnections, false);
      expect(restored.testUrl, 'https://custom.test');
    });

    test('safeFromJson returns default on null', () {
      final result = AppSettingProps.safeFromJson(null);
      expect(result, isA<AppSettingProps>());
      expect(result.onlyStatisticsProxy, false);
    });

    test('safeFromJson returns default on invalid JSON', () {
      final result = AppSettingProps.safeFromJson({'invalid': 'data'});
      expect(result, isA<AppSettingProps>());
    });
  });

  group('WindowProps JSON round-trip', () {
    test('default values', () {
      const props = WindowProps();
      expect(props.width, 0);
      expect(props.height, 0);
      expect(props.top, null);
      expect(props.left, null);
    });

    test('fromJson handles null', () {
      final props = WindowProps.fromJson(null);
      expect(props.width, 0);
    });

    test('size extension defaults to 680x580 when empty', () {
      const props = WindowProps();
      expect(props.size.width, 680);
      expect(props.size.height, 580);
    });

    test('size extension uses actual values', () {
      const props = WindowProps(width: 800, height: 600);
      expect(props.size.width, 800);
      expect(props.size.height, 600);
    });

    test('round-trip with values', () {
      const props = WindowProps(width: 1024, height: 768, top: 100, left: 200);
      final restored = roundTrip(() => props.toJson(), WindowProps.fromJson);
      expect(restored.width, 1024);
      expect(restored.height, 768);
      expect(restored.top, 100);
      expect(restored.left, 200);
    });
  });

  group('VpnProps JSON round-trip', () {
    test('default values', () {
      const props = VpnProps();
      expect(props.enable, true);
      expect(props.systemProxy, true);
      expect(props.ipv6, false);
      expect(props.allowBypass, true);
      expect(props.dnsHijacking, false);
      expect(props.accessControlProps.enable, false);
    });

    test('fromJson handles null', () {
      final props = VpnProps.fromJson(null);
      expect(props.enable, true);
    });

    test('round-trip with custom values', () {
      const accessControl = AccessControlProps(
        enable: true,
        mode: AccessControlMode.acceptSelected,
      );
      const props = VpnProps(
        enable: false,
        systemProxy: false,
        ipv6: true,
        accessControlProps: accessControl,
      );
      final restored = roundTrip(() => props.toJson(), VpnProps.fromJson);
      expect(restored.enable, false);
      expect(restored.systemProxy, false);
      expect(restored.ipv6, true);
    });
  });

  group('NetworkProps JSON round-trip', () {
    test('default values', () {
      const props = NetworkProps();
      expect(props.systemProxy, true);
      expect(props.bypassDomain, defaultBypassDomain);
      expect(props.routeMode, RouteMode.config);
      expect(props.autoSetSystemDns, true);
      expect(props.appendSystemDns, false);
    });

    test('round-trip with custom values', () {
      const props = NetworkProps(
        systemProxy: false,
        bypassDomain: ['example.com'],
        routeMode: RouteMode.bypassPrivate,
      );
      final restored = roundTrip(() => props.toJson(), NetworkProps.fromJson);
      expect(restored.systemProxy, false);
      expect(restored.bypassDomain, ['example.com']);
      expect(restored.routeMode, RouteMode.bypassPrivate);
    });
  });

  group('ProxiesStyleProps JSON round-trip', () {
    test('default values', () {
      const props = ProxiesStyleProps();
      expect(props.type, ProxiesType.tab);
      expect(props.sortType, ProxiesSortType.none);
      expect(props.layout, ProxiesLayout.standard);
    });

    test('round-trip with custom values', () {
      const props = ProxiesStyleProps(
        type: ProxiesType.list,
        sortType: ProxiesSortType.delay,
      );
      final restored = roundTrip(
        () => props.toJson(),
        ProxiesStyleProps.fromJson,
      );
      expect(restored.type, ProxiesType.list);
      expect(restored.sortType, ProxiesSortType.delay);
    });
  });

  group('BeginnerHomeProps JSON round-trip', () {
    test('retired scene does not erase other preferences', () {
      final restored = BeginnerHomeProps.safeFromJson({
        'onboardingDismissed': true,
        'recommendations': [
          {'name': 'Saved', 'url': 'https://example.invalid', 'remark': ''},
        ],
        'profiles': {
          '1': {
            'daily': {'groupName': 'PROXY', 'proxyName': 'JP Main'},
            'lanes': [
              {'scene': 'gaming', 'enable': true},
              {'scene': 'direct', 'enable': true},
            ],
          },
        },
      });
      expect(restored.profiles['1']?.daily?.proxyName, 'JP Main');
      expect(restored.profiles['1']?.lanes.single.scene, LaneScene.direct);
      expect(restored.recommendations.single.name, 'Saved');
      expect(restored.onboardingDismissed, isTrue);
    });

    test('defaults include traffic usage and editable recommendations, and legacy defaults auto-migrate', () {
      const props = BeginnerHomeProps();
      expect(props.modules, contains(BeginnerHomeModule.trafficUsage));
      expect(props.recommendations, [
        const RecommendationItem(
          name: 'ssrdog',
          url: 'https://dog.ssrdog.com/',
          remark: '速度极快的多节点机场',
        ),
        const RecommendationItem(
          name: '影子',
          url: 'https://www.yingzi03.com/',
          remark: '有部分优化 IP，相对纯净',
        ),
        const RecommendationItem(
          name: 'pp',
          url: 'https://www.peakpassvpn.com/',
          remark: '三网优化服务器，定制 1v1 家宽 IP，比较稳定（较贵）',
        ),
      ]);

      // Legacy persisted built-in bookmarks migrate automatically while preserving custom user bookmarks
      final migrated = BeginnerHomeProps.safeFromJson({
        'recommendations': [
          {'name': '三文鱼', 'url': 'https://dla.swywl.com/', 'remark': '便宜实惠'},
          {'name': 'TAG稳定', 'url': 'https://tagss.pro/', 'remark': '贵，节点多'},
          {'name': 'MyCustom', 'url': 'https://custom.example/', 'remark': '自建'},
        ],
      });
      expect(
        migrated.recommendations.map((e) => e.name).toList(),
        ['ssrdog', '影子', 'pp', 'MyCustom'],
      );
    });

    test('recommendations survive round-trip', () {
      const props = BeginnerHomeProps(
        recommendations: [
          RecommendationItem(
            name: '自定义',
            url: 'https://example.com/',
            remark: '备用入口',
          ),
        ],
      );
      final restored = roundTrip(
        () => props.toJson(),
        BeginnerHomeProps.fromJson,
      );
      expect(restored.recommendations, props.recommendations);
    });
  });

  group('ThemeProps JSON round-trip', () {
    test('default values', () {
      const props = ThemeProps();
      expect(props.primaryColor, null);
      expect(props.primaryColors, defaultPrimaryColors);
      expect(props.themeMode, ThemeMode.dark);
      expect(props.pureBlack, false);
      expect(props.textScale.scale, 1.0);
    });

    test('safeFromJson returns default on null', () {
      final result = ThemeProps.safeFromJson(null);
      expect(result.themeMode, ThemeMode.dark);
    });

    test('round-trip with custom values', () {
      const props = ThemeProps(
        primaryColor: 0xFF123456,
        themeMode: ThemeMode.light,
        pureBlack: true,
        textScale: TextScale(enable: true, scale: 1.5),
      );
      final restored = roundTrip(() => props.toJson(), ThemeProps.fromJson);
      expect(restored.primaryColor, 0xFF123456);
      expect(restored.themeMode, ThemeMode.light);
      expect(restored.pureBlack, true);
      expect(restored.textScale.scale, 1.5);
    });
  });

  group('AccessControlProps', () {
    test('currentList returns acceptList in acceptSelected mode', () {
      const props = AccessControlProps(
        enable: true,
        mode: AccessControlMode.acceptSelected,
        acceptList: ['app1', 'app2'],
        rejectList: ['app3'],
      );
      expect(props.currentList, ['app1', 'app2']);
    });

    test('currentList returns rejectList in rejectSelected mode', () {
      const props = AccessControlProps(
        enable: true,
        mode: AccessControlMode.rejectSelected,
        acceptList: ['app1'],
        rejectList: ['app3', 'app4'],
      );
      expect(props.currentList, ['app3', 'app4']);
    });
  });

  group('Config composite serialization', () {
    test('default Config round-trip', () {
      const config = Config(themeProps: ThemeProps());
      final restored = roundTrip(() => config.toJson(), Config.fromJson);
      expect(restored.currentProfileId, null);
      expect(restored.overrideDns, false);
      expect(restored.networkProps.systemProxy, true);
      expect(restored.vpnProps.enable, true);
      expect(restored.hotKeyActions, isEmpty);
    });

    test('realFromJson handles null', () {
      final result = Config.realFromJson(null);
      expect(result.appSettingProps.onlyStatisticsProxy, false);
    });

    test('full config round-trip', () {
      const config = Config(
        currentProfileId: 42,
        overrideDns: true,
        hotKeyActions: [],
        appSettingProps: AppSettingProps(locale: 'en', autoLaunch: true),
        networkProps: NetworkProps(systemProxy: false),
        vpnProps: VpnProps(enable: false),
        themeProps: ThemeProps(
          primaryColor: 0xFF00FF00,
          themeMode: ThemeMode.system,
        ),
        windowProps: WindowProps(width: 1280, height: 720),
      );
      final restored = roundTrip(() => config.toJson(), Config.fromJson);
      expect(restored.currentProfileId, 42);
      expect(restored.overrideDns, true);
      expect(restored.appSettingProps.locale, 'en');
      expect(restored.appSettingProps.autoLaunch, true);
      expect(restored.networkProps.systemProxy, false);
      expect(restored.vpnProps.enable, false);
      expect(restored.windowProps.width, 1280);
      expect(restored.windowProps.height, 720);
    });

    test(
      'realFromJson isolates invalid subtrees while preserving BeginnerHomeProps and profileId',
      () {
        final result = Config.realFromJson({
          'currentProfileId': '7',
          'overrideDns': true,
          'hotKeyActions': [
            {'action': 'unknown_legacy_action'},
          ],
          'davProps': {'invalid': true},
          'networkProps': {'routeMode': 'non_existent_mode'},
          'vpnProps': {
            'accessControlProps': {'mode': 'non_existent_access_mode'},
          },
          'proxiesStyleProps': {'type': 'non_existent_style'},
          'windowProps': {'width': 'bad_number'},
          'patchClashConfig': {'mode': 'non_existent_clash_mode'},
          'beginnerHomeProps': {
            'onboardingDismissed': true,
            'profiles': {
              '7': {
                'daily': {'groupName': 'Proxy', 'proxyName': 'HK 01'},
              },
            },
          },
          'excludeSSIDs': ['OfficeWiFi', 123],
        });
        expect(result.currentProfileId, 7);
        expect(result.overrideDns, isTrue);
        expect(result.hotKeyActions, isEmpty);
        expect(result.davProps, isNull);
        expect(result.networkProps, defaultNetworkProps);
        expect(result.vpnProps, defaultVpnProps);
        expect(result.proxiesStyleProps, defaultProxiesStyleProps);
        expect(result.windowProps, defaultWindowProps);
        expect(result.patchClashConfig, defaultClashConfig);
        expect(result.beginnerHomeProps.onboardingDismissed, isTrue);
        expect(
          result.beginnerHomeProps.profiles['7']?.daily?.proxyName,
          'HK 01',
        );
        expect(result.excludeSSIDs, ['OfficeWiFi']);
      },
    );

    test(
      'defaultBypassDomain closes 172.2* public IP leak and Config.realFromJson migrates legacy entries',
      () {
        expect(defaultBypassDomain, isNot(contains('172.2*')));
        for (var secondOctet = 20; secondOctet <= 29; secondOctet++) {
          expect(defaultBypassDomain, contains('172.$secondOctet.*'));
        }

        final migrated = Config.realFromJson({
          'networkProps': {
            'systemProxy': true,
            'bypassDomain': ['localhost', '172.2*', 'corp.internal'],
          },
          'patchClashConfig': {
            'dns': {
              'fake-ip-filter': [
                '*.lan',
                'dns.msftnsci.com',
                'www.msftnsci.com',
              ],
            },
          },
        });
        final domains = migrated.networkProps.bypassDomain;
        expect(domains, isNot(contains('172.2*')));
        expect(domains, contains('172.20.*'));
        expect(domains, contains('172.29.*'));
        expect(domains, contains('corp.internal'));

        final fakeIpFilter = migrated.patchClashConfig.dns.fakeIpFilter;
        expect(fakeIpFilter, isNot(contains('dns.msftnsci.com')));
        expect(fakeIpFilter, isNot(contains('www.msftnsci.com')));
        expect(fakeIpFilter, contains('dns.msftncsi.com'));
        expect(fakeIpFilter, contains('www.msftncsi.com'));
      },
    );
  });
}

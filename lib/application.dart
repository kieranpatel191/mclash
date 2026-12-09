import 'dart:async';
import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/custom/custom.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/manager/hotkey_manager.dart';
import 'package:fl_clash/manager/manager.dart';
import 'package:fl_clash/plugins/app.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'pages/pages.dart';

class Application extends ConsumerStatefulWidget {
  const Application({super.key});

  @override
  ConsumerState<Application> createState() => ApplicationState();
}

class ApplicationState extends ConsumerState<Application> {
  Timer? _autoUpdateProfilesTaskTimer;
  Timer? _smartProxyBackgroundProbeTimer;
  bool _preHasVpn = false;
  int _connectivityProbeEpoch = 0;

  final _pageTransitionsTheme = const PageTransitionsTheme(
    builders: <TargetPlatform, PageTransitionsBuilder>{
      TargetPlatform.android: commonSharedXPageTransitions,
      TargetPlatform.windows: commonSharedXPageTransitions,
      TargetPlatform.linux: commonSharedXPageTransitions,
      TargetPlatform.macOS: commonSharedXPageTransitions,
    },
  );

  ColorScheme _getAppColorScheme({
    required Brightness brightness,
    int? primaryColor,
  }) {
    return ref.read(genColorSchemeProvider(brightness));
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((timeStamp) async {
      if (globalState.navigatorKey.currentContext != null) {
        await globalState.attach();
      } else {
        exit(0);
      }
      _autoUpdateProfilesTask();
      _smartProxyBackgroundProbeTask();
      unawaited(
        ref
            .read(smartProxyProbeControllerProvider)
            .probeCurrentMode(SmartProxyProbeEventType.startupProbe),
      );
      unawaited(ref.read(beginnerHomeControllerProvider).probeAiLane());
      _initLink();
      app?.initShortcuts();
    });
  }

  void _initLink() {
    linkManager.initAppLinksListen((url) async {
      final res = await globalState.showMessage(
        title: currentAppLocalizations.addProfile,
        message: TextSpan(
          children: [
            TextSpan(text: currentAppLocalizations.doYouWantToPass),
            TextSpan(
              text: ' $url ',
              style: TextStyle(
                color: context.colorScheme.primary,
                decoration: TextDecoration.underline,
                decorationColor: context.colorScheme.primary,
              ),
            ),
            TextSpan(text: currentAppLocalizations.createProfile),
          ],
        ),
      );
      if (res != true) return;
      ref.read(profilesActionProvider.notifier).addProfileFormURL(url);
    });
  }

  void _autoUpdateProfilesTask() {
    _autoUpdateProfilesTaskTimer = Timer(const Duration(minutes: 20), () async {
      await ref.read(profilesActionProvider.notifier).autoUpdateProfiles();
      _autoUpdateProfilesTask();
    });
  }

  void _smartProxyBackgroundProbeTask() {
    _smartProxyBackgroundProbeTimer = Timer(
      const Duration(minutes: 30),
      () async {
        await ref
            .read(smartProxyProbeControllerProvider)
            .probeCurrentMode(SmartProxyProbeEventType.backgroundProbe);
        unawaited(ref.read(beginnerHomeControllerProvider).probeAiLane());
        _smartProxyBackgroundProbeTask();
      },
    );
  }

  Widget _buildPlatformState({required Widget child}) {
    if (system.isDesktop) {
      return WindowManager(
        child: TrayManager(
          child: HotKeyManager(child: ProxyManager(child: child)),
        ),
      );
    }
    return AndroidManager(child: TileManager(child: child));
  }

  Widget _buildState({required Widget child}) {
    return AppStateManager(
      child: CoreManager(
        child: ConnectivityManager(
          onConnectivityChanged: (results) async {
            commonPrint.log('connectivityChanged ${results.toString()}');
            ref.read(systemActionProvider.notifier).updateLocalIp();
            final hasVpn = results.contains(ConnectivityResult.vpn);
            if (_preHasVpn == hasVpn) {
              ref.read(checkIpNumProvider.notifier).add();
            }
            _preHasVpn = hasVpn;
            final tunActive = ref.read(realTunEnableProvider);
            final hasPhysicalNetwork =
                NetworkConnectivityGuard.hasPhysicalConnectivity(
                  results,
                  tunActive: tunActive,
                );
            final probeEpoch = ++_connectivityProbeEpoch;
            final isTestEnv = Platform.environment.containsKey('FLUTTER_TEST');
            if (!isTestEnv) {
              NetworkConnectivityGuard.instance.markPhysicalConnectivity(
                hasPhysical: hasPhysicalNetwork,
              );
            }
            if (!hasPhysicalNetwork) {
              // 物理网卡离线期间（含 TUN 虚拟网卡单挂 [ConnectivityResult.vpn] 假在线态）：
              // 严禁对离线网络发起节点探活而人为制造“连续 2 次超时”假熔断与负延迟污染！
              return;
            }
            if (isTestEnv) {
              unawaited(
                ref
                    .read(smartProxyProbeControllerProvider)
                    .probeCurrentMode(
                      SmartProxyProbeEventType.connectivityChanged,
                    ),
              );
              unawaited(
                ref.read(beginnerHomeControllerProvider).probeAiLane(),
              );
              return;
            }
            Future<void>.delayed(const Duration(milliseconds: 1500), () {
              if (!mounted || probeEpoch != _connectivityProbeEpoch) return;
              unawaited(
                ref
                    .read(coreActionProvider.notifier)
                    .ensureRuntimeHealthy(reason: 'connectivity-changed'),
              );
            });
            // Wi-Fi 重连后 sing-tun 重绑 en0 + DHCP/ARP 就绪通常需 2~4s：
            // 推迟至物理链路稳定后再分阶段原地恢复原锁定家宽与智能探活，免换 IP 且零误报假熔断！
            for (final waitMs in const <int>[3800, 8500]) {
              Future<void>.delayed(Duration(milliseconds: waitMs), () {
                if (!mounted || probeEpoch != _connectivityProbeEpoch) return;
                unawaited(
                  ref
                      .read(aiShieldControllerProvider)
                      .recoverPinnedNodeIfReachable(silent: true),
                );
              });
            }
            Future<void>.delayed(const Duration(milliseconds: 4300), () {
              if (!mounted ||
                  probeEpoch != _connectivityProbeEpoch ||
                  NetworkConnectivityGuard.instance.isInNetworkBlindWindow) {
                return;
              }
              unawaited(
                ref
                    .read(smartProxyProbeControllerProvider)
                    .probeCurrentMode(
                      SmartProxyProbeEventType.connectivityChanged,
                    ),
              );
              unawaited(
                ref.read(beginnerHomeControllerProvider).probeAiLane(),
              );
            });
          },
          child: child,
        ),
      ),
    );
  }

  Widget _buildPlatformApp({required Widget child}) {
    if (system.isDesktop) {
      return WindowHeaderContainer(child: child);
    }
    return VpnManager(child: child);
  }

  Widget _buildApp({required Widget child}) {
    return StatusManager(child: ThemeManager(child: child));
  }

  @override
  Widget build(context) {
    return Consumer(
      builder: (_, ref, child) {
        final locale = ref.watch(
          appSettingProvider.select((state) => state.locale),
        );
        final themeProps = ref.watch(themeSettingProvider);
        return MaterialApp(
          debugShowCheckedModeBanner: false,
          navigatorKey: globalState.navigatorKey,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
          ],
          builder: (_, child) {
            return AppEnvManager(
              child: _buildApp(
                child: _buildPlatformState(
                  child: _buildState(child: _buildPlatformApp(child: child!)),
                ),
              ),
            );
          },
          scrollBehavior: BaseScrollBehavior(),
          title: appName,
          locale: utils.getLocaleForString(locale),
          supportedLocales: AppLocalizations.delegate.supportedLocales,
          themeMode: themeProps.themeMode,
          theme: ThemeData(
            useMaterial3: true,
            pageTransitionsTheme: _pageTransitionsTheme,
            colorScheme: _getAppColorScheme(
              brightness: Brightness.light,
              primaryColor: themeProps.primaryColor,
            ),
          ),
          darkTheme: ThemeData(
            useMaterial3: true,
            pageTransitionsTheme: _pageTransitionsTheme,
            colorScheme: _getAppColorScheme(
              brightness: Brightness.dark,
              primaryColor: themeProps.primaryColor,
            ).toPureBlack(themeProps.pureBlack),
          ),
          home: child!,
        );
      },
      child: const HomePage(),
    );
  }

  @override
  Future<void> dispose() async {
    linkManager.destroy();
    _autoUpdateProfilesTaskTimer?.cancel();
    _smartProxyBackgroundProbeTimer?.cancel();
    await coreController.destroy();
    await ref.read(systemActionProvider.notifier).handleExit();
    super.dispose();
  }
}

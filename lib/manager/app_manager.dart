import 'dart:async';
import 'dart:io';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/custom/custom.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/manager/window_manager.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

class AppStateManager extends ConsumerStatefulWidget {
  final Widget child;

  const AppStateManager({super.key, required this.child});

  @override
  ConsumerState<AppStateManager> createState() => _AppStateManagerState();
}

class _AppStateManagerState extends ConsumerState<AppStateManager>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    ref.listenManual(checkIpProvider, (prev, next) {
      if (prev != next && next.a && next.c) {
        ref.read(networkDetectionProvider.notifier).startCheck();
      }
    });
    ref.listenManual(configProvider, (prev, next) {
      if (prev != next) {
        globalState.container
            .read(storeActionProvider.notifier)
            .savePreferencesDebounce();
      }
    });
    ref.listenManual(needUpdateGroupsProvider, (prev, next) {
      if (prev != next) {
        globalState.container
            .read(proxiesActionProvider.notifier)
            .updateGroupsDebounce();
      }
    });
    ref.listenManual(suspendProvider, (prev, next) {
      if (prev != next) {
        debouncer.call(FunctionTag.suspend, () async {
          await ref
              .read(setupActionProvider.notifier)
              .handleSuspendChanged(next);
          ref.read(checkIpNumProvider.notifier).add();
        });
      }
    });
    if (system.isMacOS) {
      // macOS TUN DNS 已改由 mihomo v1.19.34+ sing-tun `dns-mode: native`
      // 通过 SCDynamicStore 托管（进程退出自动清理），切换开关时仅需重载配置。
      ref.listenManual(
        networkSettingProvider.select((state) => state.autoSetSystemDns),
        (prev, next) {
          if (prev == null || prev == next) return;
          if (ref.read(isStartProvider) && ref.read(realTunEnableProvider)) {
            ref
                .read(setupActionProvider.notifier)
                .applyProfileDebounce(silence: true, force: true);
          }
        },
      );
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Future<void> didChangeAppLifecycleState(AppLifecycleState state) async {
    commonPrint.log('$state');
    if (state == AppLifecycleState.resumed) {
      permissions.check();
      if (!system.isDesktop || (window?.isCurrentlyVisible ?? true)) {
        render?.resume();
      }
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final ref = globalState.container;
        ref.read(setupActionProvider.notifier).tryCheckIp();
        if (system.isAndroid) {
          ref.read(coreActionProvider.notifier).tryStartCore();
        } else if (!Platform.environment.containsKey('FLUTTER_TEST')) {
          NetworkConnectivityGuard.instance.markAppResumed();
          Future<void>.delayed(const Duration(milliseconds: 600), () {
            unawaited(
              ref
                  .read(coreActionProvider.notifier)
                  .ensureRuntimeHealthy(reason: 'lifecycle-resumed'),
            );
          });
          Future<void>.delayed(const Duration(milliseconds: 6500), () {
            unawaited(
              ref
                  .read(coreActionProvider.notifier)
                  .ensureRuntimeHealthy(reason: 'lifecycle-resumed-settle'),
            );
          });
          ref.read(appUpdateProvider.notifier).checkIfStaleOnResume();
        }
      });
    }
  }

  @override
  void didChangePlatformBrightness() {
    globalState.container.read(themeActionProvider.notifier).updateBrightness();
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerHover: (_) {
        if (!system.isDesktop || (window?.isCurrentlyVisible ?? true)) {
          render?.resume();
        }
      },
      child: widget.child,
    );
  }
}

class AppEnvManager extends StatelessWidget {
  final Widget child;

  const AppEnvManager({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    if (kDebugMode) {
      if (globalState.isPre) {
        return Banner(
          message: 'DEBUG',
          location: BannerLocation.topEnd,
          child: child,
        );
      }
    }
    if (globalState.isPre) {
      return Banner(
        message: 'PRE',
        location: BannerLocation.topEnd,
        child: child,
      );
    }
    return child;
  }
}

class AppSidebarContainer extends ConsumerWidget {
  final Widget child;

  const AppSidebarContainer({super.key, required this.child});

  // Widget _buildLoading() {
  //   return Consumer(
  //     builder: (_, ref, _) {
  //       final loading = ref.watch(loadingProvider);
  //       final isMobileView = ref.watch(isMobileViewProvider);
  //       return loading && !isMobileView
  //           ? RotatedBox(
  //               quarterTurns: 1,
  //               child: const LinearProgressIndicator(),
  //             )
  //           : Container();
  //     },
  //   );
  // }

  Widget _buildBackground({
    required BuildContext context,
    required Widget child,
  }) {
    return Material(color: context.colorScheme.surfaceContainer, child: child);
    // if (!system.isMacOS) {
    //   return Material(
    //     color: context.colorScheme.surfaceContainer,
    //     child: child,
    //   );
    // }
    // return child;
    // return TransparentMacOSSidebar(
    //   child: Material(color: Colors.transparent, child: child),
    // );
  }

  void _updateSideBarWidth(WidgetRef ref, double contentWidth) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(sideWidthProvider.notifier).value =
          ref.read(viewSizeProvider.select((state) => state.width)) -
          contentWidth;
    });
  }

  void _handleToPage(PageLabel pageLabel) {
    globalState.container
        .read(currentPageLabelProvider.notifier)
        .toPage(pageLabel);
  }

  String _pageLabelText(PageLabel label) {
    return switch (label) {
      PageLabel.aiShield => 'AI 护航',
      PageLabel.profiles => '订阅',
      PageLabel.recommendations => '推荐',
      _ => Intl.message(label.name),
    };
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final navigationState = ref.watch(navigationStateProvider);
    final navigationItems = navigationState.navigationItems;
    final isMobileView = navigationState.viewMode == ViewMode.mobile;
    if (isMobileView) {
      return child;
    }
    final currentPageLabel = ref.watch(currentPageLabelProvider);
    final proExpanded = ref.watch(proNavigationExpandedProvider);
    final effectiveExpanded =
        proExpanded || !novicePrimaryPageLabels.contains(currentPageLabel);
    final visibleItems = effectiveExpanded
        ? navigationItems
        : navigationItems
              .where((item) => novicePrimaryPageLabels.contains(item.label))
              .toList();
    final matchedIndex = visibleItems.indexWhere(
      (item) => item.label == currentPageLabel,
    );
    final selectedIndex = matchedIndex >= 0 ? matchedIndex : 0;
    final showLabel = ref.watch(appSettingProvider).showLabel;
    return Row(
      children: [
        _buildBackground(
          context: context,
          child: SafeArea(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                if (system.isMacOS) const SizedBox(height: 22),
                const SizedBox(height: 10),
                const ClipRect(child: AppIcon()),
                const SizedBox(height: 12),
                Expanded(
                  child: ScrollConfiguration(
                    behavior: HiddenBarScrollBehavior(),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: NavigationRail(
                            scrollable: true,
                            minExtendedWidth: 200,
                            backgroundColor: Colors.transparent,
                            selectedLabelTextStyle: context
                                .textTheme
                                .labelLarge!
                                .copyWith(color: context.colorScheme.onSurface),
                            unselectedLabelTextStyle: context
                                .textTheme
                                .labelLarge!
                                .copyWith(color: context.colorScheme.onSurface),
                            destinations: visibleItems
                                .map(
                                  (e) => NavigationRailDestination(
                                    icon: Tooltip(
                                      message: _pageLabelText(e.label),
                                      waitDuration: const Duration(
                                        milliseconds: 300,
                                      ),
                                      child: e.icon,
                                    ),
                                    label: Text(_pageLabelText(e.label)),
                                  ),
                                )
                                .toList(),
                            onDestinationSelected: (index) {
                              _handleToPage(visibleItems[index].label);
                            },
                            extended: false,
                            selectedIndex: selectedIndex,
                            labelType: showLabel
                                ? NavigationRailLabelType.all
                                : NavigationRailLabelType.none,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Tooltip(
                  message: effectiveExpanded
                      ? '收起专业菜单（回到极简 4 项导航）'
                      : '展开专业视图（仪表盘 / 代理组 / 连接 / 日志）',
                  waitDuration: const Duration(milliseconds: 250),
                  child: InkWell(
                    key: const ValueKey('sidebar-pro-view-toggle'),
                    borderRadius: BorderRadius.circular(12),
                    onTap: () {
                      if (effectiveExpanded) {
                        ref
                            .read(proNavigationExpandedProvider.notifier)
                            .setExpanded(false);
                        if (!novicePrimaryPageLabels.contains(
                          currentPageLabel,
                        )) {
                          _handleToPage(PageLabel.home);
                        }
                      } else {
                        ref
                            .read(proNavigationExpandedProvider.notifier)
                            .setExpanded(true);
                      }
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            effectiveExpanded
                                ? Icons.layers_clear_rounded
                                : Icons.layers_outlined,
                            size: 20,
                            color: effectiveExpanded
                                ? context.colorScheme.primary
                                : context.colorScheme.onSurfaceVariant,
                          ),
                          if (showLabel) ...[
                            const SizedBox(height: 2),
                            Text(
                              effectiveExpanded ? '极简' : '专业',
                              style: context.textTheme.labelSmall?.copyWith(
                                color: effectiveExpanded
                                    ? context.colorScheme.primary
                                    : context.colorScheme.onSurfaceVariant,
                                fontWeight: effectiveExpanded
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                IconButton(
                  onPressed: () {
                    ref
                        .read(appSettingProvider.notifier)
                        .update(
                          (state) =>
                              state.copyWith(showLabel: !state.showLabel),
                        );
                  },
                  icon: Icon(
                    Icons.menu,
                    color: context.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 14),
              ],
            ),
          ),
        ),
        Expanded(
          flex: 1,
          child: ClipRect(
            child: LayoutBuilder(
              builder: (_, constraints) {
                _updateSideBarWidth(ref, constraints.maxWidth);
                return child;
              },
            ),
          ),
        ),
      ],
    );
  }
}

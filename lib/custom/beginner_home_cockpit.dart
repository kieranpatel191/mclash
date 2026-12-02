part of 'beginner_home.dart';

/// 新手清爽导航默认展示的 4 个核心一级入口：
/// 1. 首页（主控连网 + 双场景专线）
/// 2. AI 护航（6 大深度防封与体检面板）
/// 3. 配置/订阅（导入与更新订阅线路）
/// 4. 工具（基础设置与系统工具）
///
/// 其余极客页签（仪表盘 / 代理组 / 请求 / 连接 / 日志 / 推荐）默认折叠收纳，
/// 点首页「自定义 ›」或左侧底栏「专业视图」即可一键完整展开，零功能阉割。
const Set<PageLabel> novicePrimaryPageLabels = <PageLabel>{
  PageLabel.home,
  PageLabel.aiShield,
  PageLabel.profiles,
  PageLabel.tools,
};

class ProNavigationExpandedNotifier extends Notifier<bool> {
  @override
  bool build() => false;

  void toggle() => state = !state;

  void setExpanded(bool expanded) {
    if (state != expanded) {
      state = expanded;
    }
  }
}

final proNavigationExpandedProvider =
    NotifierProvider<ProNavigationExpandedNotifier, bool>(
      ProNavigationExpandedNotifier.new,
    );

/// 第一性原理重构版 Mclash 极简首屏：
/// - 第 1 层：主控水体舱（水线动态舞台 + 一键连/断主按钮 + 选线路/测速 + 日常/深度/自定义三档切换 + 国内外智能分流护网银条）
/// - 第 2 层：按需双专线增强（AI 护航专线 + 流媒体解锁，对等双卡、零报错自动联动）
/// - 第 3 层：静默运行仪表底栏（实时网速 + 海外连通状态 + 套餐余量，同高对齐一屏看完）
class _MinimalBeginnerHomeBody extends ConsumerWidget {
  const _MinimalBeginnerHomeBody();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final spacing = 11.mAp;
    return Material(
      type: MaterialType.transparency,
      child: SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
              16,
              system.isMacOS ? 22 : 14,
              16,
              20,
            ),
            child: _MclashHomeSurface(
              isEdit: false,
              spacing: spacing,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const _MclashMinimalTopBar(),
                  SizedBox(height: spacing),
                  CoreStartupErrorBanner(
                    margin: EdgeInsets.only(bottom: spacing),
                  ),
                  _OnboardingCard(bottomSpacing: spacing),
                  const _MclashMasterConnectionHero(),
                  SizedBox(height: spacing),
                  const _DualSceneBoosterRow(),
                  SizedBox(height: spacing),
                  const _MclashTelemetryStrip(),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 顶栏：左侧品牌标识，右侧当前订阅快切入口（砍掉旧版误导新手的常驻「关闭代理」与「拖拽编辑布局」噪音）。
class _MclashMinimalTopBar extends ConsumerWidget {
  const _MclashMinimalTopBar();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = _MclashTheme.of(context);
    final currentProfile = ref.watch(currentProfileProvider);
    final coreStatus = ref.watch(coreStatusProvider);
    final startupFailure = ref.watch(coreStartupFailureProvider);
    final rawLabel = currentProfile?.label;
    final trimmedLabel = rawLabel?.trim();
    final profileLabel = (trimmedLabel != null && trimmedLabel.isNotEmpty)
        ? trimmedLabel
        : (currentProfile != null ? '已配置订阅' : '未添加订阅');

    final isCompactTopBar = MediaQuery.sizeOf(context).width < 520;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: Row(
        children: [
          _MclashGlyph(
            type: _MclashGlyphType.mark,
            size: 20,
            color: theme.glow,
            active: true,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Row(
              children: [
                Text(
                  'Mclash',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.textTheme.titleMedium?.copyWith(
                    color: theme.ink,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.2,
                  ),
                ),
                if (!isCompactTopBar) ...[
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      '深渊静谧 · 极简连接台',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.textTheme.labelSmall?.copyWith(
                        color: theme.muted,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 6),
          Tooltip(
            message: '服务运行状态与问题日志',
            child: InkWell(
              key: const ValueKey('home-top-diagnostics-pill'),
              borderRadius: BorderRadius.circular(999),
              onTap: () {
                showServiceDiagnosticsSheet(context);
              },
              child: Container(
                padding: EdgeInsets.symmetric(
                  horizontal: isCompactTopBar ? 8 : 10,
                  vertical: 5,
                ),
                decoration: ShapeDecoration(
                  color: theme.panel,
                  shape: StadiumBorder(
                    side: BorderSide(
                      color: startupFailure != null
                          ? const Color(0xFFE07A68).withValues(alpha: 0.65)
                          : theme.line,
                    ),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 6,
                      height: 6,
                      decoration: BoxDecoration(
                        color: startupFailure != null
                            ? const Color(0xFFF28B78)
                            : (coreStatus == CoreStatus.connected
                                  ? const Color(0xFF39C992)
                                  : theme.muted),
                        shape: BoxShape.circle,
                      ),
                    ),
                    if (isCompactTopBar) ...[
                      const SizedBox(width: 4),
                      Icon(
                        Icons.receipt_long_outlined,
                        size: 13,
                        color: theme.soft,
                      ),
                    ] else ...[
                      const SizedBox(width: 5),
                      Text(
                        '服务日志',
                        style: context.textTheme.labelSmall?.copyWith(
                          color: theme.soft,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(width: 6),
          InkWell(
            key: const ValueKey('home-top-profile-pill'),
            borderRadius: BorderRadius.circular(999),
            onTap: () {
              ref
                  .read(currentPageLabelProvider.notifier)
                  .toPage(PageLabel.profiles);
            },
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: ShapeDecoration(
                color: theme.panel,
                shape: StadiumBorder(side: BorderSide(color: theme.line)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.folder_outlined,
                    size: 13,
                    color: currentProfile != null ? theme.aqua : theme.sand,
                  ),
                  const SizedBox(width: 5),
                  ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: isCompactTopBar ? 116 : 160,
                    ),
                    child: Text(
                      '订阅 · $profileLabel',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.textTheme.labelSmall?.copyWith(
                        color: theme.soft,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(width: 3),
                  Icon(
                    Icons.chevron_right_rounded,
                    size: 14,
                    color: theme.muted,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 第 1 层：主控水体舱（合一的主开关 + 节点选择 + 日常/深度/自定义三档分段器 + 国内外智能分流护网银底座）。
/// 严格守住单 AnimationController 性能红线，完整保留 Morewater 水线与海底品牌浮标动效。
class _MclashMasterConnectionHero extends ConsumerStatefulWidget {
  const _MclashMasterConnectionHero();

  @override
  ConsumerState<_MclashMasterConnectionHero> createState() =>
      _MclashMasterConnectionHeroState();
}

class _MclashMasterConnectionHeroState
    extends ConsumerState<_MclashMasterConnectionHero>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  static const _idlePeriod = Duration(seconds: 14);
  static const _activePeriod = Duration(seconds: 7);
  bool _isActiveTicker = false;

  // 未连接态下用户预选的档位（默认「日常代理」，切档不弹窗，点主按钮才正式启动）。
  BeginnerHomeMode _idleSelectedMode = BeginnerHomeMode.daily;

  final Map<LaneScene, double> _lanePresence = {
    LaneScene.ai: 0,
    LaneScene.streaming: 0,
  };
  final Map<LaneScene, bool> _laneTarget = {
    LaneScene.ai: false,
    LaneScene.streaming: false,
  };
  double _waterlinePresence = 0;
  bool _waterlineTarget = false;
  final Map<LaneScene, List<_HeroFloater>> _floaterCache = {};

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: _idlePeriod)
      ..addListener(_tickPresence)
      ..repeat();
  }

  void _tickPresence() {
    var changed = false;
    for (final scene in _lanePresence.keys) {
      final target = (_laneTarget[scene] ?? false) ? 1.0 : 0.0;
      final cur = _lanePresence[scene]!;
      final diff = target - cur;
      if (diff.abs() < 0.004) {
        if (cur != target) {
          _lanePresence[scene] = target;
          changed = true;
        }
        continue;
      }
      _lanePresence[scene] = cur + diff * 0.06;
      changed = true;
    }
    final target = _waterlineTarget ? 1.0 : 0.0;
    final diff = target - _waterlinePresence;
    if (diff.abs() < 0.004) {
      if (_waterlinePresence != target) {
        _waterlinePresence = target;
        changed = true;
      }
    } else {
      _waterlinePresence += diff * 0.06;
      changed = true;
    }
    if (changed && mounted) {
      setState(() {});
    }
  }

  void _syncLaneTargets({required bool ai, required bool streaming}) {
    if (_laneTarget[LaneScene.ai] != ai) _laneTarget[LaneScene.ai] = ai;
    if (_laneTarget[LaneScene.streaming] != streaming) {
      _laneTarget[LaneScene.streaming] = streaming;
    }
  }

  List<_HeroFloater> _floatersOf(LaneScene scene, _MclashTheme theme) {
    return _floaterCache.putIfAbsent(
      scene,
      () => _buildHeroFloaters(scene, theme),
    );
  }

  void _syncTicker(bool lively) {
    if (_isActiveTicker == lively) return;
    _isActiveTicker = lively;
    _controller.duration = lively ? _activePeriod : _idlePeriod;
    if (_controller.isAnimating) {
      _controller
        ..stop()
        ..repeat();
    }
  }

  @override
  void dispose() {
    _controller.removeListener(_tickPresence);
    _controller.dispose();
    super.dispose();
  }

  Future<void> _handleSelectMode(
    BuildContext context,
    BeginnerHomeMode mode, {
    required bool isStart,
    required BeginnerHomeMode? activeMode,
  }) async {
    if (isStart) {
      if (activeMode == mode) return;
      ref.read(smartProxyProbeControllerProvider).release();
      await ref.read(beginnerHomeControllerProvider).applyMode(context, mode);
    } else {
      setState(() => _idleSelectedMode = mode);
    }
  }

  void _handleOpenCustomMode() {
    ref.read(proNavigationExpandedProvider.notifier).setExpanded(true);
    globalState.container
        .read(currentPageLabelProvider.notifier)
        .toPage(PageLabel.dashboard);
  }

  Future<void> _handlePickNode(
    BuildContext context,
    BeginnerHomeMode effectiveMode, {
    required bool isStart,
    required BeginnerHomeMode? activeMode,
  }) async {
    final chosen = await showBeginnerTargetPicker(context, effectiveMode);
    if (chosen == null || !context.mounted) return;
    final controller = ref.read(beginnerHomeControllerProvider);
    controller.saveTarget(effectiveMode, chosen);
    if (isStart && activeMode == effectiveMode) {
      await controller.applyMode(context, effectiveMode);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = _MclashTheme.of(context);
    final isStart = ref.watch(isStartProvider);
    final activeMode = ref.watch(beginnerActiveModeProvider);
    final effectiveMode = activeMode ?? _idleSelectedMode;

    // 同步用户最近运行过的真实档位，断开后保持在同一档位记忆。
    if (activeMode != null && _idleSelectedMode != activeMode) {
      _idleSelectedMode = activeMode;
    }

    final profileId = ref.watch(currentProfileIdProvider)?.toString();
    final lanes = ref.watch(
      beginnerHomeProvider.select(
        (s) => profileId == null
            ? const <ProxyLane>[]
            : (s.profiles[profileId]?.lanes ?? const <ProxyLane>[]),
      ),
    );
    bool laneOn(LaneScene scene) {
      for (final l in lanes) {
        if (l.scene == scene) return l.enable;
      }
      return false;
    }

    final aiOn = laneOn(LaneScene.ai);
    final streamingOn = laneOn(LaneScene.streaming);
    final directOn = laneOn(LaneScene.direct);
    _syncLaneTargets(ai: aiOn, streaming: streamingOn);

    final target = ref.watch(beginnerTargetProvider(effectiveMode));
    final group = target == null
        ? null
        : ref.watch(
            groupsProvider.select((groups) => groups.getGroup(target.groupName)),
          );
    final nodeDelay = target == null
        ? null
        : ref.watch(
            delayProvider(proxyName: target.proxyName, testUrl: group?.testUrl),
          );
    final recommendation = ref.watch(
      beginnerSmartRecommendationProvider(effectiveMode),
    );

    final networkDetection = ref.watch(networkDetectionProvider);
    final activeDelayText = ref.watch(beginnerActiveDelayTextProvider);
    final hasIssue =
        isStart &&
        (activeDelayText == 'Timeout' ||
            (networkDetection.ipInfo == null && !networkDetection.isLoading));
    final statusColor = hasIssue
        ? context.colorScheme.error
        : isStart
        ? theme.glow
        : theme.muted;

    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final aiPresence = _lanePresence[LaneScene.ai] ?? 0;
    final streamingPresence = _lanePresence[LaneScene.streaming] ?? 0;
    final hasFloaters = aiPresence > 0.001 || streamingPresence > 0.001;
    final isDeep = effectiveMode == BeginnerHomeMode.deep;
    if (_waterlineTarget != isStart) _waterlineTarget = isStart;
    final waterlineSettling =
        (_waterlinePresence - (isStart ? 1.0 : 0.0)).abs() > 0.004;
    _syncTicker(
      (isStart || hasFloaters || isDeep || waterlineSettling) &&
          !disableAnimations,
    );
    final listenable = disableAnimations
        ? kAlwaysDismissedAnimation
        : _controller;
    final floaters = <_HeroFloater>[
      if (aiPresence > 0.001) ..._floatersOf(LaneScene.ai, theme),
      if (streamingPresence > 0.001) ..._floatersOf(LaneScene.streaming, theme),
    ];
    final presenceOf = <LaneScene, double>{
      LaneScene.ai: aiPresence,
      LaneScene.streaming: streamingPresence,
    };

    final currentRoutingMode = ref.watch(
      patchClashConfigProvider.select((s) => s.mode),
    );
    final exitIsCn =
        networkDetection.ipInfo?.countryCode.toUpperCase() == 'CN';
    final isCustomActive = isStart && activeMode == null;
    final headline = isStart
        ? (hasIssue
              ? '当前节点响应异常，建议点下方换一条线路'
              : (currentRoutingMode == Mode.direct || exitIsCn
                    ? '当前处于本地直连出口（未经过海外代理）'
                    : '海外网络已连通 · 水流平稳运行中'))
        : '准备就绪 · 点击主开关即可连网';
    final subheadline = isStart
        ? (currentRoutingMode == Mode.global
              ? '当前处于「全局代理 (GLOBAL)」模式：所有国内软件与网银也将经过海外节点'
              : (currentRoutingMode == Mode.direct
                    ? '当前处于「全直连 (DIRECT)」模式：外网流量未走代理，切回日常/深度代理即可恢复分流'
                    : (isCustomActive
                          ? '当前由专业自定义规则驱动 · 国内软件保持直连分流'
                          : '正在使用「${effectiveMode.label}」 · 微信与国内网银自动走本地网络')))
        : (effectiveMode == BeginnerHomeMode.daily
              ? '当前预选「日常代理」（推荐）：接管浏览器与常用软件，免管理员授权'
              : '当前预选「深度代理」：虚拟网卡接管全机流量（适合终端命令行与顽固应用）');

    return ValueListenableBuilder<BeginnerHomeOperation?>(
      valueListenable: beginnerHomeOperationNotifier,
      builder: (context, operation, _) {
        final isBusy = operation != null;
        return _MclashHeroShell(
          theme: theme,
          isActive: isStart,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 1) 顶栏：左侧人话状态标题 + 右侧「日常代理 | 深度代理 | 自定义 ›」三档分段切换
              LayoutBuilder(
                builder: (context, constraints) {
                  final compact = constraints.maxWidth < 680;
                  final switcher = _HeroModeSegmentBar(
                    theme: theme,
                    selectedMode: effectiveMode,
                    isCustomActive: isCustomActive,
                    isBusy: isBusy,
                    onSelectMode: (m) => _handleSelectMode(
                      context,
                      m,
                      isStart: isStart,
                      activeMode: activeMode,
                    ),
                    onOpenCustom: _handleOpenCustomMode,
                  );
                  final titleBlock = Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          _MclashStatusDot(
                            isActive: isStart,
                            activeColor: statusColor,
                          ),
                          const SizedBox(width: 9),
                          Expanded(
                            child: Text(
                              headline,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: context.textTheme.titleLarge?.copyWith(
                                color: theme.ink,
                                fontWeight: FontWeight.w700,
                                letterSpacing: -0.2,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        subheadline,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.textTheme.bodySmall?.copyWith(
                          color: theme.muted,
                        ),
                      ),
                    ],
                  );
                  if (compact) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        titleBlock,
                        const SizedBox(height: 10),
                        switcher,
                      ],
                    );
                  }
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: titleBlock),
                      const SizedBox(width: 12),
                      switcher,
                    ],
                  );
                },
              ),
              const SizedBox(height: 12),
              // 2) 中央水体舞台 + 主控操作坞（左：当前线路与测速/智能护航；右：一键连/断主按钮）
              ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: Stack(
                  alignment: Alignment.bottomCenter,
                  children: [
                    RepaintBoundary(
                      child: SizedBox(
                        height: 138,
                        width: double.infinity,
                        child: AnimatedBuilder(
                          animation: listenable,
                          builder: (_, _) {
                            return CustomPaint(
                              painter: _WaterlinePainter(
                                progress: listenable.value,
                                isActive: isStart,
                                accent: statusColor,
                                theme: theme,
                                mode: activeMode ?? effectiveMode,
                                floaters: floaters,
                                presence: presenceOf,
                                waterline: disableAnimations
                                    ? (isStart ? 1.0 : 0.0)
                                    : _waterlinePresence,
                              ),
                              child: const SizedBox.expand(),
                            );
                          },
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 12, 12, 10),
                      child: _HeroPrimaryControlDock(
                        theme: theme,
                        isStart: isStart,
                        isBusy: isBusy,
                        operation: operation,
                        effectiveMode: effectiveMode,
                        target: target,
                        nodeDelay: nodeDelay,
                        recommendation: recommendation,
                        onPickNode: () => _handlePickNode(
                          context,
                          effectiveMode,
                          isStart: isStart,
                          activeMode: activeMode,
                        ),
                        onTestNode: target == null || isBusy
                            ? null
                            : () {
                                ref
                                    .read(beginnerHomeControllerProvider)
                                    .testTarget(effectiveMode);
                              },
                        onShowSmartGuard: isBusy
                            ? null
                            : () => showSmartProxyDetails(context, effectiveMode),
                        onToggleConnect: isBusy
                            ? null
                            : () {
                                final ctrl = ref.read(
                                  beginnerHomeControllerProvider,
                                );
                                if (isStart) {
                                  unawaited(ctrl.closeProxy());
                                } else {
                                  ref
                                      .read(smartProxyProbeControllerProvider)
                                      .release();
                                  unawaited(
                                    ctrl.applyMode(context, effectiveMode),
                                  );
                                }
                              },
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              // 3) 底栏：「国内外智能分流 · 护网银」状态说明与一键强化开关（彻底消除“关代理不就直连了吗”的困惑）
              _DomesticSplitTunnelBar(
                theme: theme,
                directLaneEnabled: directOn,
              ),
            ],
          ),
        );
      },
    );
  }
}

/// 顶栏右侧三档模式切换器：日常代理 | 深度代理 | 自定义 ›
class _HeroModeSegmentBar extends StatelessWidget {
  final _MclashTheme theme;
  final BeginnerHomeMode selectedMode;
  final bool isCustomActive;
  final bool isBusy;
  final ValueChanged<BeginnerHomeMode> onSelectMode;
  final VoidCallback onOpenCustom;

  const _HeroModeSegmentBar({
    required this.theme,
    required this.selectedMode,
    required this.isCustomActive,
    required this.isBusy,
    required this.onSelectMode,
    required this.onOpenCustom,
  });

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Container(
        padding: const EdgeInsets.all(3),
        decoration: ShapeDecoration(
          color: theme.panelDeep,
          shape: StadiumBorder(side: BorderSide(color: theme.line)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _segmentButton(
              context: context,
              key: const ValueKey('home-mode-segment-daily'),
              label: '日常代理',
              glyph: _MclashGlyphType.daily,
              selected:
                  !isCustomActive && selectedMode == BeginnerHomeMode.daily,
              onTap: isBusy ? null : () => onSelectMode(BeginnerHomeMode.daily),
            ),
            const SizedBox(width: 3),
            _segmentButton(
              context: context,
              key: const ValueKey('home-mode-segment-deep'),
              label: '深度代理',
              glyph: _MclashGlyphType.deep,
              selected:
                  !isCustomActive && selectedMode == BeginnerHomeMode.deep,
              onTap: isBusy ? null : () => onSelectMode(BeginnerHomeMode.deep),
            ),
            const SizedBox(width: 3),
            _segmentButton(
              context: context,
              key: const ValueKey('home-mode-segment-custom'),
              label: '自定义 ›',
              glyph: _MclashGlyphType.custom,
              selected: isCustomActive,
              onTap: isBusy ? null : onOpenCustom,
            ),
          ],
        ),
      ),
    );
  }

  Widget _segmentButton({
    required BuildContext context,
    required Key key,
    required String label,
    required _MclashGlyphType glyph,
    required bool selected,
    required VoidCallback? onTap,
  }) {
    final fg = selected ? theme.glow : theme.soft;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        key: key,
        borderRadius: BorderRadius.circular(999),
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
          decoration: ShapeDecoration(
            color: selected ? theme.glow.opacity15 : Colors.transparent,
            shape: StadiumBorder(
              side: BorderSide(
                color: selected ? theme.glow.opacity60 : Colors.transparent,
              ),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _MclashGlyph(
                type: glyph,
                size: 13,
                color: fg,
                active: selected,
              ),
              const SizedBox(width: 5),
              Text(
                label,
                style: context.textTheme.labelMedium?.copyWith(
                  color: fg,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 水体舞台底部主控坞：左侧「当前节点 + 换线路/测速/护航策略」，右侧「一键开启/断开」大按钮。
class _HeroPrimaryControlDock extends StatelessWidget {
  final _MclashTheme theme;
  final bool isStart;
  final bool isBusy;
  final BeginnerHomeOperation? operation;
  final BeginnerHomeMode effectiveMode;
  final BeginnerProxyTarget? target;
  final int? nodeDelay;
  final AsyncValue<SmartProxyRecommendation?> recommendation;
  final VoidCallback onPickNode;
  final VoidCallback? onTestNode;
  final VoidCallback? onShowSmartGuard;
  final VoidCallback? onToggleConnect;

  const _HeroPrimaryControlDock({
    required this.theme,
    required this.isStart,
    required this.isBusy,
    required this.operation,
    required this.effectiveMode,
    required this.target,
    required this.nodeDelay,
    required this.recommendation,
    required this.onPickNode,
    required this.onTestNode,
    required this.onShowSmartGuard,
    required this.onToggleConnect,
  });

  @override
  Widget build(BuildContext context) {
    final cleanNodeName = target == null
        ? '未选线路（点击挑选出口国家或节点）'
        : stripLeadingFlagEmoji(target!.proxyName);
    final countryBadge = target == null
        ? '待选'
        : (target!.countryCode ??
                  inferSmartProxyCountryCode(target!.proxyName) ??
                  'AUTO')
              .toUpperCase();
    final delayStr = _delayText(nodeDelay);
    final smartStr = _smartProxyText(
      recommendation: recommendation,
      target: target,
    );

    final mainButtonLabel = isBusy
        ? operation!.label
        : (isStart ? '已连接 · 点击断开' : '一键开启${effectiveMode.label}');

    final primaryButton = SizedBox(
      height: 44,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
        decoration: ShapeDecoration(
          color: isStart ? theme.glow.opacity15 : theme.glow,
          shape: StadiumBorder(
            side: BorderSide(
              color: isStart ? theme.glow.opacity80 : theme.glow,
              width: 1.2,
            ),
          ),
          shadows: [
            if (!isStart)
              BoxShadow(
                color: theme.glow.withValues(alpha: 0.28),
                blurRadius: 18,
                spreadRadius: -4,
              ),
          ],
        ),
        child: FilledButton.icon(
          key: const ValueKey('home-master-connect-button'),
          style: FilledButton.styleFrom(
            backgroundColor: Colors.transparent,
            foregroundColor: isStart ? theme.glow : const Color(0xFF04131A),
            disabledBackgroundColor: Colors.transparent,
            disabledForegroundColor: theme.muted,
            shadowColor: Colors.transparent,
            padding: const EdgeInsets.symmetric(horizontal: 20),
          ),
          onPressed: onToggleConnect,
          icon: isBusy
              ? SizedBox.square(
                  dimension: 15,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: isStart ? theme.glow : const Color(0xFF04131A),
                  ),
                )
              : Icon(
                  isStart
                      ? Icons.power_settings_new_rounded
                      : Icons.bolt_rounded,
                  size: 18,
                ),
          label: Text(
            mainButtonLabel,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontWeight: FontWeight.w700,
              fontSize: 13.5,
              letterSpacing: 0.2,
            ),
          ),
        ),
      ),
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final compactChips = constraints.maxWidth < 540;
        final routeBlock = Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: theme.panelDeep.withValues(alpha: 0.88),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: theme.line),
          ),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                decoration: BoxDecoration(
                  color: target != null ? theme.glow.opacity15 : theme.panel,
                  borderRadius: BorderRadius.circular(7),
                  border: Border.all(
                    color: target != null ? theme.glow.opacity38 : theme.line,
                  ),
                ),
                child: Text(
                  countryBadge,
                  style: context.textTheme.labelSmall?.toJetBrainsMono.copyWith(
                    color: target != null ? theme.glow : theme.muted,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: InkWell(
                  key: const ValueKey('home-hero-node-selector'),
                  borderRadius: BorderRadius.circular(8),
                  onTap: isBusy ? null : onPickNode,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              cleanNodeName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: context.textTheme.bodyMedium?.copyWith(
                                color: theme.ink,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          if (!compactChips) ...[
                            const SizedBox(width: 6),
                            Text(
                              delayStr,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: context.textTheme.labelSmall?.copyWith(
                                color: _delayColor(context, nodeDelay),
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        compactChips ? '$delayStr · $smartStr' : smartStr,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.textTheme.labelSmall?.copyWith(
                          color: theme.muted,
                          fontSize: 10.5,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 6),
              _miniActionChip(
                context: context,
                label: '换线路',
                icon: Icons.swap_horiz_rounded,
                iconOnly: compactChips,
                onTap: isBusy ? null : onPickNode,
              ),
              const SizedBox(width: 4),
              _miniActionChip(
                context: context,
                label: '测速',
                icon: Icons.network_ping_rounded,
                iconOnly: compactChips,
                onTap: onTestNode,
              ),
              const SizedBox(width: 4),
              _miniActionChip(
                context: context,
                label: '智能诊断',
                icon: Icons.shield_outlined,
                iconOnly: compactChips,
                onTap: onShowSmartGuard,
              ),
            ],
          ),
        );

        if (constraints.maxWidth < 640) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              routeBlock,
              const SizedBox(height: 8),
              primaryButton,
            ],
          );
        }
        return Row(
          children: [
            Expanded(child: routeBlock),
            const SizedBox(width: 10),
            primaryButton,
          ],
        );
      },
    );
  }

  Widget _miniActionChip({
    required BuildContext context,
    required String label,
    required IconData icon,
    required VoidCallback? onTap,
    bool iconOnly = false,
  }) {
    return Tooltip(
      message: label,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: onTap,
          child: Container(
            padding: EdgeInsets.symmetric(
              horizontal: iconOnly ? 6 : 7,
              vertical: 5,
            ),
            decoration: BoxDecoration(
              color: theme.panel,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: theme.line),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  icon,
                  size: 13,
                  color: onTap != null ? theme.soft : theme.muted,
                ),
                if (!iconOnly) ...[
                  const SizedBox(width: 3),
                  Text(
                    label,
                    style: context.textTheme.labelSmall?.copyWith(
                      color: onTap != null ? theme.soft : theme.muted,
                      fontSize: 10.5,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 主控舱底栏：「国内外智能分流（护网银）」安心状态条。
/// 正面解答小白高频困惑：“为什么不直接关代理？因为开着代理刷外网时，也需要微信/网银自动走本地宽带不绕路！”
class _DomesticSplitTunnelBar extends ConsumerStatefulWidget {
  final _MclashTheme theme;
  final bool directLaneEnabled;

  const _DomesticSplitTunnelBar({
    required this.theme,
    required this.directLaneEnabled,
  });

  @override
  ConsumerState<_DomesticSplitTunnelBar> createState() =>
      _DomesticSplitTunnelBarState();
}

class _DomesticSplitTunnelBarState
    extends ConsumerState<_DomesticSplitTunnelBar> {
  bool _busy = false;

  Future<void> _toggleDirectLane() async {
    if (_busy) return;
    final controller = ref.read(beginnerHomeControllerProvider);
    if (widget.directLaneEnabled) {
      final ok = await globalState.showMessage(
        title: '确定关闭强效护网银分流？',
        message: const TextSpan(
          text:
              '关闭后将仅依赖订阅自带的基础规则；若订阅规则不完整，开代理期间部分国内网站或网银可能绕行海外变慢。',
        ),
        confirmText: '仍然关闭',
        cancelText: '保持开启',
      );
      if (ok != true || !mounted) return;
    }
    setState(() => _busy = true);
    try {
      if (widget.directLaneEnabled) {
        await controller.disableLane(LaneScene.direct);
      } else {
        await controller.enableLane(LaneScene.direct);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _showExplainDialog(BuildContext context) {
    final theme = widget.theme;
    showDialog<void>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        backgroundColor: theme.backgroundAlt,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: theme.line),
        ),
        title: Row(
          children: [
            _MclashGlyph(
              type: _MclashGlyphType.laneDirect,
              size: 20,
              color: theme.aqua,
              active: true,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                '为什么有「国内外智能分流」？关代理不就直连了吗？',
                style: TextStyle(
                  color: theme.ink,
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '如果靠「关掉代理」来回国内，你每次发微信文件、打开网银或刷国内视频时都得手动关一次，查外网资料时再手动开一次，非常折腾。',
                style: TextStyle(color: theme.soft, fontSize: 13, height: 1.5),
              ),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(11),
                decoration: BoxDecoration(
                  color: theme.panelDeep,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: theme.line),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '智能分流的作用 =「全天开着代理也不用操心」：',
                      style: TextStyle(
                        color: theme.aqua,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '• 海外网站 / 工具 → 自动走你选的海外高速节点\n'
                      '• 微信 / 淘宝 / 支付宝 / 国内网银 → 自动走你家本地宽带直连，既满速又不触发银行异地登录风控\n'
                      '• 点亮右侧「强效护网银」会额外置顶 6 万+ 权威国内域名白名单，防止个别机场订阅规则写错导致国内流量绕远路。',
                      style: TextStyle(
                        color: theme.soft,
                        fontSize: 12,
                        height: 1.55,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(),
            child: Text('明白了', style: TextStyle(color: theme.glow)),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = widget.theme;
    final enabled = widget.directLaneEnabled;
    final routingMode = ref.watch(
      patchClashConfigProvider.select((s) => s.mode),
    );
    final rulesInactive = routingMode != Mode.rule;
    final bannerText = rulesInactive
        ? (routingMode == Mode.global
              ? '注意：当前处于全局 (GLOBAL) 模式，国内分流与护网银规则暂不生效'
              : '当前处于全直连 (DIRECT) 模式，全机流量直走本地宽带')
        : (enabled
              ? '国内外智能分流（强效护网银已开）：开着代理刷外网时，微信 · 淘宝 · 网银置顶走本地宽带，免来回开关'
              : '国内外智能分流生效中：开着代理也不影响微信与国内网站 · 可点右侧一键开启 6 万域名强效护网银');

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        color: theme.panelDeep,
        border: Border.all(
          color: rulesInactive
              ? theme.sand.withValues(alpha: 0.45)
              : (enabled ? theme.aqua.withValues(alpha: 0.36) : theme.line),
        ),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final narrow = constraints.maxWidth < 480;
          final actionsRow = Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              InkWell(
                borderRadius: BorderRadius.circular(6),
                onTap: () => _showExplainDialog(context),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 5,
                    vertical: 3,
                  ),
                  child: Text(
                    '有什么用？',
                    style: context.textTheme.labelSmall?.copyWith(
                      color: theme.muted,
                      decoration: TextDecoration.underline,
                      decorationColor: theme.muted,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              InkWell(
                key: const ValueKey('home-domestic-split-toggle'),
                borderRadius: BorderRadius.circular(999),
                onTap: _busy ? null : _toggleDirectLane,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: ShapeDecoration(
                    color: enabled
                        ? theme.aqua.withValues(alpha: 0.16)
                        : theme.panel,
                    shape: StadiumBorder(
                      side: BorderSide(
                        color: enabled
                            ? theme.aqua.withValues(alpha: 0.65)
                            : theme.line,
                      ),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        enabled
                            ? Icons.verified_user_rounded
                            : Icons.add_moderator_outlined,
                        size: 12,
                        color: enabled ? theme.aqua : theme.soft,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        _busy
                            ? '处理中…'
                            : (enabled ? '强效护网银：已开' : '开启强效护网银'),
                        style: context.textTheme.labelSmall?.copyWith(
                          color: enabled ? theme.aqua : theme.soft,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          );
          if (narrow) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    _MclashGlyph(
                      type: _MclashGlyphType.laneDirect,
                      size: 16,
                      color: rulesInactive
                          ? theme.sand
                          : (enabled ? theme.aqua : theme.soft),
                      active: enabled && !rulesInactive,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        bannerText,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: context.textTheme.bodySmall?.copyWith(
                          color: rulesInactive
                              ? theme.sand
                              : (enabled ? theme.ink : theme.soft),
                          fontSize: 11.5,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Align(alignment: Alignment.centerRight, child: actionsRow),
              ],
            );
          }
          return Row(
            children: [
              _MclashGlyph(
                type: _MclashGlyphType.laneDirect,
                size: 16,
                color: rulesInactive
                    ? theme.sand
                    : (enabled ? theme.aqua : theme.soft),
                active: enabled && !rulesInactive,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  bannerText,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.textTheme.bodySmall?.copyWith(
                    color: rulesInactive
                        ? theme.sand
                        : (enabled ? theme.ink : theme.soft),
                    fontSize: 11.5,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              actionsRow,
            ],
          );
        },
      ),
    );
  }
}

/// 第 2 层：对等双专线增强卡（「AI 护航专线」+「流媒体解锁」）。
/// 职责边界清晰：
/// - 左卡与左侧导航「AI 护航」100% 同源（同图标、同 `:27890` 状态胶囊、复用高洁净安全选线器、一键进 6 大体检工作台）
/// - 右卡开启流媒体时若总代理未开，自动顺带拉起「日常代理」，彻底消灭红字报错。
class _DualSceneBoosterRow extends StatelessWidget {
  const _DualSceneBoosterRow();

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 680) {
          return const Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _AiShieldBoosterCard(),
              SizedBox(height: 10),
              _StreamingBoosterCard(),
            ],
          );
        }
        return const IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: _AiShieldBoosterCard()),
              SizedBox(width: 11),
              Expanded(child: _StreamingBoosterCard()),
            ],
          ),
        );
      },
    );
  }
}

class _AiShieldBoosterCard extends ConsumerStatefulWidget {
  const _AiShieldBoosterCard();

  @override
  ConsumerState<_AiShieldBoosterCard> createState() =>
      _AiShieldBoosterCardState();
}

class _AiShieldBoosterCardState extends ConsumerState<_AiShieldBoosterCard>
    with SingleTickerProviderStateMixin {
  bool _busy = false;
  bool _hovered = false;
  late final AnimationController _fillCtrl;
  late final Animation<double> _fill;

  @override
  void initState() {
    super.initState();
    _fillCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 520),
    );
    _fill = CurvedAnimation(parent: _fillCtrl, curve: Curves.easeOutCubic);
  }

  @override
  void dispose() {
    _fillCtrl.dispose();
    super.dispose();
  }

  void _syncFill(bool enabled) {
    final target = enabled ? 1.0 : 0.0;
    if ((_fillCtrl.value - target).abs() < 0.001) return;
    if (enabled) {
      _fillCtrl.animateTo(1, curve: Curves.easeOutCubic);
    } else {
      _fillCtrl.animateBack(0, curve: Curves.easeInCubic);
    }
  }

  Future<void> _toggle(bool currentlyEnabled) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final ctrl = ref.read(aiShieldControllerProvider);
      if (currentlyEnabled) {
        await ctrl.disableAiShield();
      } else {
        await ctrl.enableAiShield(context: context);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = _MclashTheme.of(context);
    final summary = ref.watch(aiShieldLiveSummaryProvider);
    final enabled = summary.enabled;
    final pinnedNode = summary.pinnedNode;
    final nodeDelay = pinnedNode == null
        ? null
        : ref.watch(delayProvider(proxyName: pinnedNode, testUrl: null));

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _syncFill(enabled);
    });

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: RepaintBoundary(
        child: AnimatedBuilder(
          animation: _fill,
          builder: (context, _) {
            final fill = _fill.value;
            final baseGlass = Color.lerp(
              theme.panel,
              theme.panelActive,
              (fill * 0.5).clamp(0.0, 1.0),
            )!;
            final borderColor = Color.lerp(
              _hovered
                  ? Color.lerp(theme.line, theme.glow.opacity30, 0.5)!
                  : theme.line,
              theme.glow.opacity80,
              fill,
            )!;

            return ClipRRect(
              borderRadius: BorderRadius.circular(18),
              child: CustomPaint(
                painter: _LaneFillPainter(
                  fill: fill,
                  hovered: _hovered,
                  glass: baseGlass,
                  glow: theme.glow,
                  aqua: theme.aqua,
                  ink: theme.ink,
                  border: borderColor,
                  radius: 18,
                ),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 13, 14, 12),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              MorewaterShieldGlyph(
                                size: 22,
                                color: enabled ? theme.aqua : theme.soft,
                                active: enabled,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'AI 护航专线',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: context.textTheme.titleSmall
                                          ?.copyWith(
                                            color: theme.ink,
                                            fontWeight: FontWeight.w700,
                                          ),
                                    ),
                                    const SizedBox(height: 1),
                                    Text(
                                      'ChatGPT · Claude · Cursor 独立防封专口',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: context.textTheme.labelSmall
                                          ?.copyWith(
                                            color: theme.muted,
                                            fontSize: 10.5,
                                          ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              _BoosterToggleButton(
                                key: const ValueKey('home-ai-booster-toggle'),
                                theme: theme,
                                enabled: enabled,
                                busy: _busy || summary.isBusy,
                                activeLabel: '护航中',
                                inactiveLabel: '一键开启',
                                onTap: () => _toggle(enabled),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          if (enabled)
                            Align(
                              alignment: Alignment.centerLeft,
                              child: _AiLaneLiveCapsule(
                                theme: theme,
                                summary: summary,
                              ),
                            )
                          else
                            Text(
                              '锁定纯净海外单点 + 断线熔断防漏（即使未开上方总代理也可独立守护）',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: context.textTheme.bodySmall?.copyWith(
                                color: theme.soft.withValues(alpha: 0.78),
                                fontSize: 11.5,
                              ),
                            ),
                        ],
                      ),
                      Padding(
                        padding: const EdgeInsets.only(top: 10),
                        child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: theme.panelDeep.withValues(alpha: 0.72),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: theme.line),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: InkWell(
                                borderRadius: BorderRadius.circular(6),
                                onTap: () =>
                                    showAiNodePickerSheet(context, ref),
                                child: Row(
                                  children: [
                                    Icon(
                                      Icons.lock_outline_rounded,
                                      size: 13,
                                      color: enabled ? theme.aqua : theme.muted,
                                    ),
                                    const SizedBox(width: 5),
                                    Flexible(
                                      child: Text(
                                        pinnedNode == null
                                            ? '点此挑选合规纯净节点'
                                            : '${stripLeadingFlagEmoji(pinnedNode)} · ${_compactDelayText(nodeDelay)}',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: context.textTheme.labelSmall
                                            ?.copyWith(color: theme.soft),
                                      ),
                                    ),
                                    const SizedBox(width: 4),
                                    Text(
                                      '换节点',
                                      style: context.textTheme.labelSmall
                                          ?.copyWith(
                                            color: theme.glow,
                                            fontWeight: FontWeight.w600,
                                          ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            Container(
                              width: 1,
                              height: 13,
                              margin: const EdgeInsets.symmetric(horizontal: 8),
                              color: theme.line,
                            ),
                            InkWell(
                              key: const ValueKey('home-ai-shield-detail-entry'),
                              borderRadius: BorderRadius.circular(6),
                              onTap: () => ref
                                  .read(currentPageLabelProvider.notifier)
                                  .toPage(PageLabel.aiShield),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    '护航工作台 ›',
                                    style: context.textTheme.labelSmall
                                        ?.copyWith(
                                          color: theme.glow,
                                          fontWeight: FontWeight.w700,
                                        ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _StreamingBoosterCard extends ConsumerStatefulWidget {
  const _StreamingBoosterCard();

  @override
  ConsumerState<_StreamingBoosterCard> createState() =>
      _StreamingBoosterCardState();
}

class _StreamingBoosterCardState extends ConsumerState<_StreamingBoosterCard>
    with SingleTickerProviderStateMixin {
  bool _busy = false;
  bool _hovered = false;
  bool _noNode = false;
  late final AnimationController _fillCtrl;
  late final Animation<double> _fill;

  @override
  void initState() {
    super.initState();
    _fillCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 520),
    );
    _fill = CurvedAnimation(parent: _fillCtrl, curve: Curves.easeOutCubic);
  }

  @override
  void dispose() {
    _fillCtrl.dispose();
    super.dispose();
  }

  void _syncFill(bool enabled) {
    final target = enabled ? 1.0 : 0.0;
    if ((_fillCtrl.value - target).abs() < 0.001) return;
    if (enabled) {
      _fillCtrl.animateTo(1, curve: Curves.easeOutCubic);
    } else {
      _fillCtrl.animateBack(0, curve: Curves.easeInCubic);
    }
  }

  Future<void> _toggle(bool currentlyEnabled) async {
    if (_busy) return;
    final controller = ref.read(beginnerHomeControllerProvider);
    setState(() => _busy = true);
    try {
      if (currentlyEnabled) {
        await controller.disableLane(LaneScene.streaming);
        if (mounted) setState(() => _noNode = false);
      } else {
        final ok = await controller.enableLane(LaneScene.streaming);
        if (mounted) {
          setState(() => _noNode = !ok);
        }
        // 智能防呆联动：用户未开总代理就直接点流媒体时，自动顺带拉起日常代理，彻底告别红字报错。
        if (ok && !ref.read(isStartProvider) && mounted) {
          await controller.applyMode(context, BeginnerHomeMode.daily);
        }
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pickStreamingNode(BuildContext context) async {
    final chosen = await _showStreamingNodeSheet(context, ref);
    if (chosen == null || !context.mounted) return;
    final controller = ref.read(beginnerHomeControllerProvider);
    await controller.setLaneNode(LaneScene.streaming, chosen);
    if (!ref.read(isStartProvider) && context.mounted) {
      await controller.applyMode(context, BeginnerHomeMode.daily);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = _MclashTheme.of(context);
    final profileId = ref.watch(currentProfileIdProvider)?.toString();
    final lane = ref.watch(
      beginnerHomeProvider.select((s) {
        final list = profileId == null
            ? const <ProxyLane>[]
            : (s.profiles[profileId]?.lanes ?? const <ProxyLane>[]);
        for (final l in list) {
          if (l.scene == LaneScene.streaming) return l;
        }
        return null;
      }),
    );
    final enabled = lane?.enable ?? false;
    final nodeName = lane?.target?.proxyName;
    final nodeCountry =
        lane?.target?.countryCode ??
        (nodeName == null ? null : inferSmartProxyCountryCode(nodeName));
    final nodeDelay = nodeName == null
        ? null
        : ref.watch(delayProvider(proxyName: nodeName, testUrl: null));

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _syncFill(enabled);
    });

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: RepaintBoundary(
        child: AnimatedBuilder(
          animation: _fill,
          builder: (context, _) {
            final fill = _fill.value;
            final baseGlass = Color.lerp(
              theme.panel,
              theme.panelActive,
              (fill * 0.5).clamp(0.0, 1.0),
            )!;
            final borderColor = Color.lerp(
              _hovered
                  ? Color.lerp(theme.line, theme.glow.opacity30, 0.5)!
                  : theme.line,
              theme.glow.opacity80,
              fill,
            )!;

            return ClipRRect(
              borderRadius: BorderRadius.circular(18),
              child: CustomPaint(
                painter: _LaneFillPainter(
                  fill: fill,
                  hovered: _hovered,
                  glass: baseGlass,
                  glow: theme.glow,
                  aqua: theme.aqua,
                  ink: theme.ink,
                  border: borderColor,
                  radius: 18,
                ),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 13, 14, 12),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              _MclashGlyph(
                                type: _MclashGlyphType.laneStreaming,
                                size: 22,
                                color: enabled ? theme.glow : theme.soft,
                                active: enabled,
                                ripple: _hovered ? 0.55 : 0,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      '流媒体解锁',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: context.textTheme.titleSmall
                                          ?.copyWith(
                                            color: theme.ink,
                                            fontWeight: FontWeight.w700,
                                          ),
                                    ),
                                    const SizedBox(height: 1),
                                    Text(
                                      'Netflix · YouTube · Disney+ 专属选区',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: context.textTheme.labelSmall
                                          ?.copyWith(
                                            color: theme.muted,
                                            fontSize: 10.5,
                                          ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              _BoosterToggleButton(
                                key: const ValueKey(
                                  'home-streaming-booster-toggle',
                                ),
                                theme: theme,
                                enabled: enabled,
                                busy: _busy,
                                activeLabel: '已分流',
                                inactiveLabel: '一键开启',
                                onTap: () => _toggle(enabled),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          if (_noNode)
                            Text(
                              '暂无可用节点，请先确认订阅包含可用海外线路',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: context.textTheme.bodySmall?.copyWith(
                                color: context.colorScheme.error,
                                fontSize: 11.5,
                              ),
                            )
                          else if (enabled)
                            Row(
                              children: [
                                MorewaterPulseDot(
                                  color: theme.glow,
                                  pulsing: true,
                                  size: 6.5,
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    '独立影音通道 · ${(nodeCountry ?? 'AUTO').toUpperCase()} · ${_compactDelayText(nodeDelay)}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: context.textTheme.bodySmall
                                        ?.toJetBrainsMono
                                        .copyWith(
                                          color: theme.glow,
                                          fontSize: 10.2,
                                        ),
                                  ),
                                ),
                              ],
                            )
                          else
                            Text(
                              '单独指定看片解锁国家（如新加坡/日本/美区），不改动主聊天与办公出口',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: context.textTheme.bodySmall?.copyWith(
                                color: theme.soft.withValues(alpha: 0.78),
                                fontSize: 11.5,
                              ),
                            ),
                        ],
                      ),
                      Padding(
                        padding: const EdgeInsets.only(top: 10),
                        child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: theme.panelDeep.withValues(alpha: 0.72),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: theme.line),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: InkWell(
                                borderRadius: BorderRadius.circular(6),
                                onTap: () => _pickStreamingNode(context),
                                child: Row(
                                  children: [
                                    Icon(
                                      Icons.public_rounded,
                                      size: 13,
                                      color: enabled ? theme.glow : theme.muted,
                                    ),
                                    const SizedBox(width: 5),
                                    Flexible(
                                      child: Text(
                                        nodeName == null
                                            ? '自动挑最快解锁节点'
                                            : '${stripLeadingFlagEmoji(nodeName)} · ${_compactDelayText(nodeDelay)}',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: context.textTheme.labelSmall
                                            ?.copyWith(color: theme.soft),
                                      ),
                                    ),
                                    const SizedBox(width: 4),
                                    Text(
                                      '换地区 ›',
                                      style: context.textTheme.labelSmall
                                          ?.copyWith(
                                            color: theme.glow,
                                            fontWeight: FontWeight.w600,
                                          ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            if (nodeName != null) ...[
                              Container(
                                width: 1,
                                height: 13,
                                margin: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                ),
                                color: theme.line,
                              ),
                              InkWell(
                                borderRadius: BorderRadius.circular(6),
                                onTap: () {
                                  unawaited(
                                    ref
                                        .read(beginnerHomeControllerProvider)
                                        .probeLaneNodeDelay(
                                          LaneScene.streaming,
                                        ),
                                  );
                                },
                                child: Text(
                                  '测速',
                                  style: context.textTheme.labelSmall?.copyWith(
                                    color: theme.soft,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _BoosterToggleButton extends StatelessWidget {
  final _MclashTheme theme;
  final bool enabled;
  final bool busy;
  final String activeLabel;
  final String inactiveLabel;
  final VoidCallback onTap;

  const _BoosterToggleButton({
    super.key,
    required this.theme,
    required this.enabled,
    required this.busy,
    required this.activeLabel,
    required this.inactiveLabel,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: busy ? null : onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
          decoration: ShapeDecoration(
            color: enabled ? theme.glow.opacity15 : theme.panelDeep,
            shape: StadiumBorder(
              side: BorderSide(
                color: enabled ? theme.glow.opacity80 : theme.line,
              ),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (busy)
                SizedBox.square(
                  dimension: 11,
                  child: CircularProgressIndicator(
                    strokeWidth: 1.8,
                    color: theme.glow,
                  ),
                )
              else
                Container(
                  width: 7,
                  height: 7,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: enabled ? theme.glow : theme.muted,
                  ),
                ),
              const SizedBox(width: 5),
              Text(
                busy ? '处理中' : (enabled ? activeLabel : inactiveLabel),
                style: context.textTheme.labelSmall?.copyWith(
                  color: enabled ? theme.glow : theme.soft,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 流媒体解锁地区/节点选择器（纯几何国家码胶囊，零 emoji 图标）。
Future<SmartProxyCandidate?> _showStreamingNodeSheet(
  BuildContext context,
  WidgetRef ref,
) {
  return showModalBottomSheet<SmartProxyCandidate>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (_) => const _StreamingNodeModal(),
  );
}

class _StreamingNodeModal extends ConsumerStatefulWidget {
  const _StreamingNodeModal();

  @override
  ConsumerState<_StreamingNodeModal> createState() =>
      _StreamingNodeModalState();
}

class _StreamingNodeModalState extends ConsumerState<_StreamingNodeModal> {
  String _selectedCountry = 'ALL';
  bool _testing = false;

  Future<void> _testAll(List<SmartProxyCandidate> candidates) async {
    if (_testing) return;
    setState(() => _testing = true);
    final targets = candidates
        .map(
          (c) => BeginnerProxyTarget(
            groupName: c.groupName,
            proxyName: c.proxyName,
          ),
        )
        .toList();
    await ref.read(beginnerHomeControllerProvider).testTargets(targets);
    if (mounted) setState(() => _testing = false);
  }

  @override
  Widget build(BuildContext context) {
    final theme = _MclashTheme.of(context);
    final candidates = ref
        .read(beginnerHomeControllerProvider)
        .laneAllCandidates();
    final countries = <String>{
      for (final c in candidates) c.countryCode.toUpperCase(),
    }.toList()..sort();

    final rows = candidates
        .where(
          (c) =>
              _selectedCountry == 'ALL' ||
              c.countryCode.toUpperCase() == _selectedCountry,
        )
        .map((c) {
          final delay = ref.watch(
            delayProvider(proxyName: c.proxyName, testUrl: null),
          );
          return (c, delay);
        })
        .toList();

    rows.sort((a, b) {
      int rank(int? d) => d == null ? 3 : (d <= 0 ? 2 : 0);
      final ra = rank(a.$2);
      final rb = rank(b.$2);
      if (ra != rb) return ra.compareTo(rb);
      if (ra == 0) return a.$2!.compareTo(b.$2!);
      return 0;
    });

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680, maxHeight: 520),
          child: _MclashPanel(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    _MclashGlyph(
                      type: _MclashGlyphType.laneStreaming,
                      size: 20,
                      color: theme.glow,
                      active: true,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '选择流媒体解锁地区与线路',
                        style: context.textTheme.titleMedium?.copyWith(
                          color: theme.ink,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: _testing ? null : () => _testAll(candidates),
                      child: Text(
                        _testing ? '测速中…' : '一键测速',
                        style: TextStyle(color: theme.glow),
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.of(context).pop(),
                      icon: Icon(Icons.close_rounded, color: theme.muted),
                      visualDensity: VisualDensity.compact,
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      _countryFilterChip(theme, 'ALL', '全部地区'),
                      for (final code in countries)
                        _countryFilterChip(theme, code, code),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                if (rows.isEmpty)
                  Expanded(
                    child: Center(
                      child: Text(
                        '暂无可用线路，请先在订阅页更新订阅',
                        style: TextStyle(color: theme.muted),
                      ),
                    ),
                  )
                else
                  Expanded(
                    child: ListView.separated(
                      itemCount: rows.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 6),
                      itemBuilder: (context, idx) {
                        final (c, delay) = rows[idx];
                        return InkWell(
                          borderRadius: BorderRadius.circular(11),
                          onTap: () => Navigator.of(context).pop(c),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 9,
                            ),
                            decoration: BoxDecoration(
                              color: theme.panelDeep,
                              borderRadius: BorderRadius.circular(11),
                              border: Border.all(color: theme.line),
                            ),
                            child: Row(
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 7,
                                    vertical: 3,
                                  ),
                                  decoration: BoxDecoration(
                                    color: theme.glow.opacity15,
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    c.countryCode.toUpperCase(),
                                    style: context
                                        .textTheme
                                        .labelSmall
                                        ?.toJetBrainsMono
                                        .copyWith(
                                          color: theme.glow,
                                          fontWeight: FontWeight.w700,
                                        ),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    stripLeadingFlagEmoji(c.proxyName),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: context.textTheme.bodyMedium
                                        ?.copyWith(color: theme.ink),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  _delayText(delay),
                                  style: context.textTheme.labelSmall?.copyWith(
                                    color: _delayColor(context, delay),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _countryFilterChip(_MclashTheme theme, String code, String label) {
    final selected = _selectedCountry == code;
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: () => setState(() => _selectedCountry = code),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: ShapeDecoration(
            color: selected ? theme.glow.opacity15 : theme.panelDeep,
            shape: StadiumBorder(
              side: BorderSide(
                color: selected ? theme.glow.opacity60 : theme.line,
              ),
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              color: selected ? theme.glow : theme.soft,
              fontSize: 11.5,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            ),
          ),
        ),
      ),
    );
  }
}

/// 第 3 层：静默运行仪表底栏（实时网速折线 + 海外连通检测 + 套餐流量余量，同高 136px 像素级对齐，零明文 IP、零 emoji）。
class _MclashTelemetryStrip extends ConsumerWidget {
  const _MclashTelemetryStrip();

  static const double _stripHeight = 136;

  List<Point> _speedPoints(List<Traffic> traffics) {
    final source = traffics.length > 28
        ? traffics.sublist(traffics.length - 28)
        : traffics;
    final points = source
        .asMap()
        .entries
        .map(
          (entry) =>
              Point(entry.key.toDouble() + 2, entry.value.speed.toDouble()),
        )
        .toList();
    return [const Point(0, 0), const Point(1, 0), ...points];
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = _MclashTheme.of(context);
    final traffics = ref.watch(trafficsProvider).list;
    final lastTraffic = traffics.isEmpty ? const Traffic() : traffics.last;

    final isStart = ref.watch(isStartProvider);
    final networkDetection = ref.watch(networkDetectionProvider);
    final ipInfo = networkDetection.ipInfo;
    final isLoading = networkDetection.isLoading;
    final regionCode = ipInfo == null
        ? (isStart ? '检测中' : '未连网')
        : ipInfo.countryCode.toUpperCase();
    final regionStatus = !isStart
        ? '开启主连接后自动核验出口'
        : ipInfo != null
        ? (regionCode == 'CN'
              ? '当前为国内本地出口（未走海外代理）'
              : '海外出口连通正常（零明文 IP 保护）')
        : isLoading
        ? '正在核验出口连通性…'
        : '连通核验超时，建议切换线路';

    final totalTraffic = ref.watch(totalTrafficProvider);
    final subscriptionInfo = ref.watch(
      currentProfileProvider.select((state) => state?.subscriptionInfo),
    );
    final hasSubscription = subscriptionInfo?.hasTraffic ?? false;
    final quotaTitle = hasSubscription ? '订阅剩余流量' : '本次会话流量';
    final quotaValue = hasSubscription
        ? subscriptionInfo!.remaining.traffic.show
        : (totalTraffic.up + totalTraffic.down).traffic.show;
    final quotaDetail = hasSubscription
        ? '套餐总量 ${subscriptionInfo!.total.traffic.show}'
        : '上行 ${totalTraffic.up.traffic.show} · 下行 ${totalTraffic.down.traffic.show}';
    final quotaProgress = hasSubscription && subscriptionInfo!.total > 0
        ? (subscriptionInfo.remaining / subscriptionInfo.total).clamp(0.0, 1.0)
        : null;

    final speedCard = SizedBox(
      height: _stripHeight,
      child: RepaintBoundary(
        child: _MclashPanel(
          deep: true,
          padding: const EdgeInsets.fromLTRB(13, 11, 13, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  _MclashGlyph(
                    type: _MclashGlyphType.speed,
                    size: 15,
                    color: theme.soft,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      '实时网速',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.textTheme.labelLarge?.copyWith(
                        color: theme.soft,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  Text(
                    lastTraffic.speedText,
                    style: context.textTheme.titleMedium?.toJetBrainsMono
                        .copyWith(
                          color: theme.ink,
                          fontWeight: FontWeight.w700,
                        ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Expanded(
                child: LineChart(
                  gradient: true,
                  color: theme.glow,
                  points: _speedPoints(traffics),
                  duration: const Duration(milliseconds: 560),
                ),
              ),
            ],
          ),
        ),
      ),
    );

    final connectivityCard = SizedBox(
      height: _stripHeight,
      child: _MclashPanel(
        deep: true,
        padding: const EdgeInsets.fromLTRB(13, 11, 13, 10),
        onPressed: () {
          ref.read(checkIpNumProvider.notifier).add();
        },
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                _MclashGlyph(
                  type: _MclashGlyphType.country,
                  size: 15,
                  color: ipInfo != null ? theme.glow : theme.soft,
                  active: ipInfo != null,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    '出口地区核验',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.textTheme.labelLarge?.copyWith(
                      color: theme.soft,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                Icon(Icons.refresh_rounded, size: 14, color: theme.muted),
              ],
            ),
            const Spacer(),
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: ipInfo != null ? theme.glow.opacity15 : theme.panel,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: ipInfo != null ? theme.glow.opacity38 : theme.line,
                    ),
                  ),
                  child: Text(
                    regionCode,
                    style: context.textTheme.titleMedium?.toJetBrainsMono
                        .copyWith(
                          color: ipInfo != null ? theme.glow : theme.ink,
                          fontWeight: FontWeight.w700,
                        ),
                  ),
                ),
                if (isLoading && isStart) ...[
                  const SizedBox(width: 8),
                  SizedBox.square(
                    dimension: 13,
                    child: CircularProgressIndicator(
                      strokeWidth: 1.8,
                      color: theme.glow,
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 8),
            Text(
              regionStatus,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: context.textTheme.labelSmall?.copyWith(
                color: theme.muted,
                fontSize: 10.8,
              ),
            ),
          ],
        ),
      ),
    );

    final quotaCard = SizedBox(
      height: _stripHeight,
      child: _MclashPanel(
        deep: true,
        padding: const EdgeInsets.fromLTRB(13, 11, 13, 10),
        onPressed: () {
          dashboard.showTrafficUsageDetails(context);
        },
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                _MclashGlyph(
                  type: _MclashGlyphType.traffic,
                  size: 15,
                  color: theme.sand,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    quotaTitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.textTheme.labelLarge?.copyWith(
                      color: theme.soft,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                Text(
                  '详情 ›',
                  style: context.textTheme.labelSmall?.copyWith(
                    color: theme.muted,
                  ),
                ),
              ],
            ),
            const Spacer(),
            Text(
              quotaValue,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: context.textTheme.titleLarge?.toJetBrainsMono.copyWith(
                color: theme.ink,
                fontWeight: FontWeight.w700,
              ),
            ),
            if (quotaProgress != null) ...[
              const SizedBox(height: 6),
              ClipRRect(
                borderRadius: BorderRadius.circular(999),
                child: LinearProgressIndicator(
                  value: quotaProgress,
                  minHeight: 5,
                  color: theme.sand,
                  backgroundColor: theme.line,
                ),
              ),
            ],
            const SizedBox(height: 6),
            Text(
              quotaDetail,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: context.textTheme.labelSmall?.copyWith(
                color: theme.muted,
                fontSize: 10.8,
              ),
            ),
          ],
        ),
      ),
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 740) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              speedCard,
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(child: connectivityCard),
                  const SizedBox(width: 10),
                  Expanded(child: quotaCard),
                ],
              ),
            ],
          );
        }
        return Row(
          children: [
            Expanded(flex: 5, child: speedCard),
            const SizedBox(width: 11),
            Expanded(flex: 3, child: connectivityCard),
            const SizedBox(width: 11),
            Expanded(flex: 3, child: quotaCard),
          ],
        );
      },
    );
  }
}

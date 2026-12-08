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
                  _HomeAiKillSwitchCrisisBanner(
                    margin: EdgeInsets.only(bottom: spacing),
                  ),
                  CoreStartupErrorBanner(
                    margin: EdgeInsets.only(bottom: spacing),
                  ),
                  _OnboardingCard(bottomSpacing: spacing),
                  const _MclashMasterConnectionHero(),
                  SizedBox(height: spacing),
                  const _DualSceneBoosterRow(),
                  SizedBox(height: spacing),
                  const _MclashTelemetryStrip(),
                  const SizedBox(height: 10),
                  const _MclashBottomVersionStatusBar(),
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
    final hasAiAlert = ref.watch(
      aiShieldLiveSummaryProvider.select(
        (s) =>
            s.enabled &&
            (s.status == AiShieldChannelStatus.circuitBroken ||
                s.status == AiShieldChannelStatus.portConflict),
      ),
    );
    final hasAnyDiagAlert = startupFailure != null || hasAiAlert;
    final rawLabel = currentProfile?.label;
    final trimmedLabel = rawLabel?.trim();
    final profileLabel = (trimmedLabel != null && trimmedLabel.isNotEmpty)
        ? trimmedLabel
        : (currentProfile != null ? '已配置订阅' : '未添加订阅');

    final isCompactTopBar = MediaQuery.sizeOf(context).width < 560;
    final (
      shortVer,
      hasUpdate,
      latestShort,
      headline,
      updatePhase,
      isCriticalUpdate,
      isSilentUpdate,
      isHotSwapZip,
      isUpdateBusy,
    ) = ref.watch(
      appUpdateProvider.select(
        (s) => (
          s.shortInstalledVersion,
          s.hasVisibleUpdate,
          s.latestRelease?.shortVersion,
          s.latestRelease?.effectiveHeadline,
          s.phase,
          s.isCriticalUpdate,
          s.isSilentUpdate,
          s.isMacosHotSwapArtifact,
          s.phase == AppUpdatePhase.checking ||
              s.phase == AppUpdatePhase.downloading,
        ),
      ),
    );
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
                if (isCompactTopBar) ...[
                  const SizedBox(width: 6),
                  Flexible(
                    child: InkWell(
                      key: const ValueKey('home-top-version-compact'),
                      borderRadius: BorderRadius.circular(999),
                      onTap: () => showAppUpdateSheet(context),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 5,
                          vertical: 2,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (hasUpdate) ...[
                              Container(
                                width: 6,
                                height: 6,
                                decoration: BoxDecoration(
                                  color: theme.glow,
                                  shape: BoxShape.circle,
                                ),
                              ),
                              const SizedBox(width: 4),
                            ],
                            Flexible(
                              child: Text(
                                shortVer,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: context.textTheme.labelSmall?.copyWith(
                                  color: hasUpdate ? theme.glow : theme.muted,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ] else ...[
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
          if (!isCompactTopBar) ...[
            const SizedBox(width: 6),
            MorewaterHoverPopover(
              title: updatePhase == AppUpdatePhase.readyToInstall &&
                      latestShort != null
                  ? 'v$latestShort 已通过 SHA-256 校验'
                  : (hasUpdate
                        ? (isCriticalUpdate
                              ? '重要稳定版更新 · v$latestShort'
                              : '发现新版本 · v$latestShort')
                        : '版本与自动更新中心'),
              message: hasUpdate
                  ? '✨ ${headline ?? "性能优化与稳定性升级"}\n点击打开更新面板，保留全部订阅与配置一键升级。'
                  : '当前已安装 $shortVer，点击可手动检查更新或管理自动提醒。',
              preferBelow: true,
              targetAnchor: Alignment.bottomRight,
              followerAnchor: Alignment.topRight,
              child: MorewaterStateCapsule(
                key: const ValueKey('home-top-version-pill'),
                label: updatePhase == AppUpdatePhase.readyToInstall &&
                        latestShort != null
                    ? (isHotSwapZip
                          ? '↑ 重启升至 v$latestShort'
                          : '↑ 安装 v$latestShort')
                    : (hasUpdate && latestShort != null && !isSilentUpdate
                          ? (isCriticalUpdate
                                ? '建议升级 v$latestShort'
                                : '新版本 v$latestShort')
                          : shortVer),
                tone: updatePhase == AppUpdatePhase.readyToInstall
                    ? MorewaterCapsuleTone.aqua
                    : (hasUpdate
                          ? (isCriticalUpdate
                                ? MorewaterCapsuleTone.warn
                                : MorewaterCapsuleTone.active)
                          : MorewaterCapsuleTone.idle),
                busy: isUpdateBusy,
                showIndicator: hasUpdate,
                onTap: () => showAppUpdateSheet(context),
              ),
            ),
          ],
          const SizedBox(width: 6),
          MorewaterHoverPopover(
            title: '代理链路与端口冲突检测',
            message: '自动检测本机代理端口占用、虚拟网卡状态与 AI 出口连通性，发现异常可一键自动修复。',
            preferBelow: true,
            targetAnchor: Alignment.bottomRight,
            followerAnchor: Alignment.topRight,
            child: MorewaterStateCapsule(
              key: const ValueKey('home-top-diagnostics-pill'),
              label: hasAnyDiagAlert
                  ? '待处理'
                  : (isCompactTopBar
                        ? '状态'
                        : (coreStatus == CoreStatus.connected
                              ? '代理正常'
                              : '连接检测')),
              tone: hasAnyDiagAlert
                  ? MorewaterCapsuleTone.warn
                  : (coreStatus == CoreStatus.connected
                        ? MorewaterCapsuleTone.aqua
                        : MorewaterCapsuleTone.idle),
              onTap: () => showServiceDiagnosticsSheet(context),
            ),
          ),
          const SizedBox(width: 6),
          ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: isCompactTopBar ? 148 : 210,
            ),
            child: MorewaterStateCapsule(
              key: const ValueKey('home-top-profile-pill'),
              label: '订阅 · $profileLabel ›',
              showIndicator: currentProfile == null,
              tone: currentProfile == null
                  ? MorewaterCapsuleTone.warn
                  : MorewaterCapsuleTone.idle,
              onTap: () {
                ref
                    .read(currentPageLabelProvider.notifier)
                    .toPage(PageLabel.profiles);
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _MclashBottomVersionStatusBar extends ConsumerWidget {
  const _MclashBottomVersionStatusBar();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = _MclashTheme.of(context);
    final autoCheck = ref.watch(
      appSettingProvider.select((s) => s.autoCheckUpdate),
    );
    final (shortVer, hasUpdate, latestShort, phase, pct) = ref.watch(
      appUpdateProvider.select(
        (s) => (
          s.shortInstalledVersion,
          s.hasVisibleUpdate,
          s.latestRelease?.shortVersion,
          s.phase,
          (s.progress * 100).round(),
        ),
      ),
    );

    final rightText = switch (phase) {
      AppUpdatePhase.checking => '正在检查更新…',
      AppUpdatePhase.downloading => '正在校验下载 $pct%…',
      AppUpdatePhase.readyToInstall => '更新包已就绪 · 点击安装 ›',
      _ =>
        hasUpdate && latestShort != null
            ? '发现新版本 v$latestShort · 一键更新 ›'
            : '检查更新 ›',
    };

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: InkWell(
        key: const ValueKey('home-bottom-version-bar'),
        borderRadius: BorderRadius.circular(10),
        onTap: () => showAppUpdateSheet(context),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'Mclash $shortVer · ${autoCheck ? "自动更新提醒已开启" : "手动检查更新"}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: theme.muted,
                    fontSize: 11.5,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (hasUpdate || phase == AppUpdatePhase.readyToInstall) ...[
                    Container(
                      width: 6,
                      height: 6,
                      decoration: BoxDecoration(
                        color: phase == AppUpdatePhase.readyToInstall
                            ? theme.aqua
                            : theme.glow,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 5),
                  ],
                  Text(
                    rightText,
                    style: TextStyle(
                      color: hasUpdate ? theme.glow : theme.soft,
                      fontSize: 11.5,
                      fontWeight: hasUpdate ? FontWeight.w700 : FontWeight.w500,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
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
    final savedMode = ref.read(beginnerHomeProvider).preferredMode;
    _idleSelectedMode = savedMode == 'deep'
        ? BeginnerHomeMode.deep
        : BeginnerHomeMode.daily;
    _controller = AnimationController(vsync: this, duration: _idlePeriod)
      ..addListener(_tickPresence);
    ambientMotionActiveNotifier.addListener(_onAmbientMotionChanged);
    _onAmbientMotionChanged();
  }

  bool get _hasUnsettledPresence {
    for (final scene in _lanePresence.keys) {
      final target = (_laneTarget[scene] ?? false) ? 1.0 : 0.0;
      if ((_lanePresence[scene]! - target).abs() >= 0.004) {
        return true;
      }
    }
    final wTarget = _waterlineTarget ? 1.0 : 0.0;
    return (_waterlinePresence - wTarget).abs() >= 0.004;
  }

  void _onAmbientMotionChanged() {
    if (!mounted) return;
    if (ambientMotionActiveNotifier.value || _hasUnsettledPresence) {
      if (!_controller.isAnimating) {
        _controller.repeat();
      }
    } else if (_controller.isAnimating) {
      _controller.stop();
    }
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
    if (!ambientMotionActiveNotifier.value && !_hasUnsettledPresence) {
      _controller.stop();
    }
  }

  void _syncLaneTargets({required bool ai, required bool streaming}) {
    var updated = false;
    if (_laneTarget[LaneScene.ai] != ai) {
      _laneTarget[LaneScene.ai] = ai;
      updated = true;
    }
    if (_laneTarget[LaneScene.streaming] != streaming) {
      _laneTarget[LaneScene.streaming] = streaming;
      updated = true;
    }
    if (updated && !_controller.isAnimating) {
      _controller.repeat();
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
    ambientMotionActiveNotifier.removeListener(_onAmbientMotionChanged);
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
      if (mode == BeginnerHomeMode.daily &&
          activeMode == BeginnerHomeMode.deep &&
          ref.read(aiShieldLiveSummaryProvider).enabled) {
        final theme = _MclashTheme.of(context);
        final downgrade = await showDialog<bool>(
          context: context,
          builder: (dCtx) => AlertDialog(
            backgroundColor: theme.backgroundAlt,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
              side: BorderSide(color: theme.glow.withValues(alpha: 0.28)),
            ),
            title: Text(
              'AI 护航建议保持「深度代理」',
              style: TextStyle(
                color: theme.ink,
                fontSize: 15.5,
                fontWeight: FontWeight.w700,
              ),
            ),
            content: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Text(
                '切回「日常代理」会关闭虚拟网卡（TUN），届时未手动配置代理的 Claude 桌面端、Cursor 子进程与命令行工具可能无法连接或直连泄露真实 IP。\n\n确定仍要关闭虚拟网卡并切回日常代理吗？',
                style: TextStyle(color: theme.soft, fontSize: 13, height: 1.55),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dCtx).pop(true),
                child: Text('仍切回日常代理', style: TextStyle(color: theme.muted)),
              ),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: theme.aqua,
                  foregroundColor: const Color(0xFF062028),
                ),
                onPressed: () => Navigator.of(dCtx).pop(false),
                child: const Text(
                  '保持深度代理（推荐）',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
        );
        if (downgrade != true || !context.mounted) return;
      }
      // 不在此处提前 release SmartProxy：applyMode 内部会先捕获 previousSmart，
      // 以便用户在权限弹窗或密码框点「取消」时完整恢复原日常模式的自动容灾守护。
      await ref.read(beginnerHomeControllerProvider).applyMode(context, mode);
    } else {
      setState(() => _idleSelectedMode = mode);
      ref
          .read(beginnerHomeProvider.notifier)
          .update((state) => state.copyWith(preferredMode: mode.name));
    }
  }

  void _handleOpenCustomMode() {
    ref.read(proNavigationExpandedProvider.notifier).setExpanded(true);
    globalState.container
        .read(currentPageLabelProvider.notifier)
        .toPage(PageLabel.dashboard);
  }

  void _showBeginnerModeGuideDialog(BuildContext context) {
    final theme = _MclashTheme.of(context);
    showDialog<void>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        backgroundColor: theme.backgroundAlt,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: theme.glow.withValues(alpha: 0.28)),
        ),
        title: Row(
          children: [
            MorewaterShieldGlyph(size: 20, color: theme.glow, active: true),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                '三秒看懂：日常代理 · 深度代理 · AI 护航',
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
          child: Text(
            '1. 日常代理（90% 场景推荐）：\n'
            '免输电脑密码，自动接管浏览器与常用桌面软件，微信与国内网银自动直连。\n\n'
            '2. 深度代理（TUN 虚拟网卡）：\n'
            '适合终端命令行或顽固应用接管；自动豁免局域网、企业办公 VPN 与 Tailscale。\n\n'
            '3. AI 护航（独立防封专口）：\n'
            '为 Claude / ChatGPT / Cursor 建立独立防漏专口 (:27890)，支持粘贴静态家宽 IP 并经日常梯子两跳中转。',
            style: TextStyle(color: theme.soft, fontSize: 12.5, height: 1.55),
          ),
        ),
        actions: [
          MorewaterStateCapsule(
            label: '明白了',
            tone: MorewaterCapsuleTone.active,
            showIndicator: false,
            onTap: () => Navigator.of(dialogCtx).pop(),
          ),
        ],
      ),
    );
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
    final preferredModeName = ref.watch(
      beginnerHomeProvider.select((s) => s.preferredMode),
    );
    final persistedIdleMode = preferredModeName == 'deep'
        ? BeginnerHomeMode.deep
        : BeginnerHomeMode.daily;
    final effectiveMode = activeMode ?? persistedIdleMode;

    // 同步用户最近运行过的真实档位，断开后保持在同一档位记忆。
    if (activeMode != null && _idleSelectedMode != activeMode) {
      _idleSelectedMode = activeMode;
    } else if (activeMode == null && _idleSelectedMode != persistedIdleMode) {
      _idleSelectedMode = persistedIdleMode;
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
    final isStandaloneProfile =
        ref.watch(currentProfileProvider)?.label == 'AI 独立代理底座';
    final isCustomActive = isStart && activeMode == null && !isStandaloneProfile;
    final standaloneAiRunning =
        isStart &&
        (activeMode == null || isStandaloneProfile) &&
        aiOn &&
        currentRoutingMode == Mode.rule;
    final headline = isStart
        ? (standaloneAiRunning
              ? (activeMode == BeginnerHomeMode.deep
                    ? 'AI 独立专线守护中（深度 TUN 已接管）· 普通网页原速直连'
                    : 'AI 独立专线守护中 · 普通网页保持原速直连')
              : (hasIssue
                    ? '当前节点响应异常，建议点下方换一条线路'
                    : (currentRoutingMode == Mode.direct || exitIsCn
                          ? '当前处于本地直连出口（未经过海外代理）'
                          : '海外网络已连通 · 水流平稳运行中')))
        : '准备就绪 · 点击主开关即可连网';
    final subheadline = isStart
        ? (standaloneAiRunning
              ? 'Claude · ChatGPT · Cursor 已锁定海外专线，微信与国内浏览维持本地网络不改动'
              : (currentRoutingMode == Mode.global
                    ? '当前处于「全局代理 (GLOBAL)」模式：所有国内软件与网银也将经过海外节点'
                    : (currentRoutingMode == Mode.direct
                          ? '当前处于「全直连 (DIRECT)」模式：外网流量未走代理，切回日常/深度代理即可恢复分流'
                          : (isCustomActive
                                ? '当前由专业自定义规则驱动 · 国内软件保持直连分流'
                                : '正在使用「${effectiveMode.label}」 · 微信与国内网银自动走本地网络'))))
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
                  final titleRow = Row(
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
                      MorewaterHoverPopover(
                        title: '日常 · 深度 · 自定义三档说明',
                        message:
                            '日常代理免密码接管浏览器；深度代理用虚拟网卡接管终端与全机应用（自动豁免内网与办公 VPN）；自定义展开专业仪表盘。',
                        preferBelow: true,
                        targetAnchor: Alignment.bottomRight,
                        followerAnchor: Alignment.topRight,
                        child: InkWell(
                          borderRadius: BorderRadius.circular(999),
                          onTap: () => _showBeginnerModeGuideDialog(context),
                          child: Padding(
                            padding: const EdgeInsets.all(4),
                            child: Icon(
                              Icons.help_outline_rounded,
                              size: 15,
                              color: theme.muted,
                            ),
                          ),
                        ),
                      ),
                    ],
                  );
                  final metaRow = Row(
                    children: [
                      Expanded(
                        child: GestureDetector(
                          onTap: isBusy
                              ? null
                              : () => showSmartProxyDetails(
                                    context,
                                    effectiveMode,
                                  ),
                          child: Text(
                            subheadline,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: context.textTheme.bodySmall?.copyWith(
                              color: theme.muted,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      _DomesticSplitTunnelBar(
                        theme: theme,
                        directLaneEnabled: directOn,
                      ),
                    ],
                  );
                  if (compact) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        titleRow,
                        const SizedBox(height: 8),
                        switcher,
                        const SizedBox(height: 8),
                        metaRow,
                      ],
                    );
                  }
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(child: titleRow),
                          const SizedBox(width: 12),
                          switcher,
                        ],
                      ),
                      const SizedBox(height: 6),
                      metaRow,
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
        ? '点击挑选出口国家或节点'
        : stripLeadingFlagEmoji(target!.proxyName);
    final countryBadge = target == null
        ? 'AUTO'
        : (target!.countryCode ??
                  inferSmartProxyCountryCode(target!.proxyName) ??
                  'AUTO')
              .toUpperCase();
    final delayStr = target == null ? null : _delayText(nodeDelay);

    final mainButtonLabel = isBusy
        ? operation!.label
        : (isStart ? '已连接 · 点击断开' : '一键开启${effectiveMode.label}');

    final primaryButton = MorewaterPrimaryCta(
      key: const ValueKey('home-master-connect-button'),
      label: mainButtonLabel,
      icon: isStart ? Icons.power_settings_new_rounded : Icons.bolt_rounded,
      activeConnected: isStart,
      busy: isBusy,
      onTap: onToggleConnect,
      height: 44,
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final routeBlock = MorewaterRouteBar(
          key: const ValueKey('home-hero-node-selector'),
          countryCode: countryBadge,
          countryTone: target != null
              ? MorewaterCapsuleTone.active
              : MorewaterCapsuleTone.idle,
          title: cleanNodeName,
          trailingMeta: delayStr,
          trailingMetaColor: _delayColor(context, nodeDelay),
          onTapMain: isBusy ? null : onPickNode,
          trailingAction: MorewaterMicroPill(
            label: '测速',
            onTap: onTestNode,
          ),
        );

        if (constraints.maxWidth < 620) {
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
            const SizedBox(width: 12),
            primaryButton,
          ],
        );
      },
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
    final enabled = widget.directLaneEnabled;
    final routingMode = ref.watch(
      patchClashConfigProvider.select((s) => s.mode),
    );
    final rulesInactive = routingMode != Mode.rule;
    final tipTitle = rulesInactive
        ? (routingMode == Mode.global
              ? '当前处于全局 (GLOBAL) 模式'
              : '当前处于全直连 (DIRECT) 模式')
        : '∞ 国内外智能分流守护中';
    final tipBody = rulesInactive
        ? '全局/全直连模式下分流规则暂不介入；切回智能分流后国内微信与网银将自动直连。'
        : '开着代理刷外网时，微信、淘宝与国内网银自动走本地宽带直连；点击点亮将额外置顶 6 万+ 权威国内域名白名单。';

    return MorewaterHoverPopover(
      title: tipTitle,
      message: tipBody,
      titleColor: rulesInactive ? widget.theme.sand : widget.theme.aqua,
      preferBelow: true,
      targetAnchor: Alignment.bottomRight,
      followerAnchor: Alignment.topRight,
      child: GestureDetector(
        onLongPress: () => _showExplainDialog(context),
        child: MorewaterStateCapsule(
          key: const ValueKey('home-domestic-split-toggle'),
          label: rulesInactive
              ? (routingMode == Mode.global ? '全局模式中' : '全直连模式')
              : (enabled ? '强效护网银已开' : '智能分流 · 护网银'),
          tone: rulesInactive
              ? MorewaterCapsuleTone.warn
              : (enabled
                    ? MorewaterCapsuleTone.aqua
                    : MorewaterCapsuleTone.idle),
          busy: _busy,
          onTap: _busy ? null : _toggleDirectLane,
        ),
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

  Future<void> _toggle(
    bool currentlyEnabled,
    bool isCircuitBroken,
  ) async {
    if (_busy) return;
    if (currentlyEnabled && isCircuitBroken) {
      setState(() => _busy = true);
      try {
        await ref
            .read(aiShieldControllerProvider)
            .tryRecoverPinnedNodeOrPick(
              context: context,
              onFallbackPick: () => showAiNodePickerSheet(context, ref),
            );
      } finally {
        if (mounted) setState(() => _busy = false);
      }
      return;
    }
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
    final isKillSwitch = summary.emergencyKillSwitch;
    final isBroken = summary.status == AiShieldChannelStatus.circuitBroken;
    final activelyProtecting = enabled && summary.isRunning && !isBroken;
    final pausedByMainStop = enabled && !summary.isRunning && !isBroken;
    final pinnedNode = summary.pinnedNode;
    final nodeDelay = pinnedNode == null
        ? null
        : ref.watch(delayProvider(proxyName: pinnedNode, testUrl: null));

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _syncFill(activelyProtecting);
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
            final borderColor = isBroken
                ? theme.sand.withValues(alpha: 0.72)
                : Color.lerp(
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
                  padding: const EdgeInsets.fromLTRB(16, 15, 16, 14),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: MorewaterHoverPopover(
                              title: 'AI 护航专线（自动启用深度代理 TUN + :${summary.dedicatedPort}）',
                              message:
                                  '开启后自动激活虚拟网卡（深度代理 TUN）与 :${summary.dedicatedPort} 专口，全机接管 Claude / ChatGPT / Cursor 与终端工具，杜绝真实 IP 与 DNS 泄露。',
                              child: Row(
                                children: [
                                  MorewaterShieldGlyph(
                                    size: 22,
                                    color: isBroken
                                        ? theme.sand
                                        : (enabled ? theme.aqua : theme.soft),
                                    active: enabled && !isBroken,
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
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
                                        const SizedBox(height: 2),
                                        if (enabled)
                                          _AiLaneLiveCapsule(
                                            theme: theme,
                                            summary: summary,
                                          )
                                        else
                                          Text(
                                            'ChatGPT · Claude · Cursor',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: context.textTheme.labelSmall
                                                ?.copyWith(
                                                  color: theme.muted,
                                                  fontSize: 11,
                                                ),
                                          ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          _BoosterToggleButton(
                            key: const ValueKey('home-ai-booster-toggle'),
                            theme: theme,
                            enabled: activelyProtecting,
                            warning: isBroken || pausedByMainStop,
                            busy: _busy || summary.isBusy,
                            activeLabel: '护航中',
                            inactiveLabel: isKillSwitch
                                ? '恢复联网'
                                : (pausedByMainStop
                                      ? '恢复护航'
                                      : (isBroken ? '重连恢复' : '开启护航')),
                            onTap: () async {
                              if (_busy) return;
                              if (isKillSwitch) {
                                setState(() => _busy = true);
                                try {
                                  await ref
                                      .read(aiShieldControllerProvider)
                                      .disengageEmergencyKillSwitch(
                                        context: context,
                                      );
                                } finally {
                                  if (mounted) setState(() => _busy = false);
                                }
                                return;
                              }
                              if (pausedByMainStop) {
                                setState(() => _busy = true);
                                try {
                                  await ref
                                      .read(aiShieldControllerProvider)
                                      .enableAiShield(context: context);
                                } finally {
                                  if (mounted) setState(() => _busy = false);
                                }
                                return;
                              }
                              await _toggle(enabled, isBroken);
                            },
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      MorewaterRouteBar(
                        countryCode: (summary.exitCountry ?? 'US')
                            .toUpperCase(),
                        countryTone: isBroken
                            ? MorewaterCapsuleTone.warn
                            : (activelyProtecting
                                  ? MorewaterCapsuleTone.active
                                  : MorewaterCapsuleTone.idle),
                        title: pinnedNode == null
                            ? '粘贴新家宽或选合规节点'
                            : (isKillSwitch
                                  ? '${stripLeadingFlagEmoji(pinnedNode)} · 已暂停防漏'
                                  : (isBroken
                                        ? '${stripLeadingFlagEmoji(pinnedNode)} · 等待重连'
                                        : stripLeadingFlagEmoji(pinnedNode))),
                        trailingMeta: (activelyProtecting && pinnedNode != null)
                            ? _compactDelayText(nodeDelay)
                            : null,
                        onTapMain: () => showAiNodePickerSheet(context, ref),
                        trailingAction: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            MorewaterMicroPill(
                              label: (isBroken && !isKillSwitch)
                                  ? '换新节点 ›'
                                  : '换地区 / 节点 ›',
                              accentColor: isBroken ? theme.sand : theme.glow,
                              onTap: () => showAiNodePickerSheet(
                                context,
                                ref,
                              ),
                            ),
                            const SizedBox(width: 6),
                            MorewaterMicroPill(
                              key: const ValueKey('home-ai-shield-detail-entry'),
                              label: '工作台 ›',
                              onTap: () => ref
                                  .read(currentPageLabelProvider.notifier)
                                  .toPage(PageLabel.aiShield),
                            ),
                          ],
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
                  padding: const EdgeInsets.fromLTRB(16, 15, 16, 14),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: MorewaterHoverPopover(
                              title: '独立影音解锁选区',
                              message:
                                  '单独为流媒体指定最快解锁国家（如新加坡 / 日本 / 美区），不改动日常网页与 AI 专线出口。',
                              child: Row(
                                children: [
                                  _MclashGlyph(
                                    type: _MclashGlyphType.laneStreaming,
                                    size: 22,
                                    color: enabled ? theme.glow : theme.soft,
                                    active: enabled,
                                    ripple: _hovered ? 0.55 : 0,
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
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
                                        const SizedBox(height: 2),
                                        Text(
                                          _noNode
                                              ? '暂无可用节点，请先更新订阅'
                                              : 'Netflix · YouTube · Disney+',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: context.textTheme.labelSmall
                                              ?.copyWith(
                                                color: _noNode
                                                    ? context.colorScheme.error
                                                    : theme.muted,
                                                fontSize: 11,
                                              ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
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
                            activeLabel: '已解锁',
                            inactiveLabel: '开启解锁',
                            onTap: () => _toggle(enabled),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      MorewaterRouteBar(
                        countryCode: (nodeCountry ?? 'AUTO').toUpperCase(),
                        countryTone: enabled
                            ? MorewaterCapsuleTone.active
                            : MorewaterCapsuleTone.idle,
                        title: nodeName == null
                            ? '自动优选最快地区 (US / SG / JP)'
                            : stripLeadingFlagEmoji(nodeName),
                        trailingMeta: nodeName != null
                            ? _compactDelayText(nodeDelay)
                            : null,
                        onTapMain: () => _pickStreamingNode(context),
                        trailingAction: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (nodeName != null) ...[
                              MorewaterMicroPill(
                                label: '测速',
                                onTap: () {
                                  unawaited(
                                    ref
                                        .read(beginnerHomeControllerProvider)
                                        .probeLaneNodeDelay(
                                          LaneScene.streaming,
                                        ),
                                  );
                                },
                              ),
                              const SizedBox(width: 6),
                            ],
                            MorewaterMicroPill(
                              label: '换地区 ›',
                              onTap: () => _pickStreamingNode(context),
                            ),
                          ],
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

/// 新手首页顶部「AI 防封断网保护」人话恢复横幅：彻底消除拉闸生效后切回首页找不到恢复入口的恐慌。
class _HomeAiKillSwitchCrisisBanner extends ConsumerWidget {
  final EdgeInsetsGeometry margin;

  const _HomeAiKillSwitchCrisisBanner({required this.margin});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final crisis = ref.watch(
      aiShieldLiveSummaryProvider.select(
        (s) => (
          active: s.emergencyKillSwitch,
          manual: s.isManualKillSwitch,
          reason: s.killSwitchReason,
          busy: s.isBusy,
        ),
      ),
    );
    if (!crisis.active) return const SizedBox.shrink();

    final theme = _MclashTheme.of(context);
    const coral = Color(0xFFEE8A82);
    final title = crisis.manual
        ? 'AI 手动断网测试生效中 · 已临时暂停 Claude / ChatGPT 联网'
        : 'AI 防封断网保护已自动开启 · 账号安全未暴露';
    final detail = crisis.manual
        ? '你的代理线路并未失效，微信与普通网页照常上网。点击右侧按钮即可 1 秒恢复 AI 正常使用。'
        : '${crisis.reason ?? "检测到线路异常波动"}（已自动拦截 AI 请求防止暴露真实 IP；可一键恢复或换新线路）。';

    return Container(
      key: const ValueKey('home-ai-killswitch-crisis-banner'),
      margin: margin,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      decoration: BoxDecoration(
        color: coral.withValues(alpha: theme.isDark ? 0.13 : 0.09),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: coral.withValues(alpha: 0.42)),
      ),
      child: Wrap(
        spacing: 12,
        runSpacing: 8,
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 620),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    color: theme.ink,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  detail,
                  style: TextStyle(
                    color: theme.soft,
                    fontSize: 11.5,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              MorewaterStateCapsule(
                key: const ValueKey('home-ai-killswitch-recover-btn'),
                label: '1 秒恢复 AI 联网',
                tone: MorewaterCapsuleTone.warn,
                busy: crisis.busy,
                showIndicator: false,
                onTap: crisis.busy
                    ? null
                    : () => ref
                          .read(aiShieldControllerProvider)
                          .disengageEmergencyKillSwitch(context: context),
              ),
              if (!crisis.manual) ...[
                const SizedBox(width: 8),
                MorewaterMicroPill(
                  label: '换新代理 ›',
                  accentColor: theme.sand,
                  onTap: () => showAiNodePickerSheet(
                    context,
                    ref,
                    initialTab: AiProxyReplaceTab.customProxy,
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

class _BoosterToggleButton extends StatelessWidget {
  final _MclashTheme theme;
  final bool enabled;
  final bool warning;
  final bool busy;
  final String activeLabel;
  final String inactiveLabel;
  final VoidCallback onTap;

  const _BoosterToggleButton({
    super.key,
    required this.theme,
    required this.enabled,
    this.warning = false,
    required this.busy,
    required this.activeLabel,
    required this.inactiveLabel,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return MorewaterStateCapsule(
      label: busy ? '处理中' : (enabled ? activeLabel : inactiveLabel),
      tone: warning
          ? MorewaterCapsuleTone.warn
          : (enabled ? MorewaterCapsuleTone.active : MorewaterCapsuleTone.idle),
      busy: busy,
      onTap: busy ? null : onTap,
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

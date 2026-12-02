import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:fl_clash/custom/ai_shield/ai_shield_models.dart';
import 'package:fl_clash/custom/ai_shield/ai_shield_provider.dart';
import 'package:fl_clash/custom/ai_shield/ai_shield_sidecar_stub.dart';
import 'package:fl_clash/custom/morewater_theme.dart';
import 'package:flutter/material.dart';

/// 3D 空间透视交互 · 实时矢量信号路由拓扑与物理摆臂熔断刀闸。
///
/// 性能纪律（对齐 Morewater §7）：
/// - 单一 `AnimationController` 驱动脉冲粒子与扫描水线；
/// - `RepaintBoundary` 严格隔离重绘，绝不连累外层布局；
/// - 尊重系统无障碍减弱动态效果设置，静止态自动降频。
class AiTopology3dStage extends StatefulWidget {
  final AiShieldLiveSummary summary;
  final AiCockpitComputedState cockpit;
  final AiHostProtectionSnapshot? host;
  final ValueChanged<AiShieldSubTab> onSelectTab;

  const AiTopology3dStage({
    super.key,
    required this.summary,
    required this.cockpit,
    required this.host,
    required this.onSelectTab,
  });

  @override
  State<AiTopology3dStage> createState() => _AiTopology3dStageState();
}

class _AiTopology3dStageState extends State<AiTopology3dStage>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  Offset _pointerTilt = Offset.zero;
  bool _enable3dTilt = true;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 5600),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncAnimation();
  }

  @override
  void didUpdateWidget(covariant AiTopology3dStage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.summary.enabled != widget.summary.enabled ||
        oldWidget.cockpit.circuitTripped != widget.cockpit.circuitTripped) {
      _syncAnimation();
    }
  }

  void _syncAnimation() {
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (reduceMotion) {
      _controller.stop();
      _controller.value = 0.35;
      return;
    }
    if (!_controller.isAnimating) {
      _controller.repeat();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  List<_TopoAppNode> _featuredApps() {
    final apps = widget.host?.protectedApps ?? const <AiProtectedAppStatus>[];
    if (apps.isEmpty) {
      return const [
        _TopoAppNode('Claude', true, '专道', 'ok'),
        _TopoAppNode('Codex', false, '待命', 'idle'),
        _TopoAppNode('Antigravity', true, '受护', 'ok'),
        _TopoAppNode('Cursor', false, '待命', 'idle'),
      ];
    }
    final preferredIds = ['claudeDesktop', 'codexApp', 'antigravity', 'cursor'];
    final picked = <_TopoAppNode>[];
    for (final id in preferredIds) {
      AiProtectedAppStatus? match;
      for (final a in apps) {
        if (a.id == id) {
          match = a;
          break;
        }
      }
      if (match != null) {
        final badge = !match.running
            ? '待命'
            : (match.sockets.everyday > 0
                  ? '串${match.sockets.everyday}'
                  : (match.sockets.dedicated > 0
                        ? '专${match.sockets.dedicated}'
                        : '${math.max(1, match.sockets.total)}连'));
        picked.add(
          _TopoAppNode(
            _shortName(match.displayName),
            match.running,
            badge,
            match.severity,
          ),
        );
      }
    }
    return picked;
  }

  String _shortName(String raw) {
    if (raw.contains('Claude')) return 'Claude';
    if (raw.contains('Codex')) return 'Codex';
    if (raw.contains('Antigravity')) return 'Antigravity';
    if (raw.contains('Cursor')) return 'Cursor';
    return raw;
  }

  Color _accentForLight(MorewaterTheme theme) {
    switch (widget.cockpit.light) {
      case AiTrafficLight.green:
        return theme.aqua;
      case AiTrafficLight.yellow:
        return theme.sand;
      case AiTrafficLight.red:
        return const Color(0xFFFF7A7A);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = MorewaterTheme.of(context);
    final accent = _accentForLight(theme);
    final tripped =
        widget.cockpit.circuitTripped || !widget.summary.enabled;
    final apps = _featuredApps();
    final purityLabel = widget.summary.purity?.tier.label ?? '待检';
    final consistentText = widget.summary.consistentCount != null
        ? '${widget.summary.consistentCount}/${widget.summary.totalDomains} 域同出口'
        : '6 大 AI 域待核验';
    final exitCode = tripped
        ? 'BLOCK'
        : (widget.summary.exitCountry?.toUpperCase() ?? 'US');
    final exitTitle = widget.cockpit.circuitTripped
        ? '熔断静默保护'
        : (!widget.summary.enabled
              ? '待开启专属出口'
              : '${exitCode == 'US' ? '美国' : exitCode} · 固定专线');

    return MouseRegion(
      onHover: (e) {
        if (!_enable3dTilt) return;
        final box = context.findRenderObject() as RenderBox?;
        if (box == null || !box.hasSize) return;
        final size = box.size;
        if (size.isEmpty) return;
        final nx = ((e.localPosition.dx / size.width) - 0.5) * 2.0;
        final ny = ((e.localPosition.dy / size.height) - 0.5) * 2.0;
        setState(() {
          _pointerTilt = Offset(nx.clamp(-1.0, 1.0), ny.clamp(-1.0, 1.0));
        });
      },
      onExit: (_) {
        if (_pointerTilt != Offset.zero) {
          setState(() => _pointerTilt = Offset.zero);
        }
      },
      child: TweenAnimationBuilder<Offset>(
        tween: Tween<Offset>(begin: Offset.zero, end: _pointerTilt),
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOutCubic,
        builder: (context, smoothTilt, child) {
          final matrix = Matrix4.identity()
            ..setEntry(3, 2, 0.00095)
            ..rotateX(_enable3dTilt ? -smoothTilt.dy * 0.075 : 0.0)
            ..rotateY(_enable3dTilt ? smoothTilt.dx * 0.095 : 0.0);
          return Transform(
            alignment: Alignment.center,
            transform: matrix,
            child: child,
          );
        },
        child: MorewaterPanel(
          deep: true,
          active: widget.summary.enabled && !widget.cockpit.circuitTripped,
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Stage Header (Wrap prevents overflow on narrow 380px windows)
              Wrap(
                spacing: 10,
                runSpacing: 6,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    '本机进程阵列',
                    style: TextStyle(
                      color: theme.muted,
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    '水线隔离闸与物理熔断刀闸',
                    style: TextStyle(
                      color: accent,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '远端固定出口 / 日常分流',
                        style: TextStyle(
                          color: theme.muted,
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(width: 8),
                      InkWell(
                        borderRadius: BorderRadius.circular(999),
                        onTap: () => setState(() {
                          _enable3dTilt = !_enable3dTilt;
                          if (!_enable3dTilt) _pointerTilt = Offset.zero;
                        }),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: _enable3dTilt
                                ? theme.glow.withValues(alpha: 0.14)
                                : theme.panel,
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(color: theme.line),
                          ),
                          child: Text(
                            _enable3dTilt ? '3D 视差已开' : '2D 平面',
                            style: TextStyle(
                              color: _enable3dTilt ? theme.glow : theme.muted,
                              fontSize: 10,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 10),
              // Interactive 3-Zone Spatial Canvas + Overlay Plates
              // Uses MediaQuery width instead of LayoutBuilder so IntrinsicHeight on >=860px wide rows never throws.
              Builder(
                builder: (context) {
                  final compactStage = MediaQuery.sizeOf(context).width < 760;
                  final stageStack = Stack(
                  children: [
                    Positioned.fill(
                      child: RepaintBoundary(
                        child: AnimatedBuilder(
                          animation: _controller,
                          builder: (context, _) {
                            return CustomPaint(
                              size: const Size(double.infinity, 204),
                              painter: _SpatialRoutingPainter(
                                phase: _controller.value,
                                tilt: _pointerTilt,
                                tripped: tripped,
                                circuitBroken: widget.cockpit.circuitTripped,
                                primaryColor: accent,
                                everydayColor: theme.glow,
                                lineColor: theme.line,
                                mutedColor: theme.muted,
                                apps: apps,
                              ),
                            );
                          },
                        ),
                      ),
                    ),
                    // Interactive Foreground 3-Column Nodes
                    Positioned.fill(
                      child: Row(
                        children: [
                          // Zone 01: 4 AI Apps + Everyday App Row
                          SizedBox(
                            width: 152,
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                for (final app in apps)
                                  _buildAppNodeTile(theme, app),
                                _buildEverydayLeftTile(theme),
                              ],
                            ),
                          ),
                          const Spacer(),
                          // Zone 02: Center Gate & Animated Physical Blade
                          SizedBox(
                            width: 216,
                            child: Column(
                              children: [
                                Expanded(
                                  child: InkWell(
                                    borderRadius: BorderRadius.circular(14),
                                    onTap: () => widget.onSelectTab(
                                      AiShieldSubTab.defenseChannels,
                                    ),
                                    child: Container(
                                      padding: const EdgeInsets.all(10),
                                      decoration: BoxDecoration(
                                        color: theme.panelActive.withValues(
                                          alpha: 0.90,
                                        ),
                                        borderRadius: BorderRadius.circular(14),
                                        border: Border.all(
                                          color: accent.withValues(alpha: 0.55),
                                          width: 1.2,
                                        ),
                                        boxShadow: [
                                          BoxShadow(
                                            color: accent.withValues(
                                              alpha: 0.14,
                                            ),
                                            blurRadius: 18,
                                            spreadRadius: -6,
                                          ),
                                        ],
                                      ),
                                      child: Column(
                                        mainAxisAlignment:
                                            MainAxisAlignment.spaceBetween,
                                        children: [
                                          Row(
                                            children: [
                                              Expanded(
                                                child: Text(
                                                  '专口 :${widget.summary.dedicatedPort}',
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: TextStyle(
                                                    color: theme.ink,
                                                    fontSize: 11.5,
                                                    fontWeight: FontWeight.w700,
                                                    fontFeatures: const [
                                                      ui.FontFeature.tabularFigures(),
                                                    ],
                                                  ),
                                                ),
                                              ),
                                              const SizedBox(width: 4),
                                              Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                      horizontal: 6,
                                                      vertical: 2,
                                                    ),
                                                decoration: BoxDecoration(
                                                  color: accent.withValues(
                                                    alpha: 0.16,
                                                  ),
                                                  borderRadius:
                                                      BorderRadius.circular(6),
                                                ),
                                                child: Text(
                                                  widget.cockpit.circuitTripped
                                                      ? '熔断拦截'
                                                      : (widget.summary.enabled
                                                            ? '禁 UDP 锁定'
                                                            : '待开启'),
                                                  style: TextStyle(
                                                    color: accent,
                                                    fontSize: 9.5,
                                                    fontWeight: FontWeight.w700,
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                          // Physical Circuit-Breaker Blade Graphic
                                          _PhysicalCircuitBlade(
                                            tripped: tripped,
                                            circuitBroken:
                                                widget.cockpit.circuitTripped,
                                            color: accent,
                                            theme: theme,
                                          ),
                                          // 3 Micro Protection Badges
                                          Row(
                                            children: [
                                              _microPill(
                                                theme: theme,
                                                label: Platform.isMacOS
                                                    ? '沙盒 ${widget.host?.installedWrappers.length ?? 0}/3'
                                                    : '专口硬锁',
                                                ok: Platform.isMacOS
                                                    ? widget
                                                              .host
                                                              ?.sandboxInstalled ==
                                                          true
                                                    : widget.summary.enabled,
                                              ),
                                              const SizedBox(width: 4),
                                              _microPill(
                                                theme: theme,
                                                label: widget.host == null
                                                    ? 'IPv6 待检'
                                                    : (widget
                                                                  .host!
                                                                  .ipv6EnabledCount ==
                                                              0
                                                          ? '无 IPv6 漏'
                                                          : 'IPv6 开'),
                                                ok:
                                                    widget.host != null &&
                                                    widget
                                                            .host!
                                                            .ipv6EnabledCount ==
                                                        0,
                                              ),
                                              const SizedBox(width: 4),
                                              _microPill(
                                                theme: theme,
                                                label: '防 QUIC',
                                                ok: widget
                                                    .summary
                                                    .dedicatedIngressEnabled,
                                              ),
                                            ],
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 8),
                                _buildEverydayCenterTile(theme),
                              ],
                            ),
                          ),
                          const Spacer(),
                          // Zone 03: Remote Fixed Exit + Domestic Direct Exit
                          SizedBox(
                            width: 158,
                            child: Column(
                              children: [
                                Expanded(
                                  child: InkWell(
                                    borderRadius: BorderRadius.circular(14),
                                    onTap: () => widget.onSelectTab(
                                      AiShieldSubTab.purityAudit,
                                    ),
                                    child: Container(
                                      padding: const EdgeInsets.all(10),
                                      decoration: BoxDecoration(
                                        color: theme.panel.withValues(
                                          alpha: 0.92,
                                        ),
                                        borderRadius: BorderRadius.circular(14),
                                        border: Border.all(
                                          color: accent.withValues(alpha: 0.42),
                                        ),
                                      ),
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        mainAxisAlignment:
                                            MainAxisAlignment.spaceBetween,
                                        children: [
                                          Row(
                                            children: [
                                              Expanded(
                                                child: Text(
                                                  exitTitle,
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: TextStyle(
                                                    color: theme.ink,
                                                    fontSize: 11.5,
                                                    fontWeight: FontWeight.w700,
                                                  ),
                                                ),
                                              ),
                                              Text(
                                                exitCode,
                                                style: TextStyle(
                                                  color: accent,
                                                  fontSize: 10.5,
                                                  fontWeight: FontWeight.w800,
                                                  fontFeatures: const [
                                                    ui.FontFeature.tabularFigures(),
                                                  ],
                                                ),
                                              ),
                                            ],
                                          ),
                                          Container(
                                            width: double.infinity,
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 8,
                                              vertical: 5,
                                            ),
                                            decoration: BoxDecoration(
                                              color: accent.withValues(
                                                alpha: 0.14,
                                              ),
                                              borderRadius:
                                                  BorderRadius.circular(8),
                                            ),
                                            child: Text(
                                              widget.cockpit.circuitTripped
                                                  ? '零直连回落保护中'
                                                  : '${widget.cockpit.dedicatedLatencyMs != null ? '${widget.cockpit.dedicatedLatencyMs} ms · ' : ''}净度 $purityLabel',
                                              textAlign: TextAlign.center,
                                              style: TextStyle(
                                                color: accent,
                                                fontSize: 10.5,
                                                fontWeight: FontWeight.w700,
                                                fontFeatures: const [
                                                  ui.FontFeature.tabularFigures(),
                                                ],
                                              ),
                                            ),
                                          ),
                                          Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                'Anthropic · OpenAI',
                                                style: TextStyle(
                                                  color: theme.soft,
                                                  fontSize: 10,
                                                  fontWeight: FontWeight.w600,
                                                ),
                                              ),
                                              const SizedBox(height: 2),
                                              Text(
                                                consistentText,
                                                style: TextStyle(
                                                  color: theme.muted,
                                                  fontSize: 9.5,
                                                  fontFeatures: const [
                                                    ui.FontFeature.tabularFigures(),
                                                  ],
                                                ),
                                              ),
                                            ],
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 8),
                                _buildEverydayRightTile(theme),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                );
                  if (compactStage) {
                    return FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: SizedBox(
                        width: 560,
                        height: 204,
                        child: stageStack,
                      ),
                    );
                  }
                  return SizedBox(height: 204, child: stageStack);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildAppNodeTile(MorewaterTheme theme, _TopoAppNode app) {
    final Color dotColor = !app.running
        ? theme.muted.withValues(alpha: 0.45)
        : (app.severity == 'bad'
              ? const Color(0xFFFF7A7A)
              : (app.severity == 'warn' ? theme.sand : theme.aqua));
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: () => widget.onSelectTab(AiShieldSubTab.appsLauncher),
      child: Container(
        height: 33,
        padding: const EdgeInsets.symmetric(horizontal: 9),
        decoration: BoxDecoration(
          color: theme.panel.withValues(alpha: 0.88),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: theme.line),
        ),
        child: Row(
          children: [
            Container(
              width: 6.5,
              height: 6.5,
              decoration: BoxDecoration(
                color: dotColor,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 7),
            Expanded(
              child: Text(
                app.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: app.running ? theme.ink : theme.soft,
                  fontSize: 11,
                  fontWeight: app.running ? FontWeight.w600 : FontWeight.w500,
                ),
              ),
            ),
            Text(
              app.badge,
              style: TextStyle(
                color: app.running ? dotColor : theme.muted,
                fontSize: 9.5,
                fontWeight: FontWeight.w700,
                fontFeatures: const [ui.FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEverydayLeftTile(MorewaterTheme theme) {
    return Container(
      height: 36,
      padding: const EdgeInsets.symmetric(horizontal: 9),
      decoration: BoxDecoration(
        color: theme.backgroundAlt.withValues(alpha: 0.72),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: theme.line),
      ),
      child: Row(
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(
              color: theme.glow,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 7),
          Expanded(
            child: Text(
              '浏览器 · 国内应用',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: theme.soft,
                fontSize: 10.5,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEverydayCenterTile(MorewaterTheme theme) {
    final everydayLeak = widget.cockpit.sockets.everyday;
    return Container(
      height: 36,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: theme.backgroundAlt.withValues(alpha: 0.72),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: everydayLeak > 0
              ? theme.sand.withValues(alpha: 0.6)
              : theme.line,
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(
              color: everydayLeak > 0 ? theme.sand : theme.glow,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              everydayLeak > 0
                  ? '发现 $everydayLeak 条 AI 连接串入日常口'
                  : '日常分流轨道 · 独立零干扰',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: everydayLeak > 0 ? theme.sand : theme.soft,
                fontSize: 10,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEverydayRightTile(MorewaterTheme theme) {
    return Container(
      height: 36,
      alignment: Alignment.centerLeft,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: theme.backgroundAlt.withValues(alpha: 0.72),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: theme.line),
      ),
      child: Text(
        '国内直连 · 原速不绕路',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: theme.soft,
          fontSize: 10,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  Widget _microPill({
    required MorewaterTheme theme,
    required String label,
    required bool ok,
  }) {
    final c = ok ? theme.aqua : theme.sand;
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 3),
        decoration: BoxDecoration(
          color: c.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(5),
        ),
        child: Text(
          label,
          textAlign: TextAlign.center,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: c,
            fontSize: 9,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}

class _PhysicalCircuitBlade extends StatelessWidget {
  final bool tripped;
  final bool circuitBroken;
  final Color color;
  final MorewaterTheme theme;

  const _PhysicalCircuitBlade({
    required this.tripped,
    required this.circuitBroken,
    required this.color,
    required this.theme,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 52,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: theme.background.withValues(alpha: 0.65),
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: theme.line),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          SizedBox(
            height: 26,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(
                  width: 20,
                  height: 1.8,
                  color: color.withValues(alpha: 0.65),
                ),
                Container(
                  width: 9,
                  height: 9,
                  decoration: BoxDecoration(
                    color: theme.panel,
                    shape: BoxShape.circle,
                    border: Border.all(color: color, width: 1.8),
                  ),
                ),
                SizedBox(
                  width: 58,
                  child: Stack(
                    alignment: Alignment.centerLeft,
                    clipBehavior: Clip.none,
                    children: [
                      if (tripped)
                        Positioned(
                          left: 10,
                          top: 10,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 5,
                              vertical: 1,
                            ),
                            decoration: BoxDecoration(
                              color: color.withValues(alpha: 0.16),
                              borderRadius: BorderRadius.circular(4),
                              border: Border.all(
                                color: color.withValues(alpha: 0.6),
                                width: 0.8,
                              ),
                            ),
                            child: Text(
                              circuitBroken ? 'BLOCK' : 'OPEN',
                              style: TextStyle(
                                color: color,
                                fontSize: 8,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ),
                      TweenAnimationBuilder<double>(
                        tween: Tween<double>(
                          begin: 0,
                          end: tripped ? -0.52 : 0.0,
                        ),
                        duration: const Duration(milliseconds: 340),
                        curve: Curves.easeOutBack,
                        builder: (context, angle, child) {
                          return Transform.rotate(
                            angle: angle,
                            alignment: Alignment.centerLeft,
                            child: child,
                          );
                        },
                        child: Container(
                          width: 56,
                          height: 3.5,
                          decoration: BoxDecoration(
                            color: color,
                            borderRadius: BorderRadius.circular(99),
                            boxShadow: [
                              BoxShadow(
                                color: color.withValues(alpha: 0.45),
                                blurRadius: 8,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  width: 9,
                  height: 9,
                  decoration: BoxDecoration(
                    color: theme.panel,
                    shape: BoxShape.circle,
                    border: Border.all(color: color, width: 1.8),
                  ),
                ),
                Container(
                  width: 20,
                  height: 1.8,
                  color: color.withValues(alpha: tripped ? 0.25 : 0.65),
                ),
              ],
            ),
          ),
          Text(
            circuitBroken
                ? '已弹开物理熔断闸 · 零直连回落'
                : (tripped ? '隔离闸待闭合 · 一键开启即接通' : '隔离刀闸已闭合 · 专道加密直达'),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: color,
              fontSize: 9.5,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _TopoAppNode {
  final String name;
  final bool running;
  final String badge;
  final String severity;

  const _TopoAppNode(this.name, this.running, this.badge, this.severity);
}

class _SpatialRoutingPainter extends CustomPainter {
  final double phase;
  final Offset tilt;
  final bool tripped;
  final bool circuitBroken;
  final Color primaryColor;
  final Color everydayColor;
  final Color lineColor;
  final Color mutedColor;
  final List<_TopoAppNode> apps;

  const _SpatialRoutingPainter({
    required this.phase,
    required this.tilt,
    required this.tripped,
    required this.circuitBroken,
    required this.primaryColor,
    required this.everydayColor,
    required this.lineColor,
    required this.mutedColor,
    required this.apps,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;

    // 1. Isometric Depth Dot Matrix (shifts subtly with 3D parallax)
    final gridPaint = Paint()..color = mutedColor.withValues(alpha: 0.16);
    final parallaxX = tilt.dx * 4.0;
    final parallaxY = tilt.dy * 3.0;
    for (double y = 12; y < size.height; y += 18) {
      for (double x = 160; x < size.width - 160; x += 18) {
        canvas.drawCircle(
          Offset(x + parallaxX, y + parallaxY),
          0.85,
          gridPaint,
        );
      }
    }

    const leftX = 152.0;
    const centerW = 216.0;
    final gateLeftX = (size.width - centerW) / 2.0;
    final gateRightX = gateLeftX + centerW;
    final rightX = size.width - 158.0;
    final gateMidY = (size.height - 44.0) * 0.5;
    final everydayY = size.height - 18.0;

    // 2. 4 S-Curve Signal Conduits from Local Apps -> Gate
    final appYs = <double>[16.5, 56.5, 96.5, 136.5];
    for (var i = 0; i < appYs.length; i++) {
      final y = appYs[i];
      final app = i < apps.length ? apps[i] : null;
      final active = app?.running ?? false;
      final wireColor = !active
          ? mutedColor.withValues(alpha: 0.24)
          : (app?.severity == 'warn' ? const Color(0xFFD0B98A) : primaryColor);

      final path = Path()
        ..moveTo(leftX, y)
        ..cubicTo(
          leftX + (gateLeftX - leftX) * 0.48,
          y,
          leftX + (gateLeftX - leftX) * 0.52,
          gateMidY,
          gateLeftX,
          gateMidY,
        );

      canvas.drawPath(
        path,
        Paint()
          ..color = wireColor.withValues(alpha: active ? 0.42 : 0.22)
          ..style = PaintingStyle.stroke
          ..strokeWidth = active ? 1.8 : 1.2,
      );

      if (active && !tripped) {
        _drawFlowBeadOnCubic(
          canvas: canvas,
          p0: Offset(leftX, y),
          p1: Offset(leftX + (gateLeftX - leftX) * 0.48, y),
          p2: Offset(leftX + (gateLeftX - leftX) * 0.52, gateMidY),
          p3: Offset(gateLeftX, gateMidY),
          t: (phase + i * 0.23) % 1.0,
          color: wireColor,
        );
      }
    }

    // 3. Armored Dedicated Trunk from Gate -> Fixed Overseas Exit
    final trunkStart = Offset(gateRightX, gateMidY);
    final trunkEnd = Offset(rightX, gateMidY);
    if (tripped) {
      _drawDashedLine(
        canvas,
        trunkStart,
        trunkEnd,
        Paint()
          ..color = primaryColor.withValues(alpha: 0.55)
          ..strokeWidth = 1.8,
        dash: 5,
        gap: 5,
      );
    } else {
      canvas.drawLine(
        trunkStart,
        trunkEnd,
        Paint()
          ..color = primaryColor.withValues(alpha: 0.48)
          ..strokeWidth = 2.4
          ..strokeCap = StrokeCap.round,
      );
      for (final offset in [0.0, 0.5]) {
        final t = (phase * 1.4 + offset) % 1.0;
        final bx = ui.lerpDouble(trunkStart.dx, trunkEnd.dx, t)!;
        canvas.drawCircle(
          Offset(bx, gateMidY),
          3.2,
          Paint()..color = primaryColor,
        );
        canvas.drawCircle(
          Offset(bx, gateMidY),
          7.0,
          Paint()..color = primaryColor.withValues(alpha: 0.22),
        );
      }
    }

    // 4. Independent Everyday Bottom Track
    final evPaint = Paint()
      ..color = everydayColor.withValues(alpha: 0.36)
      ..strokeWidth = 1.3;
    _drawDashedLine(
      canvas,
      Offset(leftX, everydayY),
      Offset(gateLeftX, everydayY),
      evPaint,
      dash: 4,
      gap: 4,
    );
    _drawDashedLine(
      canvas,
      Offset(gateRightX, everydayY),
      Offset(rightX, everydayY),
      evPaint,
      dash: 4,
      gap: 4,
    );

    // 5. Calm Waterline Scan Hairline across Center Corridor
    if (!circuitBroken) {
      final scanX = ui.lerpDouble(leftX + 8, rightX - 8, phase)!;
      final scanShader = ui.Gradient.linear(
        Offset(scanX, 8),
        Offset(scanX, size.height - 46),
        [
          primaryColor.withValues(alpha: 0.0),
          primaryColor.withValues(alpha: tripped ? 0.16 : 0.32),
          primaryColor.withValues(alpha: 0.0),
        ],
        const [0.0, 0.5, 1.0],
      );
      canvas.drawLine(
        Offset(scanX, 8),
        Offset(scanX, size.height - 46),
        Paint()
          ..shader = scanShader
          ..strokeWidth = 1.3,
      );
    }
  }

  void _drawFlowBeadOnCubic({
    required Canvas canvas,
    required Offset p0,
    required Offset p1,
    required Offset p2,
    required Offset p3,
    required double t,
    required Color color,
  }) {
    final u = 1.0 - t;
    final tt = t * t;
    final uu = u * u;
    final uuu = uu * u;
    final ttt = tt * t;
    final x =
        uuu * p0.dx + 3 * uu * t * p1.dx + 3 * u * tt * p2.dx + ttt * p3.dx;
    final y =
        uuu * p0.dy + 3 * uu * t * p1.dy + 3 * u * tt * p2.dy + ttt * p3.dy;
    final pt = Offset(x, y);
    canvas.drawCircle(pt, 5.5, Paint()..color = color.withValues(alpha: 0.22));
    canvas.drawCircle(pt, 2.6, Paint()..color = color);
  }

  void _drawDashedLine(
    Canvas canvas,
    Offset start,
    Offset end,
    Paint paint, {
    required double dash,
    required double gap,
  }) {
    final dx = end.dx - start.dx;
    final dy = end.dy - start.dy;
    final dist = math.sqrt(dx * dx + dy * dy);
    if (dist <= 0) return;
    final ux = dx / dist;
    final uy = dy / dist;
    var cur = 0.0;
    while (cur < dist) {
      final segEnd = math.min(cur + dash, dist);
      canvas.drawLine(
        Offset(start.dx + ux * cur, start.dy + uy * cur),
        Offset(start.dx + ux * segEnd, start.dy + uy * segEnd),
        paint,
      );
      cur += dash + gap;
    }
  }

  @override
  bool shouldRepaint(covariant _SpatialRoutingPainter oldDelegate) {
    return oldDelegate.phase != phase ||
        oldDelegate.tilt != tilt ||
        oldDelegate.tripped != tripped ||
        oldDelegate.circuitBroken != circuitBroken ||
        oldDelegate.primaryColor != primaryColor;
  }
}

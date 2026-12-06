import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:fl_clash/common/common.dart';
import 'package:flutter/material.dart';

/// Morewater「深渊静谧 / Abyss Still」统一水系设计系统 Token。
/// 供新手首页 (`beginner_home.dart`) 与「AI 护航」一级页签 (`ai_shield_view.dart`) 共享同源色板与材质。
class MorewaterTheme {
  final Color background;
  final Color backgroundAlt;
  final Color panel;
  final Color panelDeep;
  final Color panelActive;
  final Color ink;
  final Color soft;
  final Color muted;
  final Color line;
  final Color glow;
  final Color aqua;
  final Color sand;
  final bool isDark;
  final bool obsidian;

  const MorewaterTheme({
    required this.background,
    required this.backgroundAlt,
    required this.panel,
    required this.panelDeep,
    required this.panelActive,
    required this.ink,
    required this.soft,
    required this.muted,
    required this.line,
    required this.glow,
    required this.aqua,
    required this.sand,
    required this.isDark,
    this.obsidian = false,
  });

  static MorewaterTheme of(BuildContext context) {
    final scoped = MorewaterScope.maybeOf(context);
    if (scoped != null) return scoped;
    final colorScheme = context.colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    if (isDark) {
      return MorewaterTheme(
        background: const Color(0xFF040A0F),
        backgroundAlt: const Color(0xFF081820),
        panel: const Color(0xFF0B1C24).opacity80,
        panelDeep: const Color(0xFF07151C).opacity80,
        panelActive: const Color(0xFF0E2A33).opacity80,
        ink: const Color(0xFFF3F1EA),
        soft: const Color(0xFFC9C2B5),
        muted: const Color(0xFF7E8C88),
        line: const Color(0xFF9FE8FF).opacity12,
        glow: const Color(0xFF65D7FF),
        aqua: const Color(0xFFA7ECDB),
        sand: const Color(0xFFD0B98A),
        isDark: true,
      );
    }
    return MorewaterTheme(
      background: const Color(0xFFF7F7F2),
      backgroundAlt: const Color(0xFFEFEFEB),
      panel: Colors.white.opacity80,
      panelDeep: const Color(0xFFEEF6F6).opacity80,
      panelActive: const Color(0xFFE5F7F8),
      ink: const Color(0xFF151713),
      soft: const Color(0xFF4E5B55),
      muted: const Color(0xFF748078),
      line: const Color(0xFF151713).opacity12,
      glow: colorScheme.primary,
      aqua: const Color(0xFF3BB8C8),
      sand: const Color(0xFFB99D62),
      isDark: false,
    );
  }

  /// 供「AI 护航」内页专用的无青渍深空墨岩色板（保持首页水流色板 100% 独立不变）。
  static MorewaterTheme obsidianOf(BuildContext context) {
    final colorScheme = context.colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    if (isDark) {
      return MorewaterTheme(
        background: const Color(0xFF070A0D),
        backgroundAlt: const Color(0xFF080B0F),
        panel: const Color(0xFF0C1015),
        panelDeep: const Color(0xFF090C10),
        panelActive: const Color(0xFF121820),
        ink: const Color(0xFFF2F1EC),
        soft: const Color(0xFFC8CACF),
        muted: const Color(0xFFA4AAB6),
        line: Colors.white.withValues(alpha: 0.075),
        glow: const Color(0xFF65D7FF),
        aqua: const Color(0xFFA7ECDB),
        sand: const Color(0xFFD0B98A),
        isDark: true,
        obsidian: true,
      );
    }
    return MorewaterTheme(
      background: const Color(0xFFF6F6F3),
      backgroundAlt: const Color(0xFFEFEFEC),
      panel: Colors.white,
      panelDeep: const Color(0xFFF2F3F5),
      panelActive: const Color(0xFFEAECEF),
      ink: const Color(0xFF15171A),
      soft: const Color(0xFF4B5058),
      muted: const Color(0xFF727882),
      line: const Color(0xFF15171A).withValues(alpha: 0.09),
      glow: colorScheme.primary,
      aqua: const Color(0xFF2FA4B5),
      sand: const Color(0xFFB3965A),
      isDark: false,
      obsidian: true,
    );
  }
}

/// 局部色板作用域（如让 `AiShieldView` 切换为无青渍深空墨岩色，而完全不影响首页）。
class MorewaterScope extends InheritedWidget {
  final MorewaterTheme theme;

  const MorewaterScope({
    super.key,
    required this.theme,
    required super.child,
  });

  static MorewaterTheme? maybeOf(BuildContext context) {
    return context.dependOnInheritedWidgetOfExactType<MorewaterScope>()?.theme;
  }

  @override
  bool updateShouldNotify(covariant MorewaterScope oldWidget) {
    return oldWidget.theme.isDark != theme.isDark ||
        oldWidget.theme.obsidian != theme.obsidian ||
        oldWidget.theme.background != theme.background;
  }
}

/// 顶亮 -> 底暗深海垂直三层渐变底面（`obsidian` 模式下取消顶部青色渲染）。
class MorewaterSurface extends StatelessWidget {
  final Widget child;

  const MorewaterSurface({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    final theme = MorewaterTheme.of(context);
    if (theme.obsidian) {
      return DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [theme.backgroundAlt, theme.background],
          ),
        ),
        child: child,
      );
    }
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color.lerp(theme.backgroundAlt, theme.glow, theme.isDark ? 0.08 : 0.04)!,
            theme.backgroundAlt,
            theme.background,
          ],
          stops: const [0.0, 0.36, 1.0],
        ),
      ),
      child: child,
    );
  }
}

/// 卡片面板（支持默认 `panel`、深潜 `deep`、选中 `active` 三档层级）。
class MorewaterPanel extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final bool deep;
  final bool active;
  final double radius;

  const MorewaterPanel({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.deep = false,
    this.active = false,
    this.radius = 20,
  });

  @override
  Widget build(BuildContext context) {
    final theme = MorewaterTheme.of(context);
    final fill = active
        ? theme.panelActive
        : (deep ? theme.panelDeep : theme.panel);
    final border = theme.obsidian
        ? (active && theme.isDark
              ? Colors.white.withValues(alpha: 0.13)
              : theme.line)
        : (active ? theme.glow.withValues(alpha: 0.48) : theme.line);
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: fill,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: border, width: 1),
        boxShadow: [
          if (theme.obsidian && theme.isDark)
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.32),
              blurRadius: 28,
              offset: const Offset(0, 10),
            )
          else if (active)
            BoxShadow(
              color: theme.glow.withValues(alpha: 0.12),
              blurRadius: 22,
              spreadRadius: -8,
              offset: const Offset(0, 6),
            ),
        ],
      ),
      child: child,
    );
  }
}

/// 兼容 `NavigationItem.icon` (`Icon` 类型约束) 的自绘水系护航盾包装组件。
class MorewaterShieldIcon extends Icon {
  const MorewaterShieldIcon({super.key, super.size = 22, super.color})
    : super(null);

  @override
  Widget build(BuildContext context) {
    return MorewaterShieldGlyph(size: size ?? 22, color: color);
  }
}

/// 自绘水系护航盾线框图标（零 emoji，带波纹水线与暖金签名微点，适配左侧导航与页面标题）。
class MorewaterShieldGlyph extends StatelessWidget {
  final double size;
  final Color? color;
  final bool active;

  const MorewaterShieldGlyph({
    super.key,
    this.size = 22,
    this.color,
    this.active = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = MorewaterTheme.of(context);
    final stroke = color ?? IconTheme.of(context).color ?? theme.ink;
    return RepaintBoundary(
      child: CustomPaint(
        size: Size.square(size),
        painter: _MorewaterShieldGlyphPainter(
          stroke: stroke,
          aqua: theme.aqua,
          sand: theme.sand,
          active: active,
        ),
      ),
    );
  }
}

class _MorewaterShieldGlyphPainter extends CustomPainter {
  final Color stroke;
  final Color aqua;
  final Color sand;
  final bool active;

  const _MorewaterShieldGlyphPainter({
    required this.stroke,
    required this.aqua,
    required this.sand,
    required this.active,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final w = size.width;
    final h = size.height;
    final sw = math.max(1.4, w * 0.075);

    // 1) 圆润流体盾廓
    final shield = Path()
      ..moveTo(w * 0.50, h * 0.10)
      ..cubicTo(w * 0.68, h * 0.14, w * 0.84, h * 0.17, w * 0.86, h * 0.24)
      ..cubicTo(w * 0.87, h * 0.55, w * 0.74, h * 0.78, w * 0.50, h * 0.90)
      ..cubicTo(w * 0.26, h * 0.78, w * 0.13, h * 0.55, w * 0.14, h * 0.24)
      ..cubicTo(w * 0.16, h * 0.17, w * 0.32, h * 0.14, w * 0.50, h * 0.10)
      ..close();

    if (active) {
      canvas.drawPath(
        shield,
        Paint()
          ..shader = ui.Gradient.linear(
            Offset(0, h * 0.90),
            Offset(0, h * 0.35),
            [stroke.withValues(alpha: 0.20), stroke.withValues(alpha: 0.0)],
          ),
      );
    }

    canvas.drawPath(
      shield,
      Paint()
        ..color = stroke
        ..style = PaintingStyle.stroke
        ..strokeWidth = sw
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round,
    );

    // 2) 盾内横向流动水线
    final wave = Path()
      ..moveTo(w * 0.27, h * 0.54)
      ..cubicTo(w * 0.39, h * 0.46, w * 0.61, h * 0.62, w * 0.73, h * 0.52);
    canvas.drawPath(
      wave,
      Paint()
        ..color = active ? aqua : stroke.withValues(alpha: 0.82)
        ..style = PaintingStyle.stroke
        ..strokeWidth = sw * 0.88
        ..strokeCap = StrokeCap.round,
    );

    // 3) Morewater 共享签名暖金微点
    canvas.drawCircle(
      Offset(w * 0.50, h * 0.34),
      math.max(1.3, w * 0.065),
      Paint()..color = sand.withValues(alpha: active ? 0.95 : 0.78),
    );
  }

  @override
  bool shouldRepaint(covariant _MorewaterShieldGlyphPainter oldDelegate) {
    return oldDelegate.stroke != stroke ||
        oldDelegate.aqua != aqua ||
        oldDelegate.sand != sand ||
        oldDelegate.active != active;
  }
}

/// 低开销水光微脉冲状态点（单 Ticker 隔离于 RepaintBoundary，尊重系统无障碍动画降级）。
class MorewaterPulseDot extends StatefulWidget {
  final Color color;
  final bool pulsing;
  final bool sweeping;
  final double size;

  const MorewaterPulseDot({
    super.key,
    required this.color,
    this.pulsing = true,
    this.sweeping = false,
    this.size = 8,
  });

  @override
  State<MorewaterPulseDot> createState() => _MorewaterPulseDotState();
}

class _MorewaterPulseDotState extends State<MorewaterPulseDot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: Duration(milliseconds: widget.sweeping ? 1100 : 2600),
    );
    ambientMotionActiveNotifier.addListener(_syncTicker);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncTicker();
  }

  @override
  void didUpdateWidget(covariant MorewaterPulseDot oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.sweeping != widget.sweeping) {
      _controller.duration = Duration(
        milliseconds: widget.sweeping ? 1100 : 2600,
      );
    }
    _syncTicker();
  }

  void _syncTicker() {
    if (!mounted) return;
    final disableAnimations =
        MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final ambientActive = ambientMotionActiveNotifier.value;
    if (!disableAnimations &&
        ambientActive &&
        (widget.pulsing || widget.sweeping)) {
      if (!_controller.isAnimating) {
        _controller.repeat();
      }
    } else {
      _controller.stop();
      _controller.value = 0.5;
    }
  }

  @override
  void dispose() {
    ambientMotionActiveNotifier.removeListener(_syncTicker);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final disableAnimations =
        MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _controller,
        builder: (_, _) {
          final rawT = disableAnimations ? 0.5 : _controller.value;
          final t = (rawT * 40).round() / 40.0;
          final breath = 0.5 + 0.5 * math.sin(t * math.pi * 2);
          final haloRadius = widget.size * (0.72 + 0.45 * breath);
          return SizedBox.square(
            dimension: widget.size * 1.9,
            child: CustomPaint(
              painter: _MorewaterPulseDotPainter(
                color: widget.color,
                coreRadius: widget.size * 0.44,
                haloRadius: haloRadius,
                haloAlpha: (0.14 + 0.24 * breath).clamp(0.0, 1.0),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _MorewaterPulseDotPainter extends CustomPainter {
  final Color color;
  final double coreRadius;
  final double haloRadius;
  final double haloAlpha;

  const _MorewaterPulseDotPainter({
    required this.color,
    required this.coreRadius,
    required this.haloRadius,
    required this.haloAlpha,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final center = Offset(size.width / 2, size.height / 2);
    canvas.drawCircle(
      center,
      haloRadius,
      Paint()
        ..color = color.withValues(alpha: haloAlpha)
        ..maskFilter = const ui.MaskFilter.blur(ui.BlurStyle.normal, 2.2),
    );
    canvas.drawCircle(center, coreRadius, Paint()..color = color);
  }

  @override
  bool shouldRepaint(covariant _MorewaterPulseDotPainter oldDelegate) {
    return oldDelegate.color != color ||
        oldDelegate.haloRadius != haloRadius ||
        oldDelegate.haloAlpha != haloAlpha;
  }
}

String morewaterCountryLabel(String? code) {
  final upper = code?.trim().toUpperCase();
  if (upper == null || upper.isEmpty) return '待定';
  return upper;
}

/// 统一全站三态状态胶囊语义：
/// - [idle]: 未开启静默态（空心细环 + 深潜暗底，绝不误亮绿灯）
/// - [active]: 激活注水态（冰青实心光点 + 冷青墨底 + 冰青细边）
/// - [aqua]: 平稳健康态（海沫绿实心光点 + 深海青绿底）
/// - [warn]: 待处理提醒态（暖沙金实心光点 + 暖沙金细边）
enum MorewaterCapsuleTone { idle, active, aqua, warn }

/// 全站统一规格的状态微交互胶囊（悬停 -1px 阻尼微抬 + 细边提亮，点击微缩回弹）。
class MorewaterStateCapsule extends StatefulWidget {
  final String label;
  final MorewaterCapsuleTone tone;
  final VoidCallback? onTap;
  final bool busy;
  final bool showIndicator;
  final EdgeInsetsGeometry padding;

  const MorewaterStateCapsule({
    super.key,
    required this.label,
    this.tone = MorewaterCapsuleTone.idle,
    this.onTap,
    this.busy = false,
    this.showIndicator = true,
    this.padding = const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
  });

  @override
  State<MorewaterStateCapsule> createState() => _MorewaterStateCapsuleState();
}

class _MorewaterStateCapsuleState extends State<MorewaterStateCapsule> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final theme = MorewaterTheme.of(context);
    final sand = theme.isDark ? const Color(0xFFE6CFA0) : theme.sand;

    final (Color bg, Color border, Color fg, Color? dotFill, Color dotBorder) =
        theme.obsidian && theme.isDark
        ? switch (widget.tone) {
            MorewaterCapsuleTone.active => (
              const Color(0xFF121820),
              Colors.white.withValues(alpha: 0.16),
              theme.ink,
              theme.glow,
              theme.glow,
            ),
            MorewaterCapsuleTone.aqua => (
              const Color(0xFF10151C),
              Colors.white.withValues(alpha: 0.12),
              theme.soft,
              theme.aqua,
              theme.aqua,
            ),
            MorewaterCapsuleTone.warn => (
              const Color(0xFF171410),
              sand.withValues(alpha: 0.40),
              sand,
              sand,
              sand,
            ),
            MorewaterCapsuleTone.idle => (
              _hovered ? const Color(0xFF121820) : const Color(0xFF0C1015),
              _hovered ? Colors.white.withValues(alpha: 0.16) : theme.line,
              _hovered ? theme.ink : theme.soft,
              null,
              theme.muted.withValues(alpha: 0.62),
            ),
          }
        : switch (widget.tone) {
            MorewaterCapsuleTone.active => (
              theme.isDark ? const Color(0xFF0D2935) : theme.panelActive,
              theme.glow.withValues(alpha: 0.58),
              theme.glow,
              theme.glow,
              theme.glow,
            ),
            MorewaterCapsuleTone.aqua => (
              theme.isDark ? const Color(0xFF0A2326) : theme.panelActive,
              theme.aqua.withValues(alpha: 0.44),
              theme.aqua,
              theme.aqua,
              theme.aqua,
            ),
            MorewaterCapsuleTone.warn => (
              theme.isDark
                  ? const Color(0xFF1A1E1B)
                  : sand.withValues(alpha: 0.14),
              sand.withValues(alpha: 0.54),
              sand,
              sand,
              sand,
            ),
            MorewaterCapsuleTone.idle => (
              _hovered
                  ? (theme.isDark ? const Color(0xFF0A202B) : theme.panelActive)
                  : (theme.isDark ? const Color(0xFF050F16) : theme.panelDeep),
              _hovered ? theme.glow.withValues(alpha: 0.38) : theme.line,
              _hovered ? theme.ink : theme.soft,
              null,
              theme.muted.withValues(alpha: 0.62),
            ),
          };

    final interactive = widget.onTap != null && !widget.busy;
    final dy = interactive && _hovered && !_pressed ? -1.0 : 0.0;
    final scale = interactive && _pressed ? 0.98 : 1.0;

    return MouseRegion(
      cursor: interactive ? SystemMouseCursors.click : SystemMouseCursors.basic,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() {
        _hovered = false;
        _pressed = false;
      }),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: interactive ? (_) => setState(() => _pressed = true) : null,
        onTapUp: interactive ? (_) => setState(() => _pressed = false) : null,
        onTapCancel: interactive
            ? () => setState(() => _pressed = false)
            : null,
        onTap: interactive ? widget.onTap : null,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          transform: Matrix4.identity()
            ..translateByDouble(0.0, dy, 0.0, 1.0)
            ..scaleByDouble(scale, scale, 1.0, 1.0),
          transformAlignment: Alignment.center,
          padding: widget.padding,
          decoration: ShapeDecoration(
            color: bg,
            shape: StadiumBorder(side: BorderSide(color: border, width: 1)),
            shadows: [
              if (widget.tone == MorewaterCapsuleTone.active && theme.isDark)
                BoxShadow(
                  color: theme.glow.withValues(alpha: 0.12),
                  blurRadius: 14,
                  offset: const Offset(0, 3),
                ),
            ],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (widget.busy) ...[
                SizedBox.square(
                  dimension: 10,
                  child: CircularProgressIndicator(
                    strokeWidth: 1.6,
                    color: fg,
                  ),
                ),
                const SizedBox(width: 7),
              ] else if (widget.showIndicator) ...[
                AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  width: 7.5,
                  height: 7.5,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: dotFill ?? Colors.transparent,
                    border: Border.all(color: dotBorder, width: 1.4),
                    boxShadow: [
                      if (dotFill != null)
                        BoxShadow(
                          color: dotFill.withValues(alpha: 0.65),
                          blurRadius: 6,
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 7),
              ],
              Flexible(
                child: Text(
                  widget.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: fg,
                    fontSize: 11.5,
                    fontWeight: widget.tone == MorewaterCapsuleTone.idle
                        ? FontWeight.w600
                        : FontWeight.w700,
                    letterSpacing: -0.1,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 选线胶囊槽内的全圆角国家/地区徽标（JP / US / AUTO）。
class MorewaterCountryPill extends StatelessWidget {
  final String code;
  final MorewaterCapsuleTone tone;

  const MorewaterCountryPill({
    super.key,
    required this.code,
    this.tone = MorewaterCapsuleTone.active,
  });

  @override
  Widget build(BuildContext context) {
    final theme = MorewaterTheme.of(context);
    final sand = theme.isDark ? const Color(0xFFE6CFA0) : theme.sand;
    final (Color bg, Color border, Color fg) = switch (tone) {
      MorewaterCapsuleTone.warn => (
        sand.withValues(alpha: 0.13),
        sand.withValues(alpha: 0.40),
        sand,
      ),
      MorewaterCapsuleTone.idle => (
        theme.muted.withValues(alpha: 0.08),
        theme.line,
        theme.muted,
      ),
      MorewaterCapsuleTone.aqua => (
        theme.aqua.withValues(alpha: 0.12),
        theme.aqua.withValues(alpha: 0.34),
        theme.aqua,
      ),
      MorewaterCapsuleTone.active => (
        theme.glow.withValues(alpha: 0.13),
        theme.glow.withValues(alpha: 0.32),
        theme.glow,
      ),
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: ShapeDecoration(
        color: bg,
        shape: StadiumBorder(side: BorderSide(color: border)),
      ),
      child: Text(
        code,
        style: TextStyle(
          color: fg,
          fontSize: 11,
          fontWeight: FontWeight.w800,
          fontFeatures: const [ui.FontFeature.tabularFigures()],
        ),
      ),
    );
  }
}

/// 选线胶囊槽右侧统一的全圆角微交互胶囊（测速 / 换家宽 › / 换地区 ›）。
class MorewaterMicroPill extends StatefulWidget {
  final String label;
  final VoidCallback? onTap;
  final Color? accentColor;

  const MorewaterMicroPill({
    super.key,
    required this.label,
    this.onTap,
    this.accentColor,
  });

  @override
  State<MorewaterMicroPill> createState() => _MorewaterMicroPillState();
}

class _MorewaterMicroPillState extends State<MorewaterMicroPill> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final theme = MorewaterTheme.of(context);
    final enabled = widget.onTap != null;
    final fg = !enabled
        ? theme.muted
        : (_hovered ? (widget.accentColor ?? theme.glow) : theme.soft);
    return MouseRegion(
      cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          curve: Curves.easeOutCubic,
          transform: Matrix4.translationValues(
            0,
            enabled && _hovered ? -1.0 : 0.0,
            0,
          ),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: ShapeDecoration(
            color: _hovered
                ? (theme.isDark ? const Color(0xFF11303E) : theme.panelActive)
                : (theme.isDark
                      ? const Color(0xFF0C232E)
                      : theme.panel),
            shape: StadiumBorder(
              side: BorderSide(
                color: _hovered
                    ? (widget.accentColor ?? theme.glow).withValues(alpha: 0.42)
                    : theme.line,
              ),
            ),
          ),
          child: Text(
            widget.label,
            style: TextStyle(
              color: fg,
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ),
    );
  }
}

/// 三大板块共享的全圆角深潜选线胶囊槽（主控舱、AI 护航卡、流媒体卡统一造型）。
class MorewaterRouteBar extends StatefulWidget {
  final String countryCode;
  final MorewaterCapsuleTone countryTone;
  final String title;
  final String? trailingMeta;
  final Color? trailingMetaColor;
  final VoidCallback? onTapMain;
  final Widget? trailingAction;

  const MorewaterRouteBar({
    super.key,
    required this.countryCode,
    this.countryTone = MorewaterCapsuleTone.active,
    required this.title,
    this.trailingMeta,
    this.trailingMetaColor,
    this.onTapMain,
    this.trailingAction,
  });

  @override
  State<MorewaterRouteBar> createState() => _MorewaterRouteBarState();
}

class _MorewaterRouteBarState extends State<MorewaterRouteBar> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final theme = MorewaterTheme.of(context);
    return MouseRegion(
      cursor: widget.onTapMain != null
          ? SystemMouseCursors.click
          : SystemMouseCursors.basic,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTapMain,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          padding: const EdgeInsets.fromLTRB(9, 6, 7, 6),
          decoration: ShapeDecoration(
            color: _hovered
                ? (theme.isDark
                      ? const Color(0xFF0A1D27).withValues(alpha: 0.92)
                      : theme.panelActive)
                : (theme.isDark
                      ? const Color(0xFF050F16).withValues(alpha: 0.84)
                      : theme.panelDeep),
            shape: StadiumBorder(
              side: BorderSide(
                color: _hovered
                    ? theme.glow.withValues(alpha: 0.38)
                    : theme.line,
              ),
            ),
          ),
          child: Row(
            children: [
              MorewaterCountryPill(
                code: widget.countryCode,
                tone: widget.countryTone,
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Row(
                  children: [
                    Flexible(
                      child: Text(
                        widget.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: theme.ink,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    if (widget.trailingMeta != null &&
                        widget.trailingMeta!.isNotEmpty) ...[
                      const SizedBox(width: 7),
                      Text(
                        widget.trailingMeta!,
                        maxLines: 1,
                        style: TextStyle(
                          color: widget.trailingMetaColor ?? theme.aqua,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          fontFeatures: const [ui.FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (widget.trailingAction != null) ...[
                const SizedBox(width: 8),
                widget.trailingAction!,
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// 唯一视觉焦点主操作冰青胶囊按钮（支持未连接冰青高光与已连接深海激活两态）。
class MorewaterPrimaryCta extends StatefulWidget {
  final String label;
  final IconData? icon;
  final bool activeConnected;
  final bool busy;
  final VoidCallback? onTap;
  final EdgeInsetsGeometry padding;
  final double height;

  const MorewaterPrimaryCta({
    super.key,
    required this.label,
    this.icon,
    this.activeConnected = false,
    this.busy = false,
    this.onTap,
    this.padding = const EdgeInsets.symmetric(horizontal: 22),
    this.height = 42,
  });

  @override
  State<MorewaterPrimaryCta> createState() => _MorewaterPrimaryCtaState();
}

class _MorewaterPrimaryCtaState extends State<MorewaterPrimaryCta> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final theme = MorewaterTheme.of(context);
    final enabled = widget.onTap != null && !widget.busy;
    final fg = !enabled
        ? theme.muted
        : (widget.activeConnected ? theme.glow : const Color(0xFF04131A));

    return MouseRegion(
      cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: enabled ? widget.onTap : null,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          height: widget.height,
          padding: widget.padding,
          transform: Matrix4.translationValues(
            0,
            enabled && _hovered ? -1.0 : 0.0,
            0,
          ),
          decoration: ShapeDecoration(
            shape: StadiumBorder(
              side: widget.activeConnected
                  ? BorderSide(color: theme.glow.withValues(alpha: 0.58))
                  : BorderSide.none,
            ),
            gradient: !enabled || widget.activeConnected
                ? null
                : const LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [Color(0xFF80E2FF), Color(0xFF52C6F7)],
                  ),
            color: !enabled
                ? theme.panelDeep
                : (widget.activeConnected
                      ? (theme.isDark
                            ? const Color(0xFF0D2935)
                            : theme.panelActive)
                      : null),
            shadows: [
              if (enabled && !widget.activeConnected)
                BoxShadow(
                  color: theme.glow.withValues(alpha: _hovered ? 0.34 : 0.24),
                  blurRadius: _hovered ? 26 : 20,
                  offset: const Offset(0, 6),
                ),
            ],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (widget.busy) ...[
                SizedBox.square(
                  dimension: 14,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: fg,
                  ),
                ),
                const SizedBox(width: 8),
              ] else if (widget.icon != null) ...[
                Icon(widget.icon, size: 17, color: fg),
                const SizedBox(width: 6),
              ],
              Text(
                widget.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: fg,
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.1,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 鼠标移入才轻盈浮现的深海毛玻璃悬浮微提示（彻底消除首页常驻长篇说明文字噪音）。
class MorewaterHoverPopover extends StatefulWidget {
  final String title;
  final String message;
  final Color? titleColor;
  final bool preferBelow;
  final Alignment followerAnchor;
  final Alignment targetAnchor;
  final Widget child;

  const MorewaterHoverPopover({
    super.key,
    required this.title,
    required this.message,
    required this.child,
    this.titleColor,
    this.preferBelow = false,
    this.followerAnchor = Alignment.bottomLeft,
    this.targetAnchor = Alignment.topLeft,
  });

  @override
  State<MorewaterHoverPopover> createState() => _MorewaterHoverPopoverState();
}

class _MorewaterHoverPopoverState extends State<MorewaterHoverPopover> {
  final OverlayPortalController _portalController = OverlayPortalController();
  final LayerLink _link = LayerLink();
  bool _hovered = false;

  void _setHovered(bool next) {
    if (_hovered == next || !mounted) return;
    setState(() => _hovered = next);
    if (next) {
      _portalController.show();
    } else if (_portalController.isShowing) {
      _portalController.hide();
    }
  }

  @override
  void deactivate() {
    _hovered = false;
    if (_portalController.isShowing) {
      _portalController.hide();
    }
    super.deactivate();
  }

  @override
  Widget build(BuildContext context) {
    if (system.isAndroid) {
      return Tooltip(
        message: '${widget.title}\n${widget.message}',
        triggerMode: TooltipTriggerMode.longPress,
        child: widget.child,
      );
    }
    if (Overlay.maybeOf(context) == null) {
      return widget.child;
    }
    final theme = MorewaterTheme.of(context);
    final offset = widget.preferBelow
        ? const Offset(0, 8)
        : const Offset(0, -8);

    return CompositedTransformTarget(
      link: _link,
      child: OverlayPortal(
        controller: _portalController,
        overlayChildBuilder: (overlayCtx) {
          return CompositedTransformFollower(
            link: _link,
            showWhenUnlinked: false,
            targetAnchor: widget.targetAnchor,
            followerAnchor: widget.followerAnchor,
            offset: offset,
            child: IgnorePointer(
              child: Align(
                alignment: widget.followerAnchor,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 296),
                  child: Material(
                    type: MaterialType.transparency,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 13,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: theme.isDark
                            ? const Color(0xFF06141C).withValues(alpha: 0.96)
                            : theme.backgroundAlt.withValues(alpha: 0.97),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: theme.glow.withValues(alpha: 0.34),
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(
                              alpha: theme.isDark ? 0.58 : 0.14,
                            ),
                            blurRadius: 28,
                            offset: const Offset(0, 12),
                          ),
                        ],
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            widget.title,
                            style: TextStyle(
                              color: widget.titleColor ?? theme.glow,
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            widget.message,
                            style: TextStyle(
                              color: theme.soft,
                              fontSize: 11.5,
                              height: 1.45,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
        child: MouseRegion(
          onEnter: (_) => _setHovered(true),
          onExit: (_) => _setHovered(false),
          child: Listener(
            behavior: HitTestBehavior.translucent,
            onPointerDown: (_) => _setHovered(false),
            child: widget.child,
          ),
        ),
      ),
    );
  }
}

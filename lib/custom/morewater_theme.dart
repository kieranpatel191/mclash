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
  });

  static MorewaterTheme of(BuildContext context) {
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
}

/// 顶亮 -> 底暗深海垂直三层渐变底面。
class MorewaterSurface extends StatelessWidget {
  final Widget child;

  const MorewaterSurface({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    final theme = MorewaterTheme.of(context);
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

/// 冷青墨玻璃卡片面板（支持默认 `panel`、深潜 `deep`、选中 `active` 三档层级）。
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
    final border = active
        ? theme.glow.withValues(alpha: 0.48)
        : theme.line;
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: fill,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: border, width: 1),
        boxShadow: [
          if (active)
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
    final disableAnimations =
        mounted && (MediaQuery.maybeDisableAnimationsOf(context) ?? false);
    if (!disableAnimations && (widget.pulsing || widget.sweeping)) {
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
          final t = disableAnimations ? 0.5 : _controller.value;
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

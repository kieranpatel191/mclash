import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:fl_clash/custom/ai_shield/ai_shield_models.dart';
import 'package:fl_clash/custom/ai_shield/ai_shield_sidecar_stub.dart';
import 'package:fl_clash/custom/morewater_theme.dart';
import 'package:flutter/material.dart';

/// 可开关的人话标签组件（悬停显示底层端口与技术原理，零 emoji）。
class AiPlainTermLabel extends StatelessWidget {
  final String text;
  final String technicalHint;
  final bool hintsEnabled;
  final TextStyle? style;

  const AiPlainTermLabel({
    super.key,
    required this.text,
    required this.technicalHint,
    required this.hintsEnabled,
    this.style,
  });

  @override
  Widget build(BuildContext context) {
    final theme = MorewaterTheme.of(context);
    final content = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: style ?? TextStyle(color: theme.ink, fontSize: 12.5),
          ),
        ),
        if (hintsEnabled && technicalHint.isNotEmpty) ...[
          const SizedBox(width: 4),
          Icon(
            Icons.info_outline_rounded,
            size: 12,
            color: theme.muted.withValues(alpha: 0.78),
          ),
        ],
      ],
    );
    if (!hintsEnabled || technicalHint.isEmpty) return content;
    return Tooltip(message: technicalHint, child: content);
  }
}

/// 40 刻度 240° 精密实时防护指数仪表盘 + 18 点状态脉冲柱条。
class AiMasterHealthDial extends StatelessWidget {
  final int score;
  final AiTrafficLight light;
  final String gradeLabel;
  final String stateHeadline;
  final String emotionalSubtext;
  final List<AiTelemetrySample> recentPulse;

  const AiMasterHealthDial({
    super.key,
    required this.score,
    required this.light,
    required this.gradeLabel,
    required this.stateHeadline,
    required this.emotionalSubtext,
    required this.recentPulse,
  });

  Color _accent(MorewaterTheme theme) {
    switch (light) {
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
    final accent = _accent(theme);

    return MorewaterPanel(
      active: light == AiTrafficLight.green,
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            children: [
              Text(
                '实时防护指数',
                style: TextStyle(
                  color: theme.ink,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  gradeLabel,
                  style: TextStyle(
                    color: accent,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          SizedBox(
            width: 164,
            height: 138,
            child: TweenAnimationBuilder<double>(
              tween: Tween<double>(
                begin: 0,
                end: (score / 100.0).clamp(0.0, 1.0),
              ),
              duration: const Duration(milliseconds: 520),
              curve: Curves.easeOutCubic,
              builder: (context, animatedRatio, _) {
                return Stack(
                  alignment: Alignment.center,
                  children: [
                    RepaintBoundary(
                      child: CustomPaint(
                        size: const Size(164, 138),
                        painter: _RadialDialPainter(
                          ratio: animatedRatio,
                          accent: accent,
                          trackColor: theme.line,
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.only(top: 16),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            '${(animatedRatio * 100).round()}',
                            style: TextStyle(
                              color: theme.ink,
                              fontSize: 32,
                              fontWeight: FontWeight.w800,
                              height: 1.0,
                              fontFeatures: const [
                                ui.FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            stateHeadline,
                            style: TextStyle(
                              color: accent,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
          Text(
            emotionalSubtext,
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: theme.soft,
              fontSize: 11,
              height: 1.35,
            ),
          ),
          const SizedBox(height: 8),
          _HealthPulseStrip(samples: recentPulse, theme: theme),
        ],
      ),
    );
  }
}

class _HealthPulseStrip extends StatelessWidget {
  final List<AiTelemetrySample> samples;
  final MorewaterTheme theme;

  const _HealthPulseStrip({required this.samples, required this.theme});

  @override
  Widget build(BuildContext context) {
    final missing = math.max(0, 18 - samples.length);
    return SizedBox(
      height: 18,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (var i = 0; i < missing; i++)
            Container(
              width: 4.5,
              height: 5,
              margin: const EdgeInsets.symmetric(horizontal: 1.5),
              decoration: BoxDecoration(
                color: theme.line,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          for (final s in samples)
            Container(
              width: 4.5,
              height: ((s.dedicatedLatencyMs ?? 20) / 14 + 6).clamp(6.0, 18.0),
              margin: const EdgeInsets.symmetric(horizontal: 1.5),
              decoration: BoxDecoration(
                color: s.light == AiTrafficLight.green
                    ? theme.aqua
                    : (s.light == AiTrafficLight.yellow
                          ? theme.sand
                          : const Color(0xFFFF7A7A)),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
        ],
      ),
    );
  }
}

class _RadialDialPainter extends CustomPainter {
  final double ratio;
  final Color accent;
  final Color trackColor;

  const _RadialDialPainter({
    required this.ratio,
    required this.accent,
    required this.trackColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final center = Offset(size.width / 2, size.height / 2 + 8);
    final radius = math.min(size.width, size.height) * 0.43;
    const startRad = 150.0 * math.pi / 180.0;
    const sweepRad = 240.0 * math.pi / 180.0;
    final rect = Rect.fromCircle(center: center, radius: radius);

    canvas.drawArc(
      rect,
      startRad,
      sweepRad,
      false,
      Paint()
        ..color = trackColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 8.0
        ..strokeCap = StrokeCap.round,
    );

    final activeSweep = math.max(0.05, sweepRad * ratio);
    canvas.drawArc(
      rect,
      startRad,
      activeSweep,
      false,
      Paint()
        ..color = accent
        ..style = PaintingStyle.stroke
        ..strokeWidth = 8.0
        ..strokeCap = StrokeCap.round,
    );

    const ticks = 40;
    for (var i = 0; i <= ticks; i++) {
      final frac = i / ticks;
      final ang = startRad + sweepRad * frac;
      final major = i % 5 == 0;
      final r1 = radius - (major ? 14.5 : 11.5);
      final r2 = radius - 7.5;
      final p1 = Offset(
        center.dx + math.cos(ang) * r1,
        center.dy + math.sin(ang) * r1,
      );
      final p2 = Offset(
        center.dx + math.cos(ang) * r2,
        center.dy + math.sin(ang) * r2,
      );
      final lit = frac <= ratio;
      canvas.drawLine(
        p1,
        p2,
        Paint()
          ..color = lit
              ? accent.withValues(alpha: major ? 0.90 : 0.46)
              : trackColor
          ..strokeWidth = major ? 1.5 : 1.0
          ..strokeCap = StrokeCap.round,
      );
    }

    final tipAng = startRad + activeSweep;
    final tip = Offset(
      center.dx + math.cos(tipAng) * radius,
      center.dy + math.sin(tipAng) * radius,
    );
    canvas.drawCircle(tip, 4.8, Paint()..color = accent);
    canvas.drawCircle(tip, 2.0, Paint()..color = Colors.white);
  }

  @override
  bool shouldRepaint(covariant _RadialDialPainter oldDelegate) {
    return oldDelegate.ratio != ratio ||
        oldDelegate.accent != accent ||
        oldDelegate.trackColor != trackColor;
  }
}

/// 双通道实时响应与稳定性示波仪（支持鼠标悬停准星读数）。
class AiLatencyOscilloscope extends StatefulWidget {
  final AiTelemetryRingBuffer history;
  final bool circuitTripped;
  final AiTrafficLight light;
  final int? currentDedicatedMs;
  final int? currentEverydayMs;

  const AiLatencyOscilloscope({
    super.key,
    required this.history,
    required this.circuitTripped,
    required this.light,
    this.currentDedicatedMs,
    this.currentEverydayMs,
  });

  @override
  State<AiLatencyOscilloscope> createState() => _AiLatencyOscilloscopeState();
}

class _AiLatencyOscilloscopeState extends State<AiLatencyOscilloscope> {
  int? _hoverIndex;

  @override
  Widget build(BuildContext context) {
    final theme = MorewaterTheme.of(context);
    final primaryColor = widget.circuitTripped
        ? const Color(0xFFFF7A7A)
        : (widget.light == AiTrafficLight.yellow ? theme.sand : theme.aqua);
    final samples = widget.history.samples;
    final hovered = (_hoverIndex != null &&
            _hoverIndex! >= 0 &&
            _hoverIndex! < samples.length)
        ? samples[_hoverIndex!]
        : null;

    return MorewaterPanel(
      deep: true,
      padding: const EdgeInsets.all(15),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '双通道响应与稳定性示波仪',
                      style: TextStyle(
                        color: theme.ink,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '实时采样 AI 专口与日常通道延迟波形（鼠标悬停曲线可查看单点读数）',
                      style: TextStyle(color: theme.muted, fontSize: 11),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: primaryColor.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  '稳定率 ${widget.history.stabilityPercent}%',
                  style: TextStyle(
                    color: primaryColor,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    fontFeatures: const [ui.FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              _channelReadout(
                theme: theme,
                dotColor: primaryColor,
                label: 'AI 专属安全通道',
                value: widget.circuitTripped
                    ? '已熔断'
                    : (widget.currentDedicatedMs != null
                          ? '${widget.currentDedicatedMs}'
                          : '—'),
                unit: widget.circuitTripped ? '' : 'ms',
                highlight: widget.circuitTripped,
              ),
              const SizedBox(width: 22),
              _channelReadout(
                theme: theme,
                dotColor: theme.glow,
                label: '日常浏览通道',
                value: widget.currentEverydayMs != null
                    ? '${widget.currentEverydayMs}'
                    : '—',
                unit: 'ms',
                highlight: false,
              ),
              const Spacer(),
              if (hovered != null)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: theme.background.withValues(alpha: 0.7),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: theme.line),
                  ),
                  child: Text(
                    '${hovered.at.hour.toString().padLeft(2, '0')}:${hovered.at.minute.toString().padLeft(2, '0')}:${hovered.at.second.toString().padLeft(2, '0')} · '
                    '专口 ${hovered.dedicatedLatencyMs != null ? '${hovered.dedicatedLatencyMs}ms' : '待命'} · '
                    '日常 ${hovered.everydayLatencyMs != null ? '${hovered.everydayLatencyMs}ms' : '—'}',
                    style: TextStyle(
                      color: theme.soft,
                      fontSize: 10.5,
                      fontFeatures: const [ui.FontFeature.tabularFigures()],
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          Builder(
            builder: (canvasCtx) {
              return MouseRegion(
                onHover: (e) {
                  if (samples.length < 2) return;
                  final box = canvasCtx.findRenderObject() as RenderBox?;
                  if (box == null || !box.hasSize) return;
                  const padL = 34.0;
                  final plotW = math.max(1.0, box.size.width - padL - 12.0);
                  final frac = ((e.localPosition.dx - padL) / plotW).clamp(
                    0.0,
                    1.0,
                  );
                  final idx = (frac * (samples.length - 1)).round();
                  if (_hoverIndex != idx) {
                    setState(() => _hoverIndex = idx);
                  }
                },
                onExit: (_) {
                  if (_hoverIndex != null) {
                    setState(() => _hoverIndex = null);
                  }
                },
                child: Container(
                  width: double.infinity,
                  height: 104,
                  decoration: BoxDecoration(
                    color: theme.background.withValues(alpha: 0.55),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: theme.line),
                  ),
                  child: RepaintBoundary(
                    child: CustomPaint(
                      size: const Size(double.infinity, 104),
                      painter: _OscilloscopePainter(
                        samples: samples,
                        hoverIndex: _hoverIndex,
                        circuitTripped: widget.circuitTripped,
                        primaryColor: primaryColor,
                        everydayColor: theme.glow,
                        gridColor: theme.line,
                        labelColor: theme.muted,
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Text(
                widget.circuitTripped
                    ? '已触发断线熔断保护 · 阻止请求回落真实网络'
                    : (widget.history.minDedicatedMs != null
                          ? '近 ${samples.length} 次采样范围：${widget.history.minDedicatedMs} – ${widget.history.maxDedicatedMs} ms'
                          : '正在累积实时采样波形…'),
                style: TextStyle(
                  color: widget.circuitTripped
                      ? const Color(0xFFFF7A7A)
                      : theme.muted,
                  fontSize: 10.5,
                  fontFeatures: const [ui.FontFeature.tabularFigures()],
                ),
              ),
              const Spacer(),
              if (!widget.circuitTripped && widget.history.avgDedicatedMs != null)
                Text(
                  '均值 ${widget.history.avgDedicatedMs!.toStringAsFixed(1)} ms · 抖动 ±${(widget.history.jitterMs ?? 0).toStringAsFixed(1)} ms',
                  style: TextStyle(
                    color: theme.muted,
                    fontSize: 10.5,
                    fontFeatures: const [ui.FontFeature.tabularFigures()],
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _channelReadout({
    required MorewaterTheme theme,
    required Color dotColor,
    required String label,
    required String value,
    required String unit,
    required bool highlight,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              width: 7,
              height: 7,
              decoration: BoxDecoration(
                color: dotColor,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(width: 5),
            Text(label, style: TextStyle(color: theme.muted, fontSize: 10.5)),
          ],
        ),
        const SizedBox(height: 2),
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Text(
              value,
              style: TextStyle(
                color: highlight ? const Color(0xFFFF7A7A) : theme.ink,
                fontSize: 19,
                fontWeight: FontWeight.w800,
                fontFeatures: const [ui.FontFeature.tabularFigures()],
              ),
            ),
            if (unit.isNotEmpty) ...[
              const SizedBox(width: 3),
              Text(unit, style: TextStyle(color: theme.muted, fontSize: 10.5)),
            ],
          ],
        ),
      ],
    );
  }
}

class _OscilloscopePainter extends CustomPainter {
  final List<AiTelemetrySample> samples;
  final int? hoverIndex;
  final bool circuitTripped;
  final Color primaryColor;
  final Color everydayColor;
  final Color gridColor;
  final Color labelColor;

  const _OscilloscopePainter({
    required this.samples,
    required this.hoverIndex,
    required this.circuitTripped,
    required this.primaryColor,
    required this.everydayColor,
    required this.gridColor,
    required this.labelColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    const padL = 36.0;
    const padR = 12.0;
    const padT = 12.0;
    const padB = 12.0;
    final plotW = math.max(1.0, size.width - padL - padR);
    final plotH = math.max(1.0, size.height - padT - padB);

    var peak = 20;
    for (final s in samples) {
      peak = math.max(peak, s.dedicatedLatencyMs ?? 0);
      peak = math.max(peak, s.everydayLatencyMs ?? 0);
    }
    final maxVal = (((peak ~/ 10) + 2) * 10).toDouble();

    for (final frac in [0.25, 0.5, 0.75]) {
      final y = padT + plotH * frac;
      canvas.drawLine(
        Offset(padL, y),
        Offset(size.width - padR, y),
        Paint()
          ..color = gridColor
          ..strokeWidth = 0.8,
      );
      final tp = TextPainter(
        text: TextSpan(
          text: '${(maxVal * (1 - frac)).round()}',
          style: TextStyle(color: labelColor, fontSize: 8.5),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(6, y - tp.height / 2));
    }

    if (samples.length < 2) {
      final midY = padT + plotH * 0.58;
      canvas.drawLine(
        Offset(padL, midY),
        Offset(size.width - padR, midY),
        Paint()
          ..color = primaryColor.withValues(alpha: 0.45)
          ..strokeWidth = 1.6,
      );
      return;
    }

    Offset pt(int idx, int val) {
      final x = padL + (idx / (samples.length - 1)) * plotW;
      final y = padT + plotH - (math.min(val.toDouble(), maxVal) / maxVal) * plotH;
      return Offset(x, y);
    }

    final dayPts = [
      for (var i = 0; i < samples.length; i++)
        pt(i, samples[i].everydayLatencyMs ?? 1),
    ];
    _drawSmoothSeries(
      canvas: canvas,
      pts: dayPts,
      color: everydayColor,
      padT: padT,
      bottomY: padT + plotH,
      fillAlpha: 0.11,
    );

    if (circuitTripped) {
      canvas.drawLine(
        Offset(padL, padT + plotH - 3),
        Offset(size.width - padR, padT + plotH - 3),
        Paint()
          ..color = primaryColor
          ..strokeWidth = 1.8,
      );
    } else {
      final dedPts = [
        for (var i = 0; i < samples.length; i++)
          pt(i, samples[i].dedicatedLatencyMs ?? 1),
      ];
      _drawSmoothSeries(
        canvas: canvas,
        pts: dedPts,
        color: primaryColor,
        padT: padT,
        bottomY: padT + plotH,
        fillAlpha: 0.22,
      );
    }

    if (hoverIndex != null &&
        hoverIndex! >= 0 &&
        hoverIndex! < samples.length) {
      final hx = padL + (hoverIndex! / (samples.length - 1)) * plotW;
      canvas.drawLine(
        Offset(hx, padT),
        Offset(hx, padT + plotH),
        Paint()
          ..color = labelColor.withValues(alpha: 0.55)
          ..strokeWidth = 1.0,
      );
    }
  }

  void _drawSmoothSeries({
    required Canvas canvas,
    required List<Offset> pts,
    required Color color,
    required double padT,
    required double bottomY,
    required double fillAlpha,
  }) {
    if (pts.isEmpty) return;
    final line = Path()..moveTo(pts.first.dx, pts.first.dy);
    for (var i = 1; i < pts.length; i++) {
      final prev = pts[i - 1];
      final curr = pts[i];
      final mid = Offset((prev.dx + curr.dx) / 2, (prev.dy + curr.dy) / 2);
      line.quadraticBezierTo(prev.dx, prev.dy, mid.dx, mid.dy);
    }
    line.lineTo(pts.last.dx, pts.last.dy);

    final area = Path.from(line)
      ..lineTo(pts.last.dx, bottomY)
      ..lineTo(pts.first.dx, bottomY)
      ..close();
    canvas.drawPath(
      area,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(0, padT),
          Offset(0, bottomY),
          [color.withValues(alpha: fillAlpha), color.withValues(alpha: 0.0)],
        ),
    );
    canvas.drawPath(
      line,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawCircle(pts.last, 3.5, Paint()..color = color);
    canvas.drawCircle(pts.last, 1.5, Paint()..color = Colors.white);
  }

  @override
  bool shouldRepaint(covariant _OscilloscopePainter oldDelegate) {
    return oldDelegate.samples != samples ||
        oldDelegate.hoverIndex != hoverIndex ||
        oldDelegate.circuitTripped != circuitTripped ||
        oldDelegate.primaryColor != primaryColor;
  }
}

/// 四象限实时连接分流与防泄漏仪。
class AiConnectionSplitMeter extends StatelessWidget {
  final AiHostSocketSummary sockets;
  final VoidCallback onTapApps;

  const AiConnectionSplitMeter({
    super.key,
    required this.sockets,
    required this.onTapApps,
  });

  @override
  Widget build(BuildContext context) {
    final theme = MorewaterTheme.of(context);
    final hasEveryday = sockets.everyday > 0;
    final badgeColor = hasEveryday ? theme.sand : theme.aqua;

    return MorewaterPanel(
      deep: true,
      padding: const EdgeInsets.all(15),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '实时连接分流与防泄漏仪',
                      style: TextStyle(
                        color: theme.ink,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '统计本机所有受监管 AI 进程的实时活跃连接去向',
                      style: TextStyle(color: theme.muted, fontSize: 11),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: badgeColor.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  '${sockets.protectedPercent}% 受护',
                  style: TextStyle(
                    color: badgeColor,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    fontFeatures: const [ui.FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(
                '${sockets.total}',
                style: TextStyle(
                  color: theme.ink,
                  fontSize: 24,
                  fontWeight: FontWeight.w800,
                  fontFeatures: const [ui.FontFeature.tabularFigures()],
                ),
              ),
              const SizedBox(width: 5),
              Text(
                '条实时活跃连接',
                style: TextStyle(color: theme.muted, fontSize: 11),
              ),
              const Spacer(),
              Text(
                hasEveryday
                    ? '${sockets.everyday} 条误入日常口'
                    : (sockets.tunFakeIp > 0
                          ? '${sockets.tunFakeIp} 条虚拟网卡托管'
                          : '0 条串线泄漏'),
                style: TextStyle(
                  color: badgeColor,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          // Proportional Multi-Segment Bar
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: Container(
              height: 10,
              color: theme.line,
              child: sockets.total == 0
                  ? Container(color: theme.aqua.withValues(alpha: 0.36))
                  : Row(
                      children: [
                        if (sockets.dedicated > 0)
                          Expanded(
                            flex: sockets.dedicated,
                            child: Container(color: theme.aqua),
                          ),
                        if (sockets.local > 0)
                          Expanded(
                            flex: sockets.local,
                            child: Container(color: theme.glow),
                          ),
                        if (sockets.tunFakeIp + sockets.offGuard > 0)
                          Expanded(
                            flex: sockets.tunFakeIp + sockets.offGuard,
                            child: Container(
                              color: theme.glow.withValues(alpha: 0.52),
                            ),
                          ),
                        if (sockets.everyday > 0)
                          Expanded(
                            flex: sockets.everyday,
                            child: Container(color: theme.sand),
                          ),
                      ],
                    ),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _quadCell(
                  theme: theme,
                  label: '专属安全通道',
                  count: sockets.dedicated,
                  color: theme.aqua,
                  onTap: onTapApps,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _quadCell(
                  theme: theme,
                  label: '本机开发放行',
                  count: sockets.local,
                  color: theme.glow,
                  onTap: onTapApps,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: _quadCell(
                  theme: theme,
                  label: '误入日常代理',
                  count: sockets.everyday,
                  color: theme.sand,
                  onTap: onTapApps,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _quadCell(
                  theme: theme,
                  label: '虚拟网卡/旧会话',
                  count: sockets.tunFakeIp + sockets.offGuard,
                  color: theme.glow.withValues(alpha: 0.72),
                  onTap: onTapApps,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _quadCell({
    required MorewaterTheme theme,
    required String label,
    required int count,
    required Color color,
    required VoidCallback onTap,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(9),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: theme.background.withValues(alpha: 0.5),
          borderRadius: BorderRadius.circular(9),
          border: Border.all(color: theme.line),
        ),
        child: Row(
          children: [
            Container(
              width: 7,
              height: 7,
              decoration: BoxDecoration(
                color: color,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: theme.soft, fontSize: 11),
              ),
            ),
            Text(
              '$count',
              style: TextStyle(
                color: theme.ink,
                fontSize: 13.5,
                fontWeight: FontWeight.w800,
                fontFeatures: const [ui.FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 三层防线进度圆环微卡。
class AiDefenseRingCard extends StatelessWidget {
  final AiDefenseLayerSummary layer;
  final VoidCallback onTap;

  const AiDefenseRingCard({
    super.key,
    required this.layer,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = MorewaterTheme.of(context);
    final color = layer.severity == 'bad'
        ? const Color(0xFFFF7A7A)
        : (layer.severity == 'warn' ? theme.sand : theme.aqua);

    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: onTap,
      child: MorewaterPanel(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        radius: 16,
        child: Row(
          children: [
            SizedBox(
              width: 46,
              height: 46,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  CircularProgressIndicator(
                    value: math.max(0.08, layer.ratio),
                    strokeWidth: 4.5,
                    backgroundColor: theme.line,
                    valueColor: AlwaysStoppedAnimation<Color>(color),
                  ),
                  Text(
                    '${layer.passed}/${layer.total}',
                    style: TextStyle(
                      color: theme.ink,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w800,
                      fontFeatures: const [ui.FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    layer.title,
                    style: TextStyle(
                      color: theme.ink,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    layer.subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: theme.muted, fontSize: 10.5),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// F .. A+ 出口纯净度六档光谱条。
class AiPuritySpectrumBar extends StatelessWidget {
  final AiPurityTier activeTier;

  const AiPuritySpectrumBar({super.key, required this.activeTier});

  Color _tierColor(MorewaterTheme theme, AiPurityTier tier) {
    switch (tier) {
      case AiPurityTier.aPlus:
      case AiPurityTier.a:
        return theme.aqua;
      case AiPurityTier.b:
      case AiPurityTier.c:
        return theme.sand;
      case AiPurityTier.d:
      case AiPurityTier.f:
        return const Color(0xFFFF7A7A);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = MorewaterTheme.of(context);
    return Row(
      children: [
        for (final tier in AiPurityTier.values) ...[
          Expanded(
            child: Container(
              margin: EdgeInsets.only(
                right: tier == AiPurityTier.aPlus ? 0 : 5,
              ),
              padding: const EdgeInsets.symmetric(vertical: 5),
              decoration: BoxDecoration(
                color: tier == activeTier
                    ? _tierColor(theme, tier)
                    : theme.background.withValues(alpha: 0.55),
                borderRadius: BorderRadius.circular(7),
                border: Border.all(
                  color: tier == activeTier
                      ? _tierColor(theme, tier)
                      : theme.line,
                ),
              ),
              child: Text(
                tier.label,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: tier == activeTier
                      ? const Color(0xFF041017)
                      : theme.muted,
                  fontSize: 11,
                  fontWeight: tier == activeTier
                      ? FontWeight.w800
                      : FontWeight.w600,
                  fontFeatures: const [ui.FontFeature.tabularFigures()],
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

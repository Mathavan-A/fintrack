import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'util.dart';

/// Line + area chart of the last few months, with a dashed average line.
/// Tap near a point to select that month.
class TrendChart extends StatelessWidget {
  final List<String> labels;
  final List<double> values;
  final int selected;
  final Color color;
  final ValueChanged<int> onSelect;

  const TrendChart({
    super.key,
    required this.labels,
    required this.values,
    required this.selected,
    required this.color,
    required this.onSelect,
  });

  static const double height = 190;
  static const double padX = 26;
  static const double padTop = 28;
  static const double padBottom = 26;

  List<Offset> _points(double w) {
    final maxV = math.max(values.fold<double>(0, math.max), 1);
    final plotW = w - padX * 2;
    final plotH = height - padTop - padBottom;
    final n = values.length;
    return [
      for (var i = 0; i < n; i++)
        Offset(
          padX + (n == 1 ? plotW / 2 : plotW * i / (n - 1)),
          padTop + plotH * (1 - values[i] / maxV),
        )
    ];
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return LayoutBuilder(
      builder: (context, box) {
        final w = box.maxWidth;
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapUp: (d) {
            final pts = _points(w);
            var best = 0;
            var bestD = double.infinity;
            for (var i = 0; i < pts.length; i++) {
              final dx = (pts[i].dx - d.localPosition.dx).abs();
              if (dx < bestD) {
                bestD = dx;
                best = i;
              }
            }
            onSelect(best);
          },
          child: TweenAnimationBuilder<double>(
            key: ValueKey(values.map((v) => v.round()).join(',')),
            tween: Tween<double>(begin: 0, end: 1),
            duration: const Duration(milliseconds: 700),
            curve: Curves.easeOutCubic,
            builder: (context, t, _) => CustomPaint(
              size: Size(w, height),
              painter: _TrendPainter(
                labels: labels,
                values: values,
                points: _points(w),
                selected: selected,
                color: color,
                progress: t,
                text: cs.onSurface,
                muted: cs.onSurfaceVariant,
                grid: cs.outlineVariant,
              ),
            ),
          ),
        );
      },
    );
  }
}

class _TrendPainter extends CustomPainter {
  final List<String> labels;
  final List<double> values;
  final List<Offset> points;
  final int selected;
  final Color color;
  final double progress;
  final Color text;
  final Color muted;
  final Color grid;

  _TrendPainter({
    required this.labels,
    required this.values,
    required this.points,
    required this.selected,
    required this.color,
    required this.progress,
    required this.text,
    required this.muted,
    required this.grid,
  });

  void _label(Canvas c, String s, Offset center, Color col,
      {double size = 11, bool bold = false}) {
    final tp = TextPainter(
      text: TextSpan(
          text: s,
          style: TextStyle(
              color: col,
              fontSize: size,
              fontWeight: bold ? FontWeight.w700 : FontWeight.w500)),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(c, center - Offset(tp.width / 2, tp.height / 2));
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (points.isEmpty) return;
    final baseY = TrendChart.height - TrendChart.padBottom;

    // animate points up from the baseline
    final pts = [
      for (final p in points) Offset(p.dx, baseY + (p.dy - baseY) * progress)
    ];

    // baseline
    canvas.drawLine(Offset(TrendChart.padX / 2, baseY),
        Offset(size.width - TrendChart.padX / 2, baseY),
        Paint()
          ..color = grid
          ..strokeWidth = 1);

    // average line
    final avg = values.fold<double>(0, (a, b) => a + b) / values.length;
    final maxV = math.max(values.fold<double>(0, math.max), 1);
    final avgY = baseY -
        (baseY - TrendChart.padTop) * (avg / maxV) * progress;
    final dash = Paint()
      ..color = muted.withAlpha(150)
      ..strokeWidth = 1;
    for (var x = TrendChart.padX / 2; x < size.width - TrendChart.padX / 2; x += 8) {
      canvas.drawLine(Offset(x, avgY), Offset(x + 4, avgY), dash);
    }
    _label(canvas, 'Avg ${kfmt(avg)}', Offset(TrendChart.padX + 22, avgY - 9),
        muted,
        size: 10);

    // area
    final area = Path()..moveTo(pts.first.dx, baseY);
    for (final p in pts) {
      area.lineTo(p.dx, p.dy);
    }
    area
      ..lineTo(pts.last.dx, baseY)
      ..close();
    canvas.drawPath(
        area,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [color.withAlpha(90), color.withAlpha(5)],
          ).createShader(Rect.fromLTWH(0, 0, size.width, TrendChart.height)));

    // line
    final line = Path()..moveTo(pts.first.dx, pts.first.dy);
    for (final p in pts.skip(1)) {
      line.lineTo(p.dx, p.dy);
    }
    canvas.drawPath(
        line,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3
          ..strokeJoin = StrokeJoin.round
          ..strokeCap = StrokeCap.round);

    // points, value labels, month labels
    for (var i = 0; i < pts.length; i++) {
      final sel = i == selected;
      canvas.drawCircle(pts[i], sel ? 7 : 4, Paint()..color = color);
      canvas.drawCircle(pts[i], sel ? 3.5 : 2, Paint()..color = Colors.white);
      _label(canvas, kfmt(values[i]), pts[i] + const Offset(0, -16),
          sel ? text : muted,
          bold: sel);
      _label(canvas, labels[i], Offset(pts[i].dx, baseY + 14),
          sel ? text : muted,
          size: 10, bold: sel);
    }
  }

  @override
  bool shouldRepaint(covariant _TrendPainter old) => true;
}

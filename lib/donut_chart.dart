import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'util.dart';

/// Animated donut chart. Tap a segment to select it.
class DonutChart extends StatelessWidget {
  final List<MapEntry<String, double>> data;
  final double total;
  final String? selected;
  final ValueChanged<String?> onSelect;
  final String centerTop;
  final String centerMain;
  final String centerBottom;
  final Color Function(String)? colorOf;

  static const double size = 240;
  static const double stroke = 34;

  const DonutChart({
    super.key,
    required this.data,
    required this.total,
    required this.selected,
    required this.onSelect,
    required this.centerTop,
    required this.centerMain,
    required this.centerBottom,
    this.colorOf,
  });

  String? _hit(Offset p) {
    if (total <= 0) return null;
    final v = p - const Offset(size / 2, size / 2);
    final r = v.distance;
    const outer = size / 2;
    const inner = outer - stroke - 16;
    if (r > outer || r < inner) return null;
    var a = math.atan2(v.dy, v.dx) + math.pi / 2;
    if (a < 0) a += 2 * math.pi;
    var cum = 0.0;
    for (final e in data) {
      final sweep = e.value / total * 2 * math.pi;
      if (a < cum + sweep) return e.key;
      cum += sweep;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final colorFn = colorOf ?? (String n) => catOf(n).color;
    final sig = data.map((e) => '${e.key}${e.value.round()}').join('|');
    return SizedBox(
      width: size,
      height: size,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapUp: (d) => onSelect(_hit(d.localPosition)),
        child: TweenAnimationBuilder<double>(
          key: ValueKey(sig),
          tween: Tween<double>(begin: 0, end: 1),
          duration: const Duration(milliseconds: 900),
          curve: Curves.easeOutCubic,
          builder: (context, t, _) => CustomPaint(
            painter: _DonutPainter(
                data, total, selected, t, cs.outlineVariant.withAlpha(90), colorFn),
            child: Center(
              child: SizedBox(
                width: size - stroke * 2 - 30,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(centerTop,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: 13, color: cs.onSurfaceVariant)),
                    const SizedBox(height: 2),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(centerMain,
                          style: const TextStyle(
                              fontSize: 26, fontWeight: FontWeight.w800)),
                    ),
                    const SizedBox(height: 2),
                    Text(centerBottom,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: 12, color: cs.onSurfaceVariant)),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _DonutPainter extends CustomPainter {
  final List<MapEntry<String, double>> data;
  final double total;
  final String? selected;
  final double progress;
  final Color track;
  final Color Function(String) colorOf;

  _DonutPainter(this.data, this.total, this.selected, this.progress, this.track,
      this.colorOf);

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.width / 2 - 22;
    final rect = Rect.fromCircle(center: center, radius: radius);

    canvas.drawCircle(
        center,
        radius,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = DonutChart.stroke
          ..color = track);
    if (total <= 0) return;

    final gap = data.length > 1 ? 0.035 : 0.0;
    var start = -math.pi / 2;
    for (final e in data) {
      final full = e.value / total * 2 * math.pi * progress;
      final isSel = e.key == selected;
      final paint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = isSel ? DonutChart.stroke + 12 : DonutChart.stroke
        ..strokeCap = StrokeCap.butt
        ..color = colorOf(e.key)
            .withAlpha(selected == null || isSel ? 255 : 90);
      final sweep = math.max(full - gap, 0.002);
      canvas.drawArc(rect, start + gap / 2, sweep, false, paint);
      start += full;
    }
  }

  @override
  bool shouldRepaint(covariant _DonutPainter old) => true;
}

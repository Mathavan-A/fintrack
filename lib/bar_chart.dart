import 'package:flutter/material.dart';

import 'util.dart';

/// Month-by-month bars with a dashed average line and a tooltip on the
/// selected bar. Tap a bar to select it.
class BarTrend extends StatelessWidget {
  final List<String> labels;
  final List<double> values;
  final int selected;
  final Color color;
  final ValueChanged<int> onSelect;
  final double height;
  const BarTrend({
    super.key,
    required this.labels,
    required this.values,
    required this.selected,
    required this.onSelect,
    this.color = const Color(0xFF6B6B76),
    this.height = 250,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return TweenAnimationBuilder<double>(
      key: ValueKey(Object.hashAll(values)),
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 450),
      curve: Curves.easeOutCubic,
      builder: (context, t, _) => LayoutBuilder(
        builder: (context, box) => GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (d) {
            final n = values.length;
            if (n == 0) return;
            final i = (d.localPosition.dx / (box.maxWidth / n)).floor();
            onSelect(i.clamp(0, n - 1).toInt());
          },
          child: CustomPaint(
            size: Size(box.maxWidth, height),
            painter: _BarPainter(
              labels: labels,
              values: values,
              selected: selected,
              grow: t,
              accent: color,
              bar: dark ? const Color(0xFF3A3F3E) : const Color(0xFFEBEBEC),
              grid: cs.outlineVariant,
              text: cs.onSurface,
              muted: cs.onSurfaceVariant,
              tipBg: dark ? const Color(0xFFE6E6EA) : const Color(0xFF1D0B2F),
              tipFg: dark ? const Color(0xFF1D0B2F) : Colors.white,
              pillBg: dark ? const Color(0xFF2B2F2E) : Colors.white,
              pillBorder: dark ? const Color(0xFF444947) : const Color(0xFFE2E2E6),
            ),
          ),
        ),
      ),
    );
  }
}

class _BarPainter extends CustomPainter {
  final List<String> labels;
  final List<double> values;
  final int selected;
  final double grow;
  final Color accent, bar, grid, text, muted, tipBg, tipFg, pillBg, pillBorder;
  _BarPainter({
    required this.labels,
    required this.values,
    required this.selected,
    required this.grow,
    required this.accent,
    required this.bar,
    required this.grid,
    required this.text,
    required this.muted,
    required this.tipBg,
    required this.tipFg,
    required this.pillBg,
    required this.pillBorder,
  });

  TextPainter _tp(String s, double size, Color c,
      {FontWeight w = FontWeight.w500, double spacing = 0}) {
    return TextPainter(
      text: TextSpan(
          text: s,
          style: TextStyle(
              fontSize: size, color: c, fontWeight: w, letterSpacing: spacing)),
      textDirection: TextDirection.ltr,
    )..layout();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final n = values.length;
    if (n == 0) return;
    const labelH = 30.0;
    const topPad = 58.0; // room for the tooltip
    final baseY = size.height - labelH;
    final plotH = baseY - topPad;
    final maxV = values.fold<double>(0, (a, b) => a > b ? a : b);
    final scale = maxV <= 0 ? 1.0 : maxV;
    final avg = values.fold<double>(0, (a, b) => a + b) / n;
    final slot = size.width / n;
    final barW = (slot * 0.42).clamp(10.0, 34.0).toDouble();

    // baseline
    canvas.drawLine(Offset(0, baseY), Offset(size.width, baseY),
        Paint()..color = grid..strokeWidth = 1);

    double barTop(int i) =>
        baseY - (values[i] / scale * plotH * grow).clamp(0, plotH).toDouble();

    // bars
    for (var i = 0; i < n; i++) {
      final cx = slot * i + slot / 2;
      final h = (values[i] / scale * plotH * grow);
      final top = baseY - (h < 3 && values[i] > 0 ? 3 : h);
      final r = RRect.fromRectAndCorners(
        Rect.fromLTRB(cx - barW / 2, top, cx + barW / 2, baseY),
        topLeft: const Radius.circular(5),
        topRight: const Radius.circular(5),
      );
      canvas.drawRRect(r, Paint()..color = i == selected ? accent : bar);
      // month label
      final sel = i == selected;
      final lp = _tp(labels[i].toUpperCase(), 11, sel ? text : muted,
          w: sel ? FontWeight.w800 : FontWeight.w500, spacing: 1.4);
      lp.paint(canvas, Offset(cx - lp.width / 2, baseY + 9));
    }

    // average line
    final avgY = baseY - (avg / scale * plotH * grow);
    final dash = Paint()
      ..color = muted.withAlpha(150)
      ..strokeWidth = 1.2;
    for (double x = 0; x < size.width; x += 9) {
      canvas.drawLine(Offset(x, avgY), Offset(x + 5, avgY), dash);
    }
    final at = _tp('Avg : ${money(avg)}', 13, text, w: FontWeight.w700);
    final pw = at.width + 44;
    final pr = RRect.fromRectAndRadius(
      Rect.fromCenter(
          center: Offset(size.width * 0.42, avgY), width: pw, height: 34),
      const Radius.circular(17),
    );
    canvas.drawRRect(pr, Paint()..color = pillBg);
    canvas.drawRRect(
        pr,
        Paint()
          ..color = pillBorder
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1);
    at.paint(canvas, Offset(pr.left + 14, pr.top + (34 - at.height) / 2));
    final ic = Offset(pr.right - 15, avgY);
    canvas.drawCircle(ic, 7, Paint()..color = text);
    final i0 = _tp('i', 10, pillBg, w: FontWeight.w900);
    i0.paint(canvas, Offset(ic.dx - i0.width / 2, ic.dy - i0.height / 2));

    // tooltip on the selected bar
    if (selected >= 0 && selected < n) {
      final cx = slot * selected + slot / 2;
      final top = barTop(selected);
      final tt = _tp(money(values[selected]), 15, tipFg, w: FontWeight.w800);
      final tw = tt.width + 24;
      var left = cx - tw / 2;
      left = left.clamp(2.0, size.width - tw - 2).toDouble();
      final tipRect = RRect.fromRectAndRadius(
          Rect.fromLTWH(left, 2, tw, 32), const Radius.circular(8));
      final path = Path()
        ..addRRect(tipRect)
        ..moveTo(cx - 7, 34)
        ..lineTo(cx, 42)
        ..lineTo(cx + 7, 34)
        ..close();
      canvas.drawPath(path, Paint()..color = tipBg);
      tt.paint(canvas, Offset(left + 12, 2 + (32 - tt.height) / 2));
      final stemEnd = top - 2;
      if (stemEnd > 44) {
        canvas.drawLine(Offset(cx, 44), Offset(cx, stemEnd),
            Paint()..color = grid..strokeWidth = 1.4);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _BarPainter o) =>
      o.selected != selected ||
      o.grow != grow ||
      o.values != values ||
      o.accent != accent;
}

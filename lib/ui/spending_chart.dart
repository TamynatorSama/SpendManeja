import 'dart:math';

import 'package:flutter/material.dart';

import '../money/charts.dart';
import '../money/format.dart';
import '../money/models.dart';
import 'pictures.dart';
import 'theme.dart';

/// Stacked bars with a dashed target line and an outlined "room left" box.
class SpendingChart extends StatelessWidget {
  const SpendingChart({super.key, required this.buckets, required this.selected, required this.onSelect});
  final List<Bucket> buckets;
  final int? selected;
  final ValueChanged<int?> onSelect;

  static const height = 190.0;

  @override
  Widget build(BuildContext context) => Column(children: [
        SizedBox(
          height: height,
          child: Stack(children: [
            Positioned.fill(
              child: ExcludeSemantics(
                child: CustomPaint(painter: _ChartPainter(buckets, selected, MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.3))),
              ),
            ),
            Row(children: [
              for (final (i, b) in buckets.indexed)
                Expanded(
                  child: Semantics(
                    button: true,
                    selected: selected == i,
                    label: _describe(b),
                    child: GestureDetector(
                      key: ValueKey('bar-$i'),
                      behavior: HitTestBehavior.opaque,
                      onTap: () => onSelect(selected == i ? null : i),
                      child: const SizedBox.expand(),
                    ),
                  ),
                ),
            ]),
          ]),
        ),
        const SizedBox(height: 8),
        ExcludeSemantics(
          child: Row(children: [
            for (final (i, b) in buckets.indexed)
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(b.label, style: T.small.copyWith(color: i == (selected ?? buckets.length - 1) ? C.text : C.textMuted)),
                ),
              ),
          ]),
        ),
      ]);

  String _describe(Bucket b) {
    final parts = [
      '${b.title}: ${formatMoney(b.total)}',
      for (final e in b.spent.entries)
        if (e.value > 0) '${e.key.label} ${formatMoney(e.value)}',
      if (b.left != null) '${formatWhole(b.left!)} left',
    ];
    return parts.join(', ');
  }
}

class _ChartPainter extends CustomPainter {
  _ChartPainter(this.buckets, this.selected, this.scaler);
  final List<Bucket> buckets;
  final int? selected;
  final TextScaler scaler;

  @override
  void paint(Canvas canvas, Size size) {
    const top = 28.0;
    final plot = size.height - top;
    final peak = buckets.fold(1, (m, b) => max(m, max(b.target, b.total + (b.left ?? 0))));
    double y(num cents) => size.height - plot * cents / peak;
    final slot = size.width / buckets.length;
    final width = min(38.0, slot * 0.66);

    for (final (i, b) in buckets.indexed) {
      final x = slot * i + (slot - width) / 2;
      final fade = selected == null || selected == i ? 1.0 : 0.35;
      final column = RRect.fromRectAndRadius(Rect.fromLTRB(x, y(b.total), x + width, size.height), const Radius.circular(9));
      if (b.total > 0) {
        canvas.save();
        canvas.clipRRect(column);
        var base = 0;
        for (final c in Category.values) {
          final v = b.spent[c] ?? 0;
          if (v == 0) continue;
          final gap = base == 0 ? 0.0 : 2.0;
          canvas.drawRect(
            Rect.fromLTRB(x, y(base + v), x + width, y(base) - gap),
            Paint()..color = categoryColor(c).withValues(alpha: fade),
          );
          base += v;
        }
        canvas.restore();
      } else if (b.left == null) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(Rect.fromLTWH(x, size.height - 4, width, 4), const Radius.circular(2)),
          Paint()..color = C.line,
        );
      }
      if (b.left != null && b.left! > 0) {
        final bottom = y(b.total) - (b.total > 0 ? 3 : 0);
        final r = RRect.fromRectAndRadius(Rect.fromLTRB(x + 1, min(y(b.total + b.left!), bottom - 6), x + width - 1, bottom - 1), const Radius.circular(9));
        canvas.drawRRect(r, Paint()..color = C.chartFill);
        canvas.drawRRect(
          r,
          Paint()
            ..color = C.chart
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2,
        );
      }
    }

    final line = y(buckets.last.target).clamp(top, size.height - 1);
    final dash = Paint()
      ..color = C.textBody.withValues(alpha: 0.7)
      ..strokeWidth = 1.5;
    for (var x = 0.0; x < size.width; x += 9) {
      canvas.drawLine(Offset(x, line), Offset(min(x + 5, size.width), line), dash);
    }
    if (buckets.last.left != null) {
      final text = TextPainter(
        text: TextSpan(text: '${formatWhole(buckets.last.left!)} left', style: T.tabular(T.w(T.small, 600, C.link))),
        textDirection: TextDirection.ltr,
        textScaler: scaler,
      )..layout();
      final center = slot * (buckets.length - 0.5);
      final dx = min(center - text.width / 2, size.width - text.width);
      final box = Rect.fromLTWH(dx - 4, max(0, line - text.height - 5), text.width + 8, text.height + 2);
      canvas.drawRect(box, Paint()..color = C.background);
      text.paint(canvas, box.topLeft + const Offset(4, 1));
    }
  }

  @override
  bool shouldRepaint(_ChartPainter old) => true;
}

class ChartLegend extends StatelessWidget {
  const ChartLegend({super.key});
  @override
  Widget build(BuildContext context) => Wrap(spacing: 16, runSpacing: 6, children: [
        for (final c in Category.values)
          Row(mainAxisSize: MainAxisSize.min, children: [
            Container(width: 10, height: 10, decoration: BoxDecoration(color: categoryColor(c), borderRadius: BorderRadius.circular(3))),
            const SizedBox(width: 6),
            Text(c.label, style: T.small),
          ]),
      ]);
}

import 'package:flutter/material.dart';

import '../money/models.dart';
import 'theme.dart';

/// Flat pictures in two or three tones.
enum Picture { umbrella, box, coins, wallet }

Picture pictureFor(Goal g) {
  final n = g.name.toLowerCase();
  if (RegExp(r'mov|house|home|apart|rent').hasMatch(n)) return Picture.box;
  if (RegExp(r'emerg|rain|safe|health').hasMatch(n)) return Picture.umbrella;
  return Picture.values[g.position % 3];
}

class PictureView extends StatelessWidget {
  const PictureView(this.picture, {super.key, required this.color, required this.shade, this.size = 72});
  final Picture picture;
  final Color color, shade;
  final double size;

  @override
  Widget build(BuildContext context) =>
      ExcludeSemantics(child: CustomPaint(size: Size.square(size), painter: _PicturePainter(picture, color, shade)));
}

class _PicturePainter extends CustomPainter {
  const _PicturePainter(this.picture, this.color, this.shade);
  final Picture picture;
  final Color color, shade;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 100);
    final main = Paint()..color = color;
    final dark = Paint()..color = shade;
    final light = Paint()..color = Color.lerp(color, Colors.white, 0.45)!;
    RRect box(double l, double t, double w, double h, double r) => RRect.fromRectAndRadius(Rect.fromLTWH(l, t, w, h), Radius.circular(r));
    switch (picture) {
      case Picture.umbrella:
        final handle = Paint()
          ..color = light.color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 6
          ..strokeCap = StrokeCap.round;
        canvas.drawPath(
          Path()
            ..moveTo(50, 14)
            ..lineTo(50, 80)
            ..arcToPoint(const Offset(68, 80), radius: const Radius.circular(9), clockwise: false),
          handle,
        );
        final canopy = Path()
          ..moveTo(8, 56)
          ..arcToPoint(const Offset(92, 56), radius: const Radius.circular(42))
          ..quadraticBezierTo(78, 46, 64, 56)
          ..quadraticBezierTo(50, 46, 36, 56)
          ..quadraticBezierTo(22, 46, 8, 56)
          ..close();
        canvas.drawPath(canopy, main);
        canvas.drawPath(
          Path()
            ..moveTo(36, 56)
            ..quadraticBezierTo(36, 26, 50, 14)
            ..quadraticBezierTo(64, 26, 64, 56)
            ..quadraticBezierTo(50, 46, 36, 56)
            ..close(),
          dark,
        );
      case Picture.box:
        canvas.drawRRect(box(14, 38, 72, 48, 6), main);
        canvas.drawPath(Path()..addPolygon(const [Offset(14, 40), Offset(26, 20), Offset(74, 20), Offset(86, 40)], true), dark);
        canvas.drawRect(const Rect.fromLTWH(42, 20, 16, 34), light);
        canvas.drawRRect(box(24, 70, 20, 6, 3), dark);
      case Picture.coins:
        for (var i = 0; i < 4; i++) {
          canvas.drawRRect(box(14, 74 - i * 13.0, 40, 11, 5.5), i.isEven ? main : dark);
        }
        for (var i = 0; i < 2; i++) {
          canvas.drawRRect(box(58, 74 - i * 13.0, 30, 11, 5.5), i.isEven ? dark : main);
        }
        canvas.drawCircle(const Offset(72, 40), 13, light);
        canvas.drawCircle(const Offset(72, 40), 7, main);
      case Picture.wallet:
        canvas.drawRRect(box(24, 12, 46, 40, 5), light);
        canvas.drawRRect(box(32, 20, 24, 5, 2.5), dark);
        canvas.drawRRect(box(8, 28, 80, 58, 12), main);
        canvas.drawRRect(box(60, 47, 34, 22, 11), dark);
        canvas.drawCircle(const Offset(72, 58), 5, light);
    }
  }

  @override
  bool shouldRepaint(_PicturePainter old) => old.picture != picture || old.color != color || old.shade != shade;
}

/// Overlapping circles, like the shapes printed on a card.
class CardShapes extends StatelessWidget {
  const CardShapes({super.key, required this.color});
  final Color color;
  @override
  Widget build(BuildContext context) => Positioned.fill(
        child: ExcludeSemantics(child: CustomPaint(painter: _CardShapesPainter(color))),
      );
}

class _CardShapesPainter extends CustomPainter {
  const _CardShapesPainter(this.color);
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(Offset.zero & size);
    final p = Paint()..color = color;
    canvas.drawCircle(Offset(size.width - 10, 4), size.height * 0.55, p);
    canvas.drawCircle(Offset(size.width - size.height * 0.9, size.height + 12), size.height * 0.35, p);
  }

  @override
  bool shouldRepaint(_CardShapesPainter old) => old.color != color;
}

Color categoryColor(Category c) => switch (c) {
      Category.groceries => C.groceries,
      Category.eatingOut => C.eatingOut,
      Category.transport => C.transport,
      Category.other => C.other,
    };

IconData categoryIcon(Category c) => switch (c) {
      Category.groceries => Icons.shopping_basket_rounded,
      Category.eatingOut => Icons.restaurant_rounded,
      Category.transport => Icons.directions_car_rounded,
      Category.other => Icons.category_rounded,
    };

IconData typeIcon(String type) => switch (type) {
      'Rent' => Icons.home_rounded,
      'Subscription' => Icons.play_circle_rounded,
      'Phone' => Icons.smartphone_rounded,
      'Insurance' => Icons.shield_rounded,
      'Utilities' => Icons.bolt_rounded,
      'Shopping' => Icons.shopping_bag_rounded,
      'Travel' => Icons.flight_rounded,
      'Gift' => Icons.card_giftcard_rounded,
      'Health' || 'Medical' => Icons.favorite_rounded,
      'Car' => Icons.directions_car_rounded,
      'Card' => Icons.credit_card_rounded,
      'Loan' => Icons.account_balance_rounded,
      'School' => Icons.school_rounded,
      'A person' => Icons.person_rounded,
      _ => Icons.receipt_rounded,
    };

/// A tinted square with an icon.
class IconTile extends StatelessWidget {
  const IconTile(this.icon, {super.key, this.color = C.raised, this.ink = C.text, this.size = 44});
  final IconData icon;
  final Color color, ink;
  final double size;
  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(size * 0.34)),
          child: Icon(icon, size: size * 0.5, color: ink),
        ),
      );
}

class ProgressBar extends StatelessWidget {
  const ProgressBar({super.key, required this.value, required this.color, this.track = C.raised, this.extra = 0, this.height = 10});

  /// From 0 to 1.
  final double value;

  /// A white part after [value].
  final double extra;
  final Color color, track;
  final double height;

  @override
  Widget build(BuildContext context) {
    final a = value.clamp(0.0, 1.0), b = extra.clamp(0.0, 1.0 - a);
    return ExcludeSemantics(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(height),
        child: SizedBox(
          height: height,
          child: ColoredBox(
            color: track,
            child: Row(children: [
              if (a > 0) Expanded(flex: (a * 1000).round(), child: ColoredBox(color: color, child: const SizedBox.expand())),
              if (b > 0) Expanded(flex: (b * 1000).round(), child: const ColoredBox(color: C.text, child: SizedBox.expand())),
              if (a + b < 1) Expanded(flex: ((1 - a - b) * 1000).round(), child: const SizedBox()),
            ]),
          ),
        ),
      ),
    );
  }
}

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../money/format.dart';
import 'theme.dart';

/// An amount in tabular figures.
class MoneyText extends StatelessWidget {
  const MoneyText(this.cents, {super.key, this.style, this.whole = false, this.plus = false, this.suffix = ''});

  final int cents;
  final TextStyle? style;

  /// Round down to whole dollars.
  final bool whole;
  final bool plus;
  final String suffix;

  @override
  Widget build(BuildContext context) => Text(
        '${formatMoney(whole ? floorDollars(cents) : cents, plus: plus)}$suffix',
        style: T.tabular(style ?? T.cardTitle),
        maxLines: 1,
        softWrap: false,
        overflow: TextOverflow.ellipsis,
      );
}

/// The big number. It shrinks rather than overflowing on narrow phones.
class HeroAmount extends StatelessWidget {
  const HeroAmount(this.cents, {super.key, this.color = C.text});
  final int cents;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final text = formatWhole(cents);
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerLeft,
      child: Text(text, style: T.hero_(text).copyWith(color: color)),
    );
  }
}

class _TopHighlight extends CustomPainter {
  const _TopHighlight(this.radius, this.opacity);
  final double radius, opacity;

  @override
  void paint(Canvas canvas, Size size) {
    final r = radius.clamp(0.0, size.shortestSide / 2);
    if (r == 0) return;
    final path = Path()
      ..moveTo(0.5, r)
      ..arcToPoint(Offset(r, 0.5), radius: Radius.circular(r))
      ..lineTo(size.width - r, 0.5)
      ..arcToPoint(Offset(size.width - 0.5, r), radius: Radius.circular(r));
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Colors.white.withValues(alpha: opacity), Colors.white.withValues(alpha: 0)],
        ).createShader(Rect.fromLTWH(0, 0, size.width, r)),
    );
  }

  @override
  bool shouldRepaint(_TopHighlight old) => old.radius != radius || old.opacity != opacity;
}

class AppCard extends StatelessWidget {
  const AppCard({
    super.key,
    required this.child,
    this.color = C.surface,
    this.radius = D.cardRadius,
    this.padding = const EdgeInsets.all(20),
    this.onTap,
    this.semanticLabel,
  });

  final Widget child;
  final Color color;
  final double radius;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) => Semantics(
        label: semanticLabel,
        button: onTap != null ? true : null,
        child: Material(
          color: color,
          borderRadius: BorderRadius.circular(radius),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: CustomPaint(
              foregroundPainter: _TopHighlight(radius, color == C.accent ? 0.25 : 0.08),
              child: Padding(padding: padding, child: child),
            ),
          ),
        ),
      );
}

enum ButtonKind { primary, secondary, accent }

class AppButton extends StatelessWidget {
  const AppButton(
    this.label, {
    super.key,
    required this.onPressed,
    this.kind = ButtonKind.primary,
    this.height = D.buttonHeight,
    this.expand = true,
    this.icon,
    this.busy = false,
    this.color,
    this.textColor,
  });

  final String label;
  final VoidCallback? onPressed;
  final ButtonKind kind;
  final double height;
  final bool expand;
  final IconData? icon;
  final bool busy;
  final Color? color, textColor;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null && !busy;
    final fill = !enabled
        ? C.raised
        : color ??
            switch (kind) {
              ButtonKind.primary => C.text,
              ButtonKind.secondary => C.raised,
              ButtonKind.accent => C.accentDeep,
            };
    final ink = !enabled ? C.textMuted : textColor ?? (kind == ButtonKind.primary && color == null ? C.background : C.text);
    return Semantics(
      button: true,
      enabled: enabled,
      child: Material(
        color: fill,
        shape: const StadiumBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: enabled ? onPressed : null,
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: height, minWidth: 44),
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: height > 50 ? 24 : 16, vertical: 6),
              child: Row(
                mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (busy)
                    const Padding(
                      padding: EdgeInsets.only(right: 10),
                      child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: C.textSoft)),
                    )
                  else if (icon != null)
                    Padding(padding: const EdgeInsets.only(right: 8), child: Icon(icon, size: 20, color: ink)),
                  Flexible(
                    child: Text(label, textAlign: TextAlign.center, style: T.tabular(T.button).copyWith(color: ink)),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A plain text button like Back or Cancel, with a full-size touch target.
class LinkButton extends StatelessWidget {
  const LinkButton(this.label, {super.key, required this.onPressed, this.color = C.link});
  final String label;
  final VoidCallback? onPressed;
  final Color color;

  @override
  Widget build(BuildContext context) => TextButton(
        onPressed: onPressed,
        style: TextButton.styleFrom(
          minimumSize: const Size(44, 44),
          padding: const EdgeInsets.symmetric(horizontal: 8),
          foregroundColor: color,
        ),
        child: Text(label, style: T.w(T.body, 600, onPressed == null ? C.textMuted : color)),
      );
}

class RoundIconButton extends StatelessWidget {
  const RoundIconButton(this.icon, {super.key, required this.label, required this.onPressed, this.dot = false, this.size = 44});
  final IconData icon;
  final String label;
  final VoidCallback? onPressed;
  final bool dot;
  final double size;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: label,
        excludeSemantics: true,
        onTap: onPressed,
        child: Tooltip(
          message: label,
          child: Material(
            color: C.surface,
            shape: const CircleBorder(),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onPressed,
              child: SizedBox(
                width: size,
                height: size,
                child: Stack(alignment: Alignment.center, children: [
                  Icon(icon, size: 22, color: C.text),
                  if (dot)
                    const Positioned(
                      top: 10,
                      right: 11,
                      child: DecoratedBox(
                        decoration: BoxDecoration(color: C.cardDebt, shape: BoxShape.circle),
                        child: SizedBox(width: 9, height: 9),
                      ),
                    ),
                ]),
              ),
            ),
          ),
        ),
      );
}

class Segmented<V> extends StatelessWidget {
  const Segmented({super.key, required this.options, required this.value, required this.onChanged, this.track = C.surface});
  final Map<V, String> options;
  final V value;
  final ValueChanged<V> onChanged;
  final Color track;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(color: track, borderRadius: BorderRadius.circular(26)),
        child: Row(children: [
          for (final e in options.entries)
            Expanded(
              child: Semantics(
                button: true,
                selected: e.key == value,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => onChanged(e.key),
                  child: AnimatedContainer(
                    duration: D.motionOf(context),
                    curve: Curves.easeOut,
                    constraints: const BoxConstraints(minHeight: 44),
                    alignment: Alignment.center,
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    decoration: BoxDecoration(
                      color: e.key == value ? C.selected : C.selected.withValues(alpha: 0),
                      borderRadius: BorderRadius.circular(22),
                    ),
                    child: Text(
                      e.value,
                      textAlign: TextAlign.center,
                      style: T.w(T.label, 600, e.key == value ? C.text : C.textSoft),
                    ),
                  ),
                ),
              ),
            ),
        ]),
      );
}

enum ChipTone { good, bad, neutral, held, dueSoon, overdue }

class StatusChip extends StatelessWidget {
  const StatusChip(this.label, {super.key, this.tone = ChipTone.neutral});
  final String label;
  final ChipTone tone;

  @override
  Widget build(BuildContext context) {
    final (fill, ink) = switch (tone) {
      ChipTone.good => (C.goodFill, C.good),
      ChipTone.bad => (C.badFill, C.bad),
      ChipTone.neutral => (C.raised, C.textBody),
      ChipTone.held => (C.heldFill, C.held),
      ChipTone.dueSoon => (C.background, C.dueSoon),
      ChipTone.overdue => (C.background, C.overdue),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(color: fill, borderRadius: BorderRadius.circular(20)),
      child: Text(label, style: T.tabular(T.w(T.caption, 600, ink))),
    );
  }
}

/// A choice chip, used for filters and pickers.
class ChoicePill extends StatelessWidget {
  const ChoicePill(this.label, {super.key, required this.selected, required this.onTap, this.icon, this.color, this.fill = C.surface});
  final String label;
  final Color fill;
  final bool selected;
  final VoidCallback onTap;
  final IconData? icon;
  final Color? color;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        selected: selected,
        child: Material(
          color: selected ? C.text : fill,
          shape: const StadiumBorder(),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 44),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  if (icon != null)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: Icon(icon, size: 18, color: selected ? C.background : color ?? C.textSoft),
                    ),
                  Flexible(child: Text(label, style: T.w(T.caption, 600, selected ? C.background : C.textBody))),
                ]),
              ),
            ),
          ),
        ),
      );
}

class AppField extends StatelessWidget {
  const AppField({
    super.key,
    required this.label,
    this.controller,
    this.hint,
    this.money = false,
    this.digits = false,
    this.obscure = false,
    this.onChanged,
    this.error,
    this.fill = C.background,
    this.keyboardType,
    this.autofillHints,
    this.suffix,
  });

  final String label;
  final TextEditingController? controller;
  final String? hint, error, suffix;
  final bool money, digits, obscure;
  final ValueChanged<String>? onChanged;
  final Color fill;
  final TextInputType? keyboardType;
  final Iterable<String>? autofillHints;

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        ExcludeSemantics(child: Text(label, style: T.w(T.caption, 500, C.textSoft))),
        const SizedBox(height: 8),
        Semantics(
          label: label,
          child: TextField(
            controller: controller,
            obscureText: obscure,
            onChanged: onChanged,
            autofillHints: autofillHints,
            keyboardType: keyboardType ??
                (money
                    ? const TextInputType.numberWithOptions(decimal: true)
                    : digits
                        ? TextInputType.number
                        : null),
            inputFormatters: [
              if (money) FilteringTextInputFormatter.allow(RegExp(r'^\d{0,7}(\.\d{0,2})?')),
              if (digits) FilteringTextInputFormatter.digitsOnly,
            ],
            style: T.tabular(T.w(T.cardTitle, 500)),
            cursorColor: C.link,
            decoration: InputDecoration(
              isDense: true,
              constraints: const BoxConstraints(minHeight: D.inputHeight),
              filled: true,
              fillColor: fill,
              hintText: hint,
              hintStyle: T.w(T.cardTitle, 400, C.textMuted),
              prefixText: money ? '\$' : null,
              prefixStyle: T.w(T.cardTitle, 500),
              suffixText: suffix,
              suffixStyle: T.caption,
              contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(D.inputRadius), borderSide: BorderSide.none),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(D.inputRadius),
                borderSide: const BorderSide(color: C.link, width: 2),
              ),
            ),
          ),
        ),
        if (error != null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Semantics(liveRegion: true, child: Text(error!, style: T.w(T.caption, 500, C.bad))),
          ),
      ]);
}

class SwitchRow extends StatelessWidget {
  const SwitchRow({super.key, required this.title, this.subtitle, required this.value, required this.onChanged, this.leading});
  final String title;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool>? onChanged;
  final Widget? leading;

  @override
  Widget build(BuildContext context) => MergeSemantics(
        child: InkWell(
          onTap: onChanged == null ? null : () => onChanged!(!value),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 56),
            child: Row(children: [
              if (leading != null) ...[leading!, const SizedBox(width: 12)],
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                  Text(title, style: T.cardTitle),
                  if (subtitle != null) Text(subtitle!, style: T.caption),
                ]),
              ),
              const SizedBox(width: 12),
              Switch(
                value: value,
                onChanged: onChanged,
                activeThumbColor: C.text,
                activeTrackColor: C.accent,
                inactiveThumbColor: C.textSoft,
                inactiveTrackColor: C.raised,
              ),
            ]),
          ),
        ),
      );
}

/// Opens a bottom sheet in the app's style.
Future<R?> showAppSheet<R>(BuildContext context, WidgetBuilder builder) => showModalBottomSheet<R>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: C.surface,
      barrierColor: D.barrier,
      sheetAnimationStyle: AnimationStyle(duration: D.motionOf(context), reverseDuration: D.motionOf(context)),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(D.sheetRadius))),
      clipBehavior: Clip.antiAlias,
      builder: (context) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(D.margin, 20, D.margin, 28),
          child: builder(context),
        ),
      ),
    );

class SheetHeader extends StatelessWidget {
  const SheetHeader(this.title, {super.key});
  final String title;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: Row(children: [
          Expanded(child: Semantics(header: true, child: Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, style: T.section))),
          LinkButton('Cancel', onPressed: () => Navigator.of(context).pop()),
        ]),
      );
}

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.title, {super.key, this.action, this.onAction});
  final String title;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 28, bottom: 8),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Row(children: [
            Expanded(child: Semantics(header: true, child: Text(title, style: T.section))),
            if (action != null) LinkButton(action!, onPressed: onAction),
          ]),
        ),
      );
}

void showMessage(BuildContext context, String text) => ScaffoldMessenger.of(context)
  ..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(
    content: Text(text, style: T.w(T.body, 500, C.text)),
    backgroundColor: C.raised,
    behavior: SnackBarBehavior.floating,
    margin: const EdgeInsets.fromLTRB(20, 0, 20, 100),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
  ));

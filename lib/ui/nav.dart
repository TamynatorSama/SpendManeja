import 'package:flutter/material.dart';

import 'theme.dart';

const navTabs = [
  (label: 'Home', filled: Icons.home_rounded, outline: Icons.home_outlined),
  (label: 'Activity', filled: Icons.receipt_long_rounded, outline: Icons.receipt_long_outlined),
  (label: 'Plan', filled: Icons.pie_chart_rounded, outline: Icons.pie_chart_outline_rounded),
  (label: 'Goals', filled: Icons.flag_rounded, outline: Icons.outlined_flag_rounded),
  (label: 'Debt', filled: Icons.credit_card_rounded, outline: Icons.credit_card_outlined),
];

class FloatingNav extends StatelessWidget {
  const FloatingNav({super.key, required this.index, required this.onSelect});
  final int index;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) => Container(
        width: D.navWidth,
        height: D.navHeight,
        padding: const EdgeInsets.symmetric(horizontal: 9),
        decoration: BoxDecoration(
          color: C.raised,
          border: Border.all(color: C.navBorder),
          borderRadius: BorderRadius.circular(D.navRadius),
          boxShadow: const [BoxShadow(offset: Offset(0, 16), blurRadius: 36, color: Color(0x99000000))],
        ),
        child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          for (final (i, tab) in navTabs.indexed)
            Flexible(
              flex: i == index ? 116 : 52,
              child: Semantics(
                button: true,
                selected: i == index,
                label: tab.label,
                excludeSemantics: true,
                onTap: () => onSelect(i),
                child: GestureDetector(
                  key: ValueKey('nav-${tab.label}'),
                  behavior: HitTestBehavior.opaque,
                  onTap: () => onSelect(i),
                  child: AnimatedContainer(
                    duration: D.motionOf(context),
                    curve: Curves.easeOut,
                    width: i == index ? 116 : 52,
                    height: 50,
                    decoration: BoxDecoration(
                      color: i == index ? C.text : C.text.withValues(alpha: 0),
                      borderRadius: BorderRadius.circular(25),
                    ),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        Icon(i == index ? tab.filled : tab.outline, size: 24, color: i == index ? C.background : C.textBody),
                        if (i == index) ...[
                          const SizedBox(width: 6),
                          Text(tab.label, style: T.w(T.caption, 700, C.background)),
                        ],
                      ]),
                    ),
                  ),
                ),
              ),
            ),
        ]),
      );
}

/// The tab screens with the nav floating above them.
class NavShell extends StatelessWidget {
  const NavShell({super.key, required this.index, required this.onSelect, required this.child});
  final int index;
  final ValueChanged<int> onSelect;
  final Widget child;

  @override
  Widget build(BuildContext context) => Scaffold(
        body: Stack(children: [
          Positioned.fill(child: child),
          Positioned(
            left: 5,
            right: 5,
            bottom: D.navBottom + MediaQuery.viewPaddingOf(context).bottom,
            child: Center(child: FloatingNav(index: index, onSelect: onSelect)),
          ),
        ]),
      );
}

import 'package:flutter/material.dart';

/// Every design value in the app lives in this file.
abstract final class C {
  static const background = Color(0xFF0C0D10);
  static const surface = Color(0xFF1D2025);
  static const raised = Color(0xFF2A2D34);
  static const selected = Color(0xFF3C414B);
  static const line = Color(0xFF343841);
  static const navBorder = Color(0xFF43474F);
  static const text = Color(0xFFFFFFFF);
  static const textSoft = Color(0xFFB4B9C4);
  static const textMuted = Color(0xFFA2A8B4);
  static const textBody = Color(0xFFC3C7D0);
  static const accent = Color(0xFF1F66F0);
  static const accentDeep = Color(0xFF1549B4);
  static const link = Color(0xFF8DBBFF);
  static const chart = Color(0xFF4D94FF);
  static const chartFill = Color(0xFF14294A);
  static const goodFill = Color(0xFF123524);
  static const good = Color(0xFF6FE3A1);
  static const badFill = Color(0xFF472012);
  static const bad = Color(0xFFFFB08A);
  static const dueSoon = Color(0xFFFFC262);
  static const heldFill = Color(0xFF33240F);
  static const held = Color(0xFFFFC067);
  static const overdue = Color(0xFFFF6B5A);
  static const cardDebt = Color(0xFFFF7A3D);
  static const cardDebtShape = Color(0xFFF26425);
  static const loan = Color(0xFF2A4D8F);
  static const loanShape = Color(0xFF213F78);

  static const groceries = Color(0xFF1FA06A);
  static const eatingOut = Color(0xFFDB7A1E);
  static const transport = Color(0xFF4C8DFF);
  static const other = Color(0xFFE5558F);

  static const planMonthly = Color(0xFF8E95A3);
  static const planOneTime = Color(0xFF3CC8C8);
  static const planDebt = Color(0xFFFF7A3D);
  static const planGoals = Color(0xFFFF6A8E);

  /// Goal cards cycle through these: card, accent, track.
  static const goals = [
    (card: Color(0xFF3A1A25), accent: Color(0xFFFF8FAA), track: Color(0xFF6B3345)),
    (card: Color(0xFF33240F), accent: Color(0xFFFFC067), track: Color(0xFF654A22)),
    (card: Color(0xFF14294A), accent: Color(0xFF6FB1FF), track: Color(0xFF24406E)),
    (card: Color(0xFF123524), accent: Color(0xFF5FD38D), track: Color(0xFF1F5A3A)),
  ];
}

abstract final class T {
  static const _tabular = [FontFeature.tabularFigures()];

  static TextStyle _s(double size, double weight, Color color, {double? line, double spacing = 0}) => TextStyle(
        fontFamily: 'Geist',
        fontSize: size,
        fontWeight: FontWeight.values[(weight ~/ 100) - 1],
        fontVariations: [FontVariation.weight(weight)],
        color: color,
        height: line == null ? null : line / size,
        letterSpacing: size * spacing,
        leadingDistribution: TextLeadingDistribution.even,
      );

  static final hero = _s(76, 800, C.text, line: 80, spacing: -0.045).copyWith(fontFeatures: _tabular);
  static final heroLong = _s(62, 800, C.text, line: 80, spacing: -0.045).copyWith(fontFeatures: _tabular);
  static final title = _s(40, 800, C.text, line: 44, spacing: -0.035);
  static final section = _s(20, 700, C.text, line: 26, spacing: -0.01);
  static final cardTitle = _s(17, 600, C.text, line: 22);
  static final button = _s(17, 600, C.text, line: 22);
  static final body = _s(16, 400, C.textBody, line: 23);
  static final label = _s(16, 500, C.textSoft, line: 22);
  static final caption = _s(15, 400, C.textMuted, line: 20);
  static final small = _s(14, 500, C.textMuted, line: 18);

  static TextStyle hero_(String amount) => amount.length > 5 ? heroLong : hero;

  /// The same style with another weight. The variable font needs both values.
  static TextStyle w(TextStyle s, double weight, [Color? color]) => s.copyWith(
        fontWeight: FontWeight.values[(weight ~/ 100) - 1],
        fontVariations: [FontVariation.weight(weight)],
        color: color,
      );

  static TextStyle tabular(TextStyle s) => s.copyWith(fontFeatures: _tabular);
}

abstract final class D {
  static const margin = 20.0;
  static const cardRadius = 26.0;
  static const heroRadius = 34.0;
  static const sheetRadius = 36.0;
  static const inputRadius = 18.0;
  static const buttonHeight = 58.0;
  static const inputHeight = 52.0;
  static const navWidth = 350.0;
  static const navHeight = 68.0;
  static const navRadius = 34.0;
  static const navBottom = 20.0;
  static const bottomPadding = 120.0;
  static const barrier = Color(0xA8000000);
  static const motion = Duration(milliseconds: 200);

  /// Zero when the phone asks for reduced motion.
  static Duration motionOf(BuildContext context) =>
      MediaQuery.maybeDisableAnimationsOf(context) ?? false ? Duration.zero : motion;
}

ThemeData buildTheme() => ThemeData(
      brightness: Brightness.dark,
      fontFamily: 'Geist',
      scaffoldBackgroundColor: C.background,
      colorScheme: const ColorScheme.dark(
        primary: C.accent,
        onPrimary: C.text,
        surface: C.surface,
        onSurface: C.text,
        error: C.bad,
      ),
      textTheme: TextTheme(bodyMedium: T.body, bodyLarge: T.body),
      splashFactory: InkSparkle.splashFactory,
      dividerColor: C.line,
      sliderTheme: const SliderThemeData(
        activeTrackColor: C.accent,
        inactiveTrackColor: C.selected,
        thumbColor: C.text,
        overlayColor: Color(0x22FFFFFF),
        trackHeight: 8,
      ),
    );

import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;
import 'package:flutter/material.dart';

/// JalLink design tokens, taken from the client's reference screens.
/// Dark  = navy screens (Home, My Plan, Benefits, partner Today/Wallet) with cyan accents.
/// Light = white-body detail screens (Business, Profile, wallet & account pages) with blue accents.
@immutable
class JalColors extends ThemeExtension<JalColors> {
  const JalColors({
    required this.bg,
    required this.surface,
    required this.surface2,
    required this.line,
    required this.text,
    required this.muted,
    required this.primary,
    required this.primaryInk,
    required this.primarySoft,
    required this.sky,
    required this.skySoft,
    required this.gold,
    required this.goldSoft,
    required this.danger,
    required this.dangerSoft,
    required this.ok,
    required this.okSoft,
    required this.purple,
    required this.purpleSoft,
    required this.heroA,
    required this.heroB,
  });

  final Color bg, surface, surface2, line, text, muted;
  final Color primary, primaryInk, primarySoft;
  final Color sky, skySoft, gold, goldSoft, danger, dangerSoft, ok, okSoft, purple, purpleSoft;
  final Color heroA, heroB;

  // Fixed brand colours used by both modes.
  static const navy = Color(0xFF061529);
  static const navy2 = Color(0xFF0A1F3A);
  static const appBar = Color(0xFF0B2240);
  static const cyan = Color(0xFF22C7F0);
  static const cyan2 = Color(0xFF169FE0);
  static const blue = Color(0xFF1F63E6);
  static const navBar = Color(0xFF0A1C33);

  static const dark = JalColors(
    bg: navy,
    surface: Color(0xFF0C2340),
    surface2: Color(0xFF11304F),
    line: Color(0xFF1A3D60),
    text: Color(0xFFF2F7FC),
    muted: Color(0xFF9EB4CA),
    primary: cyan,
    primaryInk: Color(0xFF052033),
    primarySoft: Color(0xFF0F3756),
    sky: Color(0xFF3B8BF6),
    skySoft: Color(0xFF102F55),
    gold: Color(0xFFF5B83D),
    goldSoft: Color(0xFF3A2B10),
    danger: Color(0xFFF05252),
    dangerSoft: Color(0xFF3C1519),
    ok: Color(0xFF22C55E),
    okSoft: Color(0xFF0F3A27),
    purple: Color(0xFF9B6BFF),
    purpleSoft: Color(0xFF2A1C52),
    heroA: Color(0xFF0E3A66),
    heroB: Color(0xFF0B5C8C),
  );

  static const light = JalColors(
    bg: Color(0xFFF2F6FB),
    surface: Color(0xFFFFFFFF),
    surface2: Color(0xFFEEF3F9),
    line: Color(0xFFDCE5EF),
    text: Color(0xFF0D2440),
    muted: Color(0xFF5E7085),
    primary: blue,
    primaryInk: Color(0xFFFFFFFF),
    primarySoft: Color(0xFFE3EDFD),
    sky: Color(0xFF1F8FE6),
    skySoft: Color(0xFFE1F0FC),
    gold: Color(0xFFD98A06),
    goldSoft: Color(0xFFFFF3D6),
    danger: Color(0xFFE03B3B),
    dangerSoft: Color(0xFFFDE8E8),
    ok: Color(0xFF1E9E4A),
    okSoft: Color(0xFFDDF5E5),
    purple: Color(0xFF7C3AED),
    purpleSoft: Color(0xFFEFE7FD),
    heroA: Color(0xFF1F63E6),
    heroB: Color(0xFF3A8DF7),
  );

  @override
  JalColors copyWith({Color? bg, Color? surface}) => JalColors(
        bg: bg ?? this.bg,
        surface: surface ?? this.surface,
        surface2: surface2,
        line: line,
        text: text,
        muted: muted,
        primary: primary,
        primaryInk: primaryInk,
        primarySoft: primarySoft,
        sky: sky,
        skySoft: skySoft,
        gold: gold,
        goldSoft: goldSoft,
        danger: danger,
        dangerSoft: dangerSoft,
        ok: ok,
        okSoft: okSoft,
        purple: purple,
        purpleSoft: purpleSoft,
        heroA: heroA,
        heroB: heroB,
      );

  @override
  JalColors lerp(ThemeExtension<JalColors>? other, double t) {
    if (other is! JalColors) return this;
    Color l(Color a, Color b) => Color.lerp(a, b, t)!;
    return JalColors(
      bg: l(bg, other.bg),
      surface: l(surface, other.surface),
      surface2: l(surface2, other.surface2),
      line: l(line, other.line),
      text: l(text, other.text),
      muted: l(muted, other.muted),
      primary: l(primary, other.primary),
      primaryInk: l(primaryInk, other.primaryInk),
      primarySoft: l(primarySoft, other.primarySoft),
      sky: l(sky, other.sky),
      skySoft: l(skySoft, other.skySoft),
      gold: l(gold, other.gold),
      goldSoft: l(goldSoft, other.goldSoft),
      danger: l(danger, other.danger),
      dangerSoft: l(dangerSoft, other.dangerSoft),
      ok: l(ok, other.ok),
      okSoft: l(okSoft, other.okSoft),
      purple: l(purple, other.purple),
      purpleSoft: l(purpleSoft, other.purpleSoft),
      heroA: l(heroA, other.heroA),
      heroB: l(heroB, other.heroB),
    );
  }

  bool get isDark => bg.computeLuminance() < 0.2;
}

extension JalThemeX on BuildContext {
  JalColors get c => Theme.of(this).extension<JalColors>()!;
  TextTheme get t => Theme.of(this).textTheme;
}

/// Heading / number style (bold Inter, like the reference screens).
TextStyle sora(double size, {FontWeight weight = FontWeight.w700, Color? color, double? height}) =>
    TextStyle(fontFamily: 'Inter', fontSize: size, fontWeight: weight, color: color, height: height, letterSpacing: -0.2);

/// Cyan button gradient used on dark screens ("Send the code", "Continue", "Refer a Delivery Partner").
const cyanGradient = LinearGradient(colors: [Color(0xFF3FE0F5), JalColors.cyan2]);

/// Blue gradient used for balance cards and selected plan tiles.
const blueGradient = LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF2F6BF0), Color(0xFF5B3BE6)]);

class AppTheme {
  static ThemeData build(JalColors c, Brightness b) {
    final base = ThemeData(useMaterial3: true, brightness: b, fontFamily: 'Inter');
    final text = base.textTheme.apply(fontFamily: 'Inter').apply(bodyColor: c.text, displayColor: c.text);
    return base.copyWith(
      scaffoldBackgroundColor: c.bg,
      colorScheme: ColorScheme.fromSeed(
        seedColor: c.primary,
        brightness: b,
        primary: c.primary,
        onPrimary: c.primaryInk,
        surface: c.surface,
        onSurface: c.text,
        error: c.danger,
      ),
      textTheme: text,
      extensions: [c],
      pageTransitionsTheme: const PageTransitionsTheme(builders: {
        TargetPlatform.android: ZoomPageTransitionsBuilder(),
        TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
      }),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: c.primary,
          foregroundColor: c.primaryInk,
          disabledBackgroundColor: c.line,
          minimumSize: const Size.fromHeight(52),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          textStyle: const TextStyle(fontFamily: 'Inter', fontSize: 16, fontWeight: FontWeight.w700),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: c.primary,
          backgroundColor: c.surface,
          minimumSize: const Size.fromHeight(52),
          side: BorderSide(color: c.primary.withValues(alpha: 0.6)),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          textStyle: const TextStyle(fontFamily: 'Inter', fontSize: 15, fontWeight: FontWeight.w600),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: c.primary,
          textStyle: const TextStyle(fontFamily: 'Inter', fontSize: 14, fontWeight: FontWeight.w600),
        ),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.all(Colors.white),
        trackColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? c.ok : c.line),
        trackOutlineColor: WidgetStateProperty.all(Colors.transparent),
      ),
      dividerColor: c.line,
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: const Color(0xFF0D2440),
        contentTextStyle: const TextStyle(fontFamily: 'Inter', color: Colors.white, fontWeight: FontWeight.w600),
      ),
    );
  }

  static final dark = build(JalColors.dark, Brightness.dark);
  static final light = build(JalColors.light, Brightness.light);
}

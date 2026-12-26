import 'package:flutter/material.dart';

/// JalLink colours (the "new look").
class C {
  static const paper = Color(0xFFEEF4F3);
  static const surface = Colors.white;
  static const ink = Color(0xFF10302E);
  static const muted = Color(0xFF5B7471);
  static const line = Color(0xFFD5E2E0);
  static const teal = Color(0xFF0F7C80);
  static const tealDeep = Color(0xFF0A5457);
  static const waterLight = Color(0xFF8FDCF2);
  static const water = Color(0xFF2E8FE6);
  static const marigold = Color(0xFFF4A428);
  static const marigoldDeep = Color(0xFF9A5B00);
  static const marigoldTint = Color(0xFFFDECCB);
  static const leaf = Color(0xFF2F9E5B);
  static const leafText = Color(0xFF1E6B3D);
  static const leafTint = Color(0xFFE3F1EA);
  static const red = Color(0xFFD8413A);
  static const redText = Color(0xFFB3322C);
  static const redTint = Color(0xFFFBE3E1);
  static const tealTint = Color(0xFFD7ECEA);
  static const segBack = Color(0xFFDCE8E6);
  static const inkSoft = Color(0xFFA9C7C3);
  static const inkLine = Color(0xFF24504D);
}

const fontBody = 'AnekLatin';
const fontDisplay = 'AnekLatinWide';
// Gujarati letters come from Anek Gujarati, the same design family.
const fallBody = ['AnekGujarati'];
const fallDisplay = ['AnekGujaratiWide', 'AnekGujarati'];

/// Text styles used across the app.
class Tx {
  static const display = TextStyle(fontFamily: fontDisplay, fontFamilyFallback: fallDisplay, fontWeight: FontWeight.w700, color: C.ink, height: 1.08);
  static TextStyle d(double size, {Color color = C.ink, FontWeight w = FontWeight.w700}) =>
      display.copyWith(fontSize: size, color: color, fontWeight: w, fontFeatures: const [FontFeature.tabularFigures()]);
  static const body = TextStyle(fontFamily: fontBody, fontFamilyFallback: fallBody, fontSize: 15.5, color: C.ink, height: 1.4);
  static const bodyMuted = TextStyle(fontFamily: fontBody, fontFamilyFallback: fallBody, fontSize: 14.5, color: C.muted, height: 1.45);
  static const small = TextStyle(fontFamily: fontBody, fontFamilyFallback: fallBody, fontSize: 13.5, color: C.muted, height: 1.4);
  static const label = TextStyle(fontFamily: fontBody, fontFamilyFallback: fallBody, fontSize: 14.5, color: C.ink, fontWeight: FontWeight.w600);
  static const strong = TextStyle(fontFamily: fontBody, fontFamilyFallback: fallBody, fontSize: 16, color: C.ink, fontWeight: FontWeight.w600);
  static const title = TextStyle(fontFamily: fontBody, fontFamilyFallback: fallBody, fontSize: 17, color: C.ink, fontWeight: FontWeight.w600);
  static const nums = TextStyle(fontFamily: fontBody, fontFamilyFallback: fallBody, fontFeatures: [FontFeature.tabularFigures()]);
}

ThemeData buildTheme() {
  final scheme = ColorScheme.fromSeed(seedColor: C.teal, primary: C.teal, surface: C.surface, error: C.red, brightness: Brightness.light);
  final base = ThemeData(useMaterial3: true, colorScheme: scheme, fontFamily: fontBody, fontFamilyFallback: fallBody, scaffoldBackgroundColor: C.paper);
  return base.copyWith(
    textTheme: base.textTheme.apply(bodyColor: C.ink, displayColor: C.ink, fontFamily: fontBody, fontFamilyFallback: fallBody),
    splashFactory: InkSparkle.splashFactory,
    dividerTheme: const DividerThemeData(color: C.line, thickness: 1, space: 1),
    snackBarTheme: const SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: C.ink,
      contentTextStyle: TextStyle(fontFamily: fontBody, fontFamilyFallback: fallBody, fontSize: 15, color: Colors.white),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(14))),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: C.surface,
      showDragHandle: true,
      dragHandleColor: C.line,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
    ),
    progressIndicatorTheme: const ProgressIndicatorThemeData(color: C.teal),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: C.surface,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      hintStyle: const TextStyle(color: Color(0xFF8AA19E), fontSize: 16),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: const BorderSide(color: C.line, width: 1.5)),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: const BorderSide(color: C.line, width: 1.5)),
      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: const BorderSide(color: C.ink, width: 1.8)),
      errorBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: const BorderSide(color: C.red, width: 1.5)),
      focusedErrorBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: const BorderSide(color: C.red, width: 1.8)),
      errorStyle: const TextStyle(color: C.redText, fontSize: 13.5),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.all(Colors.white),
      trackColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? C.teal : const Color(0xFFC5D3D1)),
      trackOutlineColor: WidgetStateProperty.all(Colors.transparent),
    ),
    checkboxTheme: CheckboxThemeData(
      fillColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? C.teal : Colors.transparent),
      side: const BorderSide(color: C.muted, width: 1.5),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
    ),
  );
}

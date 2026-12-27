import 'package:material_ui/material_ui.dart';

/// Every colour of the Satin Chassis style. DESIGN.md is the source; nothing else in the app names a colour.
class Chassis {
  const Chassis._({
    required this.faceTop, required this.faceBottom, required this.plateTop, required this.plateBottom, //
    required this.keylineLight, required this.keylineDark, required this.groove, required this.bezelTop,
    required this.bezelBottom, required this.ink, required this.secondary, required this.tertiary,
    required this.engrave, required this.dish, required this.discLight, required this.discDark,
  });

  final Color faceTop, faceBottom, plateTop, plateBottom, keylineLight, keylineDark, groove, bezelTop, bezelBottom;
  final Color ink, secondary, tertiary, engrave, dish, discLight, discDark;

  static const glass = Color(0xFF0F1317);
  static const glassTop = Color(0xFF07090B);
  static const onGlass = Color(0xFFFFFFFF);
  static const onGlassSoft = Color(0xC7FFFFFF);
  static const onGlassUnit = Color(0x99FFFFFF);
  static const unlit = Color(0xFF3A4146);
  static const box = Color(0xFF23292E);
  static const boxInk = Color(0xFF9AA5AC);
  static const signal = Color(0xFFE0352B);
  static const shadow = Color(0x24000000);

  static const light = Chassis._(
    faceTop: Color(0xFFE7EEF2), faceBottom: Color(0xFFD3DEE4), //
    plateTop: Color(0xFFF6F9FA), plateBottom: Color(0xFFDCE5EA),
    keylineLight: Color(0xFFFFFFFF), keylineDark: Color(0xFFA9B9C2),
    groove: Color(0xFF6F808A), bezelTop: Color(0xFF5B6870), bezelBottom: Color(0xB3FFFFFF),
    ink: Color(0xFF1F272C), secondary: Color(0xFF55636C), tertiary: Color(0xFF8C9AA3),
    engrave: Color(0xFFFFFFFF), dish: Color(0xFFAEBBC3),
    discLight: Color(0xFFFBFDFD), discDark: Color(0xFFB9C6CD),
  );
  static const dark = Chassis._(
    faceTop: Color(0xFF2A3035), faceBottom: Color(0xFF1E2327), //
    plateTop: Color(0xFF3B4349), plateBottom: Color(0xFF343B41),
    keylineLight: Color(0xFF4A535A), keylineDark: Color(0xFF15191C),
    groove: Color(0xFF121619), bezelTop: Color(0xFF05070A), bezelBottom: Color(0xFF4A535A),
    ink: Color(0xFFE4EBEF), secondary: Color(0xFFA3B0B8), tertiary: Color(0xFF727F88),
    engrave: Color(0x66000000), dish: Color(0xFF22282C),
    discLight: Color(0xFF59636A), discDark: Color(0xFF2C3338),
  );

  static Chassis of(BuildContext context) => Theme.of(context).brightness == Brightness.dark ? dark : light;

  // --- type ----------------------------------------------------------------------------------

  static const _tabular = [FontFeature.tabularFigures()];
  List<Shadow> get _drop => [Shadow(color: engrave, offset: const Offset(0, 1))];

  static const readout = TextStyle(
      fontSize: 48, fontWeight: FontWeight.w500, height: 1, letterSpacing: -1, color: onGlass, fontFeatures: _tabular);
  static const readoutUnit = TextStyle(fontSize: 21, height: 1.2, color: onGlassUnit, fontFeatures: _tabular);
  static const windowTitle = TextStyle(
      fontSize: 22, fontWeight: FontWeight.w600, height: 1.25, letterSpacing: -.3, color: onGlass);
  static const glassMeta = TextStyle(fontSize: 13, height: 1.35, color: onGlassSoft, fontFeatures: _tabular);
  static const chip = TextStyle(
      fontSize: 15, fontWeight: FontWeight.w600, height: 1.2, color: onGlass, fontFeatures: _tabular);

  TextStyle get plateTitle => TextStyle(
      fontSize: 17, fontWeight: FontWeight.w600, height: 1.3, letterSpacing: -.2, color: ink, fontFeatures: _tabular);
  TextStyle get keyGlyph => TextStyle(
      fontSize: 15, fontWeight: FontWeight.w600, height: 1.25, color: ink, fontFeatures: _tabular);
  TextStyle get body => TextStyle(fontSize: 15, height: 1.45, color: ink, fontFeatures: _tabular);
  TextStyle get meta => TextStyle(fontSize: 13, height: 1.35, color: secondary, fontFeatures: _tabular);
  TextStyle get stamp => TextStyle(
      fontSize: 11.5, fontWeight: FontWeight.w500, height: 1.3, letterSpacing: .1, color: secondary, shadows: _drop);
  TextStyle get sectionStamp => TextStyle(
      fontSize: 12.5, fontWeight: FontWeight.w700, height: 1.3, letterSpacing: .2, color: secondary, shadows: _drop);
}

/// Spacing and radii, in points.
abstract final class Gap {
  static const margin = 14.0, plate = 10.0, section = 22.0, bank = 16.0;
}

abstract final class Round {
  static const segment = Radius.circular(3), key = Radius.circular(5), icon = Radius.circular(6);
  static const plate = Radius.circular(8), glass = Radius.circular(9);
}

ThemeData chassisTheme(Brightness brightness) {
  final c = brightness == Brightness.dark ? Chassis.dark : Chassis.light;
  return ThemeData(
    brightness: brightness,
    colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF6F808A), brightness: brightness)
        .copyWith(primary: c.ink, onPrimary: c.plateTop, surface: c.faceTop, onSurface: c.ink),
    scaffoldBackgroundColor: c.faceBottom,
    splashFactory: NoSplash.splashFactory,
    highlightColor: Colors.transparent,
    textSelectionTheme: TextSelectionThemeData(
        cursorColor: c.ink, selectionColor: c.tertiary.withValues(alpha: .4), selectionHandleColor: c.groove),
  );
}

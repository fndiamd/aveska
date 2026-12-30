// Dibuat oleh export_tokens.py. Jangan diubah manual.
import 'package:material_ui/material_ui.dart';

@immutable
class AppColors extends ThemeExtension<AppColors> {
  const AppColors({
    required this.brand,
    required this.action,
    required this.onAction,
    required this.bg,
    required this.surface,
    required this.sheet,
    required this.ink,
    required this.muted,
    required this.line,
    required this.ok,
    required this.warn,
    required this.down,
    required this.okArt,
    required this.warnArt,
    required this.downArt,
    required this.okFill,
    required this.warnFill,
    required this.downFill,
    required this.termBlue,
    required this.termMagenta,
    required this.termCyan,
  });

  final Color brand;
  final Color action;
  final Color onAction;
  final Color bg;
  final Color surface;
  final Color sheet;
  final Color ink;
  final Color muted;
  final Color line;
  final Color ok;
  final Color warn;
  final Color down;
  final Color okArt;
  final Color warnArt;
  final Color downArt;
  final Color okFill;
  final Color warnFill;
  final Color downFill;
  final Color termBlue;
  final Color termMagenta;
  final Color termCyan;

  static const light = AppColors(
    brand: Color(0xFFFF385C),
    action: Color(0xFFE31C5F),
    onAction: Color(0xFFFFFFFF),
    bg: Color(0xFFFFFFFF),
    surface: Color(0xFFF4F4F4),
    sheet: Color(0xFFFFFFFF),
    ink: Color(0xFF222222),
    muted: Color(0xFF6A6A6A),
    line: Color(0xFFDDDDDD),
    ok: Color(0xFF0A7A3F),
    warn: Color(0xFF9A5200),
    down: Color(0xFFC13515),
    okArt: Color(0xFFEEF3F0),
    warnArt: Color(0xFFFFF0D9),
    downArt: Color(0xFFFFE6E1),
    okFill: Color(0xFFCFE8DA),
    warnFill: Color(0xFFFFD08A),
    downFill: Color(0xFFFFB5A7),
    termBlue: Color(0xFF1F5FBF),
    termMagenta: Color(0xFF8E3A9D),
    termCyan: Color(0xFF0B6E7A),
  );

  static const dark = AppColors(
    brand: Color(0xFFFF5A78),
    action: Color(0xFFE31C5F),
    onAction: Color(0xFFFFFFFF),
    bg: Color(0xFF161616),
    surface: Color(0xFF262626),
    sheet: Color(0xFF1F1F1F),
    ink: Color(0xFFF5F5F5),
    muted: Color(0xFFB3B3B3),
    line: Color(0xFF3D3D3D),
    ok: Color(0xFF62D394),
    warn: Color(0xFFFFBA66),
    down: Color(0xFFFF9480),
    okArt: Color(0xFF1F2925),
    warnArt: Color(0xFF35291A),
    downArt: Color(0xFF3A2320),
    okFill: Color(0xFF2C5743),
    warnFill: Color(0xFF7A5012),
    downFill: Color(0xFF87392B),
    termBlue: Color(0xFF7DB3FF),
    termMagenta: Color(0xFFE29BF0),
    termCyan: Color(0xFF6FD3E0),
  );

  @override
  AppColors copyWith({
    Color? brand,
    Color? action,
    Color? onAction,
    Color? bg,
    Color? surface,
    Color? sheet,
    Color? ink,
    Color? muted,
    Color? line,
    Color? ok,
    Color? warn,
    Color? down,
    Color? okArt,
    Color? warnArt,
    Color? downArt,
    Color? okFill,
    Color? warnFill,
    Color? downFill,
    Color? termBlue,
    Color? termMagenta,
    Color? termCyan,
  }) => AppColors(
    brand: brand ?? this.brand,
    action: action ?? this.action,
    onAction: onAction ?? this.onAction,
    bg: bg ?? this.bg,
    surface: surface ?? this.surface,
    sheet: sheet ?? this.sheet,
    ink: ink ?? this.ink,
    muted: muted ?? this.muted,
    line: line ?? this.line,
    ok: ok ?? this.ok,
    warn: warn ?? this.warn,
    down: down ?? this.down,
    okArt: okArt ?? this.okArt,
    warnArt: warnArt ?? this.warnArt,
    downArt: downArt ?? this.downArt,
    okFill: okFill ?? this.okFill,
    warnFill: warnFill ?? this.warnFill,
    downFill: downFill ?? this.downFill,
    termBlue: termBlue ?? this.termBlue,
    termMagenta: termMagenta ?? this.termMagenta,
    termCyan: termCyan ?? this.termCyan,
  );

  @override
  AppColors lerp(covariant AppColors? other, double t) {
    if (other == null) return this;
    return AppColors(
      brand: Color.lerp(brand, other.brand, t)!,
      action: Color.lerp(action, other.action, t)!,
      onAction: Color.lerp(onAction, other.onAction, t)!,
      bg: Color.lerp(bg, other.bg, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      sheet: Color.lerp(sheet, other.sheet, t)!,
      ink: Color.lerp(ink, other.ink, t)!,
      muted: Color.lerp(muted, other.muted, t)!,
      line: Color.lerp(line, other.line, t)!,
      ok: Color.lerp(ok, other.ok, t)!,
      warn: Color.lerp(warn, other.warn, t)!,
      down: Color.lerp(down, other.down, t)!,
      okArt: Color.lerp(okArt, other.okArt, t)!,
      warnArt: Color.lerp(warnArt, other.warnArt, t)!,
      downArt: Color.lerp(downArt, other.downArt, t)!,
      okFill: Color.lerp(okFill, other.okFill, t)!,
      warnFill: Color.lerp(warnFill, other.warnFill, t)!,
      downFill: Color.lerp(downFill, other.downFill, t)!,
      termBlue: Color.lerp(termBlue, other.termBlue, t)!,
      termMagenta: Color.lerp(termMagenta, other.termMagenta, t)!,
      termCyan: Color.lerp(termCyan, other.termCyan, t)!,
    );
  }
}

abstract final class AppSpace {
  static const double s1 = 4;
  static const double s2 = 8;
  static const double s3 = 12;
  static const double s4 = 16;
  static const double s5 = 24;
  static const double s6 = 32;
}

abstract final class AppRadius {
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 20;
  static const double xl = 32;
}

abstract final class AppText {
  static const double caption = 14;
  static const double body = 16;
  static const double title = 22;
  static const double display = 28;
}

abstract final class AppSize {
  static const double touch = 48;
}

abstract final class AppMotion {
  static const fast = Duration(milliseconds: 220);
}

ThemeData buildTheme(Brightness b) {
  final c = b == Brightness.dark ? AppColors.dark : AppColors.light;
  return ThemeData(
    useMaterial3: true,
    colorScheme: ColorScheme.fromSeed(
      seedColor: c.brand,
      brightness: b,
      primary: c.action,
      onPrimary: c.onAction,
      surface: c.bg,
      onSurface: c.ink,
      error: c.down,
    ),
    scaffoldBackgroundColor: c.bg,
    dividerColor: c.line,
    extensions: [c],
  );
}

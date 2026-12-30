import 'package:material_ui/material_ui.dart';
import 'package:xterm2/flutter.dart' show TerminalTheme;

import 'aveska_tokens.dart';

/// Full app theme built on the generated tokens. Widgets read colours from
/// [AppColors] and type from [TextTheme]; this file is the only place that
/// turns tokens into component styles.

const fontFamily = 'Figtree';

// Line heights and tracking from the prototype's base CSS.
const _bodyHeight = 1.4;
const _headingHeight = 1.2;
const _numberHeight = 1.3;
const _headingTracking = -0.01;

TextTheme _textTheme(AppColors c) {
  TextStyle style(double size, FontWeight weight, double height) => TextStyle(
    fontFamily: fontFamily,
    fontSize: size,
    fontWeight: weight,
    height: height,
    color: c.ink,
    letterSpacing: height == _headingHeight ? size * _headingTracking : 0,
  );

  return TextTheme(
    // Screen headline: "2 hal perlu dicek".
    headlineMedium: style(AppText.display, FontWeight.w600, _headingHeight),
    // Section titles: "Berjalan normal".
    titleLarge: style(AppText.title, FontWeight.w600, _headingHeight),
    // Card names, metric values, bold rows.
    titleMedium: style(AppText.body, FontWeight.w600, _numberHeight),
    bodyLarge: style(AppText.body, FontWeight.w400, _bodyHeight),
    bodyMedium: style(AppText.caption, FontWeight.w400, _bodyHeight),
    labelLarge: style(AppText.body, FontWeight.w600, _bodyHeight),
    // Tabs and navigation.
    labelMedium: style(AppText.caption, FontWeight.w500, _bodyHeight),
    // Status labels.
    labelSmall: style(AppText.caption, FontWeight.w600, _bodyHeight),
  );
}

ThemeData appTheme(Brightness brightness) {
  final base = buildTheme(brightness);
  final c = base.extension<AppColors>()!;
  final text = _textTheme(c);
  final buttonShape = RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(AppRadius.md),
  );
  const buttonSize = Size(AppSize.touch, AppSize.touch);
  const buttonPadding = EdgeInsets.symmetric(horizontal: AppSpace.s5);

  return base.copyWith(
    textTheme: text,
    primaryTextTheme: text,
    iconTheme: IconThemeData(color: c.ink, size: AppSpace.s5),
    dividerTheme: DividerThemeData(color: c.line, thickness: 1, space: 1),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      color: c.ink,
      refreshBackgroundColor: c.sheet,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: c.action,
        foregroundColor: c.onAction,
        minimumSize: buttonSize,
        padding: buttonPadding,
        shape: buttonShape,
        textStyle: text.labelLarge,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: c.ink,
        minimumSize: buttonSize,
        padding: buttonPadding,
        shape: buttonShape,
        side: BorderSide(color: c.ink),
        textStyle: text.labelLarge,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: c.ink,
        minimumSize: buttonSize,
        textStyle: text.labelLarge?.copyWith(
          decoration: TextDecoration.underline,
        ),
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: c.bg,
      surfaceTintColor: c.bg,
      indicatorColor: c.bg,
      elevation: 0,
      height: AppSize.touch + AppSpace.s4,
      labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
      labelTextStyle: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected)
            ? text.labelMedium?.copyWith(fontWeight: FontWeight.w600)
            : text.labelMedium?.copyWith(color: c.muted),
      ),
      iconTheme: WidgetStateProperty.resolveWith(
        (s) => IconThemeData(
          size: AppSpace.s5,
          color: s.contains(WidgetState.selected) ? c.brand : c.muted,
        ),
      ),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: c.sheet,
      surfaceTintColor: c.sheet,
      modalBackgroundColor: c.sheet,
      showDragHandle: false,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.xl)),
      ),
    ),
    listTileTheme: ListTileThemeData(
      contentPadding: EdgeInsets.zero,
      minVerticalPadding: AppSpace.s3,
      minTileHeight: AppSize.touch + AppSpace.s2,
      horizontalTitleGap: AppSpace.s4,
      iconColor: c.ink,
      titleTextStyle: text.bodyLarge,
      subtitleTextStyle: text.bodyMedium?.copyWith(color: c.muted),
      leadingAndTrailingTextStyle: text.titleMedium,
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.all(c.bg),
      trackColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? c.ink : c.muted,
      ),
      trackOutlineColor: WidgetStateProperty.all(Colors.transparent),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: c.bg,
      selectedColor: c.ink,
      side: BorderSide(color: c.line),
      shape: const StadiumBorder(),
      showCheckmark: false,
      labelStyle: text.labelMedium,
      secondaryLabelStyle: text.labelMedium?.copyWith(color: c.bg),
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpace.s2,
        vertical: AppSpace.s2,
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: c.sheet,
      labelStyle: text.bodyLarge?.copyWith(color: c.muted),
      floatingLabelStyle: text.bodyMedium?.copyWith(color: c.muted),
      errorStyle: text.bodyMedium?.copyWith(color: c.down),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppRadius.md),
        borderSide: BorderSide(color: c.muted),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppRadius.md),
        borderSide: BorderSide(color: c.muted),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppRadius.md),
        borderSide: BorderSide(color: c.ink, width: AppSpace.s1 / 2),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppRadius.md),
        borderSide: BorderSide(color: c.down),
      ),
    ),
    textSelectionTheme: TextSelectionThemeData(cursorColor: c.ink),
    appBarTheme: AppBarTheme(
      backgroundColor: c.bg,
      surfaceTintColor: c.bg,
      foregroundColor: c.ink,
      elevation: 0,
      scrolledUnderElevation: 0,
      titleTextStyle: text.titleMedium,
      centerTitle: true,
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: c.ink,
      contentTextStyle: text.bodyLarge?.copyWith(color: c.bg),
      behavior: SnackBarBehavior.floating,
      shape: buttonShape,
    ),
  );
}

/// Terminal colours. Bright variants repeat the normal ones, which already
/// meet text contrast on the background; "black" and "white" swap with the
/// mode so programs that use them stay readable.
TerminalTheme terminalTheme(AppColors c) => TerminalTheme(
  cursor: c.ink,
  selection: c.termBlue.withValues(alpha: 0.35),
  foreground: c.ink,
  background: c.bg,
  black: c.line,
  red: c.down,
  green: c.ok,
  yellow: c.warn,
  blue: c.termBlue,
  magenta: c.termMagenta,
  cyan: c.termCyan,
  white: c.ink,
  brightBlack: c.muted,
  brightRed: c.down,
  brightGreen: c.ok,
  brightYellow: c.warn,
  brightBlue: c.termBlue,
  brightMagenta: c.termMagenta,
  brightCyan: c.termCyan,
  brightWhite: c.ink,
  searchHitBackground: c.warnFill,
  searchHitBackgroundCurrent: c.warn,
  searchHitForeground: c.ink,
);

/// Soft shadow under floating elements such as the workspace pill.
List<BoxShadow> liftShadow(AppColors c) => [
  BoxShadow(
    color: c.ink.withValues(alpha: 0.05),
    blurRadius: 6,
    offset: const Offset(0, 2),
  ),
  BoxShadow(
    color: c.ink.withValues(alpha: 0.10),
    blurRadius: 18,
    offset: const Offset(0, 6),
  ),
];

extension AppThemeContext on BuildContext {
  AppColors get colors => Theme.of(this).extension<AppColors>()!;

  TextTheme get text => Theme.of(this).textTheme;

  /// True when the system text size is large enough that side-by-side
  /// layouts no longer fit, so widgets stack instead.
  bool get largeText =>
      MediaQuery.textScalerOf(this).scale(AppText.body) > AppText.body * 1.3;
}

import 'package:flutter/material.dart';

import 'clay_tokens.dart';

/// Material 3, themed into the clay world so stock controls match the style guide.
ThemeData clayTheme(Clay c, Brightness brightness) {
  final scheme = ColorScheme(
    brightness: brightness,
    primary: c.mint,
    onPrimary: c.onMint,
    primaryContainer: c.mint,
    onPrimaryContainer: c.onMint,
    secondary: c.mintStrong,
    onSecondary: c.surface,
    secondaryContainer: c.mint,
    onSecondaryContainer: c.onMint,
    tertiary: c.amber,
    onTertiary: c.surface,
    error: c.alarm,
    onError: Colors.white,
    errorContainer: c.error,
    onErrorContainer: c.onError,
    surface: c.surface,
    onSurface: c.ink,
    onSurfaceVariant: c.muted,
    surfaceContainerLowest: c.surface,
    surfaceContainerLow: c.surface,
    surfaceContainer: c.surface,
    surfaceContainerHigh: c.surface,
    surfaceContainerHighest: c.sunken,
    outline: c.border,
    outlineVariant: c.border,
    shadow: c.shadow,
    scrim: Colors.black,
    inverseSurface: c.ink,
    onInverseSurface: c.surface,
    inversePrimary: c.mintStrong,
    surfaceTint: Colors.transparent,
  );

  // Size-specific tracking: tighter and heavier as type grows, open at label sizes.
  final base = Typography.material2021(platform: TargetPlatform.android).black.apply(
        bodyColor: c.ink,
        displayColor: c.ink,
      );
  TextStyle? t(TextStyle? s, FontWeight w, double tracking, [double? height]) =>
      s?.copyWith(fontWeight: w, letterSpacing: tracking, height: height);
  final text = base.copyWith(
    displayLarge: t(base.displayLarge, FontWeight.w700, -1.2, 1.05),
    displayMedium: t(base.displayMedium, FontWeight.w700, -1.0, 1.05),
    displaySmall: t(base.displaySmall, FontWeight.w700, -0.8, 1.1),
    headlineLarge: t(base.headlineLarge, FontWeight.w700, -0.6, 1.15),
    headlineMedium: t(base.headlineMedium, FontWeight.w700, -0.5, 1.15),
    headlineSmall: t(base.headlineSmall, FontWeight.w700, -0.3, 1.2),
    titleLarge: t(base.titleLarge, FontWeight.w600, -0.2),
    titleMedium: t(base.titleMedium, FontWeight.w600, 0),
    titleSmall: t(base.titleSmall, FontWeight.w600, 0.1),
    labelLarge: t(base.labelLarge, FontWeight.w600, 0.2),
    labelMedium: t(base.labelMedium, FontWeight.w600, 0.3),
    labelSmall: t(base.labelSmall, FontWeight.w600, 0.4),
  );

  const stadium = StadiumBorder();
  final buttonText = text.labelLarge?.copyWith(fontSize: 15);
  RoundedRectangleBorder rounded(double r) => RoundedRectangleBorder(borderRadius: BorderRadius.circular(r));

  OutlineInputBorder field(Color color, [double width = 1]) => OutlineInputBorder(
        borderRadius: BorderRadius.circular(Clay.rMd),
        borderSide: BorderSide(color: color, width: width),
      );

  return ThemeData(
    useMaterial3: true,
    brightness: brightness,
    colorScheme: scheme,
    textTheme: text,
    scaffoldBackgroundColor: c.ground,
    canvasColor: c.ground,
    // One press language: clay sinks (PressScale / ClayPressable); no ripples anywhere.
    splashFactory: NoSplash.splashFactory,
    extensions: [c],
    appBarTheme: AppBarTheme(
      backgroundColor: c.ground,
      foregroundColor: c.ink,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      toolbarHeight: 68,
      titleTextStyle: text.headlineSmall,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: c.mint,
        foregroundColor: c.onMint,
        disabledBackgroundColor: c.sunken,
        disabledForegroundColor: c.muted,
        shape: stadium,
        minimumSize: const Size(64, 52),
        padding: const EdgeInsets.symmetric(horizontal: 22),
        textStyle: buttonText,
        elevation: 2,
        shadowColor: c.shadow.withValues(alpha: 0.5),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: c.ink,
        side: BorderSide(color: c.border, width: 1.5),
        shape: stadium,
        minimumSize: const Size(64, 52),
        padding: const EdgeInsets.symmetric(horizontal: 22),
        textStyle: buttonText,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: c.mintInk,
        shape: stadium,
        minimumSize: const Size(48, 48),
        textStyle: buttonText,
      ),
    ),
    iconButtonTheme: IconButtonThemeData(style: IconButton.styleFrom(foregroundColor: c.muted)),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: c.surface,
      foregroundColor: c.ink,
      shape: stadium,
      elevation: 4,
      highlightElevation: 2,
      extendedTextStyle: buttonText,
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: SegmentedButton.styleFrom(
        selectedBackgroundColor: c.mint,
        selectedForegroundColor: c.onMint,
        backgroundColor: c.sunken,
        foregroundColor: c.muted,
        side: BorderSide.none,
        shape: stadium,
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: c.surface,
      surfaceTintColor: Colors.transparent,
      indicatorColor: c.mint,
      indicatorShape: stadium,
      elevation: 0,
      height: 76,
      iconTheme: WidgetStateProperty.resolveWith(
        (s) => IconThemeData(color: s.contains(WidgetState.selected) ? c.onMint : c.muted),
      ),
      labelTextStyle: WidgetStateProperty.resolveWith(
        (s) => text.labelMedium?.copyWith(color: s.contains(WidgetState.selected) ? c.ink : c.muted),
      ),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: c.sunken,
      selectedColor: c.softMint,
      disabledColor: c.sunken,
      labelStyle: text.labelLarge?.copyWith(color: c.ink),
      side: BorderSide.none,
      shape: stadium,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: c.sunken,
      contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
      labelStyle: TextStyle(color: c.muted),
      floatingLabelStyle: TextStyle(color: c.mintInk, fontWeight: FontWeight.w600),
      hintStyle: TextStyle(color: c.muted),
      helperStyle: TextStyle(color: c.muted),
      border: field(Colors.transparent),
      enabledBorder: field(Colors.transparent),
      focusedBorder: field(c.mintGlow, 2.5),
      errorBorder: field(c.alarm, 1.5),
      focusedErrorBorder: field(c.alarm, 2.5),
    ),
    textSelectionTheme: TextSelectionThemeData(
      cursorColor: c.mintStrong,
      selectionColor: c.mint.withValues(alpha: 0.7),
      selectionHandleColor: c.mintStrong,
    ),
    sliderTheme: SliderThemeData(
      activeTrackColor: c.mintStrong,
      inactiveTrackColor: c.sunken,
      thumbColor: c.mintStrong,
      overlayColor: c.mintGlow.withValues(alpha: 0.25),
      valueIndicatorColor: c.ink,
      valueIndicatorTextStyle: text.labelLarge?.copyWith(color: c.surface),
      trackHeight: 6,
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? c.onMint : c.muted),
      trackColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? c.mint : c.sunken),
      trackOutlineColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? c.mint : c.border,
      ),
    ),
    checkboxTheme: CheckboxThemeData(
      fillColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? c.mint : null),
      checkColor: WidgetStatePropertyAll(c.onMint),
      shape: rounded(6),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(color: c.mintStrong, circularTrackColor: c.sunken),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: c.ink,
      contentTextStyle: text.bodyMedium?.copyWith(color: c.surface, fontWeight: FontWeight.w500),
      actionTextColor: c.softMint,
      shape: rounded(Clay.rMd),
      elevation: 6,
      insetPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: c.surface,
      surfaceTintColor: Colors.transparent,
      shape: rounded(Clay.rLg),
      titleTextStyle: text.headlineSmall,
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: c.surface,
      surfaceTintColor: Colors.transparent,
      dragHandleColor: c.border,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(Clay.rLg))),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: c.surface,
      surfaceTintColor: Colors.transparent,
      shape: rounded(Clay.rMd),
      textStyle: text.bodyLarge,
    ),
    datePickerTheme: DatePickerThemeData(
      backgroundColor: c.surface,
      surfaceTintColor: Colors.transparent,
      shape: rounded(Clay.rLg),
      headerBackgroundColor: c.mint,
      headerForegroundColor: c.onMint,
      rangeSelectionBackgroundColor: c.mint.withValues(alpha: 0.5),
    ),
    timePickerTheme: TimePickerThemeData(
      backgroundColor: c.surface,
      shape: rounded(Clay.rLg),
      dialBackgroundColor: c.sunken,
      hourMinuteShape: rounded(Clay.rMd),
      dayPeriodShape: rounded(Clay.rSm),
    ),
    listTileTheme: ListTileThemeData(
      iconColor: c.muted,
      textColor: c.ink,
      titleTextStyle: text.bodyLarge?.copyWith(color: c.ink, fontWeight: FontWeight.w600),
      subtitleTextStyle: text.bodyMedium?.copyWith(color: c.muted),
      shape: rounded(Clay.rMd),
    ),
    dividerTheme: DividerThemeData(color: c.border, thickness: 1, space: 1),
    cardTheme: CardThemeData(color: c.surface, elevation: 0, shape: rounded(Clay.rLg), margin: EdgeInsets.zero),
  );
}

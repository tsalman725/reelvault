import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../domain/models/reel_metadata.dart';

/// ReelVault's own colors, for what Material's color scheme does not cover.
class AppColors extends ThemeExtension<AppColors> {
  const AppColors({
    required this.ground,
    required this.surface,
    required this.soft,
    required this.ink,
    required this.mutedInk,
    required this.accent,
    required this.dock,
    required this.dockButton,
    required this.good,
    required this.danger,
    required this.track,
  });

  static const AppColors light = AppColors(
    ground: Color(0xFFE3EAEE),
    surface: Color(0xFFFFFFFF),
    soft: Color(0xFFCFDAE0),
    ink: Color(0xFF12202B),
    mutedInk: Color(0xFF3C4C58),
    accent: Color(0xFF5B2FE0),
    dock: Color(0xFF12202B),
    dockButton: Color(0xFF263845),
    good: Color(0xFF0B6B5A),
    danger: Color(0xFFB3201D),
    track: Color(0xFFBECBD2),
  );

  static const AppColors dark = AppColors(
    ground: Color(0xFF0C151C),
    surface: Color(0xFF1B2A35),
    soft: Color(0xFF22323D),
    ink: Color(0xFFEAF1F4),
    mutedInk: Color(0xFFAFBEC7),
    accent: Color(0xFF7650F5),
    dock: Color(0xFF16242E),
    dockButton: Color(0xFF2C3E4A),
    good: Color(0xFF45CDAE),
    danger: Color(0xFFFF8F86),
    track: Color(0xFF3A4D59),
  );

  static AppColors of(BuildContext context) =>
      Theme.of(context).extension<AppColors>()!;

  final Color ground;
  final Color surface;
  final Color soft;
  final Color ink;
  final Color mutedInk;
  final Color accent;
  final Color dock;
  final Color dockButton;
  final Color good;
  final Color danger;
  final Color track;

  /// The color on a clip's label. White text is readable on all of them.
  static Color forClip({required ReelPlatform platform, bool isAudio = false}) {
    if (isAudio) return const Color(0xFF0B7A66);
    return switch (platform) {
      ReelPlatform.instagram => const Color(0xFFC2266B),
      ReelPlatform.facebook => const Color(0xFF1B5FD0),
      ReelPlatform.youtube => const Color(0xFFC4201D),
      ReelPlatform.x => const Color(0xFF12202B),
      ReelPlatform.unknown => const Color(0xFF4A5A66),
    };
  }

  @override
  AppColors copyWith() => this;

  @override
  AppColors lerp(AppColors? other, double t) => t < 0.5 ? this : other ?? this;
}

class AppTheme {
  static const String labelFont = 'Archivo Label';

  static final ThemeData lightTheme = _build(AppColors.light, Brightness.light);
  static final ThemeData darkTheme = _build(AppColors.dark, Brightness.dark);

  /// Colors for Android's own bars. The dock is dark in both themes, so the
  /// navigation buttons [overDock] are always light.
  static SystemUiOverlayStyle overlayStyle(
    Brightness brightness, {
    bool overDock = false,
  }) {
    final icons =
        brightness == Brightness.light ? Brightness.dark : Brightness.light;
    return SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: icons,
      statusBarBrightness: brightness,
      systemNavigationBarColor: Colors.transparent,
      systemNavigationBarIconBrightness: overDock ? Brightness.light : icons,
      systemNavigationBarContrastEnforced: false,
    );
  }

  static ThemeData _build(AppColors colors, Brightness brightness) {
    final scheme = ColorScheme.fromSeed(
      seedColor: colors.accent,
      brightness: brightness,
    ).copyWith(
      primary: colors.accent,
      onPrimary: Colors.white,
      surface: colors.surface,
      onSurface: colors.ink,
      onSurfaceVariant: colors.mutedInk,
      surfaceContainerHighest: colors.soft,
      error: colors.danger,
      outline: colors.track,
    );
    final base = ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      fontFamily: 'Archivo',
      scaffoldBackgroundColor: colors.ground,
      extensions: [colors],
    );
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(12),
    );
    const normalSpacing = TextStyle(letterSpacing: 0);
    const buttonText = TextStyle(
      fontFamily: 'Archivo',
      fontSize: 17,
      fontWeight: FontWeight.w700,
    );

    return base.copyWith(
      // Material spaces letters for Roboto, which is too loose for Archivo.
      textTheme: base.textTheme.merge(
        const TextTheme(
          titleMedium: normalSpacing,
          titleSmall: normalSpacing,
          bodyLarge: normalSpacing,
          bodyMedium: normalSpacing,
          bodySmall: normalSpacing,
          labelLarge: normalSpacing,
          labelMedium: normalSpacing,
          labelSmall: normalSpacing,
        ),
      ),
      cardTheme: CardThemeData(
        color: colors.ground,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: shape,
      ),
      dividerTheme: const DividerThemeData(color: Colors.transparent),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: colors.surface,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
        ),
      ),
      dialogTheme: DialogThemeData(backgroundColor: colors.surface),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: colors.ground,
        hintStyle: TextStyle(color: colors.mutedInk),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: colors.accent, width: 2),
        ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 14,
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: colors.accent,
          foregroundColor: Colors.white,
          minimumSize: const Size.fromHeight(56),
          shape: shape,
          textStyle: buttonText,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: colors.ink,
          side: BorderSide(color: colors.track, width: 2),
          minimumSize: const Size.fromHeight(52),
          shape: shape,
          textStyle: buttonText.copyWith(fontSize: 16),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: AppColors.light.ink,
        contentTextStyle: const TextStyle(
          fontFamily: 'Archivo',
          color: Colors.white,
          fontSize: 15,
          fontWeight: FontWeight.w700,
        ),
        actionTextColor: const Color(0xFFC9B9FF),
        shape: shape,
      ),
    );
  }
}

import 'package:flutter/material.dart';
import 'wayfinder_tokens.dart';

/// Helpers tipograficos OFL embarcados offline para sinalizacao, UI e telemetria.
abstract final class WayfinderTypography {
  static TextStyle display({
    double fontSize = 20,
    FontWeight fontWeight = FontWeight.w700,
    Color color = WayfinderTokens.ink950,
  }) {
    return TextStyle(
      fontFamily: 'Archivo',
      fontSize: fontSize,
      fontWeight: fontWeight,
      letterSpacing: -0.02 * fontSize,
      color: color,
    );
  }

  static TextStyle body({
    double fontSize = 14,
    FontWeight fontWeight = FontWeight.w400,
    Color color = WayfinderTokens.ink800,
  }) {
    return TextStyle(
      fontFamily: 'PlusJakartaSans',
      fontSize: fontSize,
      fontWeight: fontWeight,
      color: color,
    );
  }

  static TextStyle telemetry({
    double fontSize = 13,
    FontWeight fontWeight = FontWeight.w600,
    Color color = WayfinderTokens.ink950,
  }) {
    return TextStyle(
      fontFamily: 'IBMPlexMono',
      fontSize: fontSize,
      fontWeight: fontWeight,
      fontFeatures: const [FontFeature.tabularFigures()],
      color: color,
    );
  }
}

/// Tema principal da plataforma Wayfinder.
abstract final class WayfinderTheme {
  static ThemeData light() {
    const colorScheme = ColorScheme.light(
      primary: WayfinderTokens.ink950,
      onPrimary: WayfinderTokens.paper0,
      secondary: WayfinderTokens.transitCobalt,
      onSecondary: WayfinderTokens.paper0,
      surface: WayfinderTokens.paper0,
      onSurface: WayfinderTokens.ink800,
      error: WayfinderTokens.statusError,
      onError: WayfinderTokens.paper0,
    );

    return ThemeData(
      useMaterial3: true,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: WayfinderTokens.paper50,
      cardColor: WayfinderTokens.paper0,
      dividerColor: WayfinderTokens.paper200,
      fontFamily: 'PlusJakartaSans',
      textTheme: TextTheme(
        headlineSmall: WayfinderTypography.display(fontSize: 22),
        titleLarge: WayfinderTypography.display(fontSize: 18),
        titleMedium: WayfinderTypography.display(fontSize: 15),
        bodyLarge: WayfinderTypography.body(fontSize: 15),
        bodyMedium: WayfinderTypography.body(fontSize: 14),
        bodySmall: WayfinderTypography.body(
          fontSize: 12,
          color: WayfinderTokens.ink600,
        ),
        labelMedium: WayfinderTypography.telemetry(fontSize: 12),
      ),
    );
  }
}

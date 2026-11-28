import 'package:flutter/material.dart';

/// Tokens imutaveis da identidade visual Wayfinder (sinalizacao arquitetonica).
abstract final class WayfinderTokens {
  // Papel tecnico (superficies claras)
  static const Color paper0 = Color(0xFFFFFFFF);
  static const Color paper50 = Color(0xFFF4F3EE);
  static const Color paper100 = Color(0xFFE9E7DF);
  static const Color paper200 = Color(0xFFD5D2C7);

  // Tinta grafite de sinalizacao
  static const Color ink950 = Color(0xFF111315);
  static const Color ink800 = Color(0xFF252A30);
  static const Color ink600 = Color(0xFF525963);
  static const Color ink400 = Color(0xFF8A919C);

  // Acento de orientacao ativa (sempre pareado com texto ink950)
  static const Color signalVolt = Color(0xFFD4FF00);
  static const Color signalVoltTint = Color(0xFFEFF6C8);

  // Telemetria espacial e Planta
  static const Color transitCobalt = Color(0xFF175CD3);
  static const Color transitCobaltSoft = Color(0xFFE8F0FE);
  static const Color anchorSky = Color(0xFF38BDF8);
  static const Color suggestionIndigo = Color(0xFF6941C6);

  // Estados semanticos
  static const Color statusOk = Color(0xFF0E7C55);
  static const Color statusOkDark = Color(0xFF34D399);
  static const Color statusOkTint = Color(0xFFE6F6EF);

  static const Color statusWarn = Color(0xFFB54708);
  static const Color statusWarnAccent = Color(0xFFF79009);
  static const Color statusWarnTint = Color(0xFFFEF0C7);

  static const Color statusError = Color(0xFFD92D20);
  static const Color statusErrorTint = Color(0xFFFEE4E2);

  // HUD da camera AR (sem BackdropFilter nem ShaderMask)
  static const Color hudPlate = Color(0xED111315);
  static const Color hudPlateBorder = Color(0x29FFFFFF);
  static const Color hudPlateSolid = Color(0xFF111315);
  static const Color minimapBg = Color(0xFF14181D);
}

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wayfinder_app/design_system/hud/hud_plate_surface.dart';
import 'package:wayfinder_app/design_system/wayfinder_theme.dart';
import 'package:wayfinder_app/design_system/wayfinder_tokens.dart';
import 'package:wayfinder_app/design_system/widgets/posicao_signage_pill.dart';
import 'package:wayfinder_app/design_system/widgets/rede_loja_badge.dart';
import 'package:wayfinder_app/main.dart';

double _channelLuminance(double channel) {
  return channel <= 0.03928
      ? channel / 12.92
      : math.pow((channel + 0.055) / 1.055, 2.4).toDouble();
}

double _relativeLuminance(Color color) {
  final r = _channelLuminance(color.r);
  final g = _channelLuminance(color.g);
  final b = _channelLuminance(color.b);
  return 0.2126 * r + 0.7152 * g + 0.0722 * b;
}

double _contrastRatio(Color a, Color b) {
  final l1 = _relativeLuminance(a);
  final l2 = _relativeLuminance(b);
  final lighter = math.max(l1, l2);
  final darker = math.min(l1, l2);
  return (lighter + 0.05) / (darker + 0.05);
}

void main() {
  group('WayfinderTokens e WayfinderTheme', () {
    test('mantem contraste WCAG nos pares criticos da especificacao', () {
      expect(
        _contrastRatio(WayfinderTokens.signalVolt, WayfinderTokens.ink950),
        greaterThanOrEqualTo(15.0),
      );
      expect(
        _contrastRatio(WayfinderTokens.ink950, WayfinderTokens.paper50),
        greaterThanOrEqualTo(12.0),
      );
      expect(
        _contrastRatio(WayfinderTokens.transitCobalt, WayfinderTokens.paper0),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        _contrastRatio(WayfinderTokens.statusError, WayfinderTokens.paper0),
        greaterThanOrEqualTo(4.5),
      );
    });

    test('configura fundo em papel tecnico e tipografia OFL com tabular-nums', () {
      final theme = WayfinderTheme.light();
      expect(theme.scaffoldBackgroundColor, WayfinderTokens.paper50);
      expect(theme.textTheme.bodyMedium?.fontFamily, 'PlusJakartaSans');
      expect(theme.textTheme.headlineSmall?.fontFamily, 'Archivo');

      final telemetryStyle = WayfinderTypography.telemetry();
      expect(telemetryStyle.fontFamily, 'IBMPlexMono');
      expect(
        telemetryStyle.fontFeatures,
        contains(const FontFeature.tabularFigures()),
      );
    });
  });

  group('Widgets Wayfinder e restricoes do HUD', () {
    testWidgets('renderiza selo multi-Rede, placa de Posicao e HUD sem blur/shader', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: WayfinderTheme.light(),
          home: const Scaffold(
            body: Column(
              children: [
                RedeLojaBadge(
                  redeNome: 'Rede Horizonte',
                  lojaNome: 'Loja Centro',
                  versaoPlanta: 4,
                ),
                PosicaoSignagePill(
                  corredorCode: 'C04',
                  detalhe: 'ESQ · CAFÉS',
                  highlightVolt: true,
                ),
                HudPlateSurface(
                  child: Text('ANC-05 CALIBRADA · 14,5 m'),
                ),
              ],
            ),
          ),
        ),
      );

      expect(find.byType(RedeLojaBadge), findsOneWidget);
      expect(find.textContaining('Rede Horizonte'), findsOneWidget);
      expect(find.textContaining('Loja Centro'), findsOneWidget);
      expect(find.textContaining('Offline pronto · Planta v4'), findsOneWidget);

      expect(find.byType(PosicaoSignagePill), findsOneWidget);
      expect(find.text('C04'), findsOneWidget);
      expect(find.text('ESQ · CAFÉS'), findsOneWidget);

      expect(find.byType(HudPlateSurface), findsOneWidget);
      expect(find.byType(BackdropFilter), findsNothing);
      expect(find.byType(ShaderMask), findsNothing);
    });

    testWidgets('WayfinderApp exibe os fluxos reais sem vitrine demo hardcoded', (
      tester,
    ) async {
      await tester.pumpWidget(const WayfinderApp());

      expect(find.text('WAYFINDER'), findsOneWidget);
      expect(find.byKey(const Key('open-buyer-flow-btn')), findsOneWidget);
      expect(find.text('Buscar Produtos (Sem Login)'), findsOneWidget);
      expect(find.text('Painel Administrativo'), findsOneWidget);
      expect(find.textContaining('Rede Horizonte'), findsNothing);
    });
  });
}

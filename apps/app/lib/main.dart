import 'package:flutter/material.dart';
import 'package:planta_core/planta_core.dart';
import 'design_system/hud/hud_plate_surface.dart';
import 'design_system/wayfinder_theme.dart';
import 'design_system/wayfinder_tokens.dart';
import 'design_system/widgets/posicao_signage_pill.dart';
import 'design_system/widgets/rede_loja_badge.dart';

void main() {
  runApp(const WayfinderApp());
}

/// Aplicacao base Wayfinder validando tema, tipografia offline e `planta_core`.
class WayfinderApp extends StatelessWidget {
  const WayfinderApp({super.key});

  @override
  Widget build(BuildContext context) {
    final MetricPoint snappedAnchor = PlantaEngine.snapPoint(
      const MetricPoint(11.18, 6.44),
    );

    return MaterialApp(
      title: 'Wayfinder',
      theme: WayfinderTheme.light(),
      home: Scaffold(
        body: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'WAYFINDER',
                  style: WayfinderTypography.display(
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 12),
                const RedeLojaBadge(
                  redeNome: 'Rede Horizonte',
                  lojaNome: 'Loja Centro',
                  versaoPlanta: 4,
                ),
                const SizedBox(height: 16),
                const Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    PosicaoSignagePill(
                      corredorCode: 'C04',
                      detalhe: 'ESQ · CAFÉS',
                      highlightVolt: true,
                    ),
                    PosicaoSignagePill(
                      corredorCode: 'C02',
                      detalhe: 'DIR · LÁCTEOS',
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                HudPlateSurface(
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'ANC-05 CALIBRADA',
                            style: WayfinderTypography.telemetry(
                              fontSize: 11,
                              color: WayfinderTokens.signalVolt,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '(${snappedAnchor.x.toStringAsFixed(2)} m, '
                            '${snappedAnchor.y.toStringAsFixed(2)} m)',
                            style: WayfinderTypography.telemetry(
                              fontSize: 14,
                              color: WayfinderTokens.paper0,
                            ),
                          ),
                        ],
                      ),
                      Text(
                        '14,5 m',
                        style: WayfinderTypography.telemetry(
                          fontSize: 22,
                          fontWeight: FontWeight.w700,
                          color: WayfinderTokens.signalVolt,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

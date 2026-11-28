import 'package:flutter/material.dart';
import '../wayfinder_theme.dart';
import '../wayfinder_tokens.dart';

/// Placa bipartida de `Posicao` inspirada em sinalizacao de metro.
class PosicaoSignagePill extends StatelessWidget {
  const PosicaoSignagePill({
    super.key,
    required this.corredorCode,
    required this.detalhe,
    this.highlightVolt = false,
  });

  final String corredorCode;
  final String detalhe;
  final bool highlightVolt;

  @override
  Widget build(BuildContext context) {
    final Color rightBg =
        highlightVolt ? WayfinderTokens.signalVolt : WayfinderTokens.paper50;

    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: WayfinderTokens.ink950, width: 1.5),
      ),
      clipBehavior: Clip.antiAlias,
      child: IntrinsicHeight(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              color: WayfinderTokens.ink950,
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
              alignment: Alignment.center,
              child: Text(
                corredorCode,
                style: WayfinderTypography.telemetry(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: WayfinderTokens.paper0,
                ),
              ),
            ),
            Container(
              color: rightBg,
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
              alignment: Alignment.center,
              child: Text(
                detalhe,
                style: WayfinderTypography.display(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: WayfinderTokens.ink950,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

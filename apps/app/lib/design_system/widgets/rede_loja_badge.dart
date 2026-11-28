import 'package:flutter/material.dart';
import '../wayfinder_theme.dart';
import '../wayfinder_tokens.dart';

/// Selo fixo multi-`Rede` e `Loja` preservando contraste da plataforma.
class RedeLojaBadge extends StatelessWidget {
  const RedeLojaBadge({
    super.key,
    required this.redeNome,
    required this.lojaNome,
    required this.versaoPlanta,
    this.siglaRede = 'RH',
  });

  final String redeNome;
  final String lojaNome;
  final int versaoPlanta;
  final String siglaRede;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: WayfinderTokens.paper0,
        border: Border.all(color: WayfinderTokens.ink950, width: 1.5),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Wrap(
        spacing: 10,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        alignment: WrapAlignment.spaceBetween,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 24,
                height: 24,
                decoration: BoxDecoration(
                  color: WayfinderTokens.ink950,
                  borderRadius: BorderRadius.circular(5),
                ),
                alignment: Alignment.center,
                child: Text(
                  siglaRede,
                  style: WayfinderTypography.display(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    color: WayfinderTokens.signalVolt,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  '$redeNome · $lojaNome',
                  style: WayfinderTypography.display(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: WayfinderTokens.ink950,
                  ),
                ),
              ),
            ],
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
            decoration: BoxDecoration(
              color: WayfinderTokens.statusOkTint,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(
                color: WayfinderTokens.statusOk.withValues(alpha: 0.35),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 7,
                  height: 7,
                  decoration: const BoxDecoration(
                    color: WayfinderTokens.statusOk,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  'Offline pronto · Planta v$versaoPlanta',
                  style: WayfinderTypography.telemetry(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: WayfinderTokens.statusOk,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

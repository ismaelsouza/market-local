import 'package:flutter/material.dart';
import '../wayfinder_tokens.dart';

/// Placa fosca solida com sombra direta exibida sobre o video da camera AR.
class HudPlateSurface extends StatelessWidget {
  const HudPlateSurface({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(12),
    this.solid = false,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final bool solid;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: solid ? WayfinderTokens.hudPlateSolid : WayfinderTokens.hudPlate,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: WayfinderTokens.hudPlateBorder),
        boxShadow: const [
          BoxShadow(
            color: Color(0x6B000000),
            blurRadius: 24,
            offset: Offset(0, 8),
          ),
        ],
      ),
      child: child,
    );
  }
}

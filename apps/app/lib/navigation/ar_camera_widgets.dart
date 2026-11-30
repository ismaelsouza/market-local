import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:planta_core/planta_core.dart';

import '../design_system/hud/hud_plate_surface.dart';
import '../design_system/wayfinder_theme.dart';
import '../design_system/wayfinder_tokens.dart';
import '../design_system/widgets/posicao_signage_pill.dart';
import '../offline/buyer_models.dart';

/// Camera simulada AR com seta `--signal-volt` sobre fundo escuro, sem BackdropFilter/ShaderMask.
class ArSimulatedCameraView extends StatelessWidget {
  const ArSimulatedCameraView({
    super.key,
    required this.snapshot,
    required this.topHud,
    required this.minimap,
    this.arrivalCard,
  });

  final NavigationSnapshot snapshot;
  final Widget topHud;
  final Widget minimap;
  final Widget? arrivalCard;

  @override
  Widget build(BuildContext context) {
    final duration = Duration(
      milliseconds: snapshot.shouldSmoothRecalibration ? 400 : 140,
    );

    return Container(
      key: const Key('nav-ar-camera-view'),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color(0xFF1A2026),
            Color(0xFF28313A),
            Color(0xFF14181D),
          ],
        ),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          Positioned.fill(
            child: CustomPaint(
              painter: _SimulatedCorridorFeedPainter(),
            ),
          ),
          Center(
            child: TweenAnimationBuilder<double>(
              key: const Key('nav-ar-arrow'),
              tween: Tween<double>(end: snapshot.relativeArrowAngleRad),
              duration: duration,
              curve: Curves.easeOutCubic,
              builder: (context, angleRad, _) {
                return Transform.rotate(
                  angle: angleRad,
                  child: CustomPaint(
                    size: const Size(128, 128),
                    painter: _SignalVoltArrowPainter(),
                  ),
                );
              },
            ),
          ),
          Positioned(
            top: 12,
            left: 12,
            right: 12,
            child: topHud,
          ),
          Positioned(
            right: 12,
            bottom: arrivalCard != null ? 210 : 12,
            child: minimap,
          ),
          if (arrivalCard != null)
            Positioned(
              left: 12,
              right: 12,
              bottom: 12,
              child: arrivalCard!,
            ),
        ],
      ),
    );
  }
}

class ArTopHudOverlay extends StatelessWidget {
  const ArTopHudOverlay({
    super.key,
    required this.snapshot,
    required this.alocacao,
    required this.confidenceLabel,
    required this.confidenceColor,
  });

  final NavigationSnapshot snapshot;
  final BuyerAlocacao? alocacao;
  final String confidenceLabel;
  final Color confidenceColor;

  @override
  Widget build(BuildContext context) {
    return HudPlateSurface(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Text(
                '${snapshot.remainingMeters.toStringAsFixed(1)} m',
                style: WayfinderTypography.telemetry(
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                  color: WayfinderTokens.signalVolt,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  snapshot.shortInstruction,
                  style: WayfinderTypography.display(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: WayfinderTokens.paper0,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (alocacao != null)
                PosicaoSignagePill(
                  corredorCode: alocacao!.corredor,
                  detalhe: '${alocacao!.detalhePlaca} (${alocacao!.posicaoCodigo})',
                  highlightVolt: true,
                ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: confidenceColor.withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: confidenceColor),
                ),
                child: Text(
                  'Confianca: $confidenceLabel',
                  style: WayfinderTypography.body(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: WayfinderTokens.paper0,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class ArMinimapOverlay extends StatefulWidget {
  const ArMinimapOverlay({
    super.key,
    required this.document,
    required this.snapshot,
    required this.nearestAnchor,
  });

  final PlantaDocument document;
  final NavigationSnapshot snapshot;
  final NearestAnchorInfo? nearestAnchor;

  @override
  State<ArMinimapOverlay> createState() => _ArMinimapOverlayState();
}

class _ArMinimapOverlayState extends State<ArMinimapOverlay> {
  bool _expanded = true;

  @override
  Widget build(BuildContext context) {
    final nearest = widget.nearestAnchor;
    return Container(
      key: const Key('ar-minimap-container'),
      width: _expanded ? 196 : 164,
      decoration: BoxDecoration(
        color: WayfinderTokens.minimapBg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: WayfinderTokens.hudPlateBorder),
        boxShadow: const [
          BoxShadow(
            color: Color(0x70000000),
            blurRadius: 16,
            offset: Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            key: const Key('ar-minimap-toggle'),
            onTap: () => setState(() => _expanded = !_expanded),
            borderRadius: BorderRadius.circular(12),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              child: Row(
                children: [
                  const Icon(
                    Icons.map_outlined,
                    size: 16,
                    color: WayfinderTokens.anchorSky,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      nearest != null
                          ? '${nearest.anchor.codigo} · ${nearest.distanceMeters.toStringAsFixed(1)} m'
                          : 'Minimapa',
                      key: const Key('ar-nearest-anchor-label'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: WayfinderTypography.telemetry(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: WayfinderTokens.signalVolt,
                      ),
                    ),
                  ),
                  Icon(
                    _expanded ? Icons.expand_more : Icons.expand_less,
                    size: 16,
                    color: WayfinderTokens.paper0,
                  ),
                ],
              ),
            ),
          ),
          if (_expanded) ...[
            SizedBox(
              key: const Key('ar-minimap-canvas'),
              height: 120,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
                child: CustomPaint(
                  painter: _MinimapPainter(
                    document: widget.document,
                    snapshot: widget.snapshot,
                    nearestAnchorId: nearest?.anchor.id,
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class ArrivalCardOverlay extends StatefulWidget {
  const ArrivalCardOverlay({
    super.key,
    required this.produto,
    required this.alocacao,
    required this.confirmed,
    required this.loadPhoto,
    required this.onConfirmFound,
    required this.onSearchAnother,
  });

  final BuyerProduto produto;
  final BuyerAlocacao? alocacao;
  final bool confirmed;
  final Future<CachedMediaPayload?> Function() loadPhoto;
  final VoidCallback onConfirmFound;
  final VoidCallback onSearchAnother;

  @override
  State<ArrivalCardOverlay> createState() => _ArrivalCardOverlayState();
}

class _ArrivalCardOverlayState extends State<ArrivalCardOverlay> {
  Uint8List? _photoBytes;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final res = await widget.loadPhoto();
      if (!mounted || res == null) return;
      setState(() => _photoBytes = res.bytes);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final aloc = widget.alocacao;
    return HudPlateSurface(
      key: const Key('nav-arrival-card'),
      solid: true,
      padding: const EdgeInsets.all(14),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              if (_photoBytes != null) ...[
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: Image.memory(
                    _photoBytes!,
                    width: 48,
                    height: 48,
                    fit: BoxFit.cover,
                  ),
                ),
                const SizedBox(width: 10),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Voce chegou ao ponto do produto',
                      style: WayfinderTypography.display(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: WayfinderTokens.signalVolt,
                      ),
                    ),
                    const SizedBox(height: 4),
                    if (aloc != null)
                      PosicaoSignagePill(
                        corredorCode: aloc.corredor,
                        detalhe: '${aloc.detalhePlaca} (${aloc.posicaoCodigo})',
                        highlightVolt: true,
                      ),
                  ],
                ),
              ),
            ],
          ),
          if (aloc?.dica != null && aloc!.dica!.trim().isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              aloc.dica!,
              style: WayfinderTypography.body(
                fontSize: 13,
                color: WayfinderTokens.paper0,
              ),
            ),
          ],
          const SizedBox(height: 12),
          Wrap(
            spacing: 10,
            runSpacing: 8,
            children: [
              ElevatedButton.icon(
                key: const Key('nav-arrival-found-btn'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: WayfinderTokens.signalVolt,
                  foregroundColor: WayfinderTokens.ink950,
                ),
                onPressed: widget.confirmed ? null : widget.onConfirmFound,
                icon: Icon(
                  widget.confirmed ? Icons.check_circle : Icons.check,
                  size: 18,
                ),
                label: Text(widget.confirmed ? 'Confirmado' : 'Encontrei'),
              ),
              OutlinedButton.icon(
                key: const Key('nav-arrival-search-another-btn'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: WayfinderTokens.paper0,
                  side: const BorderSide(color: WayfinderTokens.hudPlateBorder),
                ),
                onPressed: widget.onSearchAnother,
                icon: const Icon(Icons.search, size: 18),
                label: const Text('Buscar outro produto'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SimulatedCorridorFeedPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = const Color(0x18FFFFFF)
      ..strokeWidth = 1.2;
    final cx = size.width / 2;
    final horizon = size.height * 0.36;
    for (int i = -3; i <= 3; i++) {
      canvas.drawLine(
        Offset(cx + i * 24, horizon),
        Offset(cx + i * 110, size.height),
        p,
      );
    }
    canvas.drawLine(Offset(0, horizon), Offset(size.width, horizon), p);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _SignalVoltArrowPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    // Seta apontando para direita (0 rad) para alinhar com atan2(dy, dx).
    final path = Path()
      ..moveTo(w * 0.14, h * 0.38)
      ..lineTo(w * 0.56, h * 0.38)
      ..lineTo(w * 0.56, h * 0.18)
      ..lineTo(w * 0.90, h * 0.50)
      ..lineTo(w * 0.56, h * 0.82)
      ..lineTo(w * 0.56, h * 0.62)
      ..lineTo(w * 0.14, h * 0.62)
      ..close();

    canvas.drawPath(path, Paint()..color = WayfinderTokens.signalVolt);
    canvas.drawPath(
      path,
      Paint()
        ..color = WayfinderTokens.ink950
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _MinimapPainter extends CustomPainter {
  _MinimapPainter({
    required this.document,
    required this.snapshot,
    required this.nearestAnchorId,
  });

  final PlantaDocument document;
  final NavigationSnapshot snapshot;
  final String? nearestAnchorId;

  @override
  void paint(Canvas canvas, Size size) {
    final boundaries =
        document.blocks.whereType<WalkableBoundaryBlock>().toList();
    double minX = 0;
    double minY = 0;
    double maxX = 20;
    double maxY = 12;
    if (boundaries.isNotEmpty) {
      minX = boundaries.first.x;
      minY = boundaries.first.y;
      maxX = boundaries.first.x + boundaries.first.width;
      maxY = boundaries.first.y + boundaries.first.height;
      for (final b in boundaries.skip(1)) {
        minX = math.min(minX, b.x);
        minY = math.min(minY, b.y);
        maxX = math.max(maxX, b.x + b.width);
        maxY = math.max(maxY, b.y + b.height);
      }
    }

    final spanX = math.max(1.0, maxX - minX);
    final spanY = math.max(1.0, maxY - minY);
    final scale = math.min(
      math.max(1.0, size.width - 8) / spanX,
      math.max(1.0, size.height - 8) / spanY,
    );
    final offsetX = (size.width - spanX * scale) / 2 - minX * scale;
    final offsetY = (size.height - spanY * scale) / 2 - minY * scale;

    Offset toPx(double mx, double my) =>
        Offset(mx * scale + offsetX, my * scale + offsetY);

    final gondolaPaint = Paint()..color = const Color(0xFF2D3540);
    for (final b in document.blocks) {
      if (b is GondolaRunBlock || b is FixtureBlock) {
        final r = PlantaEngine.footprintOf(b);
        canvas.drawRect(
          Rect.fromLTWH(
            r.x * scale + offsetX,
            r.y * scale + offsetY,
            r.width * scale,
            r.height * scale,
          ),
          gondolaPaint,
        );
      }
    }

    final route = snapshot.route;
    if (route != null && route.waypoints.length >= 2) {
      final path = Path()
        ..moveTo(
          toPx(route.waypoints.first.x, route.waypoints.first.y).dx,
          toPx(route.waypoints.first.x, route.waypoints.first.y).dy,
        );
      for (final wp in route.waypoints.skip(1)) {
        final p = toPx(wp.x, wp.y);
        path.lineTo(p.dx, p.dy);
      }
      canvas.drawPath(
        path,
        Paint()
          ..color = WayfinderTokens.transitCobalt
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5,
      );
    }

    for (final a in document.blocks.whereType<AnchorBlock>()) {
      if (!a.ativa) continue;
      final pt = toPx(a.x, a.y);
      final isNearest = a.id == nearestAnchorId;
      if (isNearest) {
        canvas.drawCircle(
          pt,
          7,
          Paint()
            ..color = WayfinderTokens.signalVolt
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2,
        );
      }
      canvas.drawCircle(pt, 3.5, Paint()..color = WayfinderTokens.anchorSky);
    }

    canvas.drawCircle(
      toPx(snapshot.goal.x, snapshot.goal.y),
      4.5,
      Paint()..color = WayfinderTokens.signalVolt,
    );

    final pose = snapshot.matchedPose;
    if (pose != null) {
      canvas.drawCircle(
        toPx(pose.x, pose.y),
        4,
        Paint()..color = WayfinderTokens.paper0,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _MinimapPainter oldDelegate) {
    return oldDelegate.snapshot != snapshot ||
        oldDelegate.nearestAnchorId != nearestAnchorId;
  }
}

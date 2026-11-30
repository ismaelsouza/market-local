import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:planta_core/planta_core.dart';

import '../buyer/location_provider.dart';
import '../design_system/wayfinder_theme.dart';
import '../design_system/wayfinder_tokens.dart';
import '../design_system/widgets/posicao_signage_pill.dart';
import '../design_system/widgets/rede_loja_badge.dart';
import '../offline/buyer_models.dart';
import '../offline/buyer_sync_api_client.dart';
import '../offline/store_local_repository.dart';
import 'ar_camera_widgets.dart';
import 'native_ar_camera_view.dart';
import 'navigation_controller.dart';
import 'platform_spatial_tracker.dart';

class Navigation2dScreen extends StatefulWidget {
  const Navigation2dScreen({
    super.key,
    required this.storeData,
    required this.produto,
    required this.repository,
    required this.apiClient,
    this.spatialTracker,
    this.locationProvider,
    this.initialCalibration,
  });

  final CachedStoreData storeData;
  final BuyerProduto produto;
  final StoreLocalRepository repository;
  final BuyerSyncApiClient apiClient;
  final SpatialTracker? spatialTracker;
  final LocationProvider? locationProvider;
  final CalibrationCarryover? initialCalibration;

  @override
  State<Navigation2dScreen> createState() => _Navigation2dScreenState();
}

class _Navigation2dScreenState extends State<Navigation2dScreen> {
  late final NavigationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = NavigationController(
      storeData: widget.storeData,
      produto: widget.produto,
      repository: widget.repository,
      apiClient: widget.apiClient,
      spatialTracker: widget.spatialTracker,
      locationProvider: widget.locationProvider,
      initialCalibration: widget.initialCalibration,
    );
    _controller.initialize();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  String _statusLabel(NavigationStatus status) {
    return switch (status) {
      NavigationStatus.buscando => 'Buscando',
      NavigationStatus.aguardandoAncora => 'Aguardando Ancora',
      NavigationStatus.preCalibradoGps => 'Pre-calibrado (GPS)',
      NavigationStatus.navegandoAr => 'Navegando AR',
      NavigationStatus.navegando2d => 'Modo 2D',
      NavigationStatus.chegada => 'Chegada',
    };
  }

  ({String label, Color bg, Color fg}) _confidenceStyle(
    TrackingConfidence confidence,
  ) {
    return switch (confidence) {
      TrackingConfidence.semCalibracao => (
          label: 'Sem calibracao',
          bg: WayfinderTokens.paper100,
          fg: WayfinderTokens.ink800,
        ),
      TrackingConfidence.alta => (
          label: 'Alta',
          bg: WayfinderTokens.statusOkTint,
          fg: WayfinderTokens.statusOk,
        ),
      TrackingConfidence.media => (
          label: 'Media',
          bg: WayfinderTokens.statusWarnTint,
          fg: WayfinderTokens.statusWarn,
        ),
      TrackingConfidence.perdida => (
          label: 'Perdida',
          bg: WayfinderTokens.statusErrorTint,
          fg: WayfinderTokens.statusError,
        ),
    };
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final manifest = widget.storeData.manifest;
        final isReady = _controller.isInitialized;
        final snap = isReady ? _controller.snapshot : null;
        final aloc = _controller.activeAlocacao;
        final alocs = _controller.navigableAlocacoes;
        final conf = snap != null
            ? _confidenceStyle(snap.confidence)
            : _confidenceStyle(TrackingConfidence.semCalibracao);

        final arActive = _controller.isArViewActive;
        final isArrival = snap?.status == NavigationStatus.chegada;

        return PopScope(
          canPop: false,
          onPopInvokedWithResult: (didPop, _) {
            if (didPop) return;
            Navigator.of(context).pop(_controller.calibrationCarryover);
          },
          child: Scaffold(
            backgroundColor: WayfinderTokens.paper50,
            appBar: AppBar(
              backgroundColor: WayfinderTokens.ink950,
              foregroundColor: WayfinderTokens.paper0,
              leading: IconButton(
                icon: const Icon(Icons.arrow_back),
                onPressed: () => Navigator.of(context)
                    .pop(_controller.calibrationCarryover),
              ),
              title: Text(
                widget.produto.nome,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: WayfinderTypography.display(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: WayfinderTokens.paper0,
                ),
              ),
              actions: [
                if (isReady && _controller.tracker.isArSupported)
                  TextButton.icon(
                    key: const Key('nav-toggle-mode-btn'),
                    onPressed: _controller.toggleAr2dMode,
                    icon: Icon(
                      arActive ? Icons.map_outlined : Icons.view_in_ar,
                      color: WayfinderTokens.signalVolt,
                      size: 18,
                    ),
                    label: Text(
                      arActive ? 'Modo 2D' : 'Camera AR',
                      style: WayfinderTypography.body(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: WayfinderTokens.signalVolt,
                      ),
                    ),
                  ),
              ],
            ),
            body: !isReady || snap == null
                ? const Center(child: CircularProgressIndicator())
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (!arActive) ...[
                        Padding(
                          padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
                          child: RedeLojaBadge(
                            redeNome: manifest.redeNome,
                            lojaNome: '${manifest.lojaCodigo} · ${manifest.lojaNome}',
                            versaoPlanta: manifest.versaoPlanta,
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          child: Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: WayfinderTokens.paper0,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: WayfinderTokens.paper200),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 6,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    if (aloc != null)
                                      PosicaoSignagePill(
                                        corredorCode: aloc.corredor,
                                        detalhe:
                                            '${aloc.detalhePlaca} (${aloc.posicaoCodigo})',
                                        highlightVolt:
                                            aloc.tipo == AlocacaoTipo.principal,
                                      ),
                                    _StatusChip(
                                      label: _statusLabel(snap.status),
                                      bg: WayfinderTokens.transitCobaltSoft,
                                      fg: WayfinderTokens.transitCobalt,
                                    ),
                                    _StatusChip(
                                      label: 'Confianca: ${conf.label}',
                                      bg: conf.bg,
                                      fg: conf.fg,
                                    ),
                                    Text(
                                      '${snap.remainingMeters.toStringAsFixed(1)} m',
                                      style: WayfinderTypography.telemetry(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ],
                                ),
                                if (_controller.hasGeoref &&
                                    !snap.calibrated &&
                                    snap.preCalibratedGpsPoint != null) ...[
                                  const SizedBox(height: 8),
                                  Container(
                                    key: const Key('nav-gps-precalib-badge'),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 6,
                                    ),
                                    decoration: BoxDecoration(
                                      color: WayfinderTokens.transitCobaltSoft,
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Text(
                                      'Pre-calibracao GPS aproximada ativa; enquadre uma Ancora para precisao metrica.',
                                      style: WayfinderTypography.body(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                        color: WayfinderTokens.transitCobalt,
                                      ),
                                    ),
                                  ),
                                ],
                                if (alocs.length > 1) ...[
                                  const SizedBox(height: 8),
                                  Wrap(
                                    spacing: 8,
                                    runSpacing: 6,
                                    crossAxisAlignment: WrapCrossAlignment.center,
                                    children: [
                                      OutlinedButton.icon(
                                        key: const Key('nav-switch-alocacao-btn'),
                                        onPressed: _controller.switchToNextAlocacao,
                                        icon: const Icon(Icons.swap_horiz, size: 18),
                                        label: const Text('Trocar alocacao'),
                                      ),
                                      for (final opt in alocs)
                                        ChoiceChip(
                                          key: Key('nav-alocacao-${opt.id}'),
                                          label: Text(opt.posicaoCodigo),
                                          selected: opt.id == aloc?.id,
                                          onSelected: (_) =>
                                              _controller.switchToAlocacao(opt),
                                        ),
                                    ],
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                      ],
                      Expanded(
                        child: arActive
                            ? (_controller.tracker is PlatformSpatialTracker
                                ? NativeArCameraHost(
                                    topHud: ArTopHudOverlay(
                                      snapshot: snap,
                                      alocacao: aloc,
                                      confidenceLabel: conf.label,
                                      confidenceColor: conf.fg,
                                    ),
                                    minimap: ArMinimapOverlay(
                                      document: widget.storeData.planta.documento,
                                      snapshot: snap,
                                      nearestAnchor:
                                          _controller.nearestActiveAnchor,
                                    ),
                                    arrivalCard: isArrival
                                        ? ArrivalCardOverlay(
                                            produto: widget.produto,
                                            alocacao: aloc,
                                            confirmed:
                                                _controller.arrivalConfirmed,
                                            loadPhoto:
                                                _controller.loadProductPhoto,
                                            onConfirmFound:
                                                _controller.confirmArrivalFound,
                                            onSearchAnother: () =>
                                                Navigator.of(context).pop(
                                              _controller.calibrationCarryover,
                                            ),
                                          )
                                        : null,
                                  )
                                : ArSimulatedCameraView(
                                    snapshot: snap,
                                    topHud: ArTopHudOverlay(
                                      snapshot: snap,
                                      alocacao: aloc,
                                      confidenceLabel: conf.label,
                                      confidenceColor: conf.fg,
                                    ),
                                    minimap: ArMinimapOverlay(
                                      document: widget.storeData.planta.documento,
                                      snapshot: snap,
                                      nearestAnchor:
                                          _controller.nearestActiveAnchor,
                                    ),
                                    arrivalCard: isArrival
                                        ? ArrivalCardOverlay(
                                            produto: widget.produto,
                                            alocacao: aloc,
                                            confirmed:
                                                _controller.arrivalConfirmed,
                                            loadPhoto:
                                                _controller.loadProductPhoto,
                                            onConfirmFound:
                                                _controller.confirmArrivalFound,
                                            onSearchAnother: () =>
                                                Navigator.of(context).pop(
                                              _controller.calibrationCarryover,
                                            ),
                                          )
                                        : null,
                                  ))
                            : Stack(
                                children: [
                                  Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                    ),
                                    child: Container(
                                      key: const Key('nav-2d-canvas'),
                                      decoration: BoxDecoration(
                                        color: WayfinderTokens.paper50,
                                        borderRadius: BorderRadius.circular(12),
                                        border: Border.all(
                                          color: WayfinderTokens.ink950,
                                          width: 1.5,
                                        ),
                                      ),
                                      clipBehavior: Clip.antiAlias,
                                      child: InteractiveViewer(
                                        minScale: 0.6,
                                        maxScale: 4.0,
                                        child: LayoutBuilder(
                                          builder: (context, constraints) =>
                                              CustomPaint(
                                            size: Size(
                                              constraints.maxWidth,
                                              constraints.maxHeight,
                                            ),
                                            painter: _Navigation2dPainter(
                                              document: widget
                                                  .storeData.planta.documento,
                                              snapshot: snap,
                                              showGpsCircle:
                                                  _controller.hasGeoref &&
                                                      !snap.calibrated &&
                                                      snap.preCalibratedGpsPoint !=
                                                          null,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                  if (isArrival)
                                    Positioned(
                                      left: 20,
                                      right: 20,
                                      bottom: 12,
                                      child: ArrivalCardOverlay(
                                        produto: widget.produto,
                                        alocacao: aloc,
                                        confirmed: _controller.arrivalConfirmed,
                                        loadPhoto: _controller.loadProductPhoto,
                                        onConfirmFound:
                                            _controller.confirmArrivalFound,
                                        onSearchAnother: () =>
                                            Navigator.of(context).pop(
                                          _controller.calibrationCarryover,
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                      ),
                      if (_controller.tracker is SimulatedSpatialTracker)
                        Padding(
                          padding: const EdgeInsets.all(12),
                          child: Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              OutlinedButton(
                                key: const Key('nav-sim-read-anchor'),
                                onPressed: _controller.triggerSimulatedAnchorRead,
                                child: const Text('Ler Ancora'),
                              ),
                              OutlinedButton(
                                key: const Key('nav-sim-walk'),
                                onPressed: _controller.triggerSimulatedWalkStep,
                                child: const Text('Andar +2m'),
                              ),
                              OutlinedButton(
                                key: const Key('nav-sim-deviate'),
                                onPressed: _controller.triggerSimulatedDeviation,
                                child: const Text('Desviar 3m'),
                              ),
                              OutlinedButton(
                                key: const Key('nav-sim-vio-loss'),
                                onPressed: _controller.triggerSimulatedVioLoss,
                                child: const Text('Perda VIO (3s)'),
                              ),
                            ],
                          ),
                        )
                      else
                        const SizedBox(height: 12),
                    ],
                  ),
          ),
        );
      },
    );
  }
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({
    required this.label,
    required this.bg,
    required this.fg,
  });

  final String label;
  final Color bg;
  final Color fg;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        label,
        style: WayfinderTypography.body(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          color: fg,
        ),
      ),
    );
  }
}

class _Navigation2dPainter extends CustomPainter {
  _Navigation2dPainter({
    required this.document,
    required this.snapshot,
    required this.showGpsCircle,
  });

  final PlantaDocument document;
  final NavigationSnapshot snapshot;
  final bool showGpsCircle;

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
    const padding = 24.0;
    final scale = math.min(
      math.max(1.0, size.width - padding * 2) / spanX,
      math.max(1.0, size.height - padding * 2) / spanY,
    );
    final offsetX = (size.width - spanX * scale) / 2 - minX * scale;
    final offsetY = (size.height - spanY * scale) / 2 - minY * scale;

    Offset toPx(double mx, double my) =>
        Offset(mx * scale + offsetX, my * scale + offsetY);
    Rect rectPx(MetricRect r) =>
        Rect.fromLTWH(r.x * scale + offsetX, r.y * scale + offsetY, r.width * scale, r.height * scale);

    // Fundo papel tecnico
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = WayfinderTokens.paper50,
    );

    // Grade metrica de 1.0 m (subdividida)
    final gridPaint = Paint()
      ..color = const Color(0x14111315)
      ..strokeWidth = 1;
    for (double x = minX.floorToDouble(); x <= maxX.ceilToDouble(); x += 1.0) {
      canvas.drawLine(toPx(x, minY), toPx(x, maxY), gridPaint);
    }
    for (double y = minY.floorToDouble(); y <= maxY.ceilToDouble(); y += 1.0) {
      canvas.drawLine(toPx(minX, y), toPx(maxX, y), gridPaint);
    }

    // Perimetro caminhavel
    final boundaryFill = Paint()..color = WayfinderTokens.paper0;
    final boundaryStroke = Paint()
      ..color = WayfinderTokens.ink950
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    for (final b in boundaries) {
      final r = rectPx(PlantaEngine.footprintOf(b));
      canvas.drawRect(r, boundaryFill);
      canvas.drawRect(r, boundaryStroke);
    }

    // Secoes tematicas
    for (final s in document.blocks.whereType<SectionBlock>()) {
      final r = rectPx(PlantaEngine.footprintOf(s));
      canvas.drawRect(r, Paint()..color = const Color(0x12175CD3));
    }

    // Obstaculos e gondolas
    final gondolaFill = Paint()..color = WayfinderTokens.paper200;
    final gondolaStroke = Paint()
      ..color = WayfinderTokens.ink800
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    for (final b in document.blocks) {
      if (b is GondolaRunBlock || b is FixtureBlock) {
        final r = rectPx(PlantaEngine.footprintOf(b));
        canvas.drawRect(r, gondolaFill);
        canvas.drawRect(r, gondolaStroke);
      } else if (b is OpeningBlock) {
        final r = rectPx(PlantaEngine.footprintOf(b));
        canvas.drawRect(r, Paint()..color = WayfinderTokens.statusOk);
      }
    }

    // Circulo aproximado de GPS pre-calibracao (somente se georref e !calibrated)
    if (showGpsCircle && snapshot.preCalibratedGpsPoint != null) {
      final gpsPt = snapshot.preCalibratedGpsPoint!;
      final center = toPx(gpsPt.x, gpsPt.y);
      final radiusPx =
          (snapshot.preCalibratedGpsRadiusMeters ?? 6.0) * scale;
      canvas.drawCircle(
        center,
        radiusPx,
        Paint()..color = const Color(0x22175CD3),
      );
      canvas.drawCircle(
        center,
        radiusPx,
        Paint()
          ..color = WayfinderTokens.transitCobalt
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5,
      );
    }

    // Rota A* em #175CD3 (transitCobalt)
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
          ..strokeWidth = 3.5
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );
    }

    // Mira look-ahead
    if (snapshot.lookAheadTarget != null) {
      final la = snapshot.lookAheadTarget!;
      canvas.drawCircle(
        toPx(la.x, la.y),
        4.5,
        Paint()..color = WayfinderTokens.transitCobalt,
      );
    }

    // Ancoras ativas (#38BDF8)
    for (final a in document.blocks.whereType<AnchorBlock>()) {
      if (!a.ativa) continue;
      final p = toPx(a.x, a.y);
      canvas.drawCircle(p, 5.5, Paint()..color = WayfinderTokens.anchorSky);
      canvas.drawCircle(
        p,
        5.5,
        Paint()
          ..color = WayfinderTokens.ink950
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2,
      );
    }

    // Destino final (#D4FF00 + #111315)
    final goalPx = toPx(snapshot.goal.x, snapshot.goal.y);
    canvas.drawCircle(goalPx, 8, Paint()..color = WayfinderTokens.signalVolt);
    canvas.drawCircle(
      goalPx,
      8,
      Paint()
        ..color = WayfinderTokens.ink950
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );

    // Cone direcional com map matching
    final pose = snapshot.matchedPose;
    if (pose != null) {
      final center = toPx(pose.x, pose.y);
      final h = snapshot.headingRad;
      const coneLen = 18.0;
      const spread = 0.55;
      final conePath = Path()
        ..moveTo(center.dx, center.dy)
        ..lineTo(
          center.dx + math.cos(h - spread) * coneLen,
          center.dy + math.sin(h - spread) * coneLen,
        )
        ..lineTo(
          center.dx + math.cos(h + spread) * coneLen,
          center.dy + math.sin(h + spread) * coneLen,
        )
        ..close();
      canvas.drawPath(
        conePath,
        Paint()..color = const Color(0x44175CD3),
      );
      canvas.drawCircle(center, 6, Paint()..color = WayfinderTokens.transitCobalt);
      canvas.drawCircle(
        center,
        6,
        Paint()
          ..color = WayfinderTokens.paper0
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _Navigation2dPainter oldDelegate) {
    return oldDelegate.snapshot != snapshot ||
        oldDelegate.document != document ||
        oldDelegate.showGpsCircle != showGpsCircle;
  }
}

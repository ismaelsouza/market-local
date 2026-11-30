import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:planta_core/planta_core.dart';

import '../design_system/wayfinder_theme.dart';
import '../design_system/wayfinder_tokens.dart';

class PlantaLayerVisibility {
  const PlantaLayerVisibility({
    this.showGondolas = true,
    this.showPosicoes = true,
    this.showAnchors = true,
    this.showSuggestions = true,
  });

  final bool showGondolas;
  final bool showPosicoes;
  final bool showAnchors;
  final bool showSuggestions;

  PlantaLayerVisibility copyWith({
    bool? showGondolas,
    bool? showPosicoes,
    bool? showAnchors,
    bool? showSuggestions,
  }) {
    return PlantaLayerVisibility(
      showGondolas: showGondolas ?? this.showGondolas,
      showPosicoes: showPosicoes ?? this.showPosicoes,
      showAnchors: showAnchors ?? this.showAnchors,
      showSuggestions: showSuggestions ?? this.showSuggestions,
    );
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is PlantaLayerVisibility &&
            other.showGondolas == showGondolas &&
            other.showPosicoes == showPosicoes &&
            other.showAnchors == showAnchors &&
            other.showSuggestions == showSuggestions;
  }

  @override
  int get hashCode =>
      Object.hash(showGondolas, showPosicoes, showAnchors, showSuggestions);
}

class PlantaCanvas extends StatefulWidget {
  const PlantaCanvas({
    super.key,
    required this.document,
    required this.posicoes,
    required this.validation,
    this.referenciaFundo,
    this.referenceImage,
    this.pendingReferenceFileName,
    this.referenceContentType,
    this.pdfSheetSizePx,
    this.selectedBlockId,
    this.selectedPosicaoId,
    this.layerVisibility = const PlantaLayerVisibility(),
    this.isCalibratingRuler = false,
    this.rulerPointA,
    this.rulerPointB,
    this.anchorSuggestions = const [],
    this.onRulerTap,
    this.onAcceptSuggestion,
    this.onSelectPosicao,
    required this.onSelectBlock,
    this.onMoveBlock,
  });

  final PlantaDocument document;
  final List<GeneratedPosicao> posicoes;
  final ValidationReport validation;
  final ReferenciaFundoCalibracao? referenciaFundo;
  final ui.Image? referenceImage;
  final String? pendingReferenceFileName;
  final String? referenceContentType;
  final Size? pdfSheetSizePx;
  final String? selectedBlockId;
  final String? selectedPosicaoId;
  final PlantaLayerVisibility layerVisibility;
  final bool isCalibratingRuler;
  final MetricPoint? rulerPointA;
  final MetricPoint? rulerPointB;
  final List<AnchorSuggestion> anchorSuggestions;
  final ValueChanged<MetricPoint>? onRulerTap;
  final ValueChanged<AnchorSuggestion>? onAcceptSuggestion;
  final ValueChanged<GeneratedPosicao?>? onSelectPosicao;
  final ValueChanged<String?> onSelectBlock;
  final void Function(String blockId, double newX, double newY)? onMoveBlock;

  static const double pixelsPerMeter = 36.0;
  static const double originOffsetPx = 40.0;

  @override
  State<PlantaCanvas> createState() => _PlantaCanvasState();
}

class _PlantaCanvasState extends State<PlantaCanvas> {
  bool _panCameraMode = false;
  String? _draggingBlockId;
  Offset? _dragStartLocalPx;
  MetricPoint? _blockStartMetric;
  MetricPoint? _lastEmittedDragMetric;

  @override
  Widget build(BuildContext context) {
    final MetricRect worldBounds = _computeWorldBounds(widget.document);
    double canvasWidth = (worldBounds.right + 4) * PlantaCanvas.pixelsPerMeter;
    double canvasHeight = (worldBounds.bottom + 4) * PlantaCanvas.pixelsPerMeter;
    if (widget.isCalibratingRuler) {
      if (widget.referenceImage != null) {
        final double imgW =
            widget.referenceImage!.width + PlantaCanvas.originOffsetPx * 2;
        final double imgH =
            widget.referenceImage!.height + PlantaCanvas.originOffsetPx * 2;
        if (imgW > canvasWidth) canvasWidth = imgW;
        if (imgH > canvasHeight) canvasHeight = imgH;
      } else if (widget.pendingReferenceFileName != null) {
        final Size sheet = widget.pdfSheetSizePx ?? const Size(800, 600);
        final double sheetW = sheet.width + PlantaCanvas.originOffsetPx * 2;
        final double sheetH = sheet.height + PlantaCanvas.originOffsetPx * 2;
        if (sheetW > canvasWidth) canvasWidth = sheetW;
        if (sheetH > canvasHeight) canvasHeight = sheetH;
      }
    }

    final bool allowDragMove = widget.onMoveBlock != null;

    return Container(
      decoration: BoxDecoration(
        color: WayfinderTokens.paper50,
        border: Border.all(color: WayfinderTokens.ink950, width: 1.5),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Stack(
        children: [
          InteractiveViewer(
            minScale: 0.4,
            maxScale: 3.5,
            constrained: false,
            panEnabled: !allowDragMove || _panCameraMode,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              dragStartBehavior: DragStartBehavior.down,
              onTapUp: (details) => _handleTap(details.localPosition),
              onPanDown:
                  !allowDragMove || _panCameraMode || widget.isCalibratingRuler
                      ? null
                      : (details) => _handlePanDown(details.localPosition),
              onPanStart:
                  !allowDragMove || _panCameraMode || widget.isCalibratingRuler
                      ? null
                      : (details) => _handlePanStart(details.localPosition),
              onPanUpdate:
                  !allowDragMove || _panCameraMode || widget.isCalibratingRuler
                      ? null
                      : (details) => _handlePanUpdate(details.localPosition),
              onPanEnd:
                  !allowDragMove || _panCameraMode || widget.isCalibratingRuler
                      ? null
                      : (_) => _clearDrag(),
              onPanCancel: _clearDrag,
              child: CustomPaint(
                key: const Key('planta-custom-paint'),
                size: Size(
                  canvasWidth < 720 ? 720 : canvasWidth,
                  canvasHeight < 520 ? 520 : canvasHeight,
                ),
                painter: PlantaCanvasPainter(
                  document: widget.document,
                  posicoes: widget.posicoes,
                  validation: widget.validation,
                  referenciaFundo: widget.referenciaFundo,
                  referenceImage: widget.referenceImage,
                  pendingReferenceFileName: widget.pendingReferenceFileName,
                  referenceContentType: widget.referenceContentType,
                  pdfSheetSizePx: widget.pdfSheetSizePx,
                  selectedBlockId: widget.selectedBlockId,
                  selectedPosicaoId: widget.selectedPosicaoId,
                  layerVisibility: widget.layerVisibility,
                  isCalibratingRuler: widget.isCalibratingRuler,
                  rulerPointA: widget.rulerPointA,
                  rulerPointB: widget.rulerPointB,
                  anchorSuggestions: widget.anchorSuggestions,
                  pixelsPerMeter: PlantaCanvas.pixelsPerMeter,
                  originOffsetPx: PlantaCanvas.originOffsetPx,
                ),
              ),
            ),
          ),
          Positioned(
            top: 10,
            left: 10,
            child: Container(
              decoration: BoxDecoration(
                color: WayfinderTokens.paper0.withValues(alpha: 0.94),
                border: Border.all(color: WayfinderTokens.paper200),
                borderRadius: BorderRadius.circular(8),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    !allowDragMove
                        ? 'Modo: Selecao (toque)'
                        : (_panCameraMode ? 'Modo: Camera' : 'Modo: Mover (0,25 m)'),
                    style: WayfinderTypography.telemetry(fontSize: 11),
                  ),
                  if (allowDragMove) ...[
                    const SizedBox(width: 6),
                    TextButton(
                      key: const Key('canvas-pan-mode-toggle'),
                      onPressed: () {
                        setState(() {
                          _panCameraMode = !_panCameraMode;
                          _clearDrag();
                        });
                      },
                      child: Text(
                        _panCameraMode ? 'Editar Blocos' : 'Mover Camera',
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          Positioned(
            left: 12,
            bottom: 12,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: WayfinderTokens.ink950,
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                widget.isCalibratingRuler
                    ? 'Regua 2 pontos ativa: clique Ponto A e Ponto B sobre a referencia'
                    : (widget.referenciaFundo == null
                          ? 'Grade 0,25 m · 1,00 m = ${PlantaCanvas.pixelsPerMeter.toInt()} px'
                          : 'Fundo: ${widget.referenciaFundo!.fileName} (${widget.referenciaFundo!.metrosPorPixel.toStringAsFixed(4)} m/px)'),
                style: WayfinderTypography.telemetry(
                  fontSize: 11,
                  color: WayfinderTokens.signalVolt,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  MetricPoint _toMetricPoint(Offset localPosition) {
    return MetricPoint(
      (localPosition.dx - PlantaCanvas.originOffsetPx) /
          PlantaCanvas.pixelsPerMeter,
      (localPosition.dy - PlantaCanvas.originOffsetPx) /
          PlantaCanvas.pixelsPerMeter,
    );
  }

  PlantaBlock? _hitTestBlock(Offset localPosition) {
    final MetricPoint metric = _toMetricPoint(localPosition);
    // Ordem espelha camadas visuais de pintura (topo -> base).
    if (widget.layerVisibility.showAnchors) {
      for (final block in widget.document.blocks.reversed.whereType<AnchorBlock>()) {
        if (MetricPoint(block.x, block.y).distanceTo(metric) <= 0.6) {
          return block;
        }
      }
    }
    for (final block in widget.document.blocks.reversed.whereType<OpeningBlock>()) {
      if (PlantaEngine.footprintOf(block).containsPoint(metric, epsilon: 0.25)) {
        return block;
      }
    }
    if (widget.layerVisibility.showGondolas) {
      for (final block in widget.document.blocks.reversed.whereType<GondolaRunBlock>()) {
        if (PlantaEngine.footprintOf(block).containsPoint(metric, epsilon: 0.25)) {
          return block;
        }
      }
    }
    for (final block in widget.document.blocks.reversed.whereType<FixtureBlock>()) {
      if (PlantaEngine.footprintOf(block).containsPoint(metric, epsilon: 0.25)) {
        return block;
      }
    }
    for (final block in widget.document.blocks.reversed.whereType<SectionBlock>()) {
      if (PlantaEngine.footprintOf(block).containsPoint(metric, epsilon: 0.25)) {
        return block;
      }
    }
    for (final block in widget.document.blocks.reversed.whereType<WalkableBoundaryBlock>()) {
      if (PlantaEngine.footprintOf(block).containsPoint(metric, epsilon: 0.25)) {
        return block;
      }
    }
    return null;
  }

  GeneratedPosicao? _hitTestPosicao(Offset localPosition) {
    if (!widget.layerVisibility.showPosicoes) return null;
    final MetricPoint metric = _toMetricPoint(localPosition);
    for (final pos in widget.posicoes) {
      if (pos.ponto.distanceTo(metric) <= 0.45 ||
          pos.parada.distanceTo(metric) <= 0.45) {
        return pos;
      }
    }
    return null;
  }

  static (double x, double y) _originOfBlock(PlantaBlock block) {
    return switch (block) {
      final WalkableBoundaryBlock b => (b.x, b.y),
      final OpeningBlock b => (b.x, b.y),
      final GondolaRunBlock b => (b.x, b.y),
      final FixtureBlock b => (b.x, b.y),
      final SectionBlock b => (b.x, b.y),
      final AnchorBlock b => (b.x, b.y),
    };
  }

  AnchorSuggestion? _hitTestSuggestion(Offset localPosition) {
    if (!widget.layerVisibility.showSuggestions) return null;
    final MetricPoint metric = _toMetricPoint(localPosition);
    for (final suggestion in widget.anchorSuggestions) {
      if (MetricPoint(suggestion.x, suggestion.y).distanceTo(metric) <= 0.6) {
        return suggestion;
      }
    }
    return null;
  }

  void _handleTap(Offset localPosition) {
    if (widget.isCalibratingRuler) {
      final px = MetricPoint(
        localPosition.dx - PlantaCanvas.originOffsetPx,
        localPosition.dy - PlantaCanvas.originOffsetPx,
      );
      widget.onRulerTap?.call(px);
      return;
    }

    final hit = _hitTestBlock(localPosition);
    if (hit is AnchorBlock || hit is OpeningBlock || hit is FixtureBlock) {
      widget.onSelectPosicao?.call(null);
      widget.onSelectBlock(hit!.id);
      return;
    }

    if (widget.onSelectPosicao != null) {
      final pos = _hitTestPosicao(localPosition);
      if (pos != null) {
        widget.onSelectBlock(null);
        widget.onSelectPosicao!(pos);
        return;
      }
    }

    if (hit is GondolaRunBlock) {
      widget.onSelectPosicao?.call(null);
      widget.onSelectBlock(hit.id);
      return;
    }

    final suggestion = _hitTestSuggestion(localPosition);
    if (suggestion != null) {
      widget.onAcceptSuggestion?.call(suggestion);
      return;
    }

    widget.onSelectPosicao?.call(null);
    widget.onSelectBlock(hit?.id);
  }

  void _handlePanDown(Offset localPosition) {
    final hit = _hitTestBlock(localPosition);
    if (hit == null) {
      _clearDrag();
      return;
    }
    final (bx, by) = _originOfBlock(hit);
    _draggingBlockId = hit.id;
    _dragStartLocalPx = localPosition;
    _blockStartMetric = MetricPoint(bx, by);
    _lastEmittedDragMetric = MetricPoint(bx, by);
  }

  void _handlePanStart(Offset localPosition) {
    if (_draggingBlockId == null) {
      _handlePanDown(localPosition);
    }
    final draggingId = _draggingBlockId;
    if (draggingId == null) return;
    widget.onSelectBlock(draggingId);
    _handlePanUpdate(localPosition);
  }

  void _handlePanUpdate(Offset localPosition) {
    final draggingId = _draggingBlockId;
    final startPx = _dragStartLocalPx;
    final startMetric = _blockStartMetric;
    if (draggingId == null || startPx == null || startMetric == null) return;

    final double dxMeters =
        (localPosition.dx - startPx.dx) / PlantaCanvas.pixelsPerMeter;
    final double dyMeters =
        (localPosition.dy - startPx.dy) / PlantaCanvas.pixelsPerMeter;
    final double snappedX = PlantaEngine.snapScalar(startMetric.x + dxMeters);
    final double snappedY = PlantaEngine.snapScalar(startMetric.y + dyMeters);

    if (_lastEmittedDragMetric?.x == snappedX &&
        _lastEmittedDragMetric?.y == snappedY) {
      return;
    }
    _lastEmittedDragMetric = MetricPoint(snappedX, snappedY);
    widget.onMoveBlock?.call(draggingId, snappedX, snappedY);
  }

  void _clearDrag() {
    _draggingBlockId = null;
    _dragStartLocalPx = null;
    _blockStartMetric = null;
    _lastEmittedDragMetric = null;
  }

  static MetricRect _computeWorldBounds(PlantaDocument document) {
    double maxRight = 18.0;
    double maxBottom = 14.0;
    for (final block in document.blocks) {
      final MetricRect r = PlantaEngine.footprintOf(block);
      if (r.right > maxRight) maxRight = r.right;
      if (r.bottom > maxBottom) maxBottom = r.bottom;
    }
    return MetricRect(x: 0, y: 0, width: maxRight, height: maxBottom);
  }
}

class PlantaCanvasPainter extends CustomPainter {
  PlantaCanvasPainter({
    required this.document,
    required this.posicoes,
    required this.validation,
    required this.referenciaFundo,
    required this.referenceImage,
    required this.pendingReferenceFileName,
    required this.referenceContentType,
    required this.pdfSheetSizePx,
    required this.selectedBlockId,
    required this.selectedPosicaoId,
    required this.layerVisibility,
    required this.isCalibratingRuler,
    required this.rulerPointA,
    required this.rulerPointB,
    required this.anchorSuggestions,
    required this.pixelsPerMeter,
    required this.originOffsetPx,
  });

  final PlantaDocument document;
  final List<GeneratedPosicao> posicoes;
  final ValidationReport validation;
  final ReferenciaFundoCalibracao? referenciaFundo;
  final ui.Image? referenceImage;
  final String? pendingReferenceFileName;
  final String? referenceContentType;
  final Size? pdfSheetSizePx;
  final String? selectedBlockId;
  final String? selectedPosicaoId;
  final PlantaLayerVisibility layerVisibility;
  final bool isCalibratingRuler;
  final MetricPoint? rulerPointA;
  final MetricPoint? rulerPointB;
  final List<AnchorSuggestion> anchorSuggestions;
  final double pixelsPerMeter;
  final double originOffsetPx;

  Offset _toCanvas(double mx, double my) {
    return Offset(
      originOffsetPx + mx * pixelsPerMeter,
      originOffsetPx + my * pixelsPerMeter,
    );
  }

  Rect _rectToCanvas(MetricRect r) {
    final topLeft = _toCanvas(r.left, r.top);
    return Rect.fromLTWH(
      topLeft.dx,
      topLeft.dy,
      r.width * pixelsPerMeter,
      r.height * pixelsPerMeter,
    );
  }

  @override
  void paint(Canvas canvas, Size size) {
    _drawGrid(canvas, size);
    _drawReferenceLayer(canvas, size);

    final Set<String> errorBlockIds = {
      for (final e in validation.errors) ...e.blockIds,
    };
    final Set<String> warningBlockIds = {
      for (final w in validation.warnings) ...w.blockIds,
    };

    for (final block in document.blocks.whereType<WalkableBoundaryBlock>()) {
      final Rect rect = _rectToCanvas(PlantaEngine.footprintOf(block));
      canvas.drawRect(
        rect,
        Paint()..color = WayfinderTokens.paper0.withValues(alpha: 0.72),
      );
      canvas.drawRect(
        rect,
        Paint()
          ..color = block.id == selectedBlockId
              ? WayfinderTokens.transitCobalt
              : WayfinderTokens.ink950
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.0,
      );
    }

    for (final block in document.blocks.whereType<SectionBlock>()) {
      final Rect rect = _rectToCanvas(PlantaEngine.footprintOf(block));
      canvas.drawRect(
        rect,
        Paint()..color = WayfinderTokens.transitCobalt.withValues(alpha: 0.08),
      );
      canvas.drawRect(
        rect,
        Paint()
          ..color = block.id == selectedBlockId
              ? WayfinderTokens.signalVolt
              : WayfinderTokens.transitCobalt.withValues(alpha: 0.4)
          ..style = PaintingStyle.stroke
          ..strokeWidth = block.id == selectedBlockId ? 2.0 : 1.0,
      );
      _drawLabel(canvas, block.nome, rect.topLeft + const Offset(6, 4));
    }

    for (final block in document.blocks.whereType<FixtureBlock>()) {
      final Rect rect = _rectToCanvas(PlantaEngine.footprintOf(block));
      final bool hasError = errorBlockIds.contains(block.id);
      final bool hasWarn = warningBlockIds.contains(block.id);
      canvas.drawRect(
        rect,
        Paint()
          ..color = hasError
              ? WayfinderTokens.statusErrorTint
              : (hasWarn
                    ? WayfinderTokens.statusWarnTint
                    : WayfinderTokens.paper200),
      );
      canvas.drawRect(
        rect,
        Paint()
          ..color = hasError
              ? WayfinderTokens.statusError
              : (block.id == selectedBlockId
                    ? WayfinderTokens.transitCobalt
                    : WayfinderTokens.ink600)
          ..style = PaintingStyle.stroke
          ..strokeWidth = hasError ? 2.5 : 1.5,
      );
    }

    if (layerVisibility.showGondolas) {
      for (final block in document.blocks.whereType<GondolaRunBlock>()) {
        final Rect rect = _rectToCanvas(PlantaEngine.footprintOf(block));
        final bool hasError = errorBlockIds.contains(block.id);
        final bool hasWarn = warningBlockIds.contains(block.id);
        canvas.drawRect(
          rect,
          Paint()
            ..color = hasError
                ? WayfinderTokens.statusErrorTint
                : (hasWarn
                      ? WayfinderTokens.statusWarnTint
                      : WayfinderTokens.ink800),
        );
        canvas.drawRect(
          rect,
          Paint()
            ..color = hasError
                ? WayfinderTokens.statusError
                : (hasWarn
                      ? WayfinderTokens.statusWarnAccent
                      : (block.id == selectedBlockId
                            ? WayfinderTokens.signalVolt
                            : WayfinderTokens.ink950))
            ..style = PaintingStyle.stroke
            ..strokeWidth =
                (hasError || hasWarn || block.id == selectedBlockId) ? 2.5 : 1.5,
        );
        _drawLabel(
          canvas,
          block.corredor,
          rect.center - const Offset(12, 7),
          color: hasError || hasWarn
              ? WayfinderTokens.ink950
              : WayfinderTokens.paper0,
        );
      }
    }

    if (layerVisibility.showPosicoes) {
      for (final pos in posicoes) {
        final Offset ponto = _toCanvas(pos.ponto.x, pos.ponto.y);
        final Offset parada = _toCanvas(pos.parada.x, pos.parada.y);
        final bool selectedPos = pos.id == selectedPosicaoId;
        canvas.drawCircle(
          ponto,
          selectedPos ? 6.5 : 3.0,
          Paint()..color = WayfinderTokens.signalVolt,
        );
        if (selectedPos) {
          canvas.drawCircle(
            ponto,
            6.5,
            Paint()
              ..color = WayfinderTokens.ink950
              ..style = PaintingStyle.stroke
              ..strokeWidth = 2.0,
          );
        }
        canvas.drawCircle(
          parada,
          2.5,
          Paint()..color = WayfinderTokens.transitCobalt,
        );
      }
    }

    for (final block in document.blocks.whereType<OpeningBlock>()) {
      final Rect rect = _rectToCanvas(PlantaEngine.footprintOf(block));
      final bool hasError = errorBlockIds.contains(block.id);
      canvas.drawRect(
        rect,
        Paint()
          ..color = hasError
              ? WayfinderTokens.statusError
              : (block.id == selectedBlockId
                    ? WayfinderTokens.signalVolt
                    : WayfinderTokens.transitCobalt),
      );
    }

    if (layerVisibility.showSuggestions) {
      for (final suggestion in anchorSuggestions) {
        _drawAnchorSuggestion(canvas, _toCanvas(suggestion.x, suggestion.y));
      }
    }

    if (layerVisibility.showAnchors) {
      for (final block in document.blocks.whereType<AnchorBlock>()) {
        final Offset center = _toCanvas(block.x, block.y);
        final bool hasError = errorBlockIds.contains(block.id);
        final Color fill = hasError
            ? WayfinderTokens.statusError
            : (block.ativa
                  ? WayfinderTokens.anchorSky
                  : WayfinderTokens.ink400);
        canvas.drawCircle(center, 7, Paint()..color = fill);
        canvas.drawCircle(
          center,
          7,
          Paint()
            ..color = block.id == selectedBlockId
                ? WayfinderTokens.signalVolt
                : WayfinderTokens.ink950
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.5,
        );
      }
    }

    for (final warn in validation.warnings) {
      if (warn.focusPoint != null) {
        canvas.drawCircle(
          _toCanvas(warn.focusPoint!.x, warn.focusPoint!.y),
          10,
          Paint()
            ..color = WayfinderTokens.statusWarnAccent.withValues(alpha: 0.75)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.0,
        );
      }
    }

    for (final error in validation.errors) {
      if (error.focusPoint != null) {
        canvas.drawCircle(
          _toCanvas(error.focusPoint!.x, error.focusPoint!.y),
          11,
          Paint()
            ..color = WayfinderTokens.statusError
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.5,
        );
      }
    }

    if (isCalibratingRuler) {
      _drawRulerOverlay(canvas);
    }
  }

  void _drawGrid(Canvas canvas, Size size) {
    final double minorStepPx = PlantaEngine.gridStepMeters * pixelsPerMeter;
    final Paint minorPaint = Paint()
      ..color = WayfinderTokens.paper100
      ..strokeWidth = 1.0;
    final Paint majorPaint = Paint()
      ..color = WayfinderTokens.paper200
      ..strokeWidth = 1.2;

    int col = 0;
    for (double x = originOffsetPx; x <= size.width; x += minorStepPx) {
      canvas.drawLine(
        Offset(x, originOffsetPx),
        Offset(x, size.height),
        col % 4 == 0 ? majorPaint : minorPaint,
      );
      col++;
    }

    int row = 0;
    for (double y = originOffsetPx; y <= size.height; y += minorStepPx) {
      canvas.drawLine(
        Offset(originOffsetPx, y),
        Offset(size.width, y),
        row % 4 == 0 ? majorPaint : minorPaint,
      );
      row++;
    }
  }

  void _drawReferenceLayer(Canvas canvas, Size size) {
    final image = referenceImage;
    if (image != null) {
      final double scaleFactor =
          isCalibratingRuler || referenciaFundo == null
              ? 1.0
              : referenciaFundo!.metrosPorPixel * pixelsPerMeter;
      final Rect src = Rect.fromLTWH(
        0,
        0,
        image.width.toDouble(),
        image.height.toDouble(),
      );
      final Rect dst = Rect.fromLTWH(
        originOffsetPx,
        originOffsetPx,
        image.width * scaleFactor,
        image.height * scaleFactor,
      );
      final double alpha = referenciaFundo?.opacity ?? 0.45;
      canvas.drawImageRect(
        image,
        src,
        dst,
        Paint()..color = Color.fromRGBO(255, 255, 255, alpha),
      );
      canvas.drawRect(
        dst,
        Paint()
          ..color = WayfinderTokens.suggestionIndigo.withValues(alpha: 0.45)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2,
      );
      return;
    }

    if (isCalibratingRuler && pendingReferenceFileName != null) {
      final Size sheet = pdfSheetSizePx ?? const Size(800, 600);
      final Rect frame = Rect.fromLTWH(
        originOffsetPx,
        originOffsetPx,
        sheet.width,
        sheet.height,
      );
      canvas.drawRect(
        frame,
        Paint()
          ..color = WayfinderTokens.suggestionIndigo.withValues(alpha: 0.08),
      );
      canvas.drawRect(
        frame,
        Paint()
          ..color = WayfinderTokens.suggestionIndigo.withValues(alpha: 0.65)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5,
      );
      _drawLabel(
        canvas,
        'PDF · $pendingReferenceFileName (marque Ponto A e Ponto B na folha)',
        frame.topLeft + const Offset(8, 8),
        color: WayfinderTokens.suggestionIndigo,
      );
      return;
    }

    if (referenciaFundo == null) return;
    final Size baseSheet = pdfSheetSizePx ??
        Size(
          referenciaFundo!.pontoAPx.distanceTo(referenciaFundo!.pontoBPx),
          referenciaFundo!.pontoAPx.distanceTo(referenciaFundo!.pontoBPx) * 0.7,
        );
    final double pxToCanvas = referenciaFundo!.metrosPorPixel * pixelsPerMeter;
    final Rect frame = Rect.fromLTWH(
      originOffsetPx,
      originOffsetPx,
      baseSheet.width * pxToCanvas,
      baseSheet.height * pxToCanvas,
    );
    canvas.drawRect(
      frame,
      Paint()
        ..color = WayfinderTokens.suggestionIndigo.withValues(alpha: 0.08),
    );
    canvas.drawRect(
      frame,
      Paint()
        ..color = WayfinderTokens.suggestionIndigo.withValues(alpha: 0.45)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2,
    );
    _drawLabel(
      canvas,
      '${referenciaFundo!.fileName} (${referenciaFundo!.contentType})',
      frame.topLeft + const Offset(8, 8),
      color: WayfinderTokens.suggestionIndigo,
    );
  }

  void _drawRulerOverlay(Canvas canvas) {
    final pA = rulerPointA;
    final pB = rulerPointB;
    if (pA != null) {
      final offsetA = Offset(originOffsetPx + pA.x, originOffsetPx + pA.y);
      canvas.drawCircle(
        offsetA,
        6,
        Paint()..color = WayfinderTokens.suggestionIndigo,
      );
      _drawLabel(canvas, 'A', offsetA + const Offset(8, -6));
      if (pB != null) {
        final offsetB = Offset(originOffsetPx + pB.x, originOffsetPx + pB.y);
        canvas.drawLine(
          offsetA,
          offsetB,
          Paint()
            ..color = WayfinderTokens.suggestionIndigo
            ..strokeWidth = 2.5,
        );
        canvas.drawCircle(
          offsetB,
          6,
          Paint()..color = WayfinderTokens.suggestionIndigo,
        );
        _drawLabel(canvas, 'B', offsetB + const Offset(8, -6));
      }
    }
  }

  void _drawAnchorSuggestion(Canvas canvas, Offset center) {
    canvas.drawCircle(
      center,
      8,
      Paint()..color = WayfinderTokens.suggestionIndigo.withValues(alpha: 0.14),
    );
    final Paint strokePaint = Paint()
      ..color = WayfinderTokens.suggestionIndigo
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6;
    const double twoPi = 6.283185307179586;
    const int segments = 8;
    const double sweep = twoPi / (segments * 2);
    final Rect arcRect = Rect.fromCircle(center: center, radius: 8);
    for (int i = 0; i < segments; i++) {
      canvas.drawArc(arcRect, i * sweep * 2, sweep, false, strokePaint);
    }
    canvas.drawLine(
      center + const Offset(-3.5, 0),
      center + const Offset(3.5, 0),
      strokePaint,
    );
    canvas.drawLine(
      center + const Offset(0, -3.5),
      center + const Offset(0, 3.5),
      strokePaint,
    );
  }

  void _drawLabel(
    Canvas canvas,
    String text,
    Offset offset, {
    Color color = WayfinderTokens.ink950,
  }) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: WayfinderTypography.telemetry(fontSize: 10, color: color),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    painter.paint(canvas, offset);
    painter.dispose();
  }

  @override
  bool shouldRepaint(covariant PlantaCanvasPainter oldDelegate) {
    return oldDelegate.document != document ||
        oldDelegate.posicoes != posicoes ||
        oldDelegate.validation != validation ||
        oldDelegate.referenciaFundo != referenciaFundo ||
        oldDelegate.referenceImage != referenceImage ||
        oldDelegate.pendingReferenceFileName != pendingReferenceFileName ||
        oldDelegate.referenceContentType != referenceContentType ||
        oldDelegate.pdfSheetSizePx != pdfSheetSizePx ||
        oldDelegate.selectedBlockId != selectedBlockId ||
        oldDelegate.selectedPosicaoId != selectedPosicaoId ||
        oldDelegate.layerVisibility != layerVisibility ||
        oldDelegate.isCalibratingRuler != isCalibratingRuler ||
        oldDelegate.rulerPointA != rulerPointA ||
        oldDelegate.rulerPointB != rulerPointB ||
        oldDelegate.anchorSuggestions != anchorSuggestions;
  }
}

import 'dart:math' as math;

import 'metric_point.dart';
import 'planta_models.dart';
import 'planta_routing.dart';

/// Nucleo deterministico para geometria, snapping, geracao de `Posicao`s e assistentes da `Planta`.
class PlantaEngine {
  PlantaEngine._();

  static const double gridStepMeters = 0.25;
  static const double corridorStopOffsetMeters = 0.5;

  static double snapScalar(double value) {
    final double snapped = (value / gridStepMeters).roundToDouble() * gridStepMeters;
    return snapped == 0.0 ? 0.0 : snapped;
  }

  static double snapPositiveDimension(double value) {
    final double snapped = snapScalar(value);
    return snapped < gridStepMeters ? gridStepMeters : snapped;
  }

  static MetricPoint snapPoint(MetricPoint point) {
    return MetricPoint(snapScalar(point.x), snapScalar(point.y));
  }

  /// Normaliza rotacoes ortogonais para {0, 90, 180, 270} e rejeita outros angulos.
  static int normalizeOrthogonalAngle(int degrees) {
    if (degrees % 90 != 0) {
      throw ArgumentError.value(
        degrees,
        'degrees',
        'Apenas rotacoes em multiplos de 90 graus sao permitidas na Planta.',
      );
    }
    final int normalized = degrees % 360;
    return normalized < 0 ? normalized + 360 : normalized;
  }

  /// Ajusta coordenadas, dimensoes positivas e rotacao ortogonal de qualquer bloco para a grade de `0,25 m`.
  static PlantaBlock snapBlock(PlantaBlock block) {
    switch (block) {
      case final WalkableBoundaryBlock b:
        return b.copyWith(
          x: snapScalar(b.x),
          y: snapScalar(b.y),
          width: snapPositiveDimension(b.width),
          height: snapPositiveDimension(b.height),
        );
      case final OpeningBlock b:
        return b.copyWith(
          x: snapScalar(b.x),
          y: snapScalar(b.y),
          width: snapPositiveDimension(b.width),
          rotation: normalizeOrthogonalAngle(b.rotation),
        );
      case final GondolaRunBlock b:
        return b.copyWith(
          x: snapScalar(b.x),
          y: snapScalar(b.y),
          length: snapPositiveDimension(b.length),
          depth: snapPositiveDimension(b.depth),
          rotation: normalizeOrthogonalAngle(b.rotation),
          modulos: b.modulos < 1 ? 1 : b.modulos,
        );
      case final FixtureBlock b:
        return b.copyWith(
          x: snapScalar(b.x),
          y: snapScalar(b.y),
          width: snapPositiveDimension(b.width),
          height: snapPositiveDimension(b.height),
          rotation: normalizeOrthogonalAngle(b.rotation),
        );
      case final SectionBlock b:
        return b.copyWith(
          x: snapScalar(b.x),
          y: snapScalar(b.y),
          width: snapPositiveDimension(b.width),
          height: snapPositiveDimension(b.height),
        );
      case final AnchorBlock b:
        return b.copyWith(
          x: snapScalar(b.x),
          y: snapScalar(b.y),
          rotation: normalizeOrthogonalAngle(b.rotation),
        );
    }
  }

  /// Retorna a caixa delimitadora alinhada aos eixos de um bloco considerando sua rotacao.
  static MetricRect footprintOf(PlantaBlock block) {
    switch (block) {
      case final WalkableBoundaryBlock b:
        return MetricRect(x: b.x, y: b.y, width: b.width, height: b.height);
      case final SectionBlock b:
        return MetricRect(x: b.x, y: b.y, width: b.width, height: b.height);
      case final GondolaRunBlock b:
        final int rot = normalizeOrthogonalAngle(b.rotation);
        final bool vertical = rot == 90 || rot == 270;
        return MetricRect(
          x: b.x,
          y: b.y,
          width: vertical ? b.depth : b.length,
          height: vertical ? b.length : b.depth,
        );
      case final FixtureBlock b:
        final int rot = normalizeOrthogonalAngle(b.rotation);
        final bool vertical = rot == 90 || rot == 270;
        return MetricRect(
          x: b.x,
          y: b.y,
          width: vertical ? b.height : b.width,
          height: vertical ? b.width : b.height,
        );
      case final OpeningBlock b:
        final int rot = normalizeOrthogonalAngle(b.rotation);
        final bool vertical = rot == 90 || rot == 270;
        return MetricRect(
          x: b.x,
          y: b.y,
          width: vertical ? gridStepMeters : b.width,
          height: vertical ? b.width : gridStepMeters,
        );
      case final AnchorBlock b:
        return MetricRect(x: b.x, y: b.y, width: 0, height: 0);
    }
  }

  /// Calcula o fator `metrosPorPixel` a partir de dois pontos e distancia real na referencia.
  static double calibrateReferenceScale({
    required MetricPoint pontoAPx,
    required MetricPoint pontoBPx,
    required double distanciaMetros,
  }) {
    if (distanciaMetros <= 0) {
      throw ArgumentError.value(
        distanciaMetros,
        'distanciaMetros',
        'A distancia real da regua deve ser maior que zero.',
      );
    }
    final double pixelDistance = pontoAPx.distanceTo(pontoBPx);
    if (pixelDistance <= 0) {
      throw ArgumentError('Os dois pontos da regua de calibracao devem ser distintos.');
    }
    return distanciaMetros / pixelDistance;
  }

  /// Converte um ponto em pixels da imagem/PDF de referencia para coordenadas metricas encaixadas na grade.
  static MetricPoint pixelToMetric(
    MetricPoint pointPx, {
    required double metrosPerPixel,
    MetricPoint originPx = const MetricPoint(0, 0),
  }) {
    if (metrosPerPixel <= 0) {
      throw ArgumentError.value(metrosPerPixel, 'metrosPerPixel', 'Escala deve ser positiva.');
    }
    return snapPoint(
      MetricPoint(
        (pointPx.x - originPx.x) * metrosPerPixel,
        (pointPx.y - originPx.y) * metrosPerPixel,
      ),
    );
  }

  /// Gera `Posicao`s e pontos de parada adjacentes em corredor para todos os `gondola_run`.
  static List<GeneratedPosicao> generatePosicoes(PlantaDocument document) {
    final List<GeneratedPosicao> result = [];
    for (final block in document.blocks) {
      if (block is! GondolaRunBlock) continue;

      final GondolaRunBlock snapped = snapBlock(block) as GondolaRunBlock;
      final MetricRect rect = footprintOf(snapped);
      final int rot = snapped.rotation;
      final int modulos = snapped.modulos;
      final List<String> activeSides = switch (snapped.lados) {
        GondolaLados.ambos => const ['esquerda', 'direita'],
        GondolaLados.esquerda => const ['esquerda'],
        GondolaLados.direita => const ['direita'],
      };

      for (final lado in activeSides) {
        for (int index = 1; index <= modulos; index++) {
          final String id = '${snapped.id}:$lado:$index';
          if (snapped.removedPosicaoIds.contains(id)) continue;

          final double fraction = (index - 0.5) / modulos;
          final ({MetricPoint ponto, MetricPoint parada}) coords =
              _computeModuleCoords(
            rect: rect,
            length: snapped.length,
            rotation: rot,
            lado: lado,
            fraction: fraction,
          );

          final String ladoTag = lado == 'esquerda' ? 'E' : 'D';
          final String codigo =
              '${snapped.corredor}-$ladoTag${index.toString().padLeft(2, '0')}';

          result.add(
            GeneratedPosicao(
              id: id,
              gondolaId: snapped.id,
              codigo: codigo,
              corredor: snapped.corredor,
              lado: lado,
              secaoId: snapped.secaoId,
              ponto: coords.ponto,
              parada: coords.parada,
            ),
          );
        }
      }
    }
    return result;
  }

  static ({MetricPoint ponto, MetricPoint parada}) _computeModuleCoords({
    required MetricRect rect,
    required double length,
    required int rotation,
    required String lado,
    required double fraction,
  }) {
    final bool isLeft = lado == 'esquerda';
    switch (rotation) {
      case 0:
        final double px = rect.left + fraction * length;
        final double faceY = isLeft ? rect.top : rect.bottom;
        final double stopY =
            isLeft ? faceY - corridorStopOffsetMeters : faceY + corridorStopOffsetMeters;
        return (
          ponto: snapPoint(MetricPoint(px, faceY)),
          parada: snapPoint(MetricPoint(px, stopY)),
        );
      case 180:
        final double px = rect.right - fraction * length;
        final double faceY = isLeft ? rect.bottom : rect.top;
        final double stopY =
            isLeft ? faceY + corridorStopOffsetMeters : faceY - corridorStopOffsetMeters;
        return (
          ponto: snapPoint(MetricPoint(px, faceY)),
          parada: snapPoint(MetricPoint(px, stopY)),
        );
      case 90:
        final double py = rect.top + fraction * length;
        final double faceX = isLeft ? rect.right : rect.left;
        final double stopX =
            isLeft ? faceX + corridorStopOffsetMeters : faceX - corridorStopOffsetMeters;
        return (
          ponto: snapPoint(MetricPoint(faceX, py)),
          parada: snapPoint(MetricPoint(stopX, py)),
        );
      case 270:
        final double py = rect.bottom - fraction * length;
        final double faceX = isLeft ? rect.left : rect.right;
        final double stopX =
            isLeft ? faceX - corridorStopOffsetMeters : faceX + corridorStopOffsetMeters;
        return (
          ponto: snapPoint(MetricPoint(faceX, py)),
          parada: snapPoint(MetricPoint(stopX, py)),
        );
      default:
        throw StateError('Rotacao nao normalizada: $rotation');
    }
  }

  /// Gera uma `Planta` parametrica valida em grade metrica com `N` corredores paralelos.
  static PlantaDocument generateParallelAisles({
    required double larguraLoja,
    required double profundidadeLoja,
    required int quantidadeCorredores,
    double larguraCorredor = 2.0,
    double profundidadeGondola = 1.0,
    int modulosPorGondola = 4,
  }) {
    if (quantidadeCorredores < 1) {
      throw ArgumentError.value(
        quantidadeCorredores,
        'quantidadeCorredores',
        'Informe ao menos 1 corredor paralelo.',
      );
    }

    final double snappedCorridor = math.max(
      snapPositiveDimension(larguraCorredor),
      1.5,
    );
    final double snappedDepth = snapPositiveDimension(profundidadeGondola);
    final int rowCount = quantidadeCorredores + 1;
    const double frontBackMargin = 2.0;
    const double sideMargin = 2.0;

    final double minWidth = 6.0;
    final double effectiveWidth =
        math.max(snapPositiveDimension(larguraLoja), minWidth);

    final double requiredDepth = (frontBackMargin * 2) +
        (rowCount * snappedDepth) +
        (quantidadeCorredores * snappedCorridor);
    final double effectiveDepth =
        math.max(snapPositiveDimension(profundidadeLoja), requiredDepth);

    final double gondolaLength =
        snapPositiveDimension(effectiveWidth - (sideMargin * 2));
    final double entranceWidth = math.min(3.0, effectiveWidth - 1.0);
    final double entranceX = snapScalar((effectiveWidth - entranceWidth) / 2);

    final List<PlantaBlock> blocks = [
      WalkableBoundaryBlock(
        id: 'wb-1',
        x: 0,
        y: 0,
        width: effectiveWidth,
        height: effectiveDepth,
        label: 'Salao Principal',
      ),
      OpeningBlock(
        id: 'open-main',
        x: entranceX,
        y: 0,
        width: snapPositiveDimension(entranceWidth),
        rotation: 0,
        kind: OpeningKind.entradaPrincipal,
        label: 'Entrada Principal',
      ),
      SectionBlock(
        id: 'sec-1',
        x: sideMargin,
        y: frontBackMargin,
        width: gondolaLength,
        height: snapPositiveDimension(
          (rowCount * snappedDepth) + (quantidadeCorredores * snappedCorridor),
        ),
        nome: 'Mercearia Geral',
        corHex: '#E8F0FE',
      ),
    ];

    for (int row = 0; row < rowCount; row++) {
      final double y = frontBackMargin + row * (snappedDepth + snappedCorridor);
      final String corredorCode = 'C${(row + 1).toString().padLeft(2, '0')}';
      blocks.add(
        GondolaRunBlock(
          id: 'gond-${row + 1}',
          x: sideMargin,
          y: snapScalar(y),
          length: gondolaLength,
          depth: snappedDepth,
          rotation: 0,
          corredor: corredorCode,
          modulos: modulosPorGondola < 1 ? 1 : modulosPorGondola,
          lados: GondolaLados.ambos,
          secaoId: 'sec-1',
        ),
      );
    }

    // Distribui Ancoras ativas evitando sobreposicao com Gondolas para garantir alcance <= 15 m.
    final List<MetricRect> obstacleRects = [
      for (final block in blocks)
        if (block is GondolaRunBlock || block is FixtureBlock) footprintOf(block),
    ];

    bool hitsObstacle(double x, double y) {
      for (final rect in obstacleRects) {
        if (rect.containsPoint(MetricPoint(x, y), epsilon: 1e-6)) {
          return true;
        }
      }
      return false;
    }

    double? findSafeAnchorY(double ax, double candidateY) {
      if (!hitsObstacle(ax, candidateY)) return candidateY;
      for (final rect in obstacleRects) {
        if (rect.containsPoint(MetricPoint(ax, candidateY), epsilon: 1e-6)) {
          final List<double> candidates = [
            snapScalar(rect.top - snappedCorridor / 2),
            snapScalar(rect.bottom + snappedCorridor / 2),
            snapScalar(rect.top - gridStepMeters),
            snapScalar(rect.bottom + gridStepMeters),
          ];
          for (final cy in candidates) {
            if (cy >= 0.5 &&
                cy <= effectiveDepth - 0.5 &&
                !hitsObstacle(ax, cy)) {
              return cy;
            }
          }
        }
      }
      for (final fallback in [0.5, effectiveDepth - 0.5]) {
        final double snappedFallback = snapScalar(fallback);
        if (!hitsObstacle(ax, snappedFallback)) return snappedFallback;
      }
      return null;
    }

    final List<double> anchorXs = [];
    for (double ax = 1.0; ax <= effectiveWidth - 1.0; ax += 10.0) {
      anchorXs.add(snapScalar(ax));
    }
    if (anchorXs.isEmpty) {
      anchorXs.add(snapScalar(effectiveWidth / 2));
    }

    final List<double> anchorYs = [];
    for (double ay = 1.0; ay <= effectiveDepth - 1.0; ay += 10.0) {
      anchorYs.add(snapScalar(ay));
    }
    if (anchorYs.isEmpty) {
      anchorYs.add(1.0);
    }

    final Set<String> emittedAnchorCoords = {};
    int anchorSeq = 1;
    for (final ay in anchorYs) {
      for (final ax in anchorXs) {
        final double? safeY = findSafeAnchorY(ax, ay);
        if (safeY == null) continue;
        final String coordKey =
            '${ax.toStringAsFixed(2)},${safeY.toStringAsFixed(2)}';
        if (!emittedAnchorCoords.add(coordKey)) continue;
        blocks.add(
          AnchorBlock(
            id: 'anc-$anchorSeq',
            codigo: 'ANC-${anchorSeq.toString().padLeft(2, '0')}',
            x: ax,
            y: safeY,
            rotation: 0,
            ativa: true,
          ),
        );
        anchorSeq++;
      }
    }

    return PlantaDocument(schemaVersion: 1, blocks: blocks);
  }

  /// Gera sugestoes opcionais de `Ancora` em extremidades, cabeceiras e trechos medios das gondolas,
  /// descartando candidatos a menos de [minDistanceMeters] (`2,5 m`) de qualquer `Ancora` ativa.
  static List<AnchorSuggestion> suggestAnchors(
    PlantaDocument document, {
    double minDistanceMeters = 2.5,
  }) {
    final List<MetricRect> boundaries = [
      for (final block in document.blocks)
        if (block is WalkableBoundaryBlock) footprintOf(block),
    ];
    if (boundaries.isEmpty) return const [];

    final List<MetricRect> obstacles = [
      for (final block in document.blocks)
        if (block is GondolaRunBlock || block is FixtureBlock)
          footprintOf(block),
    ];
    final List<MetricPoint> occupiedPoints = [
      for (final block in document.blocks)
        if (block is AnchorBlock && block.ativa) MetricPoint(block.x, block.y),
    ];

    final List<AnchorSuggestion> suggestions = [];
    int seq = 1;

    void tryAddCandidate({
      required String gondolaId,
      required double rawX,
      required double rawY,
      required int rotation,
      required AnchorSuggestionReason reason,
    }) {
      final MetricPoint candidate = snapPoint(MetricPoint(rawX, rawY));
      final bool insideWalkable = boundaries.any(
        (wb) => wb.containsPoint(candidate, epsilon: -0.20),
      );
      if (!insideWalkable) return;

      final bool hitsObstacle = obstacles.any(
        (obs) => obs.containsPoint(candidate, epsilon: 0.1),
      );
      if (hitsObstacle) return;

      for (final existing in occupiedPoints) {
        if (candidate.distanceTo(existing) < minDistanceMeters - 1e-6) {
          return;
        }
      }

      occupiedPoints.add(candidate);
      suggestions.add(
        AnchorSuggestion(
          id: 'sug-$seq',
          x: candidate.x,
          y: candidate.y,
          rotation: rotation,
          reason: reason,
          gondolaId: gondolaId,
        ),
      );
      seq++;
    }

    for (final block in document.blocks) {
      if (block is! GondolaRunBlock) continue;
      final MetricRect rect = footprintOf(block);
      final int rot = normalizeOrthogonalAngle(block.rotation);
      final bool vertical = rot == 90 || rot == 270;
      _suggestAnchorsForGondola(
        gondolaId: block.id,
        rect: rect,
        vertical: vertical,
        tryAddCandidate: tryAddCandidate,
      );
    }

    return suggestions;
  }

  static void _suggestAnchorsForGondola({
    required String gondolaId,
    required MetricRect rect,
    required bool vertical,
    required void Function({
      required String gondolaId,
      required double rawX,
      required double rawY,
      required int rotation,
      required AnchorSuggestionReason reason,
    })
    tryAddCandidate,
  }) {
    MetricPoint mapAxis(double major, double minor) {
      return vertical ? MetricPoint(minor, major) : MetricPoint(major, minor);
    }

    final double majorStart = vertical ? rect.top : rect.left;
    final double majorEnd = vertical ? rect.bottom : rect.right;
    final double majorLen = vertical ? rect.height : rect.width;
    final double minorStart = vertical ? rect.left : rect.top;
    final double minorEnd = vertical ? rect.right : rect.bottom;
    final double minorMid = (minorStart + minorEnd) / 2;

    final int rotStart = vertical ? 90 : 0;
    final int rotEnd = vertical ? 270 : 180;
    final int rotSideA = vertical ? 0 : 90;
    final int rotSideB = vertical ? 180 : 270;

    final pExtStart = mapAxis(majorStart - 0.5, minorMid);
    tryAddCandidate(
      gondolaId: gondolaId,
      rawX: pExtStart.x,
      rawY: pExtStart.y,
      rotation: rotStart,
      reason: AnchorSuggestionReason.extremidade,
    );
    final pExtEnd = mapAxis(majorEnd + 0.5, minorMid);
    tryAddCandidate(
      gondolaId: gondolaId,
      rawX: pExtEnd.x,
      rawY: pExtEnd.y,
      rotation: rotEnd,
      reason: AnchorSuggestionReason.extremidade,
    );

    if (majorLen >= 2.0) {
      final pCabA = mapAxis(majorStart + 0.5, minorStart - 0.5);
      tryAddCandidate(
        gondolaId: gondolaId,
        rawX: pCabA.x,
        rawY: pCabA.y,
        rotation: rotSideA,
        reason: AnchorSuggestionReason.cabeceira,
      );
      final pCabB = mapAxis(majorEnd - 0.5, minorEnd + 0.5);
      tryAddCandidate(
        gondolaId: gondolaId,
        rawX: pCabB.x,
        rawY: pCabB.y,
        rotation: rotSideB,
        reason: AnchorSuggestionReason.cabeceira,
      );
    }

    if (majorLen >= 6.0) {
      final int spans = (majorLen / 6.0).floor().clamp(1, 10);
      final double step = majorLen / (spans + 1);
      for (int i = 1; i <= spans; i++) {
        final double pos = majorStart + step * i;
        final pMidA = mapAxis(pos, minorStart - 0.5);
        tryAddCandidate(
          gondolaId: gondolaId,
          rawX: pMidA.x,
          rawY: pMidA.y,
          rotation: rotSideA,
          reason: AnchorSuggestionReason.trechoMedio,
        );
        final pMidB = mapAxis(pos, minorEnd + 0.5);
        tryAddCandidate(
          gondolaId: gondolaId,
          rawX: pMidB.x,
          rawY: pMidB.y,
          rotation: rotSideB,
          reason: AnchorSuggestionReason.trechoMedio,
        );
      }
    }
  }

  /// Move um bloco para `(newX, newY)` aplicando snapping na grade de `0,25 m`.
  static PlantaBlock moveBlockTo(PlantaBlock block, double newX, double newY) {
    final moved = switch (block) {
      final WalkableBoundaryBlock b => b.copyWith(x: newX, y: newY),
      final OpeningBlock b => b.copyWith(x: newX, y: newY),
      final GondolaRunBlock b => b.copyWith(x: newX, y: newY),
      final FixtureBlock b => b.copyWith(x: newX, y: newY),
      final SectionBlock b => b.copyWith(x: newX, y: newY),
      final AnchorBlock b => b.copyWith(x: newX, y: newY),
    };
    return snapBlock(moved);
  }

  /// Desloca um bloco por `(dx, dy)` aplicando snapping na grade de `0,25 m`.
  static PlantaBlock moveBlockBy(PlantaBlock block, double dx, double dy) {
    final moved = switch (block) {
      final WalkableBoundaryBlock b => b.copyWith(x: b.x + dx, y: b.y + dy),
      final OpeningBlock b => b.copyWith(x: b.x + dx, y: b.y + dy),
      final GondolaRunBlock b => b.copyWith(x: b.x + dx, y: b.y + dy),
      final FixtureBlock b => b.copyWith(x: b.x + dx, y: b.y + dy),
      final SectionBlock b => b.copyWith(x: b.x + dx, y: b.y + dy),
      final AnchorBlock b => b.copyWith(x: b.x + dx, y: b.y + dy),
    };
    return snapBlock(moved);
  }

  /// Rotaciona o bloco em +90 graus (ou retorna `null` para blocos sem rotacao).
  static PlantaBlock? rotateBlock90(PlantaBlock block) {
    final rotated = switch (block) {
      final OpeningBlock b => b.copyWith(
          rotation: normalizeOrthogonalAngle(b.rotation + 90),
        ),
      final GondolaRunBlock b => b.copyWith(
          rotation: normalizeOrthogonalAngle(b.rotation + 90),
        ),
      final FixtureBlock b => b.copyWith(
          rotation: normalizeOrthogonalAngle(b.rotation + 90),
        ),
      final AnchorBlock b => b.copyWith(
          rotation: normalizeOrthogonalAngle(b.rotation + 90),
        ),
      WalkableBoundaryBlock() || SectionBlock() => null,
    };
    return rotated != null ? snapBlock(rotated) : null;
  }

  /// Gera o proximo codigo sequencial `ANC-XX` evitando codigos ativos e aposentados.
  static String nextAnchorCode(
    PlantaDocument document, {
    Set<String> retiredCodes = const {},
  }) {
    final used = <String>{
      ...retiredCodes,
      for (final b in document.blocks.whereType<AnchorBlock>()) b.codigo,
    };
    int idx = 1;
    while (used.contains('ANC-${idx.toString().padLeft(2, '0')}')) {
      idx++;
    }
    return 'ANC-${idx.toString().padLeft(2, '0')}';
  }

  /// Gera o proximo `tag_id` inteiro positivo livre para AprilTag na Planta.
  static int nextAnchorTagId(PlantaDocument document) {
    final used = <int>{
      for (final b in document.blocks.whereType<AnchorBlock>())
        if (b.tagId != null) b.tagId!,
    };
    int tagId = 1;
    while (used.contains(tagId)) {
      tagId++;
    }
    return tagId;
  }

  /// Materializa uma `AnchorSuggestion` como `AnchorBlock` valido e snappado.
  static AnchorBlock createAnchorFromSuggestion(
    PlantaDocument document,
    AnchorSuggestion suggestion, {
    Set<String> retiredCodes = const {},
  }) {
    int seq = document.blocks.length + 1;
    final existingIds = document.blocks.map((b) => b.id).toSet();
    while (existingIds.contains('anc-$seq')) {
      seq++;
    }
    final created = AnchorBlock(
      id: 'anc-$seq',
      codigo: nextAnchorCode(document, retiredCodes: retiredCodes),
      x: suggestion.x,
      y: suggestion.y,
      rotation: suggestion.rotation,
      ativa: true,
      tamanhoCm: 14.0,
      familia: AnchorFamily.tagStandard41h12,
      tagId: nextAnchorTagId(document),
    );
    return snapBlock(created) as AnchorBlock;
  }

  /// Constroi o grafo caminhavel com obstaculos inflados em 0,45 m e projecoes ortogonais.
  static WalkableGraph buildWalkableGraph(PlantaDocument document) {
    return PlantaRouter.buildWalkableGraph(document);
  }

  /// Calcula rota A* deterministica com heuristica euclidiana e penalidade de curva de +0,8 m.
  static NavigationRoute? findRoute(
    WalkableGraph graph, {
    required MetricPoint start,
    required MetricPoint goal,
  }) {
    return PlantaRouter.findRoute(graph, start: start, goal: goal);
  }

  /// Converte latitude/longitude usando o georreferenciamento afim da Planta.
  static MetricPoint georefToLocalMetric({
    required GeorreferenciamentoAfim georef,
    required double latitude,
    required double longitude,
  }) {
    return PlantaRouter.georefToLocalMetric(
      georef: georef,
      latitude: latitude,
      longitude: longitude,
    );
  }

  /// Retorna a `Ancora` ativa mais proxima de um ponto metrico da `Planta`.
  static NearestAnchorInfo? findNearestActiveAnchor(
    PlantaDocument document,
    MetricPoint referencePoint,
  ) {
    return PlantaRouter.findNearestActiveAnchor(document, referencePoint);
  }
}

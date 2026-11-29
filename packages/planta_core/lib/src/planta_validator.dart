import 'dart:collection';
import 'dart:math' as math;

import 'metric_point.dart';
import 'planta_engine.dart';
import 'planta_models.dart';

enum ValidationSeverity {
  error,
  warning,
}

enum ValidationIssueCode {
  missingWalkableBoundary,
  obstacleOverlap,
  obstacleOutsideBoundary,
  missingMainEntrance,
  entranceBlocked,
  narrowCorridorBlocking,
  zeroActiveAnchors,
  unreachablePosicao,
  unreachableAnchor,
  narrowCorridorWarning,
  longStretchWithoutAnchor,
}

class ValidationIssue {
  const ValidationIssue({
    required this.severity,
    required this.code,
    required this.message,
    this.blockIds = const [],
    this.focusPoint,
    this.measuredMeters,
  });

  final ValidationSeverity severity;
  final ValidationIssueCode code;
  final String message;
  final List<String> blockIds;
  final MetricPoint? focusPoint;
  final double? measuredMeters;

  Map<String, dynamic> toJson() => {
        'severity': severity.name,
        'code': code.name,
        'message': message,
        'block_ids': blockIds,
        if (focusPoint != null)
          'focus_point': {'x': focusPoint!.x, 'y': focusPoint!.y},
        if (measuredMeters != null) 'measured_meters': measuredMeters,
      };
}

class ValidationReport {
  const ValidationReport({
    required this.errors,
    required this.warnings,
  });

  final List<ValidationIssue> errors;
  final List<ValidationIssue> warnings;

  bool get canPublish => errors.isEmpty;

  Map<String, dynamic> toJson() => {
        'can_publish': canPublish,
        'errors': errors.map((e) => e.toJson()).toList(),
        'warnings': warnings.map((w) => w.toJson()).toList(),
      };
}

class _ObstacleBox {
  const _ObstacleBox({required this.id, required this.rect});

  final String id;
  final MetricRect rect;
}

/// Validador topologico deterministico da `Planta`.
class PlantaValidator {
  PlantaValidator._();

  static const double minBlockingCorridorMeters = 0.90;
  static const double minRecommendedCorridorMeters = 1.40;
  static const double maxAnchorStretchMeters = 15.0;
  static const double entranceClearanceMeters = 0.75;
  static const double _eps = 1e-6;

  static ValidationReport validate(PlantaDocument document) {
    final List<ValidationIssue> errors = [];
    final List<ValidationIssue> warnings = [];

    final List<PlantaBlock> snappedBlocks =
        document.blocks.map(PlantaEngine.snapBlock).toList();
    final PlantaDocument snappedDoc = document.copyWith(blocks: snappedBlocks);

    final List<WalkableBoundaryBlock> boundaries =
        snappedBlocks.whereType<WalkableBoundaryBlock>().toList();
    final List<OpeningBlock> openings =
        snappedBlocks.whereType<OpeningBlock>().toList();
    final List<AnchorBlock> anchors =
        snappedBlocks.whereType<AnchorBlock>().toList();

    final List<MetricRect> boundaryRects =
        boundaries.map(PlantaEngine.footprintOf).toList();
    final List<_ObstacleBox> obstacles = [
      for (final b in snappedBlocks)
        if (b is GondolaRunBlock || b is FixtureBlock)
          _ObstacleBox(id: b.id, rect: PlantaEngine.footprintOf(b)),
    ];

    if (boundaries.isEmpty) {
      errors.add(
        const ValidationIssue(
          severity: ValidationSeverity.error,
          code: ValidationIssueCode.missingWalkableBoundary,
          message: 'Defina ao menos um perimetro caminhavel (walkable_boundary).',
        ),
      );
    }

    // 1. Obstaculos fora do perimetro caminhavel.
    if (boundaryRects.isNotEmpty) {
      for (final obs in obstacles) {
        if (!_isContainedInBoundaries(obs.rect, boundaryRects)) {
          errors.add(
            ValidationIssue(
              severity: ValidationSeverity.error,
              code: ValidationIssueCode.obstacleOutsideBoundary,
              message: 'Obstaculo ${obs.id} excede os limites da area caminhavel.',
              blockIds: [obs.id],
              focusPoint: MetricPoint(
                obs.rect.x + obs.rect.width / 2,
                obs.rect.y + obs.rect.height / 2,
              ),
            ),
          );
        }
      }
    }

    // 2. Sobreposicao e largura de corredor entre obstaculos.
    for (int i = 0; i < obstacles.length; i++) {
      for (int j = i + 1; j < obstacles.length; j++) {
        final _ObstacleBox a = obstacles[i];
        final _ObstacleBox b = obstacles[j];
        if (a.rect.overlaps(b.rect, epsilon: _eps)) {
          errors.add(
            ValidationIssue(
              severity: ValidationSeverity.error,
              code: ValidationIssueCode.obstacleOverlap,
              message: 'Sobreposicao detectada entre ${a.id} e ${b.id}.',
              blockIds: [a.id, b.id],
              focusPoint: _midpoint(a.rect, b.rect),
            ),
          );
          continue;
        }

        final double? gap = _corridorGapBetween(a.rect, b.rect);
        if (gap != null && gap > _eps) {
          _recordClearanceIssue(
            gap: gap,
            blockIds: [a.id, b.id],
            focusPoint: _midpoint(a.rect, b.rect),
            errors: errors,
            warnings: warnings,
          );
        }
      }
    }

    // 3. Passagem livre entre obstaculos e paredes externas do perimetro.
    if (boundaryRects.isNotEmpty) {
      for (final obs in obstacles) {
        if (!_isContainedInBoundaries(obs.rect, boundaryRects)) continue;
        final double? wallGap = _wallClearanceForObstacle(obs.rect, boundaryRects);
        if (wallGap != null && wallGap > _eps) {
          _recordClearanceIssue(
            gap: wallGap,
            blockIds: [obs.id],
            focusPoint: MetricPoint(
              obs.rect.x + obs.rect.width / 2,
              obs.rect.y + obs.rect.height / 2,
            ),
            errors: errors,
            warnings: warnings,
            measuredMeters: wallGap,
          );
        }
      }
    }

    // 4. Ancoras ativas.
    final List<AnchorBlock> activeAnchors =
        anchors.where((a) => a.ativa).toList();
    if (activeAnchors.isEmpty) {
      errors.add(
        const ValidationIssue(
          severity: ValidationSeverity.error,
          code: ValidationIssueCode.zeroActiveAnchors,
          message: 'Cadastre ao menos uma Ancora ativa para publicar a Planta.',
        ),
      );
    }

    // 5. Entrada principal e grafo de navegabilidade 0,25 m (BFS).
    final List<OpeningBlock> mainEntrances = openings
        .where((o) => o.kind == OpeningKind.entradaPrincipal)
        .toList();
    if (mainEntrances.isEmpty) {
      errors.add(
        const ValidationIssue(
          severity: ValidationSeverity.error,
          code: ValidationIssueCode.missingMainEntrance,
          message: 'Defina uma abertura de entrada principal (opening).',
        ),
      );
      return ValidationReport(errors: errors, warnings: warnings);
    }

    if (boundaryRects.isEmpty) {
      return ValidationReport(errors: errors, warnings: warnings);
    }

    final _WalkableGrid grid = _WalkableGrid.build(
      boundaries: boundaryRects,
      obstacles: obstacles,
    );

    final Set<int> bfsSeeds = {};
    for (final entrance in mainEntrances) {
      final List<MetricRect> strips =
          _entranceInteriorStrips(entrance, boundaryRects);
      bool blocked = strips.isEmpty;
      if (!blocked) {
        for (final strip in strips) {
          for (final obs in obstacles) {
            if (obs.rect.overlaps(strip, epsilon: _eps)) {
              blocked = true;
              break;
            }
          }
          if (blocked) break;
        }
      }

      final Set<int> entranceCells = grid.seedCellsForEntrance(entrance, boundaryRects);
      if (entranceCells.isEmpty) {
        blocked = true;
      }

      if (blocked) {
        errors.add(
          ValidationIssue(
            severity: ValidationSeverity.error,
            code: ValidationIssueCode.entranceBlocked,
            message: 'Entrada principal ${entrance.id} esta bloqueada.',
            blockIds: [entrance.id],
            focusPoint: MetricPoint(entrance.x, entrance.y),
          ),
        );
      } else {
        bfsSeeds.addAll(entranceCells);
      }
    }

    final Set<int> reachableCells = grid.bfsReachable(bfsSeeds);

    // 6. Alcançabilidade de Posicaos geradas e Ancoras ativas.
    final List<GeneratedPosicao> posicoes =
        PlantaEngine.generatePosicoes(snappedDoc);
    for (final pos in posicoes) {
      if (!grid.isPointReachable(pos.parada, reachableCells)) {
        errors.add(
          ValidationIssue(
            severity: ValidationSeverity.error,
            code: ValidationIssueCode.unreachablePosicao,
            message:
                'Posicao ${pos.codigo} sem acesso caminhavel a partir da entrada principal.',
            blockIds: [pos.gondolaId],
            focusPoint: pos.parada,
          ),
        );
      }
    }

    final List<int> reachableAnchorSeeds = [];
    for (final anchor in activeAnchors) {
      final List<int> matching = grid.reachableCellsContainingPoint(
        MetricPoint(anchor.x, anchor.y),
        reachableCells,
      );
      if (matching.isEmpty) {
        errors.add(
          ValidationIssue(
            severity: ValidationSeverity.error,
            code: ValidationIssueCode.unreachableAnchor,
            message:
                'Ancora ${anchor.codigo} inacessivel a partir da entrada principal.',
            blockIds: [anchor.id],
            focusPoint: MetricPoint(anchor.x, anchor.y),
          ),
        );
      } else {
        reachableAnchorSeeds.addAll(matching);
      }
    }

    // 7. Trechos caminhaveis acima de 15 m sem Ancora (alerta ambar nao-bloqueante).
    if (reachableAnchorSeeds.isNotEmpty) {
      final ({double maxMeters, MetricPoint farthestPoint}) stretch =
          grid.maxDistanceFromSeeds(reachableCells, reachableAnchorSeeds);
      if (stretch.maxMeters > maxAnchorStretchMeters + _eps) {
        warnings.add(
          ValidationIssue(
            severity: ValidationSeverity.warning,
            code: ValidationIssueCode.longStretchWithoutAnchor,
            message:
                'Trecho de ${stretch.maxMeters.toStringAsFixed(2)} m sem cobertura de Ancora (limite recomendado: 15,00 m).',
            focusPoint: stretch.farthestPoint,
            measuredMeters: stretch.maxMeters,
          ),
        );
      }
    }

    return ValidationReport(errors: errors, warnings: warnings);
  }

  static void _recordClearanceIssue({
    required double gap,
    required List<String> blockIds,
    required MetricPoint focusPoint,
    required List<ValidationIssue> errors,
    required List<ValidationIssue> warnings,
    double? measuredMeters,
  }) {
    final double meters = measuredMeters ?? gap;
    if (gap < minBlockingCorridorMeters - _eps) {
      errors.add(
        ValidationIssue(
          severity: ValidationSeverity.error,
          code: ValidationIssueCode.narrowCorridorBlocking,
          message:
              'Passagem livre de ${meters.toStringAsFixed(2)} m menor que o minimo de 0,90 m.',
          blockIds: blockIds,
          focusPoint: focusPoint,
          measuredMeters: meters,
        ),
      );
    } else if (gap <= minRecommendedCorridorMeters + _eps) {
      warnings.add(
        ValidationIssue(
          severity: ValidationSeverity.warning,
          code: ValidationIssueCode.narrowCorridorWarning,
          message:
              'Corredor estreito (${meters.toStringAsFixed(2)} m) entre 0,90 m e 1,40 m.',
          blockIds: blockIds,
          focusPoint: focusPoint,
          measuredMeters: meters,
        ),
      );
    }
  }

  static double? _corridorGapBetween(MetricRect a, MetricRect b) {
    final double dx = math.max(0.0, math.max(a.left - b.right, b.left - a.right));
    final double dy = math.max(0.0, math.max(a.top - b.bottom, b.top - a.bottom));
    if (dx > _eps && dy > _eps) {
      final double diag = math.sqrt(dx * dx + dy * dy);
      return diag <= minRecommendedCorridorMeters + _eps ? diag : null;
    }
    if (dx > _eps) return dx;
    if (dy > _eps) return dy;
    return null;
  }

  static double? _wallClearanceForObstacle(
    MetricRect obs,
    List<MetricRect> boundaries,
  ) {
    // Usa o perimetro que contem o centro do obstaculo.
    final MetricPoint center = MetricPoint(
      obs.x + obs.width / 2,
      obs.y + obs.height / 2,
    );
    MetricRect? host;
    for (final wb in boundaries) {
      if (wb.containsPoint(center)) {
        host = wb;
        break;
      }
    }
    if (host == null) return null;

    double? minRelevantGap;
    final double probeOffset = PlantaEngine.gridStepMeters / 2;
    final List<({double gap, MetricPoint outsideProbe})> edgeChecks = [
      (
        gap: obs.left - host.left,
        outsideProbe: MetricPoint(host.left - probeOffset, center.y),
      ),
      (
        gap: host.right - obs.right,
        outsideProbe: MetricPoint(host.right + probeOffset, center.y),
      ),
      (
        gap: obs.top - host.top,
        outsideProbe: MetricPoint(center.x, host.top - probeOffset),
      ),
      (
        gap: host.bottom - obs.bottom,
        outsideProbe: MetricPoint(center.x, host.bottom + probeOffset),
      ),
    ];
    for (final check in edgeChecks) {
      // Se o ponto logo apos a borda pertence a outro WalkableBoundaryBlock, e costura interna e nao parede.
      final bool isInteriorSeam = boundaries.any(
        (wb) => wb.containsPoint(check.outsideProbe),
      );
      if (isInteriorSeam) continue;

      if (check.gap > _eps &&
          check.gap <= minRecommendedCorridorMeters + _eps) {
        if (minRelevantGap == null || check.gap < minRelevantGap) {
          minRelevantGap = check.gap;
        }
      }
    }
    return minRelevantGap;
  }

  static bool _isContainedInBoundaries(
    MetricRect rect,
    List<MetricRect> boundaries,
  ) {
    // Subdivide pela grade de 0,25 m para suportar uniao de multiplos perimetros.
    final double step = PlantaEngine.gridStepMeters;
    for (double y = rect.top + step / 2; y < rect.bottom; y += step) {
      for (double x = rect.left + step / 2; x < rect.right; x += step) {
        final MetricPoint sample = MetricPoint(x, y);
        bool insideAny = false;
        for (final wb in boundaries) {
          if (wb.containsPoint(sample)) {
            insideAny = true;
            break;
          }
        }
        if (!insideAny) return false;
      }
    }
    return true;
  }

  static List<MetricRect> _entranceInteriorStrips(
    OpeningBlock entrance,
    List<MetricRect> boundaries,
  ) {
    final int rot = PlantaEngine.normalizeOrthogonalAngle(entrance.rotation);
    final bool vertical = rot == 90 || rot == 270;
    final List<MetricRect> candidates = vertical
        ? [
            MetricRect(
              x: entrance.x,
              y: entrance.y,
              width: entranceClearanceMeters,
              height: entrance.width,
            ),
            MetricRect(
              x: entrance.x - entranceClearanceMeters,
              y: entrance.y,
              width: entranceClearanceMeters,
              height: entrance.width,
            ),
          ]
        : [
            MetricRect(
              x: entrance.x,
              y: entrance.y,
              width: entrance.width,
              height: entranceClearanceMeters,
            ),
            MetricRect(
              x: entrance.x,
              y: entrance.y - entranceClearanceMeters,
              width: entrance.width,
              height: entranceClearanceMeters,
            ),
          ];

    return candidates
        .where((c) => boundaries.any((wb) => wb.overlaps(c, epsilon: _eps)))
        .toList();
  }

  static MetricPoint _midpoint(MetricRect a, MetricRect b) {
    return MetricPoint(
      (a.left + a.right + b.left + b.right) / 4,
      (a.top + a.bottom + b.top + b.bottom) / 4,
    );
  }
}

class _WalkableGrid {
  _WalkableGrid({
    required this.minX,
    required this.minY,
    required this.cols,
    required this.rows,
    required this.walkable,
  });

  final double minX;
  final double minY;
  final int cols;
  final int rows;
  final List<bool> walkable;

  static const double _step = PlantaEngine.gridStepMeters;
  static const double _eps = 1e-6;

  static _WalkableGrid build({
    required List<MetricRect> boundaries,
    required List<_ObstacleBox> obstacles,
  }) {
    double minX = double.infinity;
    double minY = double.infinity;
    double maxX = double.negativeInfinity;
    double maxY = double.negativeInfinity;

    for (final wb in boundaries) {
      if (wb.left < minX) minX = wb.left;
      if (wb.top < minY) minY = wb.top;
      if (wb.right > maxX) maxX = wb.right;
      if (wb.bottom > maxY) maxY = wb.bottom;
    }

    final int cols = math.max(1, ((maxX - minX) / _step).round());
    final int rows = math.max(1, ((maxY - minY) / _step).round());
    final List<bool> walkable = List<bool>.filled(cols * rows, false);

    for (int r = 0; r < rows; r++) {
      final double cy = minY + (r + 0.5) * _step;
      for (int c = 0; c < cols; c++) {
        final double cx = minX + (c + 0.5) * _step;
        final MetricPoint center = MetricPoint(cx, cy);

        bool inBoundary = false;
        for (final wb in boundaries) {
          if (wb.containsPoint(center)) {
            inBoundary = true;
            break;
          }
        }
        if (!inBoundary) continue;

        bool blocked = false;
        for (final obs in obstacles) {
          if (obs.rect.containsPoint(center)) {
            blocked = true;
            break;
          }
        }
        if (!blocked) {
          walkable[r * cols + c] = true;
        }
      }
    }

    return _WalkableGrid(
      minX: minX,
      minY: minY,
      cols: cols,
      rows: rows,
      walkable: walkable,
    );
  }

  Set<int> seedCellsForEntrance(
    OpeningBlock entrance,
    List<MetricRect> boundaries,
  ) {
    final int rot = PlantaEngine.normalizeOrthogonalAngle(entrance.rotation);
    final bool vertical = rot == 90 || rot == 270;
    final List<MetricRect> thresholdBands = (vertical
            ? [
                MetricRect(
                  x: entrance.x,
                  y: entrance.y,
                  width: _step,
                  height: entrance.width,
                ),
                MetricRect(
                  x: entrance.x - _step,
                  y: entrance.y,
                  width: _step,
                  height: entrance.width,
                ),
              ]
            : [
                MetricRect(
                  x: entrance.x,
                  y: entrance.y,
                  width: entrance.width,
                  height: _step,
                ),
                MetricRect(
                  x: entrance.x,
                  y: entrance.y - _step,
                  width: entrance.width,
                  height: _step,
                ),
              ])
        .where((band) => boundaries.any((wb) => wb.overlaps(band, epsilon: _eps)))
        .toList();

    final Set<int> seeds = {};
    for (int r = 0; r < rows; r++) {
      final double top = minY + r * _step;
      for (int c = 0; c < cols; c++) {
        final int idx = r * cols + c;
        if (!walkable[idx]) continue;
        final MetricRect cellRect = MetricRect(
          x: minX + c * _step,
          y: top,
          width: _step,
          height: _step,
        );
        for (final band in thresholdBands) {
          if (cellRect.overlaps(band, epsilon: _eps)) {
            seeds.add(idx);
            break;
          }
        }
      }
    }
    return seeds;
  }

  Set<int> bfsReachable(Set<int> seeds) {
    final Set<int> visited = {};
    final Queue<int> queue = Queue<int>();
    for (final seed in seeds) {
      if (walkable[seed] && visited.add(seed)) {
        queue.add(seed);
      }
    }

    while (queue.isNotEmpty) {
      final int curr = queue.removeFirst();
      final int r = curr ~/ cols;
      final int c = curr % cols;
      if (r > 0) _visitIfWalkable(curr - cols, visited, queue);
      if (r + 1 < rows) _visitIfWalkable(curr + cols, visited, queue);
      if (c > 0) _visitIfWalkable(curr - 1, visited, queue);
      if (c + 1 < cols) _visitIfWalkable(curr + 1, visited, queue);
    }
    return visited;
  }

  void _visitIfWalkable(int idx, Set<int> visited, Queue<int> queue) {
    if (walkable[idx] && visited.add(idx)) {
      queue.add(idx);
    }
  }

  List<int> reachableCellsContainingPoint(
    MetricPoint point,
    Set<int> reachable,
  ) {
    final List<int> matches = [];
    final int approxC = ((point.x - minX) / _step).floor();
    final int approxR = ((point.y - minY) / _step).floor();
    for (int dr = -1; dr <= 1; dr++) {
      final int r = approxR + dr;
      if (r < 0 || r >= rows) continue;
      for (int dc = -1; dc <= 1; dc++) {
        final int c = approxC + dc;
        if (c < 0 || c >= cols) continue;
        final int idx = r * cols + c;
        if (!reachable.contains(idx)) continue;
        final MetricRect cellRect = MetricRect(
          x: minX + c * _step,
          y: minY + r * _step,
          width: _step,
          height: _step,
        );
        if (cellRect.containsPoint(point, epsilon: _eps)) {
          matches.add(idx);
        }
      }
    }
    return matches;
  }

  bool isPointReachable(MetricPoint point, Set<int> reachable) {
    return reachableCellsContainingPoint(point, reachable).isNotEmpty;
  }

  ({double maxMeters, MetricPoint farthestPoint}) maxDistanceFromSeeds(
    Set<int> reachable,
    List<int> seedCells,
  ) {
    final Map<int, int> distSteps = {};
    final Queue<int> queue = Queue<int>();

    for (final seed in seedCells) {
      if (reachable.contains(seed) && !distSteps.containsKey(seed)) {
        distSteps[seed] = 0;
        queue.add(seed);
      }
    }

    int maxSteps = 0;
    int farthestIdx = seedCells.first;

    while (queue.isNotEmpty) {
      final int curr = queue.removeFirst();
      final int nextDist = distSteps[curr]! + 1;
      final int r = curr ~/ cols;
      final int c = curr % cols;
      final List<int> neighbors = [
        if (r > 0) curr - cols,
        if (r + 1 < rows) curr + cols,
        if (c > 0) curr - 1,
        if (c + 1 < cols) curr + 1,
      ];
      for (final nb in neighbors) {
        if (reachable.contains(nb) && !distSteps.containsKey(nb)) {
          distSteps[nb] = nextDist;
          queue.add(nb);
          if (nextDist > maxSteps) {
            maxSteps = nextDist;
            farthestIdx = nb;
          }
        }
      }
    }

    final int fr = farthestIdx ~/ cols;
    final int fc = farthestIdx % cols;
    return (
      maxMeters: maxSteps * _step,
      farthestPoint: MetricPoint(
        minX + (fc + 0.5) * _step,
        minY + (fr + 0.5) * _step,
      ),
    );
  }
}

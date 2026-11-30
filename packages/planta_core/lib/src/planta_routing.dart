import 'dart:math' as math;

import 'metric_point.dart';
import 'planta_engine.dart';
import 'planta_models.dart';

const double kObstacleInflationMeters = 0.45;
const double kTurnPenalty90Meters = 0.8;
const double kDefaultLookAheadMeters = 2.5;

class WalkableNode {
  const WalkableNode({
    required this.id,
    required this.point,
  });

  final int id;
  final MetricPoint point;
}

class NearestAnchorInfo {
  const NearestAnchorInfo({
    required this.anchor,
    required this.distanceMeters,
  });

  final AnchorBlock anchor;
  final double distanceMeters;
}

class MapMatchResult {
  const MapMatchResult({
    required this.point,
    required this.correctionMeters,
    required this.clamped,
  });

  final MetricPoint point;
  final double correctionMeters;
  final bool clamped;
}

class RouteProjection {
  const RouteProjection({
    required this.projectedPoint,
    required this.segmentIndex,
    required this.traveledMeters,
    required this.remainingMeters,
    required this.perpendicularDistanceMeters,
  });

  final MetricPoint projectedPoint;
  final int segmentIndex;
  final double traveledMeters;
  final double remainingMeters;
  final double perpendicularDistanceMeters;
}

class NavigationRoute {
  const NavigationRoute({
    required this.waypoints,
    required this.totalDistanceMeters,
    required this.turnCount,
  });

  final List<MetricPoint> waypoints;
  final double totalDistanceMeters;
  final int turnCount;

  double get costWithTurns =>
      totalDistanceMeters + turnCount * kTurnPenalty90Meters;

  bool get isEmpty => waypoints.isEmpty;
  bool get isNotEmpty => waypoints.isNotEmpty;

  RouteProjection project(MetricPoint pose) {
    if (waypoints.isEmpty) {
      return RouteProjection(
        projectedPoint: pose,
        segmentIndex: 0,
        traveledMeters: 0,
        remainingMeters: 0,
        perpendicularDistanceMeters: double.infinity,
      );
    }
    if (waypoints.length == 1) {
      final d = pose.distanceTo(waypoints.first);
      return RouteProjection(
        projectedPoint: waypoints.first,
        segmentIndex: 0,
        traveledMeters: 0,
        remainingMeters: 0,
        perpendicularDistanceMeters: d,
      );
    }

    double bestDist = double.infinity;
    int bestSeg = 0;
    MetricPoint bestPoint = waypoints.first;
    double bestTraveled = 0;
    double cumulative = 0;

    for (int i = 0; i < waypoints.length - 1; i++) {
      final a = waypoints[i];
      final b = waypoints[i + 1];
      final segLen = a.distanceTo(b);
      final proj = _projectOntoSegment(pose, a, b);
      final dist = pose.distanceTo(proj);
      if (dist < bestDist - 1e-9) {
        bestDist = dist;
        bestSeg = i;
        bestPoint = proj;
        bestTraveled = cumulative + a.distanceTo(proj);
      }
      cumulative += segLen;
    }

    final remaining = math.max(0.0, totalDistanceMeters - bestTraveled);
    return RouteProjection(
      projectedPoint: bestPoint,
      segmentIndex: bestSeg,
      traveledMeters: bestTraveled,
      remainingMeters: remaining,
      perpendicularDistanceMeters: bestDist,
    );
  }

  double distanceTo(MetricPoint pose) => project(pose).perpendicularDistanceMeters;

  /// Retorna mira look-ahead a `~lookAheadMeters` na polilinha ou o proximo vertice de curva.
  MetricPoint lookAheadTarget(
    MetricPoint pose, {
    double lookAheadMeters = kDefaultLookAheadMeters,
  }) {
    if (waypoints.isEmpty) return pose;
    if (waypoints.length == 1) return waypoints.first;

    final proj = project(pose);
    final idx = proj.segmentIndex;
    final segEnd = waypoints[idx + 1];
    final segRem = proj.projectedPoint.distanceTo(segEnd);
    final isNextCorner = idx + 1 < waypoints.length - 1;

    if (isNextCorner && segRem <= lookAheadMeters) {
      return segEnd;
    }
    if (segRem >= lookAheadMeters && segRem > 1e-9) {
      final t = lookAheadMeters / segRem;
      return MetricPoint(
        proj.projectedPoint.x + (segEnd.x - proj.projectedPoint.x) * t,
        proj.projectedPoint.y + (segEnd.y - proj.projectedPoint.y) * t,
      );
    }
    return waypoints.last;
  }

  /// Gera instrucao curta de trecho para o HUD da camera AR.
  String shortInstruction(MetricPoint pose) {
    if (waypoints.isEmpty) return 'Aguardando rota';
    final proj = project(pose);
    if (proj.remainingMeters <= 2.0) {
      return 'Destino proximo (${proj.remainingMeters.toStringAsFixed(1)} m)';
    }
    if (waypoints.length < 2) {
      return 'Siga em frente';
    }
    final idx = proj.segmentIndex;
    final segEnd = waypoints[idx + 1];
    final segRem = proj.projectedPoint.distanceTo(segEnd);
    if (idx + 1 < waypoints.length - 1 && segRem <= kDefaultLookAheadMeters) {
      final a = waypoints[idx];
      final b = waypoints[idx + 1];
      final c = waypoints[idx + 2];
      final cross = (b.x - a.x) * (c.y - b.y) - (b.y - a.y) * (c.x - b.x);
      if (cross.abs() > 1e-6) {
        return cross > 0
            ? 'Vire a direita em ${segRem.toStringAsFixed(1)} m'
            : 'Vire a esquerda em ${segRem.toStringAsFixed(1)} m';
      }
    }
    return 'Siga em frente por ${segRem.toStringAsFixed(1)} m';
  }

  static MetricPoint _projectOntoSegment(
    MetricPoint p,
    MetricPoint a,
    MetricPoint b,
  ) {
    final dx = b.x - a.x;
    final dy = b.y - a.y;
    final lenSq = dx * dx + dy * dy;
    if (lenSq <= 1e-12) return a;
    final t = (((p.x - a.x) * dx + (p.y - a.y) * dy) / lenSq).clamp(0.0, 1.0);
    return MetricPoint(a.x + dx * t, a.y + dy * t);
  }
}

class WalkableGraph {
  const WalkableGraph({
    required this.boundaryRects,
    required this.obstacleRects,
    required this.inflatedObstacles,
    required this.nodes,
    required this.adjacency,
    required this.openingNodes,
    required this.posicaoNodes,
    required this.anchorNodes,
  });

  final List<MetricRect> boundaryRects;
  final List<MetricRect> obstacleRects;
  final List<MetricRect> inflatedObstacles;
  final List<WalkableNode> nodes;
  final List<List<int>> adjacency;
  final Map<String, int> openingNodes;
  final Map<String, int> posicaoNodes;
  final Map<String, int> anchorNodes;

  static const double _eps = 1e-6;

  bool isWalkable(MetricPoint point) {
    final insideBoundary = boundaryRects.any((r) => r.containsPoint(point, epsilon: _eps));
    if (!insideBoundary) return false;
    for (final obs in inflatedObstacles) {
      if (point.x > obs.left + _eps &&
          point.x < obs.right - _eps &&
          point.y > obs.top + _eps &&
          point.y < obs.bottom - _eps) {
        return false;
      }
    }
    return true;
  }

  int? nearestNodeId(MetricPoint point) {
    if (nodes.isEmpty) return null;
    int bestId = 0;
    double bestDist = double.infinity;
    for (final node in nodes) {
      final d = point.distanceTo(node.point);
      if (d < bestDist - 1e-9 ||
          ((d - bestDist).abs() <= 1e-9 &&
              (node.point.x < nodes[bestId].point.x - 1e-9 ||
                  ((node.point.x - nodes[bestId].point.x).abs() <= 1e-9 &&
                      node.point.y < nodes[bestId].point.y)))) {
        bestDist = d;
        bestId = node.id;
      }
    }
    return bestId;
  }

  MapMatchResult mapMatch(MetricPoint point) {
    if (isWalkable(point)) {
      return MapMatchResult(point: point, correctionMeters: 0.0, clamped: false);
    }
    final nodeId = nearestNodeId(point);
    if (nodeId == null) {
      return MapMatchResult(point: point, correctionMeters: 0.0, clamped: false);
    }
    final matched = nodes[nodeId].point;
    return MapMatchResult(
      point: matched,
      correctionMeters: point.distanceTo(matched),
      clamped: true,
    );
  }

  NavigationRoute? findRoute({
    required MetricPoint start,
    required MetricPoint goal,
  }) {
    return PlantaRouter.findRoute(this, start: start, goal: goal);
  }
}

class PlantaRouter {
  PlantaRouter._();

  static const double _eps = 1e-6;

  static WalkableGraph buildWalkableGraph(PlantaDocument document) {
    final snappedBlocks = document.blocks.map(PlantaEngine.snapBlock).toList();
    final snappedDoc = document.copyWith(blocks: snappedBlocks);

    final boundaryRects = <MetricRect>[
      for (final b in snappedBlocks.whereType<WalkableBoundaryBlock>())
        PlantaEngine.footprintOf(b),
    ];

    final obstacleRects = <MetricRect>[
      for (final b in snappedBlocks)
        if (b is GondolaRunBlock || b is FixtureBlock)
          PlantaEngine.footprintOf(b),
    ];

    final inflatedObstacles = <MetricRect>[
      for (final r in obstacleRects)
        MetricRect(
          x: r.x - kObstacleInflationMeters,
          y: r.y - kObstacleInflationMeters,
          width: r.width + 2 * kObstacleInflationMeters,
          height: r.height + 2 * kObstacleInflationMeters,
        ),
    ];

    if (boundaryRects.isEmpty) {
      return WalkableGraph(
        boundaryRects: boundaryRects,
        obstacleRects: obstacleRects,
        inflatedObstacles: inflatedObstacles,
        nodes: const [],
        adjacency: const [],
        openingNodes: const {},
        posicaoNodes: const {},
        anchorNodes: const {},
      );
    }

    double minX = boundaryRects.first.left;
    double minY = boundaryRects.first.top;
    double maxX = boundaryRects.first.right;
    double maxY = boundaryRects.first.bottom;
    for (final r in boundaryRects.skip(1)) {
      if (r.left < minX) minX = r.left;
      if (r.top < minY) minY = r.top;
      if (r.right > maxX) maxX = r.right;
      if (r.bottom > maxY) maxY = r.bottom;
    }

    const step = PlantaEngine.gridStepMeters;
    final cols = ((maxX - minX) / step).round() + 1;
    final rows = ((maxY - minY) / step).round() + 1;

    final nodes = <WalkableNode>[];
    final cellToNode = List<int>.filled(rows * cols, -1);

    bool isPointWalkable(MetricPoint p) {
      if (!boundaryRects.any((r) => r.containsPoint(p, epsilon: _eps))) {
        return false;
      }
      for (final obs in inflatedObstacles) {
        if (p.x > obs.left + _eps &&
            p.x < obs.right - _eps &&
            p.y > obs.top + _eps &&
            p.y < obs.bottom - _eps) {
          return false;
        }
      }
      return true;
    }

    for (int r = 0; r < rows; r++) {
      final y = PlantaEngine.snapScalar(minY + r * step);
      for (int c = 0; c < cols; c++) {
        final x = PlantaEngine.snapScalar(minX + c * step);
        final pt = MetricPoint(x, y);
        if (isPointWalkable(pt)) {
          final id = nodes.length;
          nodes.add(WalkableNode(id: id, point: pt));
          cellToNode[r * cols + c] = id;
        }
      }
    }

    final adjacency = List<List<int>>.generate(nodes.length, (_) => <int>[]);
    const dirs = [
      (0, -1), // N
      (1, 0), // E
      (0, 1), // S
      (-1, 0), // W
    ];

    for (int r = 0; r < rows; r++) {
      for (int c = 0; c < cols; c++) {
        final id = cellToNode[r * cols + c];
        if (id < 0) continue;
        final a = nodes[id].point;
        for (final (dc, dr) in dirs) {
          final nr = r + dr;
          final nc = c + dc;
          if (nr < 0 || nr >= rows || nc < 0 || nc >= cols) continue;
          final nid = cellToNode[nr * cols + nc];
          if (nid < 0) continue;
          final b = nodes[nid].point;
          final mid = MetricPoint((a.x + b.x) / 2, (a.y + b.y) / 2);
          if (isPointWalkable(mid)) {
            adjacency[id].add(nid);
          }
        }
      }
    }

    // Remove componentes isolados desconectados caso haja nichos inacessiveis?
    // Mantemos todos os nos e fazemos projecao ortogonal por bloco abaixo.
    final tempGraph = WalkableGraph(
      boundaryRects: boundaryRects,
      obstacleRects: obstacleRects,
      inflatedObstacles: inflatedObstacles,
      nodes: nodes,
      adjacency: adjacency,
      openingNodes: const {},
      posicaoNodes: const {},
      anchorNodes: const {},
    );

    final openingNodes = <String, int>{};
    for (final opening in snappedBlocks.whereType<OpeningBlock>()) {
      final rect = PlantaEngine.footprintOf(opening);
      final center = MetricPoint(
        rect.left + rect.width / 2,
        rect.top + rect.height / 2,
      );
      final nodeId = tempGraph.nearestNodeId(center);
      if (nodeId != null) {
        openingNodes[opening.id] = nodeId;
      }
    }

    final posicaoNodes = <String, int>{};
    for (final pos in PlantaEngine.generatePosicoes(snappedDoc)) {
      final nodeId = tempGraph.nearestNodeId(pos.parada);
      if (nodeId != null) {
        posicaoNodes[pos.id] = nodeId;
      }
    }

    final anchorNodes = <String, int>{};
    for (final anchor in snappedBlocks.whereType<AnchorBlock>()) {
      if (!anchor.ativa) continue;
      final nodeId = tempGraph.nearestNodeId(MetricPoint(anchor.x, anchor.y));
      if (nodeId != null) {
        anchorNodes[anchor.id] = nodeId;
      }
    }

    return WalkableGraph(
      boundaryRects: boundaryRects,
      obstacleRects: obstacleRects,
      inflatedObstacles: inflatedObstacles,
      nodes: nodes,
      adjacency: adjacency,
      openingNodes: Map.unmodifiable(openingNodes),
      posicaoNodes: Map.unmodifiable(posicaoNodes),
      anchorNodes: Map.unmodifiable(anchorNodes),
    );
  }

  static NavigationRoute? findRoute(
    WalkableGraph graph, {
    required MetricPoint start,
    required MetricPoint goal,
  }) {
    final startId = graph.nearestNodeId(start);
    final goalId = graph.nearestNodeId(goal);
    if (startId == null || goalId == null) return null;

    if (startId == goalId) {
      final single = graph.nodes[startId].point;
      return NavigationRoute(
        waypoints: [single],
        totalDistanceMeters: 0.0,
        turnCount: 0,
      );
    }

    // Estado: stateIdx = nodeId * 5 + dir (0=inicio, 1=N, 2=E, 3=S, 4=W)
    final numStates = graph.nodes.length * 5;
    final gScore = List<double>.filled(numStates, double.infinity);
    final parent = List<int>.filled(numStates, -1);
    final closed = List<bool>.filled(numStates, false);

    final startState = startId * 5;
    gScore[startState] = 0.0;

    final goalPt = graph.nodes[goalId].point;
    final heap = _MinHeap<_AStarEntry>(
      (a, b) {
        final fCmp = a.f.compareTo(b.f);
        if (fCmp != 0) return fCmp;
        final gCmp = a.g.compareTo(b.g);
        if (gCmp != 0) return gCmp;
        return a.state.compareTo(b.state);
      },
    );
    heap.push(
      _AStarEntry(
        state: startState,
        g: 0.0,
        f: graph.nodes[startId].point.distanceTo(goalPt),
      ),
    );

    int? winningState;
    while (heap.isNotEmpty) {
      final current = heap.pop();
      final state = current.state;
      if (closed[state]) continue;
      closed[state] = true;

      final nodeId = state ~/ 5;
      final prevDir = state % 5;

      if (nodeId == goalId) {
        winningState = state;
        break;
      }

      final currPt = graph.nodes[nodeId].point;
      for (final nextId in graph.adjacency[nodeId]) {
        final nextPt = graph.nodes[nextId].point;
        final nextDir = _cardinalDir(currPt, nextPt);
        final nextState = nextId * 5 + nextDir;
        if (closed[nextState]) continue;

        final stepDist = currPt.distanceTo(nextPt);
        double turnPenalty = 0.0;
        if (prevDir != 0 && prevDir != nextDir) {
          turnPenalty = (prevDir - nextDir).abs() == 2
              ? 2 * kTurnPenalty90Meters
              : kTurnPenalty90Meters;
        }

        final tentativeG = gScore[state] + stepDist + turnPenalty;
        if (tentativeG + 1e-9 < gScore[nextState]) {
          gScore[nextState] = tentativeG;
          parent[nextState] = state;
          final f = tentativeG + nextPt.distanceTo(goalPt);
          heap.push(_AStarEntry(state: nextState, g: tentativeG, f: f));
        }
      }
    }

    if (winningState == null) return null;

    final rawPoints = <MetricPoint>[];
    int cursor = winningState;
    while (cursor != -1) {
      rawPoints.add(graph.nodes[cursor ~/ 5].point);
      cursor = parent[cursor];
    }
    final ordered = rawPoints.reversed.toList();
    final compressed = _compressCollinear(ordered);
    double totalDist = 0.0;
    for (int i = 0; i < compressed.length - 1; i++) {
      totalDist += compressed[i].distanceTo(compressed[i + 1]);
    }
    final turns = compressed.length >= 2 ? compressed.length - 2 : 0;

    return NavigationRoute(
      waypoints: List.unmodifiable(compressed),
      totalDistanceMeters: totalDist,
      turnCount: turns,
    );
  }

  /// Converte coordenadas geograficas para metros locais da Planta via projecao afim com azimute.
  static MetricPoint georefToLocalMetric({
    required GeorreferenciamentoAfim georef,
    required double latitude,
    required double longitude,
  }) {
    const metersPerDegLat = 111320.0;
    final metersPerDegLon =
        111320.0 * math.cos(georef.latitude * math.pi / 180.0);
    final northMeters = (latitude - georef.latitude) * metersPerDegLat;
    final eastMeters = (longitude - georef.longitude) * metersPerDegLon;

    final theta = georef.azimute * math.pi / 180.0;
    final localX = eastMeters * math.cos(theta) - northMeters * math.sin(theta);
    final localY =
        -(eastMeters * math.sin(theta) + northMeters * math.cos(theta));
    return MetricPoint(localX, localY);
  }

  /// Retorna a `Ancora` ativa mais proxima de `referencePoint`.
  static NearestAnchorInfo? findNearestActiveAnchor(
    PlantaDocument document,
    MetricPoint referencePoint,
  ) {
    AnchorBlock? bestAnchor;
    double bestDist = double.infinity;
    for (final anchor in document.blocks.whereType<AnchorBlock>()) {
      if (!anchor.ativa) continue;
      final d = referencePoint.distanceTo(MetricPoint(anchor.x, anchor.y));
      if (d < bestDist - 1e-9 ||
          ((d - bestDist).abs() <= 1e-9 &&
              bestAnchor != null &&
              anchor.codigo.compareTo(bestAnchor.codigo) < 0)) {
        bestDist = d;
        bestAnchor = anchor;
      }
    }
    if (bestAnchor == null) return null;
    return NearestAnchorInfo(anchor: bestAnchor, distanceMeters: bestDist);
  }

  static int _cardinalDir(MetricPoint a, MetricPoint b) {
    final dx = b.x - a.x;
    final dy = b.y - a.y;
    if (dx.abs() >= dy.abs()) {
      return dx >= 0 ? 2 : 4; // E=2, W=4
    }
    return dy >= 0 ? 3 : 1; // S=3, N=1
  }

  static List<MetricPoint> _compressCollinear(List<MetricPoint> points) {
    if (points.length <= 2) return points;
    final result = <MetricPoint>[points.first];
    for (int i = 1; i < points.length - 1; i++) {
      final a = result.last;
      final b = points[i];
      final c = points[i + 1];
      final cross = (b.x - a.x) * (c.y - b.y) - (b.y - a.y) * (c.x - b.x);
      if (cross.abs() > 1e-6) {
        result.add(b);
      }
    }
    result.add(points.last);
    return result;
  }
}

class _AStarEntry {
  const _AStarEntry({
    required this.state,
    required this.g,
    required this.f,
  });

  final int state;
  final double g;
  final double f;
}

class _MinHeap<T> {
  _MinHeap(this._compare);

  final int Function(T a, T b) _compare;
  final List<T> _items = <T>[];

  bool get isNotEmpty => _items.isNotEmpty;

  void push(T item) {
    _items.add(item);
    _siftUp(_items.length - 1);
  }

  T pop() {
    final top = _items.first;
    final last = _items.removeLast();
    if (_items.isNotEmpty) {
      _items[0] = last;
      _siftDown(0);
    }
    return top;
  }

  void _siftUp(int index) {
    int i = index;
    while (i > 0) {
      final parent = (i - 1) >> 1;
      if (_compare(_items[i], _items[parent]) >= 0) break;
      final tmp = _items[i];
      _items[i] = _items[parent];
      _items[parent] = tmp;
      i = parent;
    }
  }

  void _siftDown(int index) {
    int i = index;
    final n = _items.length;
    while (true) {
      final left = i * 2 + 1;
      final right = left + 1;
      int smallest = i;
      if (left < n && _compare(_items[left], _items[smallest]) < 0) {
        smallest = left;
      }
      if (right < n && _compare(_items[right], _items[smallest]) < 0) {
        smallest = right;
      }
      if (smallest == i) break;
      final tmp = _items[i];
      _items[i] = _items[smallest];
      _items[smallest] = tmp;
      i = smallest;
    }
  }
}

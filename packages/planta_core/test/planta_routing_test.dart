import 'package:planta_core/planta_core.dart';
import 'package:test/test.dart';

PlantaDocument _corridorTestDoc({bool includeSecondBranch = false}) {
  return PlantaDocument(
    schemaVersion: 1,
    georreferenciamento: const GeorreferenciamentoAfim(
      latitude: -23.5505,
      longitude: -46.6333,
      azimute: 0.0,
    ),
    blocks: [
      const WalkableBoundaryBlock(
        id: 'wb-1',
        x: 0,
        y: 0,
        width: 16,
        height: 12,
      ),
      const OpeningBlock(
        id: 'open-ent',
        x: 1,
        y: 0,
        width: 2,
        rotation: 0,
        kind: OpeningKind.entradaPrincipal,
      ),
      // Gondola horizontal no meio bloqueando linha reta de (2, 1) ate (2, 8)
      const GondolaRunBlock(
        id: 'gond-1',
        corredor: 'C01',
        x: 1,
        y: 3.5,
        length: 8,
        depth: 1,
        rotation: 0,
        modulos: 4,
        lados: GondolaLados.ambos,
      ),
      if (includeSecondBranch)
        const FixtureBlock(
          id: 'fix-pillar',
          kind: FixtureKind.pilar,
          x: 10.5,
          y: 3.5,
          width: 1,
          height: 1,
          rotation: 0,
        ),
      const AnchorBlock(
        id: 'anc-1',
        codigo: 'ANC-01',
        x: 2,
        y: 3.5,
        rotation: 0,
        ativa: true,
        tagId: 1,
      ),
      const AnchorBlock(
        id: 'anc-off',
        codigo: 'ANC-02',
        x: 8,
        y: 3.5,
        rotation: 0,
        ativa: false,
        tagId: 2,
      ),
    ],
  );
}

void main() {
  group('WalkableGraph & A* routing', () {
    test('inflates obstacles by 0.45m and projects openings, posicoes and active anchors', () {
      final doc = _corridorTestDoc();
      final graph = PlantaEngine.buildWalkableGraph(doc);

      // Dentro da gondola (y=4.0) e dentro da margem de 0.45m (y=3.25) ficam bloqueados.
      expect(graph.isWalkable(const MetricPoint(4, 4.0)), isFalse);
      expect(graph.isWalkable(const MetricPoint(4, 3.25)), isFalse);
      // Corredor fora da inflacao (y=3.0 -> distancia 0.50 >= 0.45) fica caminhavel.
      expect(graph.isWalkable(const MetricPoint(4, 3.0)), isTrue);

      expect(graph.openingNodes.containsKey('open-ent'), isTrue);
      expect(graph.anchorNodes.containsKey('anc-1'), isTrue);
      expect(graph.anchorNodes.containsKey('anc-off'), isFalse);

      final posicoes = PlantaEngine.generatePosicoes(doc);
      expect(posicoes, isNotEmpty);
      for (final pos in posicoes) {
        expect(graph.posicaoNodes.containsKey(pos.id), isTrue);
      }
    });

    test('computes deterministic A* path avoiding inflated obstacles', () {
      final doc = _corridorTestDoc();
      final graph = PlantaEngine.buildWalkableGraph(doc);

      final start = const MetricPoint(2, 1.5);
      final goal = const MetricPoint(2, 6.0);
      final routeA = PlantaEngine.findRoute(graph, start: start, goal: goal);
      final routeB = PlantaEngine.findRoute(graph, start: start, goal: goal);

      expect(routeA, isNotNull);
      expect(routeB, isNotNull);
      expect(routeA!.waypoints, equals(routeB!.waypoints));
      expect(routeA.totalDistanceMeters, greaterThan(start.distanceTo(goal)));

      // Nenhum ponto amostrado ao longo dos segmentos invade o obstaculo inflado.
      for (int i = 0; i < routeA.waypoints.length - 1; i++) {
        final a = routeA.waypoints[i];
        final b = routeA.waypoints[i + 1];
        for (int step = 0; step <= 10; step++) {
          final t = step / 10.0;
          final sample = MetricPoint(a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t);
          expect(graph.isWalkable(sample), isTrue, reason: 'Ponto $sample invadiu obstaculo');
        }
      }
    });

    test('penalizes 90-degree turns by +0.8m equivalent when geometric lengths tie', () {
      // Malha aberta: de (2, 2) ate (10, 6).
      // L-shape (1 curva de 90 deg) vs Z-shape (2+ curvas) ambos tem distancia Manhattan 12m,
      // mas 1 curva tem penalidade 0.8m < 1.6m e vence deterministicamente.
      const openDoc = PlantaDocument(
        blocks: [
          WalkableBoundaryBlock(id: 'wb', x: 0, y: 0, width: 12, height: 8),
          OpeningBlock(
            id: 'ent',
            x: 1,
            y: 0,
            width: 2,
            rotation: 0,
            kind: OpeningKind.entradaPrincipal,
          ),
        ],
      );
      final graph = PlantaEngine.buildWalkableGraph(openDoc);
      final route = PlantaEngine.findRoute(
        graph,
        start: const MetricPoint(2, 2),
        goal: const MetricPoint(10, 6),
      );
      expect(route, isNotNull);
      expect(route!.totalDistanceMeters, closeTo(12.0, 0.01));
      expect(route.turnCount, equals(1));
      expect(route.costWithTurns, closeTo(12.8, 0.01));
    });

    test('computes look-ahead (~2.5m or next corner) and map-matches non-walkable poses', () {
      final doc = _corridorTestDoc();
      final graph = PlantaEngine.buildWalkableGraph(doc);
      const route = NavigationRoute(
        waypoints: [
          MetricPoint(2, 2),
          MetricPoint(10, 2),
          MetricPoint(10, 6),
        ],
        totalDistanceMeters: 12.0,
        turnCount: 1,
      );

      // Longe da curva -> avanca 2.5m em linha reta
      final farLookAhead = route.lookAheadTarget(const MetricPoint(3, 2));
      expect(farLookAhead.x, closeTo(5.5, 0.05));
      expect(farLookAhead.y, closeTo(2.0, 0.05));

      // Perto da curva (< 2.5m) -> mira o proximo vertice de curva
      final cornerLookAhead = route.lookAheadTarget(const MetricPoint(8.5, 2));
      expect(cornerLookAhead, equals(const MetricPoint(10, 2)));

      // Perto do destino final -> mira o destino
      final endLookAhead = route.lookAheadTarget(const MetricPoint(10, 4.5));
      expect(endLookAhead, equals(const MetricPoint(10, 6)));

      // Map matching dentro de gondola projeta para fora da margem de 0.45m
      final clampedInside = graph.mapMatch(const MetricPoint(4, 4.0));
      expect(clampedInside.clamped, isTrue);
      expect(graph.isWalkable(clampedInside.point), isTrue);
      expect(clampedInside.correctionMeters, greaterThan(0.45));

      // Pose ja caminhavel permanece inalterada
      final untouched = graph.mapMatch(const MetricPoint(4, 2.5));
      expect(untouched.clamped, isFalse);
      expect(untouched.point, equals(const MetricPoint(4, 2.5)));
    });
  });
}

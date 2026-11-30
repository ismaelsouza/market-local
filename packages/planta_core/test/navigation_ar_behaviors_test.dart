import 'dart:math' as math;

import 'package:planta_core/planta_core.dart';
import 'package:test/test.dart';

PlantaDocument _arDoc() {
  return const PlantaDocument(
    schemaVersion: 1,
    georreferenciamento: GeorreferenciamentoAfim(
      latitude: -23.5505,
      longitude: -46.6333,
      azimute: 0.0,
    ),
    blocks: [
      WalkableBoundaryBlock(id: 'wb-1', x: 0, y: 0, width: 24, height: 14),
      OpeningBlock(
        id: 'open-ent',
        x: 1,
        y: 0,
        width: 2,
        rotation: 0,
        kind: OpeningKind.entradaPrincipal,
      ),
      GondolaRunBlock(
        id: 'gond-1',
        corredor: 'C01',
        x: 4,
        y: 4,
        length: 12,
        depth: 1,
        rotation: 0,
        modulos: 4,
        lados: GondolaLados.ambos,
      ),
      AnchorBlock(
        id: 'anc-far',
        codigo: 'ANC-01',
        x: 2,
        y: 2,
        rotation: 0,
        ativa: true,
        tagId: 1,
      ),
      AnchorBlock(
        id: 'anc-disabled',
        codigo: 'ANC-02',
        x: 9.5,
        y: 2,
        rotation: 0,
        ativa: false,
        tagId: 2,
      ),
      AnchorBlock(
        id: 'anc-near',
        codigo: 'ANC-03',
        x: 10.0,
        y: 2,
        rotation: 0,
        ativa: true,
        tagId: 3,
      ),
    ],
  );
}

void main() {
  group('AR behaviors in planta_core', () {
    test('findNearestActiveAnchor ignores deactivated anchors and computes exact distance', () {
      final doc = _arDoc();
      final nearest = PlantaEngine.findNearestActiveAnchor(
        doc,
        const MetricPoint(9.2, 2.0),
      );
      expect(nearest, isNotNull);
      expect(nearest!.anchor.id, 'anc-near');
      expect(nearest.anchor.codigo, 'ANC-03');
      expect(nearest.distanceMeters, closeTo(0.8, 0.001));
    });

    test('shortInstruction emits straight and directional turn instructions', () {
      const route = NavigationRoute(
        waypoints: [
          MetricPoint(2, 2),
          MetricPoint(10, 2),
          MetricPoint(10, 8),
        ],
        totalDistanceMeters: 14.0,
        turnCount: 1,
      );

      // Longe da curva -> siga em frente
      expect(
        route.shortInstruction(const MetricPoint(3, 2)),
        contains('Siga em frente'),
      );
      // Curva para +Y depois de +X (cross = 1*6 = +6 -> direita na planta screen/metric)
      expect(
        route.shortInstruction(const MetricPoint(8.8, 2)),
        contains('Vire a direita'),
      );
      // Perto do destino final
      expect(
        route.shortInstruction(const MetricPoint(10, 6.8)),
        contains('Destino proximo'),
      );
    });

    test('recalibration <= 2.0m flags smooth interpolation and exposes relative arrow angle', () {
      final doc = _arDoc();
      final graph = PlantaEngine.buildWalkableGraph(doc);
      final engine = NavigationSessionEngine(
        graph: graph,
        hasGeoref: true,
        arSupported: true,
      );

      engine.startNavigation(goal: const MetricPoint(18, 2));
      var snap = engine.processEvent(
        const SpatialAnchorEvent(
          anchorId: 'anc-far',
          anchorPose: MetricPoint(2, 2),
          headingRad: 0.0,
          consistentFrames: 2,
        ),
      );
      // Primeira calibracao nao e recalibracao suave
      expect(snap.shouldSmoothRecalibration, isFalse);
      // Destino esta a leste (+X), usuario olhando para leste (0 rad) -> angulo relativo ~ 0
      expect(snap.relativeArrowAngleRad, closeTo(0.0, 0.05));

      // Move ate x=8.5, y=2 olhando para sul (pi/2)
      engine.processEvent(
        const SpatialPoseEvent(
          pose: MetricPoint(8.5, 2),
          headingRad: math.pi / 2,
          dtSeconds: 1.0,
        ),
      );

      // Recalibra em ANC-03 (10.0, 2.0): correcao de 1.5m <= 2.0m -> smooth=true
      snap = engine.processEvent(
        const SpatialAnchorEvent(
          anchorId: 'anc-near',
          anchorPose: MetricPoint(10.0, 2.0),
          headingRad: math.pi / 2,
          consistentFrames: 2,
        ),
      );
      expect(snap.shouldSmoothRecalibration, isTrue);
      expect(snap.recalibrationDeltaMeters, closeTo(1.5, 0.05));
      // Olhando sul (+Y), mira continua leste (+X) -> -pi/2 (-90 deg, esquerda relativa)
      expect(snap.relativeArrowAngleRad, closeTo(-math.pi / 2, 0.05));
    });

    test('background GPS never alters indoor pose while calibrated and resets session only after >100m for >30s', () {
      final doc = _arDoc();
      final graph = PlantaEngine.buildWalkableGraph(doc);
      final engine = NavigationSessionEngine(
        graph: graph,
        hasGeoref: true,
        arSupported: true,
      );

      engine.startNavigation(goal: const MetricPoint(18, 2));
      engine.processEvent(
        const SpatialAnchorEvent(
          anchorId: 'anc-far',
          anchorPose: MetricPoint(2, 2),
          consistentFrames: 2,
        ),
      );

      // GPS reporta 40m fora, pose interna nao muda
      var snap = engine.processBackgroundGps(
        distanceFromStoreMeters: 40.0,
        dtSeconds: 20.0,
      );
      expect(snap.calibrated, isTrue);
      expect(snap.matchedPose, equals(const MetricPoint(2, 2)));
      expect(snap.outsideStoreSeconds, 0.0);

      // > 100m por 25s (<= 30s) ainda mantem calibracao
      snap = engine.processBackgroundGps(
        distanceFromStoreMeters: 120.0,
        dtSeconds: 25.0,
      );
      expect(snap.calibrated, isTrue);
      expect(snap.outsideStoreSeconds, closeTo(25.0, 0.01));

      // Mais 10s > 100m (total 35s > 30s) -> encerra calibracao da sessao
      snap = engine.processBackgroundGps(
        distanceFromStoreMeters: 120.0,
        dtSeconds: 10.0,
      );
      expect(snap.calibrated, isFalse);
      expect(snap.confidence, TrackingConfidence.semCalibracao);
      expect(snap.status, NavigationStatus.aguardandoAncora);
      expect(snap.sessionEndedByStoreExit, isTrue);
    });

    test('CalibrationCarryover preserves active calibration across new product searches', () {
      final doc = _arDoc();
      final graph = PlantaEngine.buildWalkableGraph(doc);
      final engineA = NavigationSessionEngine(
        graph: graph,
        hasGeoref: true,
        arSupported: true,
      );

      engineA.startNavigation(goal: const MetricPoint(14, 2));
      engineA.processEvent(
        const SpatialAnchorEvent(
          anchorId: 'anc-near',
          anchorPose: MetricPoint(13, 2),
          consistentFrames: 3,
        ),
      );
      final carryover = engineA.snapshot.toCarryover();
      expect(carryover, isNotNull);

      final engineB = NavigationSessionEngine(
        graph: graph,
        hasGeoref: true,
        arSupported: true,
      );
      final snapB = engineB.startNavigation(
        goal: const MetricPoint(20, 2),
        initialCalibration: carryover,
      );
      expect(snapB.calibrated, isTrue);
      expect(snapB.confidence, TrackingConfidence.alta);
      expect(snapB.status, NavigationStatus.navegandoAr);
      expect(snapB.matchedPose, equals(const MetricPoint(13, 2)));
      expect(snapB.route, isNotNull);
    });
  });
}

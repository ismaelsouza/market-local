import 'dart:async';

import 'package:planta_core/planta_core.dart';
import 'package:test/test.dart';

PlantaDocument _navTestDoc({bool withGeoref = true}) {
  return PlantaDocument(
    schemaVersion: 1,
    georreferenciamento: withGeoref
        ? const GeorreferenciamentoAfim(
            latitude: -23.5505,
            longitude: -46.6333,
            azimute: 0.0,
          )
        : null,
    blocks: const [
      WalkableBoundaryBlock(id: 'wb-1', x: 0, y: 0, width: 45, height: 14),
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
        x: 6,
        y: 3,
        length: 30,
        depth: 1,
        rotation: 0,
        modulos: 10,
        lados: GondolaLados.ambos,
      ),
      AnchorBlock(
        id: 'anc-1',
        codigo: 'ANC-01',
        x: 2,
        y: 2,
        rotation: 0,
        ativa: true,
        tagId: 1,
      ),
    ],
  );
}

void main() {
  group('NavigationSessionEngine & drift state machine', () {
    test('rejects anchor read below 2 frames and calibrates on >= 2 frames', () {
      final graph = PlantaEngine.buildWalkableGraph(_navTestDoc(withGeoref: false));
      final engine = NavigationSessionEngine(graph: graph, arSupported: true);

      var snap = engine.startNavigation(goal: const MetricPoint(20, 2));
      expect(snap.status, NavigationStatus.aguardandoAncora);
      expect(snap.confidence, TrackingConfidence.semCalibracao);
      expect(snap.calibrated, isFalse);

      snap = engine.processEvent(
        const SpatialAnchorEvent(
          anchorId: 'anc-1',
          anchorPose: MetricPoint(2, 2),
          consistentFrames: 1,
        ),
      );
      expect(snap.calibrated, isFalse);
      expect(snap.confidence, TrackingConfidence.semCalibracao);
      expect(snap.rejectedAnchorReads, 1);
      expect(snap.status, NavigationStatus.aguardandoAncora);

      snap = engine.processEvent(
        const SpatialAnchorEvent(
          anchorId: 'anc-1',
          anchorPose: MetricPoint(2, 2),
          consistentFrames: 2,
        ),
      );
      expect(snap.calibrated, isTrue);
      expect(snap.confidence, TrackingConfidence.alta);
      expect(snap.distanceSinceAnchorMeters, 0.0);
      expect(snap.status, NavigationStatus.navegandoAr);
      expect(snap.route, isNotNull);
    });

    test('applies drift confidence thresholds (>15m media, >35m perdida -> 2D) and arrives <=2m keeping calibration', () {
      final graph = PlantaEngine.buildWalkableGraph(_navTestDoc());
      final engine = NavigationSessionEngine(graph: graph, arSupported: true);

      // Rota reta de x=2 ate x=42 (40m) ao longo de y=1.5
      var snap = engine.startNavigation(goal: const MetricPoint(42, 1.5));
      snap = engine.processEvent(
        const SpatialAnchorEvent(
          anchorId: 'anc-1',
          anchorPose: MetricPoint(2, 1.5),
          consistentFrames: 3,
        ),
      );
      expect(snap.confidence, TrackingConfidence.alta);

      // Anda 10m (total 10 <= 15m) -> alta
      snap = engine.processEvent(
        const SpatialPoseEvent(pose: MetricPoint(12, 1.5), dtSeconds: 1.0),
      );
      expect(snap.distanceSinceAnchorMeters, closeTo(10.0, 0.1));
      expect(snap.confidence, TrackingConfidence.alta);
      expect(snap.status, NavigationStatus.navegandoAr);

      // Anda +6m (total 16 > 15m) -> media
      snap = engine.processEvent(
        const SpatialPoseEvent(pose: MetricPoint(18, 1.5), dtSeconds: 1.0),
      );
      expect(snap.distanceSinceAnchorMeters, closeTo(16.0, 0.1));
      expect(snap.confidence, TrackingConfidence.media);
      expect(snap.status, NavigationStatus.navegandoAr);

      // Anda +20m (total 36 > 35m) -> perdida e migra para navegando2d
      snap = engine.processEvent(
        const SpatialPoseEvent(pose: MetricPoint(38, 1.5), dtSeconds: 1.0),
      );
      expect(snap.distanceSinceAnchorMeters, closeTo(36.0, 0.1));
      expect(snap.confidence, TrackingConfidence.perdida);
      expect(snap.status, NavigationStatus.navegando2d);

      // Recalibra em anc-2 perto do destino e chega a <= 2.0m mantendo calibrated=true
      snap = engine.processEvent(
        const SpatialAnchorEvent(
          anchorId: 'anc-1',
          anchorPose: MetricPoint(41, 1.5),
          consistentFrames: 2,
        ),
      );
      expect(snap.calibrated, isTrue);
      expect(snap.status, NavigationStatus.chegada);
    });

    test('VIO loss < 3s degrades to media and >= 3s transitions to perdida + navegando2d', () {
      final graph = PlantaEngine.buildWalkableGraph(_navTestDoc());
      final engine = NavigationSessionEngine(graph: graph, arSupported: true);
      engine.startNavigation(goal: const MetricPoint(20, 1.5));
      engine.processEvent(
        const SpatialAnchorEvent(
          anchorId: 'anc-1',
          anchorPose: MetricPoint(2, 1.5),
          consistentFrames: 2,
        ),
      );

      var snap = engine.processEvent(
        const SpatialVioQualityEvent(
          quality: VioQuality.lost,
          degradedDurationSeconds: 1.8,
        ),
      );
      expect(snap.confidence, TrackingConfidence.media);
      expect(snap.status, NavigationStatus.navegandoAr);

      snap = engine.processEvent(
        const SpatialVioQualityEvent(
          quality: VioQuality.lost,
          degradedDurationSeconds: 3.0,
        ),
      );
      expect(snap.confidence, TrackingConfidence.perdida);
      expect(snap.status, NavigationStatus.navegando2d);
    });

    test('triggers automatic A* re-routing only after >2.0m off-route for >1.5s', () {
      final graph = PlantaEngine.buildWalkableGraph(_navTestDoc());
      final engine = NavigationSessionEngine(graph: graph, arSupported: false);
      engine.startNavigation(goal: const MetricPoint(20, 1.5));
      var snap = engine.processEvent(
        const SpatialAnchorEvent(
          anchorId: 'anc-1',
          anchorPose: MetricPoint(2, 1.5),
          consistentFrames: 2,
        ),
      );
      expect(snap.status, NavigationStatus.navegando2d);
      expect(snap.rerouteCount, 0);

      // Desvia > 2.0m (y=6.0 -> embaixo da gondola) por 1.0s (< 1.5s): nao rerroteia ainda
      snap = engine.processEvent(
        const SpatialPoseEvent(pose: MetricPoint(4, 6.0), dtSeconds: 1.0),
      );
      expect(snap.rerouteCount, 0);
      expect(snap.offRouteSeconds, closeTo(1.0, 0.01));

      // Mais 0.8s fora da rota (total 1.8s > 1.5s): dispara re-routing A*
      snap = engine.processEvent(
        const SpatialPoseEvent(pose: MetricPoint(4, 6.5), dtSeconds: 0.8),
      );
      expect(snap.rerouteCount, 1);
      expect(snap.offRouteSeconds, 0.0);
      expect(snap.route, isNotNull);
    });

    test('uses preCalibradoGps only when georef exists and uncalibrated', () {
      final docWithGeo = _navTestDoc(withGeoref: true);
      final graphGeo = PlantaEngine.buildWalkableGraph(docWithGeo);
      final engGeo = NavigationSessionEngine(
        graph: graphGeo,
        hasGeoref: docWithGeo.georreferenciamento != null,
        arSupported: false,
      );
      final snapGeo = engGeo.startNavigation(
        goal: const MetricPoint(20, 1.5),
        initialGpsPoint: const MetricPoint(3, 2),
      );
      expect(snapGeo.status, NavigationStatus.preCalibradoGps);
      expect(snapGeo.preCalibratedGpsPoint, const MetricPoint(3, 2));

      final docNoGeo = _navTestDoc(withGeoref: false);
      final graphNoGeo = PlantaEngine.buildWalkableGraph(docNoGeo);
      final engNoGeo = NavigationSessionEngine(
        graph: graphNoGeo,
        hasGeoref: false,
        arSupported: false,
      );
      final snapNoGeo = engNoGeo.startNavigation(
        goal: const MetricPoint(20, 1.5),
        initialGpsPoint: const MetricPoint(3, 2),
      );
      expect(snapNoGeo.status, NavigationStatus.aguardandoAncora);
      expect(snapNoGeo.preCalibratedGpsPoint, isNull);
    });

    test('SimulatedSpatialTracker drives NavigationSessionEngine deterministically on single stream', () async {
      final graph = PlantaEngine.buildWalkableGraph(_navTestDoc());
      final tracker = SimulatedSpatialTracker(isArSupported: true);
      final engine = NavigationSessionEngine(
        graph: graph,
        arSupported: tracker.isArSupported,
      );
      engine.startNavigation(goal: const MetricPoint(14, 1.5));

      final snapshots = <NavigationSnapshot>[];
      final sub = tracker.events.listen((event) {
        snapshots.add(engine.processEvent(event));
      });
      await tracker.start();

      tracker.emitAnchorRead(
        anchorId: 'anc-1',
        anchorPose: const MetricPoint(2, 1.5),
        consistentFrames: 2,
      );
      await Future<void>.delayed(Duration.zero);
      final route = engine.snapshot.route!;
      tracker.walkAlongRoute(route, stepMeters: 4.0, maxSteps: 1);
      tracker.simulateVioLoss(seconds: 3.5);

      await Future<void>.delayed(Duration.zero);
      expect(snapshots, isNotEmpty);
      expect(snapshots.first.calibrated, isTrue);
      expect(snapshots.last.confidence, TrackingConfidence.perdida);
      expect(snapshots.last.status, NavigationStatus.navegando2d);

      await sub.cancel();
      await tracker.dispose();
    });
  });
}

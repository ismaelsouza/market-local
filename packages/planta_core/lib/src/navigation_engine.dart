import 'metric_point.dart';
import 'planta_routing.dart';
import 'spatial_tracker.dart';

enum NavigationStatus {
  buscando,
  aguardandoAncora,
  preCalibradoGps,
  navegandoAr,
  navegando2d,
  chegada,
}

enum TrackingConfidence {
  semCalibracao,
  alta,
  media,
  perdida,
}

class NavigationSnapshot {
  const NavigationSnapshot({
    required this.status,
    required this.confidence,
    required this.calibrated,
    required this.arSupported,
    required this.goal,
    this.rawPose,
    this.matchedPose,
    this.headingRad = 0.0,
    this.route,
    this.lookAheadTarget,
    this.remainingMeters = 0.0,
    this.distanceSinceAnchorMeters = 0.0,
    this.offRouteSeconds = 0.0,
    this.rerouteCount = 0,
    this.rejectedAnchorReads = 0,
    this.lastAnchorId,
    this.preCalibratedGpsPoint,
    this.preCalibratedGpsRadiusMeters,
  });

  final NavigationStatus status;
  final TrackingConfidence confidence;
  final bool calibrated;
  final bool arSupported;
  final MetricPoint goal;
  final MetricPoint? rawPose;
  final MetricPoint? matchedPose;
  final double headingRad;
  final NavigationRoute? route;
  final MetricPoint? lookAheadTarget;
  final double remainingMeters;
  final double distanceSinceAnchorMeters;
  final double offRouteSeconds;
  final int rerouteCount;
  final int rejectedAnchorReads;
  final String? lastAnchorId;
  final MetricPoint? preCalibratedGpsPoint;
  final double? preCalibratedGpsRadiusMeters;
}

/// Maquina de estados deterministica de navegacao, drift e re-routing A*.
class NavigationSessionEngine {
  NavigationSessionEngine({
    required this.graph,
    this.hasGeoref = false,
    this.arSupported = false,
    this.minConsistentAnchorFrames = 2,
  });

  static const double altaConfidenceMaxMeters = 15.0;
  static const double mediaConfidenceMaxMeters = 35.0;
  static const double vioLossPerdidaSeconds = 3.0;
  static const double offRouteDistanceThresholdMeters = 2.0;
  static const double offRouteDurationThresholdSeconds = 1.5;
  static const double arrivalThresholdMeters = 2.0;

  final WalkableGraph graph;
  final bool hasGeoref;
  final bool arSupported;
  final int minConsistentAnchorFrames;

  NavigationSnapshot _snapshot = const NavigationSnapshot(
    status: NavigationStatus.buscando,
    confidence: TrackingConfidence.semCalibracao,
    calibrated: false,
    arSupported: false,
    goal: MetricPoint(0, 0),
  );

  NavigationSnapshot get snapshot => _snapshot;

  NavigationSnapshot startNavigation({
    required MetricPoint goal,
    MetricPoint? initialGpsPoint,
    double gpsAccuracyMeters = 6.0,
  }) {
    final matchedGoal = graph.mapMatch(goal).point;
    final canPreCalibrate = hasGeoref && initialGpsPoint != null;
    final matchedGps =
        canPreCalibrate ? graph.mapMatch(initialGpsPoint).point : null;

    NavigationRoute? initialRoute;
    MetricPoint? lookAhead;
    double remaining = 0.0;
    if (matchedGps != null) {
      initialRoute = graph.findRoute(start: matchedGps, goal: matchedGoal);
      if (initialRoute != null) {
        lookAhead = initialRoute.lookAheadTarget(matchedGps);
        remaining = initialRoute.totalDistanceMeters;
      }
    }

    _snapshot = NavigationSnapshot(
      status: canPreCalibrate
          ? NavigationStatus.preCalibradoGps
          : NavigationStatus.aguardandoAncora,
      confidence: TrackingConfidence.semCalibracao,
      calibrated: false,
      arSupported: arSupported,
      goal: matchedGoal,
      rawPose: matchedGps,
      matchedPose: matchedGps,
      route: initialRoute,
      lookAheadTarget: lookAhead,
      remainingMeters: remaining,
      preCalibratedGpsPoint: matchedGps,
      preCalibratedGpsRadiusMeters: canPreCalibrate ? gpsAccuracyMeters : null,
    );
    return _snapshot;
  }

  /// Atualiza o destino (ex.: troca entre multiplas Alocacoes) recalculando rota A*.
  NavigationSnapshot updateGoal(MetricPoint newGoal) {
    final matchedGoal = graph.mapMatch(newGoal).point;
    final origin = _snapshot.matchedPose ?? _snapshot.preCalibratedGpsPoint;
    NavigationRoute? route;
    MetricPoint? lookAhead;
    double remaining = _snapshot.remainingMeters;

    if (origin != null) {
      route = graph.findRoute(start: origin, goal: matchedGoal);
      if (route != null) {
        lookAhead = route.lookAheadTarget(origin);
        remaining = route.project(origin).remainingMeters;
      }
    }

    final nextStatus = _deriveActiveStatus(
      calibrated: _snapshot.calibrated,
      confidence: _snapshot.confidence,
      remainingMeters: remaining,
      hasPreCalibGps: _snapshot.preCalibratedGpsPoint != null,
    );

    _snapshot = NavigationSnapshot(
      status: nextStatus,
      confidence: _snapshot.confidence,
      calibrated: _snapshot.calibrated,
      arSupported: arSupported,
      goal: matchedGoal,
      rawPose: _snapshot.rawPose,
      matchedPose: _snapshot.matchedPose,
      headingRad: _snapshot.headingRad,
      route: route,
      lookAheadTarget: lookAhead,
      remainingMeters: remaining,
      distanceSinceAnchorMeters: _snapshot.distanceSinceAnchorMeters,
      offRouteSeconds: 0.0,
      rerouteCount: _snapshot.rerouteCount,
      rejectedAnchorReads: _snapshot.rejectedAnchorReads,
      lastAnchorId: _snapshot.lastAnchorId,
      preCalibratedGpsPoint: _snapshot.preCalibratedGpsPoint,
      preCalibratedGpsRadiusMeters: _snapshot.preCalibratedGpsRadiusMeters,
    );
    return _snapshot;
  }

  /// Seleciona o alvo mais proximo quando calibrado ou o fallback antes da calibracao.
  T selectBestTarget<T>(
    List<T> candidates,
    MetricPoint Function(T) pointOf, {
    required T Function(List<T>) fallbackBeforeCalibration,
  }) {
    if (candidates.length <= 1) return candidates.first;
    final currentPose = _snapshot.matchedPose;
    if (!_snapshot.calibrated || currentPose == null) {
      return fallbackBeforeCalibration(candidates);
    }

    T best = candidates.first;
    double bestCost = double.infinity;
    for (final item in candidates) {
      final targetPt = graph.mapMatch(pointOf(item)).point;
      final route = graph.findRoute(start: currentPose, goal: targetPt);
      final cost = route?.totalDistanceMeters ?? currentPose.distanceTo(targetPt);
      if (cost < bestCost - 1e-9) {
        bestCost = cost;
        best = item;
      }
    }
    return best;
  }

  NavigationSnapshot processEvent(SpatialTrackingEvent event) {
    switch (event) {
      case final SpatialAnchorEvent e:
        return _onAnchorRead(e);
      case final SpatialPoseEvent e:
        return _onPose(e);
      case final SpatialVioQualityEvent e:
        return _onVioQuality(e);
    }
  }

  NavigationSnapshot _onAnchorRead(SpatialAnchorEvent event) {
    if (event.consistentFrames < minConsistentAnchorFrames) {
      _snapshot = NavigationSnapshot(
        status: _snapshot.status,
        confidence: _snapshot.confidence,
        calibrated: _snapshot.calibrated,
        arSupported: arSupported,
        goal: _snapshot.goal,
        rawPose: _snapshot.rawPose,
        matchedPose: _snapshot.matchedPose,
        headingRad: _snapshot.headingRad,
        route: _snapshot.route,
        lookAheadTarget: _snapshot.lookAheadTarget,
        remainingMeters: _snapshot.remainingMeters,
        distanceSinceAnchorMeters: _snapshot.distanceSinceAnchorMeters,
        offRouteSeconds: _snapshot.offRouteSeconds,
        rerouteCount: _snapshot.rerouteCount,
        rejectedAnchorReads: _snapshot.rejectedAnchorReads + 1,
        lastAnchorId: _snapshot.lastAnchorId,
        preCalibratedGpsPoint: _snapshot.preCalibratedGpsPoint,
        preCalibratedGpsRadiusMeters: _snapshot.preCalibratedGpsRadiusMeters,
      );
      return _snapshot;
    }

    final matched = graph.mapMatch(event.anchorPose).point;
    final route = graph.findRoute(start: matched, goal: _snapshot.goal);
    final remaining = route?.totalDistanceMeters ?? matched.distanceTo(_snapshot.goal);
    final lookAhead = route?.lookAheadTarget(matched);
    final status = remaining <= arrivalThresholdMeters
        ? NavigationStatus.chegada
        : (arSupported
            ? NavigationStatus.navegandoAr
            : NavigationStatus.navegando2d);

    _snapshot = NavigationSnapshot(
      status: status,
      confidence: TrackingConfidence.alta,
      calibrated: true,
      arSupported: arSupported,
      goal: _snapshot.goal,
      rawPose: event.anchorPose,
      matchedPose: matched,
      headingRad: event.headingRad,
      route: route,
      lookAheadTarget: lookAhead,
      remainingMeters: remaining,
      distanceSinceAnchorMeters: 0.0,
      offRouteSeconds: 0.0,
      rerouteCount: _snapshot.rerouteCount,
      rejectedAnchorReads: _snapshot.rejectedAnchorReads,
      lastAnchorId: event.anchorId,
      preCalibratedGpsPoint: null,
      preCalibratedGpsRadiusMeters: null,
    );
    return _snapshot;
  }

  NavigationSnapshot _onPose(SpatialPoseEvent event) {
    final matched = graph.mapMatch(event.pose).point;
    if (!_snapshot.calibrated) {
      return _snapshot;
    }

    final prevPose = _snapshot.matchedPose ?? matched;
    final stepDelta = prevPose.distanceTo(matched);
    final nextDistanceSinceAnchor =
        _snapshot.distanceSinceAnchorMeters + stepDelta;

    final confidence = _confidenceFromDistance(nextDistanceSinceAnchor);

    NavigationRoute? route = _snapshot.route;
    int rerouteCount = _snapshot.rerouteCount;
    double offRouteSeconds = _snapshot.offRouteSeconds;

    if (route != null && route.isNotEmpty) {
      final proj = route.project(matched);
      if (proj.perpendicularDistanceMeters > offRouteDistanceThresholdMeters) {
        offRouteSeconds += event.dtSeconds;
        if (offRouteSeconds > offRouteDurationThresholdSeconds) {
          final rerouted = graph.findRoute(start: matched, goal: _snapshot.goal);
          if (rerouted != null) {
            route = rerouted;
            rerouteCount++;
          }
          offRouteSeconds = 0.0;
        }
      } else {
        offRouteSeconds = 0.0;
      }
    } else {
      route = graph.findRoute(start: matched, goal: _snapshot.goal);
    }

    final remaining = route != null
        ? route.project(matched).remainingMeters
        : matched.distanceTo(_snapshot.goal);
    final lookAhead = route?.lookAheadTarget(matched);
    final status = _deriveActiveStatus(
      calibrated: true,
      confidence: confidence,
      remainingMeters: remaining,
      hasPreCalibGps: false,
    );

    _snapshot = NavigationSnapshot(
      status: status,
      confidence: confidence,
      calibrated: true,
      arSupported: arSupported,
      goal: _snapshot.goal,
      rawPose: event.pose,
      matchedPose: matched,
      headingRad: event.headingRad,
      route: route,
      lookAheadTarget: lookAhead,
      remainingMeters: remaining,
      distanceSinceAnchorMeters: nextDistanceSinceAnchor,
      offRouteSeconds: offRouteSeconds,
      rerouteCount: rerouteCount,
      rejectedAnchorReads: _snapshot.rejectedAnchorReads,
      lastAnchorId: _snapshot.lastAnchorId,
    );
    return _snapshot;
  }

  NavigationSnapshot _onVioQuality(SpatialVioQualityEvent event) {
    if (!_snapshot.calibrated) return _snapshot;

    TrackingConfidence nextConf = _snapshot.confidence;
    if (event.quality == VioQuality.lost &&
        event.degradedDurationSeconds >= vioLossPerdidaSeconds) {
      nextConf = TrackingConfidence.perdida;
    } else if (event.quality != VioQuality.good) {
      if (nextConf != TrackingConfidence.perdida) {
        nextConf = TrackingConfidence.media;
      }
    }

    final status = _deriveActiveStatus(
      calibrated: true,
      confidence: nextConf,
      remainingMeters: _snapshot.remainingMeters,
      hasPreCalibGps: false,
    );

    _snapshot = NavigationSnapshot(
      status: status,
      confidence: nextConf,
      calibrated: true,
      arSupported: arSupported,
      goal: _snapshot.goal,
      rawPose: _snapshot.rawPose,
      matchedPose: _snapshot.matchedPose,
      headingRad: _snapshot.headingRad,
      route: _snapshot.route,
      lookAheadTarget: _snapshot.lookAheadTarget,
      remainingMeters: _snapshot.remainingMeters,
      distanceSinceAnchorMeters: _snapshot.distanceSinceAnchorMeters,
      offRouteSeconds: _snapshot.offRouteSeconds,
      rerouteCount: _snapshot.rerouteCount,
      rejectedAnchorReads: _snapshot.rejectedAnchorReads,
      lastAnchorId: _snapshot.lastAnchorId,
    );
    return _snapshot;
  }

  TrackingConfidence _confidenceFromDistance(double distanceMeters) {
    if (distanceMeters > mediaConfidenceMaxMeters) {
      return TrackingConfidence.perdida;
    }
    if (distanceMeters > altaConfidenceMaxMeters) {
      return TrackingConfidence.media;
    }
    return TrackingConfidence.alta;
  }

  NavigationStatus _deriveActiveStatus({
    required bool calibrated,
    required TrackingConfidence confidence,
    required double remainingMeters,
    required bool hasPreCalibGps,
  }) {
    if (!calibrated) {
      return hasPreCalibGps
          ? NavigationStatus.preCalibradoGps
          : NavigationStatus.aguardandoAncora;
    }
    if (remainingMeters <= arrivalThresholdMeters) {
      return NavigationStatus.chegada;
    }
    if (confidence == TrackingConfidence.perdida || !arSupported) {
      return NavigationStatus.navegando2d;
    }
    return NavigationStatus.navegandoAr;
  }
}

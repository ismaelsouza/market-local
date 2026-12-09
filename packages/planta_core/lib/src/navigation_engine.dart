import 'dart:math' as math;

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

/// Estado de calibracao preservado entre buscas na mesma visita a `Loja`.
class CalibrationCarryover {
  const CalibrationCarryover({
    required this.matchedPose,
    required this.headingRad,
    required this.confidence,
    required this.distanceSinceAnchorMeters,
    this.lastAnchorId,
  });

  final MetricPoint matchedPose;
  final double headingRad;
  final TrackingConfidence confidence;
  final double distanceSinceAnchorMeters;
  final String? lastAnchorId;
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
    this.recalibrationDeltaMeters = 0.0,
    this.shouldSmoothRecalibration = false,
    this.relativeArrowAngleRad = 0.0,
    this.shortInstruction = 'Aguardando leitura de Ancora',
    this.outsideStoreSeconds = 0.0,
    this.sessionEndedByStoreExit = false,
  });

  static const Object _unset = Object();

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
  final double recalibrationDeltaMeters;
  final bool shouldSmoothRecalibration;
  final double relativeArrowAngleRad;
  final String shortInstruction;
  final double outsideStoreSeconds;
  final bool sessionEndedByStoreExit;

  NavigationSnapshot copyWith({
    NavigationStatus? status,
    TrackingConfidence? confidence,
    bool? calibrated,
    bool? arSupported,
    MetricPoint? goal,
    Object? rawPose = _unset,
    Object? matchedPose = _unset,
    double? headingRad,
    Object? route = _unset,
    Object? lookAheadTarget = _unset,
    double? remainingMeters,
    double? distanceSinceAnchorMeters,
    double? offRouteSeconds,
    int? rerouteCount,
    int? rejectedAnchorReads,
    Object? lastAnchorId = _unset,
    Object? preCalibratedGpsPoint = _unset,
    Object? preCalibratedGpsRadiusMeters = _unset,
    double? recalibrationDeltaMeters,
    bool? shouldSmoothRecalibration,
    double? relativeArrowAngleRad,
    String? shortInstruction,
    double? outsideStoreSeconds,
    bool? sessionEndedByStoreExit,
  }) {
    return NavigationSnapshot(
      status: status ?? this.status,
      confidence: confidence ?? this.confidence,
      calibrated: calibrated ?? this.calibrated,
      arSupported: arSupported ?? this.arSupported,
      goal: goal ?? this.goal,
      rawPose: identical(rawPose, _unset) ? this.rawPose : rawPose as MetricPoint?,
      matchedPose: identical(matchedPose, _unset)
          ? this.matchedPose
          : matchedPose as MetricPoint?,
      headingRad: headingRad ?? this.headingRad,
      route: identical(route, _unset) ? this.route : route as NavigationRoute?,
      lookAheadTarget: identical(lookAheadTarget, _unset)
          ? this.lookAheadTarget
          : lookAheadTarget as MetricPoint?,
      remainingMeters: remainingMeters ?? this.remainingMeters,
      distanceSinceAnchorMeters:
          distanceSinceAnchorMeters ?? this.distanceSinceAnchorMeters,
      offRouteSeconds: offRouteSeconds ?? this.offRouteSeconds,
      rerouteCount: rerouteCount ?? this.rerouteCount,
      rejectedAnchorReads: rejectedAnchorReads ?? this.rejectedAnchorReads,
      lastAnchorId: identical(lastAnchorId, _unset)
          ? this.lastAnchorId
          : lastAnchorId as String?,
      preCalibratedGpsPoint: identical(preCalibratedGpsPoint, _unset)
          ? this.preCalibratedGpsPoint
          : preCalibratedGpsPoint as MetricPoint?,
      preCalibratedGpsRadiusMeters:
          identical(preCalibratedGpsRadiusMeters, _unset)
              ? this.preCalibratedGpsRadiusMeters
              : preCalibratedGpsRadiusMeters as double?,
      recalibrationDeltaMeters:
          recalibrationDeltaMeters ?? this.recalibrationDeltaMeters,
      shouldSmoothRecalibration:
          shouldSmoothRecalibration ?? this.shouldSmoothRecalibration,
      relativeArrowAngleRad:
          relativeArrowAngleRad ?? this.relativeArrowAngleRad,
      shortInstruction: shortInstruction ?? this.shortInstruction,
      outsideStoreSeconds: outsideStoreSeconds ?? this.outsideStoreSeconds,
      sessionEndedByStoreExit:
          sessionEndedByStoreExit ?? this.sessionEndedByStoreExit,
    );
  }

  CalibrationCarryover? toCarryover() {
    if (!calibrated ||
        matchedPose == null ||
        confidence == TrackingConfidence.semCalibracao ||
        confidence == TrackingConfidence.perdida) {
      return null;
    }
    return CalibrationCarryover(
      matchedPose: matchedPose!,
      headingRad: headingRad,
      confidence: confidence,
      distanceSinceAnchorMeters: distanceSinceAnchorMeters,
      lastAnchorId: lastAnchorId,
    );
  }
}

/// Maquina de estados deterministica de navegacao, drift, re-routing A* e guarda GPS.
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
  static const double smoothRecalibrationMaxMeters = 2.0;
  static const double storeExitDistanceThresholdMeters = 100.0;
  static const double storeExitDurationThresholdSeconds = 30.0;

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
    CalibrationCarryover? initialCalibration,
  }) {
    final matchedGoal = graph.mapMatch(goal).point;

    if (initialCalibration != null &&
        initialCalibration.confidence != TrackingConfidence.semCalibracao) {
      final origin = graph.mapMatch(initialCalibration.matchedPose).point;
      final route = graph.findRoute(start: origin, goal: matchedGoal);
      final remaining = route?.totalDistanceMeters ?? origin.distanceTo(matchedGoal);
      final lookAhead = route?.lookAheadTarget(origin) ?? matchedGoal;
      final relativeArrowAngle = _computeRelativeArrowAngle(
        origin: origin,
        target: lookAhead,
        headingRad: initialCalibration.headingRad,
      );
      final status = _deriveActiveStatus(
        calibrated: true,
        confidence: initialCalibration.confidence,
        remainingMeters: remaining,
        hasPreCalibGps: false,
      );

      _snapshot = NavigationSnapshot(
        status: status,
        confidence: initialCalibration.confidence,
        calibrated: true,
        arSupported: arSupported,
        goal: matchedGoal,
        rawPose: origin,
        matchedPose: origin,
        headingRad: initialCalibration.headingRad,
        route: route,
        lookAheadTarget: lookAhead,
        remainingMeters: remaining,
        distanceSinceAnchorMeters: initialCalibration.distanceSinceAnchorMeters,
        lastAnchorId: initialCalibration.lastAnchorId,
        relativeArrowAngleRad: relativeArrowAngle,
        shortInstruction:
            route?.shortInstruction(origin) ?? 'Siga ate o destino',
      );
      return _snapshot;
    }

    final canPreCalibrate = hasGeoref && initialGpsPoint != null;
    final matchedGps =
        canPreCalibrate ? graph.mapMatch(initialGpsPoint).point : null;

    NavigationRoute? initialRoute;
    MetricPoint? lookAhead;
    double remaining = 0.0;
    double relativeAngle = 0.0;
    String instruction = 'Enquadre uma Ancora para calibrar';

    if (matchedGps != null) {
      initialRoute = graph.findRoute(start: matchedGps, goal: matchedGoal);
      if (initialRoute != null) {
        lookAhead = initialRoute.lookAheadTarget(matchedGps);
        remaining = initialRoute.totalDistanceMeters;
        relativeAngle = _computeRelativeArrowAngle(
          origin: matchedGps,
          target: lookAhead,
          headingRad: 0.0,
        );
        instruction = initialRoute.shortInstruction(matchedGps);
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
      relativeArrowAngleRad: relativeAngle,
      shortInstruction: instruction,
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
    double relativeAngle = _snapshot.relativeArrowAngleRad;
    String instruction = _snapshot.shortInstruction;

    if (origin != null) {
      route = graph.findRoute(start: origin, goal: matchedGoal);
      if (route != null) {
        lookAhead = route.lookAheadTarget(origin);
        remaining = route.project(origin).remainingMeters;
        relativeAngle = _computeRelativeArrowAngle(
          origin: origin,
          target: lookAhead,
          headingRad: _snapshot.headingRad,
        );
        instruction = route.shortInstruction(origin);
      }
    }

    final nextStatus = _deriveActiveStatus(
      calibrated: _snapshot.calibrated,
      confidence: _snapshot.confidence,
      remainingMeters: remaining,
      hasPreCalibGps: _snapshot.preCalibratedGpsPoint != null,
    );

    _snapshot = _snapshot.copyWith(
      status: nextStatus,
      arSupported: arSupported,
      goal: matchedGoal,
      route: route,
      lookAheadTarget: lookAhead,
      remainingMeters: remaining,
      offRouteSeconds: 0.0,
      recalibrationDeltaMeters: 0.0,
      shouldSmoothRecalibration: false,
      relativeArrowAngleRad: relativeAngle,
      shortInstruction: instruction,
    );
    return _snapshot;
  }

  /// Monitora saida fisica da Loja em segundo plano (>100m por >30s) sem tocar na pose interna.
  NavigationSnapshot processBackgroundGps({
    required double distanceFromStoreMeters,
    required double dtSeconds,
  }) {
    if (!_snapshot.calibrated) return _snapshot;

    if (distanceFromStoreMeters <= storeExitDistanceThresholdMeters) {
      _snapshot = _snapshot.copyWith(
        arSupported: arSupported,
        preCalibratedGpsPoint: null,
        preCalibratedGpsRadiusMeters: null,
        shouldSmoothRecalibration: false,
        outsideStoreSeconds: 0.0,
        sessionEndedByStoreExit: false,
      );
      return _snapshot;
    }

    final nextOutside = _snapshot.outsideStoreSeconds + dtSeconds;
    if (nextOutside > storeExitDurationThresholdSeconds) {
      _snapshot = NavigationSnapshot(
        status: NavigationStatus.aguardandoAncora,
        confidence: TrackingConfidence.semCalibracao,
        calibrated: false,
        arSupported: arSupported,
        goal: _snapshot.goal,
        rejectedAnchorReads: _snapshot.rejectedAnchorReads,
        rerouteCount: _snapshot.rerouteCount,
        shortInstruction: 'Sessao encerrada ao sair da Loja',
        outsideStoreSeconds: nextOutside,
        sessionEndedByStoreExit: true,
      );
      return _snapshot;
    }

    _snapshot = _snapshot.copyWith(
      arSupported: arSupported,
      preCalibratedGpsPoint: null,
      preCalibratedGpsRadiusMeters: null,
      recalibrationDeltaMeters: 0.0,
      shouldSmoothRecalibration: false,
      outsideStoreSeconds: nextOutside,
      sessionEndedByStoreExit: false,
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
      _snapshot = _snapshot.copyWith(
        arSupported: arSupported,
        rejectedAnchorReads: _snapshot.rejectedAnchorReads + 1,
        recalibrationDeltaMeters: 0.0,
        shouldSmoothRecalibration: false,
      );
      return _snapshot;
    }

    final matched = graph.mapMatch(event.anchorPose).point;
    final previousPose = _snapshot.matchedPose;
    final delta = (_snapshot.calibrated && previousPose != null)
        ? previousPose.distanceTo(matched)
        : 0.0;
    final shouldSmooth = _snapshot.calibrated &&
        previousPose != null &&
        delta <= smoothRecalibrationMaxMeters;

    final route = graph.findRoute(start: matched, goal: _snapshot.goal);
    final remaining = route?.totalDistanceMeters ?? matched.distanceTo(_snapshot.goal);
    final lookAhead = route?.lookAheadTarget(matched) ?? _snapshot.goal;
    final relativeArrowAngle = _computeRelativeArrowAngle(
      origin: matched,
      target: lookAhead,
      headingRad: event.headingRad,
    );
    final status = remaining <= arrivalThresholdMeters
        ? NavigationStatus.chegada
        : (arSupported
            ? NavigationStatus.navegandoAr
            : NavigationStatus.navegando2d);

    _snapshot = _snapshot.copyWith(
      status: status,
      confidence: TrackingConfidence.alta,
      calibrated: true,
      arSupported: arSupported,
      rawPose: event.anchorPose,
      matchedPose: matched,
      headingRad: event.headingRad,
      route: route,
      lookAheadTarget: lookAhead,
      remainingMeters: remaining,
      distanceSinceAnchorMeters: 0.0,
      offRouteSeconds: 0.0,
      lastAnchorId: event.anchorId,
      preCalibratedGpsPoint: null,
      preCalibratedGpsRadiusMeters: null,
      recalibrationDeltaMeters: delta,
      shouldSmoothRecalibration: shouldSmooth,
      relativeArrowAngleRad: relativeArrowAngle,
      shortInstruction: route?.shortInstruction(matched) ?? 'Siga ate o destino',
      outsideStoreSeconds: 0.0,
      sessionEndedByStoreExit: false,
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
    final lookAhead = route?.lookAheadTarget(matched) ?? _snapshot.goal;
    final relativeArrowAngle = _computeRelativeArrowAngle(
      origin: matched,
      target: lookAhead,
      headingRad: event.headingRad,
    );
    final status = _deriveActiveStatus(
      calibrated: true,
      confidence: confidence,
      remainingMeters: remaining,
      hasPreCalibGps: false,
    );

    _snapshot = _snapshot.copyWith(
      status: status,
      confidence: confidence,
      calibrated: true,
      arSupported: arSupported,
      rawPose: event.pose,
      matchedPose: matched,
      headingRad: event.headingRad,
      route: route,
      lookAheadTarget: lookAhead,
      remainingMeters: remaining,
      distanceSinceAnchorMeters: nextDistanceSinceAnchor,
      offRouteSeconds: offRouteSeconds,
      rerouteCount: rerouteCount,
      preCalibratedGpsPoint: null,
      preCalibratedGpsRadiusMeters: null,
      recalibrationDeltaMeters: 0.0,
      shouldSmoothRecalibration: false,
      relativeArrowAngleRad: relativeArrowAngle,
      shortInstruction: route?.shortInstruction(matched) ?? 'Siga ate o destino',
      sessionEndedByStoreExit: false,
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

    _snapshot = _snapshot.copyWith(
      status: status,
      confidence: nextConf,
      calibrated: true,
      arSupported: arSupported,
      preCalibratedGpsPoint: null,
      preCalibratedGpsRadiusMeters: null,
      recalibrationDeltaMeters: 0.0,
      shouldSmoothRecalibration: false,
      sessionEndedByStoreExit: false,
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

  static double _computeRelativeArrowAngle({
    required MetricPoint origin,
    required MetricPoint target,
    required double headingRad,
  }) {
    final dx = target.x - origin.x;
    final dy = target.y - origin.y;
    final bearing = (dx * dx + dy * dy) <= 1e-12
        ? headingRad
        : math.atan2(dy, dx);
    double rel = bearing - headingRad;
    while (rel > math.pi) {
      rel -= 2 * math.pi;
    }
    while (rel <= -math.pi) {
      rel += 2 * math.pi;
    }
    return rel;
  }
}

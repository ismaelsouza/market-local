import 'dart:async';
import 'dart:math' as math;

import 'metric_point.dart';
import 'planta_routing.dart';

enum VioQuality {
  good,
  degraded,
  lost,
}

sealed class SpatialTrackingEvent {
  const SpatialTrackingEvent();
}

final class SpatialPoseEvent extends SpatialTrackingEvent {
  const SpatialPoseEvent({
    required this.pose,
    this.headingRad = 0.0,
    this.dtSeconds = 0.5,
  });

  final MetricPoint pose;
  final double headingRad;
  final double dtSeconds;
}

final class SpatialAnchorEvent extends SpatialTrackingEvent {
  const SpatialAnchorEvent({
    required this.anchorId,
    required this.anchorPose,
    this.headingRad = 0.0,
    required this.consistentFrames,
  });

  final String anchorId;
  final MetricPoint anchorPose;
  final double headingRad;
  final int consistentFrames;
}

final class SpatialVioQualityEvent extends SpatialTrackingEvent {
  const SpatialVioQualityEvent({
    required this.quality,
    this.degradedDurationSeconds = 0.0,
  });

  final VioQuality quality;
  final double degradedDurationSeconds;
}

/// Contrato unico de rastreamento espacial (ARKit, ARCore ou simulado).
abstract interface class SpatialTracker {
  bool get isArSupported;
  Stream<SpatialTrackingEvent> get events;

  Future<void> start();
  Future<void> stop();
  Future<void> dispose();
}

/// Implementacao deterministica de `SpatialTracker` para testes, Web e emulador.
class SimulatedSpatialTracker implements SpatialTracker {
  SimulatedSpatialTracker({this.isArSupported = false});

  @override
  final bool isArSupported;

  final StreamController<SpatialTrackingEvent> _controller =
      StreamController<SpatialTrackingEvent>.broadcast();

  bool _running = false;
  bool _disposed = false;

  bool get isRunning => _running;

  @override
  Stream<SpatialTrackingEvent> get events => _controller.stream;

  @override
  Future<void> start() async {
    _running = true;
  }

  @override
  Future<void> stop() async {
    _running = false;
  }

  @override
  Future<void> dispose() async {
    _running = false;
    if (!_disposed) {
      _disposed = true;
      await _controller.close();
    }
  }

  void emitAnchorRead({
    required String anchorId,
    required MetricPoint anchorPose,
    double headingRad = 0.0,
    required int consistentFrames,
  }) {
    if (_disposed) return;
    _controller.add(
      SpatialAnchorEvent(
        anchorId: anchorId,
        anchorPose: anchorPose,
        headingRad: headingRad,
        consistentFrames: consistentFrames,
      ),
    );
  }

  void emitPose({
    required MetricPoint pose,
    double headingRad = 0.0,
    double dtSeconds = 0.5,
  }) {
    if (_disposed) return;
    _controller.add(
      SpatialPoseEvent(
        pose: pose,
        headingRad: headingRad,
        dtSeconds: dtSeconds,
      ),
    );
  }

  /// Emite passos deterministicos ao longo de uma `NavigationRoute`.
  void walkAlongRoute(
    NavigationRoute route, {
    double stepMeters = 2.0,
    double dtSeconds = 0.5,
    int? maxSteps,
  }) {
    if (_disposed || route.waypoints.length < 2 || stepMeters <= 0) return;

    int emitted = 0;
    for (int i = 0; i < route.waypoints.length - 1; i++) {
      final a = route.waypoints[i];
      final b = route.waypoints[i + 1];
      final segLen = a.distanceTo(b);
      if (segLen <= 1e-9) continue;
      final heading = math.atan2(b.y - a.y, b.x - a.x);
      final steps = (segLen / stepMeters).ceil();
      for (int s = 1; s <= steps; s++) {
        if (maxSteps != null && emitted >= maxSteps) return;
        final t = math.min(1.0, (s * stepMeters) / segLen);
        final pt = MetricPoint(
          a.x + (b.x - a.x) * t,
          a.y + (b.y - a.y) * t,
        );
        emitPose(pose: pt, headingRad: heading, dtSeconds: dtSeconds);
        emitted++;
      }
    }
  }

  void simulateVioLoss({required double seconds}) {
    if (_disposed) return;
    _controller.add(
      SpatialVioQualityEvent(
        quality: seconds > 0 ? VioQuality.lost : VioQuality.good,
        degradedDurationSeconds: seconds,
      ),
    );
  }
}

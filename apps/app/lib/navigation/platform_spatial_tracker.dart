import 'dart:async';

import 'package:flutter/services.dart';
import 'package:planta_core/planta_core.dart';

/// Ponte Flutter <-> AR nativo (ARKit/RealityKit no iOS e ARCore/SceneView no Android) por Platform Channels sem trafegar pixels.
class PlatformSpatialTracker implements SpatialTracker {
  PlatformSpatialTracker._(
    this.isArSupported,
    this._methodChannel,
    this._eventChannel,
  );

  static const String methodChannelName = 'wayfinder/spatial_tracker/methods';
  static const String eventChannelName = 'wayfinder/spatial_tracker/events';
  static const String arViewType = 'wayfinder/ar_camera_view';

  final MethodChannel _methodChannel;
  final EventChannel _eventChannel;
  final StreamController<SpatialTrackingEvent> _controller =
      StreamController<SpatialTrackingEvent>.broadcast();

  StreamSubscription<dynamic>? _nativeSub;
  bool _disposed = false;

  @override
  final bool isArSupported;

  @override
  Stream<SpatialTrackingEvent> get events => _controller.stream;

  /// Consulta suporte nativo ao AR (ARKit/ARCore) e degrada sem erros quando indisponivel.
  static Future<PlatformSpatialTracker> create({
    MethodChannel methodChannel = const MethodChannel(methodChannelName),
    EventChannel eventChannel = const EventChannel(eventChannelName),
  }) async {
    bool supported = false;
    try {
      final res = await methodChannel.invokeMapMethod<String, dynamic>(
        'checkAvailability',
      );
      supported = res?['supported'] == true;
    } on PlatformException {
      supported = false;
    } on MissingPluginException {
      supported = false;
    }
    return PlatformSpatialTracker._(
      supported,
      methodChannel,
      eventChannel,
    );
  }

  Future<void> configureAnchors(List<AnchorBlock> anchors) async {
    if (!isArSupported || _disposed) return;
    final serialized = [
      for (final a in anchors)
        if (a.ativa && a.tagId != null)
          {
            'id': a.id,
            'codigo': a.codigo,
            'tag_id': a.tagId,
            'family': a.familia == AnchorFamily.tag36h11
                ? 'tag36h11'
                : 'tagStandard41h12',
            'size_meters': a.tamanhoCm / 100.0,
            'x': a.x,
            'y': a.y,
            'rotation_deg': a.rotation,
          },
    ];
    try {
      await _methodChannel.invokeMethod<void>(
        'configureAnchors',
        {'anchors': serialized},
      );
    } on PlatformException {
      // Ignora erro caso sessao ainda nao esteja ativa.
    } on MissingPluginException {
      // Ignora fora do host nativo AR.
    }
  }

  Future<void> setLookAheadTarget(MetricPoint target) async {
    if (!isArSupported || _disposed) return;
    try {
      await _methodChannel.invokeMethod<void>(
        'setLookAheadTarget',
        {'x': target.x, 'y': target.y},
      );
    } on PlatformException {
      // Sem impacto na navegacao 2D.
    } on MissingPluginException {
      // Ignora fora do host nativo AR.
    }
  }

  @override
  Future<void> start() async {
    if (!isArSupported || _disposed) return;
    _nativeSub ??= _eventChannel.receiveBroadcastStream().listen(
      _onNativeEvent,
      onError: (_) {},
    );
    try {
      await _methodChannel.invokeMethod<void>('start');
    } on PlatformException {
      // Degradado limpo.
    } on MissingPluginException {
      // Ignora fora do host nativo AR.
    }
  }

  @override
  Future<void> stop() async {
    if (_disposed) return;
    await _nativeSub?.cancel();
    _nativeSub = null;
    if (!isArSupported) return;
    try {
      await _methodChannel.invokeMethod<void>('stop');
    } on PlatformException {
      // Ignora em teardown.
    } on MissingPluginException {
      // Ignora fora do host nativo AR.
    }
  }

  @override
  Future<void> dispose() async {
    await stop();
    if (!_disposed) {
      _disposed = true;
      await _controller.close();
    }
  }

  void _onNativeEvent(dynamic raw) {
    if (_disposed || raw is! Map) return;
    final type = raw['type'] as String?;
    switch (type) {
      case 'anchor':
        final anchorId = raw['anchor_id'] as String?;
        final x = (raw['x'] as num?)?.toDouble();
        final y = (raw['y'] as num?)?.toDouble();
        final heading = (raw['heading_rad'] as num?)?.toDouble() ?? 0.0;
        final frames = (raw['consistent_frames'] as num?)?.toInt() ?? 0;
        if (anchorId != null && x != null && y != null) {
          _controller.add(
            SpatialAnchorEvent(
              anchorId: anchorId,
              anchorPose: MetricPoint(x, y),
              headingRad: heading,
              consistentFrames: frames,
            ),
          );
        }
      case 'pose':
        final x = (raw['x'] as num?)?.toDouble();
        final y = (raw['y'] as num?)?.toDouble();
        final heading = (raw['heading_rad'] as num?)?.toDouble() ?? 0.0;
        final dt = (raw['dt_seconds'] as num?)?.toDouble() ?? 0.125;
        if (x != null && y != null) {
          _controller.add(
            SpatialPoseEvent(
              pose: MetricPoint(x, y),
              headingRad: heading,
              dtSeconds: dt,
            ),
          );
        }
      case 'vio':
        final rawQ = raw['quality'] as String? ?? 'good';
        final quality = switch (rawQ) {
          'lost' => VioQuality.lost,
          'degraded' => VioQuality.degraded,
          _ => VioQuality.good,
        };
        final seconds = (raw['degraded_seconds'] as num?)?.toDouble() ?? 0.0;
        _controller.add(
          SpatialVioQualityEvent(
            quality: quality,
            degradedDurationSeconds: seconds,
          ),
        );
    }
  }
}

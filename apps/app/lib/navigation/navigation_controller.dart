import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:planta_core/planta_core.dart';

import '../buyer/location_provider.dart';
import '../offline/buyer_models.dart';
import '../offline/buyer_sync_api_client.dart';
import '../offline/store_local_repository.dart';
import 'platform_spatial_tracker.dart';

class NavigationController extends ChangeNotifier {
  NavigationController({
    required this.storeData,
    required this.produto,
    required this.repository,
    required this.apiClient,
    SpatialTracker? spatialTracker,
    this.locationProvider,
    this.initialCalibration,
  })  : _injectedTracker = spatialTracker,
        _ownsTracker = spatialTracker == null;

  final CachedStoreData storeData;
  final BuyerProduto produto;
  final StoreLocalRepository repository;
  final BuyerSyncApiClient apiClient;
  final SpatialTracker? _injectedTracker;
  final LocationProvider? locationProvider;
  final CalibrationCarryover? initialCalibration;
  final bool _ownsTracker;

  late final SpatialTracker tracker;

  late final WalkableGraph graph;
  late final NavigationSessionEngine _engine;
  Map<String, PublicPosicao> _posicoesById = const {};
  List<BuyerAlocacao> _navigableAlocacoes = const [];

  BuyerAlocacao? _activeAlocacao;
  bool _manualAlocacaoOverride = false;
  bool _manual2dMode = false;
  bool _arrivalConfirmed = false;
  bool _initialized = false;
  bool _disposed = false;
  int _outboxSeq = 0;
  StreamSubscription<SpatialTrackingEvent>? _sub;

  bool get isInitialized => _initialized;
  BuyerAlocacao? get activeAlocacao => _activeAlocacao;
  List<BuyerAlocacao> get navigableAlocacoes => _navigableAlocacoes;
  NavigationSnapshot get snapshot => _engine.snapshot;
  bool get hasGeoref => storeData.planta.georreferenciamento != null;
  bool get manual2dMode => _manual2dMode;
  bool get arrivalConfirmed => _arrivalConfirmed;

  bool get isArViewActive =>
      _initialized &&
      tracker.isArSupported &&
      !_manual2dMode &&
      snapshot.calibrated &&
      snapshot.confidence != TrackingConfidence.perdida &&
      snapshot.status != NavigationStatus.navegando2d;

  NearestAnchorInfo? get nearestActiveAnchor {
    if (!_initialized) return null;
    final ref = snapshot.matchedPose ?? snapshot.goal;
    return PlantaEngine.findNearestActiveAnchor(storeData.planta.documento, ref);
  }

  CalibrationCarryover? get calibrationCarryover =>
      _initialized ? _engine.snapshot.toCarryover() : null;

  Future<void> initialize() async {
    if (_injectedTracker != null) {
      tracker = _injectedTracker;
    } else if (!kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.iOS ||
            defaultTargetPlatform == TargetPlatform.android)) {
      tracker = await PlatformSpatialTracker.create();
    } else {
      tracker = SimulatedSpatialTracker(isArSupported: true);
    }

    graph = PlantaEngine.buildWalkableGraph(storeData.planta.documento);
    _engine = NavigationSessionEngine(
      graph: graph,
      hasGeoref: hasGeoref,
      arSupported: tracker.isArSupported,
    );
    _posicoesById = {
      for (final p in storeData.planta.posicoes) p.id: p,
    };
    _navigableAlocacoes = [
      for (final a in produto.alocacoes)
        if (_posicoesById.containsKey(a.posicaoId)) a,
    ];
    _activeAlocacao = _defaultAlocacao(_navigableAlocacoes);

    final initialGoal = _resolveInitialGoal();
    _engine.startNavigation(
      goal: initialGoal,
      initialCalibration: initialCalibration,
    );

    if (initialCalibration != null &&
        _navigableAlocacoes.length > 1 &&
        _engine.snapshot.calibrated) {
      final best = _engine.selectBestTarget<BuyerAlocacao>(
        _navigableAlocacoes,
        _goalPointOf,
        fallbackBeforeCalibration: (list) =>
            _defaultAlocacao(list) ?? list.first,
      );
      if (best.id != _activeAlocacao?.id) {
        _activeAlocacao = best;
        _engine.updateGoal(_goalPointOf(best));
      }
    }

    final activeTracker = tracker;
    if (activeTracker is PlatformSpatialTracker) {
      await activeTracker.configureAnchors(
        storeData.planta.documento.blocks.whereType<AnchorBlock>().toList(),
      );
      await _syncNativeLookAhead(_engine.snapshot.lookAheadTarget);
    }

    _sub = tracker.events.listen(_handleEvent);
    await tracker.start();
    _initialized = true;
    _safeNotify();

    if (!_engine.snapshot.calibrated && hasGeoref && locationProvider != null) {
      try {
        final coords = await locationProvider!();
        if (!_disposed && coords != null && !_engine.snapshot.calibrated) {
          final gpsLocal = PlantaEngine.georefToLocalMetric(
            georef: storeData.planta.georreferenciamento!,
            latitude: coords.latitude,
            longitude: coords.longitude,
          );
          _engine.startNavigation(
            goal: initialGoal,
            initialGpsPoint: gpsLocal,
          );
          _safeNotify();
        }
      } catch (_) {
        // Sem GPS disponivel segue em aguardandoAncora.
      }
    }

    await _recordOutbox(
      OutboxEventType.navegacaoIniciada,
      payload: {
        if (_activeAlocacao != null) 'alocacao_id': _activeAlocacao!.id,
      },
    );
  }

  void toggleAr2dMode() {
    if (!_initialized || _disposed || !tracker.isArSupported) return;
    if (snapshot.confidence == TrackingConfidence.perdida) {
      _manual2dMode = true;
      _safeNotify();
      return;
    }
    _manual2dMode = !_manual2dMode;
    _safeNotify();
  }

  void switchToAlocacao(BuyerAlocacao alocacao) {
    if (!_initialized || _disposed) return;
    _manualAlocacaoOverride = true;
    _activeAlocacao = alocacao;
    final next = _engine.updateGoal(_goalPointOf(alocacao));
    unawaited(_syncNativeLookAhead(next.lookAheadTarget));
    _safeNotify();
  }

  void switchToNextAlocacao() {
    if (_navigableAlocacoes.length <= 1 || _activeAlocacao == null) return;
    final idx =
        _navigableAlocacoes.indexWhere((a) => a.id == _activeAlocacao!.id);
    final nextIdx = idx < 0 ? 0 : (idx + 1) % _navigableAlocacoes.length;
    switchToAlocacao(_navigableAlocacoes[nextIdx]);
  }

  void reportBackgroundGps({
    required GeoCoordinates coords,
    required double dtSeconds,
  }) {
    final georef = storeData.planta.georreferenciamento;
    if (!_initialized || _disposed || georef == null) return;
    final distanceMeters = haversineMeters(
      coords,
      GeoCoordinates(latitude: georef.latitude, longitude: georef.longitude),
    );
    _engine.processBackgroundGps(
      distanceFromStoreMeters: distanceMeters,
      dtSeconds: dtSeconds,
    );
    _safeNotify();
  }

  Future<void> confirmArrivalFound() async {
    if (_disposed) return;
    _arrivalConfirmed = true;
    _safeNotify();
    final key =
        'chegada:${storeData.manifest.lojaId}:${produto.id}:${_activeAlocacao?.id ?? 'none'}';
    await _recordOutbox(
      OutboxEventType.chegadaConfirmada,
      explicitKey: key,
      payload: {
        if (_activeAlocacao != null) 'alocacao_id': _activeAlocacao!.id,
      },
    );
  }

  Future<CachedMediaPayload?> loadProductPhoto() {
    final url = produto.fotoUrl ?? produto.miniaturaUrl;
    if (url == null || url.isEmpty) {
      return Future<CachedMediaPayload?>.value(null);
    }
    return repository.loadMediaOnDemand(
      lojaId: storeData.manifest.lojaId,
      produtoId: produto.id,
      variant: produto.fotoUrl != null ? 'original' : 'miniatura',
      mediaUrl: url,
      apiClient: apiClient,
    );
  }

  Future<void> triggerSimulatedAnchorRead() async {
    final t = tracker;
    if (t is! SimulatedSpatialTracker) return;
    final nearest = nearestActiveAnchor;
    final fallbackPose =
        graph.nodes.isNotEmpty ? graph.nodes.first.point : const MetricPoint(1, 1);
    final pose = nearest != null
        ? MetricPoint(nearest.anchor.x, nearest.anchor.y)
        : fallbackPose;
    t.emitAnchorRead(
      anchorId: nearest?.anchor.id ?? 'sim-anc-1',
      anchorPose: pose,
      consistentFrames: 3,
    );
  }

  Future<void> triggerSimulatedWalkStep() async {
    final t = tracker;
    if (t is! SimulatedSpatialTracker) return;
    final route = _engine.snapshot.route;
    if (route != null) {
      t.walkAlongRoute(route, stepMeters: 2.0, maxSteps: 1);
    } else {
      final curr = _engine.snapshot.matchedPose ?? const MetricPoint(1, 1);
      t.emitPose(pose: MetricPoint(curr.x + 2.0, curr.y));
    }
  }

  Future<void> triggerSimulatedDeviation() async {
    final t = tracker;
    if (t is! SimulatedSpatialTracker) return;
    final curr = _engine.snapshot.matchedPose ?? const MetricPoint(2, 2);
    final deviated = MetricPoint(curr.x, curr.y + 3.0);
    t.emitPose(pose: deviated, dtSeconds: 1.0);
    t.emitPose(pose: deviated, dtSeconds: 0.8);
  }

  Future<void> triggerSimulatedVioLoss() async {
    final t = tracker;
    if (t is! SimulatedSpatialTracker) return;
    t.simulateVioLoss(seconds: 3.5);
  }

  void _handleEvent(SpatialTrackingEvent event) {
    if (_disposed) return;
    final prevCalibrated = _engine.snapshot.calibrated;
    final prevConf = _engine.snapshot.confidence;

    var next = _engine.processEvent(event);

    if (event is SpatialAnchorEvent &&
        next.calibrated &&
        next.confidence == TrackingConfidence.alta) {
      _manual2dMode = false;
    }

    if (!prevCalibrated &&
        next.calibrated &&
        !_manualAlocacaoOverride &&
        _navigableAlocacoes.length > 1) {
      final best = _engine.selectBestTarget<BuyerAlocacao>(
        _navigableAlocacoes,
        _goalPointOf,
        fallbackBeforeCalibration: (list) =>
            _defaultAlocacao(list) ?? list.first,
      );
      if (best.id != _activeAlocacao?.id) {
        _activeAlocacao = best;
        next = _engine.updateGoal(_goalPointOf(best));
      }
    }

    if (prevConf != TrackingConfidence.perdida &&
        next.confidence == TrackingConfidence.perdida) {
      unawaited(
        _recordOutbox(
          OutboxEventType.recalibracaoOuPerdaTracking,
          payload: {'reroute_count': next.rerouteCount},
        ),
      );
    }

    unawaited(_syncNativeLookAhead(next.lookAheadTarget));
    _safeNotify();
  }

  Future<void> _syncNativeLookAhead(MetricPoint? target) async {
    final activeTracker = tracker;
    if (activeTracker is PlatformSpatialTracker && target != null) {
      await activeTracker.setLookAheadTarget(target);
    }
  }

  Future<void> _recordOutbox(
    OutboxEventType tipo, {
    String? explicitKey,
    Map<String, dynamic> payload = const {},
  }) async {
    _outboxSeq++;
    final now = DateTime.now().toUtc();
    final key = explicitKey ??
        '${tipo.wireName}:${storeData.manifest.lojaId}:${produto.id}:${now.microsecondsSinceEpoch}:$_outboxSeq';
    try {
      await repository.enqueueOutboxEvent(
        OutboxEventRecord(
          idempotencyKey: key,
          lojaId: storeData.manifest.lojaId,
          tipo: tipo,
          produtoId: produto.id,
          payload: payload,
          occurredAt: now,
        ),
      );
      await repository.flushOutbox(
        apiClient: apiClient,
        lojaId: storeData.manifest.lojaId,
      );
    } catch (_) {
      // Offline permanece na fila outbox local.
    }
  }

  BuyerAlocacao? _defaultAlocacao(List<BuyerAlocacao> list) {
    if (list.isEmpty) return null;
    for (final a in list) {
      if (a.tipo == AlocacaoTipo.principal) return a;
    }
    return list.first;
  }

  MetricPoint _resolveInitialGoal() {
    if (_activeAlocacao != null) return _goalPointOf(_activeAlocacao!);
    final opening = storeData.planta.documento.blocks
        .whereType<OpeningBlock>()
        .cast<OpeningBlock?>()
        .firstWhere((_) => true, orElse: () => null);
    if (opening != null) return MetricPoint(opening.x, opening.y);
    return graph.nodes.isNotEmpty
        ? graph.nodes.first.point
        : const MetricPoint(1, 1);
  }

  MetricPoint _goalPointOf(BuyerAlocacao aloc) {
    final pos = _posicoesById[aloc.posicaoId];
    if (pos == null) return const MetricPoint(1, 1);
    return MetricPoint(pos.paradaX, pos.paradaY);
  }

  void _safeNotify() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _sub?.cancel();
    if (_ownsTracker) {
      tracker.dispose();
    }
    super.dispose();
  }
}

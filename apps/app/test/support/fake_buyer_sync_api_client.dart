import 'dart:async';
import 'dart:typed_data';

import 'package:wayfinder_app/offline/buyer_models.dart';
import 'package:wayfinder_app/offline/buyer_sync_api_client.dart';
import 'package:wayfinder_app/shared/api_http_client.dart';

class FakeBuyerSyncApiClient implements BuyerSyncApiClient {
  FakeBuyerSyncApiClient({
    this.stores = const [],
    this.onListStores,
    this.onManifest,
    this.onPlanta,
    this.onCatalogo,
    this.onMedia,
    this.throwOnMissingStore = false,
  });

  List<PublicStoreSummary> stores;
  final Map<String, StoreManifest> manifests = {};
  final Map<String, PlantaSnapshotPayload> plantas = {};
  final Map<String, CatalogoSnapshotPayload> catalogos = {};
  final Map<String, ({Uint8List bytes, String contentType})> media = {};

  Future<List<PublicStoreSummary>> Function({
    double? lat,
    double? lon,
    String? query,
  })? onListStores;
  Future<StoreManifest> Function(String lojaId)? onManifest;
  Future<PlantaSnapshotPayload> Function(String lojaId)? onPlanta;
  Future<CatalogoSnapshotPayload> Function(String lojaId)? onCatalogo;
  Future<({Uint8List bytes, String contentType})> Function(String url)? onMedia;

  final bool throwOnMissingStore;
  bool offline = false;
  bool failMedia = false;
  Duration manifestDelay = Duration.zero;
  Object? manifestError;
  Object? mediaError;
  Object? outboxError;

  int plantaDownloads = 0;
  int catalogoDownloads = 0;
  int mediaDownloads = 0;
  final List<List<OutboxEventRecord>> sentBatches = [];
  final Set<String> ingestedKeys = {};

  List<OutboxEventRecord> get sentEvents =>
      [for (final batch in sentBatches) ...batch];

  @override
  Future<List<PublicStoreSummary>> listStores({
    double? lat,
    double? lon,
    String? query,
  }) async {
    if (offline) throw Exception('Sem conexao');
    if (onListStores != null) {
      return onListStores!(lat: lat, lon: lon, query: query);
    }
    if (query == null || query.trim().isEmpty) return stores;
    final lower = query.toLowerCase();
    return stores
        .where(
          (s) =>
              s.lojaNome.toLowerCase().contains(lower) ||
              s.lojaCodigo.toLowerCase().contains(lower),
        )
        .toList();
  }

  @override
  Future<StoreManifest> getManifest({required String lojaId}) async {
    if (manifestDelay > Duration.zero) {
      await Future<void>.delayed(manifestDelay);
    }
    if (manifestError != null) {
      throw manifestError!;
    }
    if (offline) {
      throw TimeoutException('Manifesto expirou');
    }
    if (onManifest != null) {
      return onManifest!(lojaId);
    }
    final m = manifests[lojaId];
    if (m != null) return m;
    if (throwOnMissingStore) {
      throw const ApiException(404, 'Loja nao encontrada');
    }
    return StoreManifest(
      lojaId: lojaId,
      redeId: 'rede-1',
      redeNome: 'Rede Horizonte',
      redeSlug: 'rede-horizonte',
      lojaCodigo: 'LJ-01',
      lojaNome: 'Centro',
      versaoPlanta: 1,
      versaoCatalogo: 1,
      hashPlanta: 'h_$lojaId'.padRight(64, '0'),
      updatedAt: '2026-11-30T10:00:00.000Z',
    );
  }

  @override
  Future<PlantaSnapshotPayload> getPlantaSnapshot({
    required String lojaId,
  }) async {
    if (offline) throw Exception('Sem conexao');
    plantaDownloads++;
    if (onPlanta != null) {
      return onPlanta!(lojaId);
    }
    return plantas[lojaId]!;
  }

  @override
  Future<CatalogoSnapshotPayload> getCatalogoSnapshot({
    required String lojaId,
  }) async {
    if (offline) throw Exception('Sem conexao');
    catalogoDownloads++;
    if (onCatalogo != null) {
      return onCatalogo!(lojaId);
    }
    return catalogos[lojaId]!;
  }

  @override
  Future<({Uint8List bytes, String contentType})> downloadMedia({
    required String relativeOrAbsoluteUrl,
  }) async {
    mediaDownloads++;
    if (mediaError != null) {
      throw mediaError!;
    }
    if (failMedia || offline) {
      throw Exception('Midia indisponivel offline');
    }
    if (onMedia != null) {
      return onMedia!(relativeOrAbsoluteUrl);
    }
    final item = media[relativeOrAbsoluteUrl];
    if (item != null) return item;
    throw Exception('sem midia');
  }

  @override
  Future<OutboxFlushOutcome> sendOutboxEvents({
    required String lojaId,
    required List<OutboxEventRecord> events,
  }) async {
    if (outboxError != null) {
      throw outboxError!;
    }
    if (offline) {
      throw Exception('Sem conexao');
    }
    sentBatches.add(List.of(events));
    var accepted = 0;
    var duplicates = 0;
    final processed = <String>[];
    for (final e in events) {
      if (ingestedKeys.add(e.idempotencyKey)) {
        accepted++;
      } else {
        duplicates++;
      }
      processed.add(e.idempotencyKey);
    }
    return OutboxFlushOutcome(
      accepted: accepted,
      duplicates: duplicates,
      rejected: 0,
      processedKeys: processed,
    );
  }
}

import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../shared/api_http_client.dart';
import 'buyer_models.dart';
import 'gzip_decoder.dart';

abstract interface class BuyerSyncApiClient {
  Future<List<PublicStoreSummary>> listStores({
    double? lat,
    double? lon,
    String? query,
  });

  Future<StoreManifest> getManifest({required String lojaId});

  Future<PlantaSnapshotPayload> getPlantaSnapshot({required String lojaId});

  Future<CatalogoSnapshotPayload> getCatalogoSnapshot({required String lojaId});

  Future<({Uint8List bytes, String contentType})> downloadMedia({
    required String relativeOrAbsoluteUrl,
  });

  Future<OutboxFlushOutcome> sendOutboxEvents({
    required String lojaId,
    required List<OutboxEventRecord> events,
  });
}

class HttpBuyerSyncApiClient implements BuyerSyncApiClient {
  HttpBuyerSyncApiClient({
    required String baseUrl,
    http.Client? httpClient,
  }) : _http = ApiHttpClient(baseUrl: baseUrl, httpClient: httpClient);

  final ApiHttpClient _http;

  @override
  Future<List<PublicStoreSummary>> listStores({
    double? lat,
    double? lon,
    String? query,
  }) async {
    final params = <String, String>{};
    if (lat != null && lon != null) {
      params['lat'] = lat.toString();
      params['lon'] = lon.toString();
    }
    if (query != null && query.trim().isNotEmpty) {
      params['q'] = query.trim();
    }
    final body = await _http.sendJsonMap(
      'GET',
      '/stores',
      query: params,
      fallbackErrorMessage: 'Falha ao carregar lista de Lojas.',
    );
    final list = body['stores'] as List<dynamic>? ?? const [];
    return [
      for (final item in list)
        PublicStoreSummary.fromJson(item as Map<String, dynamic>),
    ];
  }

  @override
  Future<StoreManifest> getManifest({required String lojaId}) async {
    final body = await _http.sendJsonMap(
      'GET',
      '/stores/$lojaId/manifest',
      fallbackErrorMessage: 'Falha ao verificar manifesto da Loja.',
    );
    return StoreManifest.fromJson(body);
  }

  @override
  Future<PlantaSnapshotPayload> getPlantaSnapshot({
    required String lojaId,
  }) async {
    final response = await _http.sendRaw(
      'GET',
      '/stores/$lojaId/planta',
      headers: const {'Accept-Encoding': 'gzip'},
      fallbackErrorMessage: 'Falha ao baixar Planta da Loja.',
    );
    final jsonStr = decodePossiblyGzippedUtf8(response.bodyBytes);
    return PlantaSnapshotPayload.fromJson(
      jsonDecode(jsonStr) as Map<String, dynamic>,
    );
  }

  @override
  Future<CatalogoSnapshotPayload> getCatalogoSnapshot({
    required String lojaId,
  }) async {
    final response = await _http.sendRaw(
      'GET',
      '/stores/$lojaId/catalogo',
      headers: const {'Accept-Encoding': 'gzip'},
      fallbackErrorMessage: 'Falha ao baixar catalogo da Loja.',
    );
    final jsonStr = decodePossiblyGzippedUtf8(response.bodyBytes);
    return CatalogoSnapshotPayload.fromJson(
      jsonDecode(jsonStr) as Map<String, dynamic>,
    );
  }

  @override
  Future<({Uint8List bytes, String contentType})> downloadMedia({
    required String relativeOrAbsoluteUrl,
  }) async {
    final response = await _http.sendRaw(
      'GET',
      relativeOrAbsoluteUrl,
      fallbackErrorMessage: 'Falha ao baixar imagem do Produto.',
    );
    final contentType =
        response.headers['content-type'] ?? 'application/octet-stream';
    return (bytes: response.bodyBytes, contentType: contentType);
  }

  @override
  Future<OutboxFlushOutcome> sendOutboxEvents({
    required String lojaId,
    required List<OutboxEventRecord> events,
  }) async {
    final body = await _http.sendJsonMap(
      'POST',
      '/stores/$lojaId/events',
      body: {
        'events': [for (final e in events) e.toApiJson()],
      },
      fallbackErrorMessage: 'Falha ao enviar fila offline de eventos.',
    );
    return OutboxFlushOutcome.fromJson(body);
  }
}

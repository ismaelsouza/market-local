import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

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
    required this.baseUrl,
    http.Client? httpClient,
  }) : _http = httpClient ?? http.Client();

  final String baseUrl;
  final http.Client _http;

  Uri _buildUri(String pathOrUrl, [Map<String, String>? query]) {
    if (pathOrUrl.startsWith('http://') || pathOrUrl.startsWith('https://')) {
      return Uri.parse(pathOrUrl);
    }
    final cleanBase = baseUrl.endsWith('/')
        ? baseUrl.substring(0, baseUrl.length - 1)
        : baseUrl;
    final normalizedPath = pathOrUrl.startsWith('/') ? pathOrUrl : '/$pathOrUrl';
    final uri = Uri.parse('$cleanBase$normalizedPath');
    if (query == null || query.isEmpty) return uri;
    return uri.replace(queryParameters: query);
  }

  void _ensureSuccess(http.Response response, String fallbackMessage) {
    if (response.statusCode >= 200 && response.statusCode < 300) {
      return;
    }
    var message = fallbackMessage;
    try {
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is Map<String, dynamic> && decoded['error'] is String) {
        message = decoded['error'] as String;
      }
    } on Object catch (_) {}
    throw StoreSyncException(statusCode: response.statusCode, message: message);
  }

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
    final response = await _http.get(_buildUri('/stores', params));
    _ensureSuccess(response, 'Falha ao carregar lista de Lojas.');
    final body =
        jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
    final list = body['stores'] as List<dynamic>? ?? const [];
    return [
      for (final item in list)
        PublicStoreSummary.fromJson(item as Map<String, dynamic>),
    ];
  }

  @override
  Future<StoreManifest> getManifest({required String lojaId}) async {
    final response = await _http.get(_buildUri('/stores/$lojaId/manifest'));
    _ensureSuccess(response, 'Falha ao verificar manifesto da Loja.');
    final body =
        jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
    return StoreManifest.fromJson(body);
  }

  @override
  Future<PlantaSnapshotPayload> getPlantaSnapshot({
    required String lojaId,
  }) async {
    final response = await _http.get(
      _buildUri('/stores/$lojaId/planta'),
      headers: const {'Accept-Encoding': 'gzip'},
    );
    _ensureSuccess(response, 'Falha ao baixar Planta da Loja.');
    final jsonStr = decodePossiblyGzippedUtf8(response.bodyBytes);
    return PlantaSnapshotPayload.fromJson(
      jsonDecode(jsonStr) as Map<String, dynamic>,
    );
  }

  @override
  Future<CatalogoSnapshotPayload> getCatalogoSnapshot({
    required String lojaId,
  }) async {
    final response = await _http.get(
      _buildUri('/stores/$lojaId/catalogo'),
      headers: const {'Accept-Encoding': 'gzip'},
    );
    _ensureSuccess(response, 'Falha ao baixar catalogo da Loja.');
    final jsonStr = decodePossiblyGzippedUtf8(response.bodyBytes);
    return CatalogoSnapshotPayload.fromJson(
      jsonDecode(jsonStr) as Map<String, dynamic>,
    );
  }

  @override
  Future<({Uint8List bytes, String contentType})> downloadMedia({
    required String relativeOrAbsoluteUrl,
  }) async {
    final response = await _http.get(_buildUri(relativeOrAbsoluteUrl));
    _ensureSuccess(response, 'Falha ao baixar imagem do Produto.');
    final contentType =
        response.headers['content-type'] ?? 'application/octet-stream';
    return (bytes: response.bodyBytes, contentType: contentType);
  }

  @override
  Future<OutboxFlushOutcome> sendOutboxEvents({
    required String lojaId,
    required List<OutboxEventRecord> events,
  }) async {
    final response = await _http.post(
      _buildUri('/stores/$lojaId/events'),
      headers: const {'Content-Type': 'application/json'},
      body: jsonEncode({
        'events': [for (final e in events) e.toApiJson()],
      }),
    );
    _ensureSuccess(response, 'Falha ao enviar fila offline de eventos.');
    final body =
        jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
    return OutboxFlushOutcome.fromJson(body);
  }
}

import 'dart:convert';

import 'package:http/http.dart' as http;

import 'demandas_models.dart';

class DemandasApiException implements Exception {
  const DemandasApiException({required this.statusCode, required this.message});

  final int statusCode;
  final String message;

  @override
  String toString() => 'DemandasApiException($statusCode): $message';
}

abstract interface class DemandasApiClient {
  Future<List<DemandaSemLocalizacaoItem>> listMaisProcuradosSemLocalizacao({
    required String accessToken,
    required String lojaId,
  });
}

class HttpDemandasApiClient implements DemandasApiClient {
  HttpDemandasApiClient({
    required this.baseUrl,
    http.Client? httpClient,
  }) : _http = httpClient ?? http.Client();

  final String baseUrl;
  final http.Client _http;

  Uri _buildUri(String path) {
    final cleanBase = baseUrl.endsWith('/')
        ? baseUrl.substring(0, baseUrl.length - 1)
        : baseUrl;
    return Uri.parse('$cleanBase$path');
  }

  @override
  Future<List<DemandaSemLocalizacaoItem>> listMaisProcuradosSemLocalizacao({
    required String accessToken,
    required String lojaId,
  }) async {
    final response = await _http.get(
      _buildUri('/lojas/$lojaId/demandas/sem-localizacao'),
      headers: {'Authorization': 'Bearer $accessToken'},
    );

    if (response.statusCode < 200 || response.statusCode >= 300) {
      var message = 'Falha ao carregar demandas sem localizacao.';
      try {
        final decoded = jsonDecode(utf8.decode(response.bodyBytes));
        if (decoded is Map<String, dynamic> && decoded['error'] is String) {
          message = decoded['error'] as String;
        }
      } on Object catch (_) {}
      throw DemandasApiException(
        statusCode: response.statusCode,
        message: message,
      );
    }

    final body =
        jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
    final list = body['demandas'] as List<dynamic>? ?? const [];
    return [
      for (final item in list)
        DemandaSemLocalizacaoItem.fromJson(item as Map<String, dynamic>),
    ];
  }
}

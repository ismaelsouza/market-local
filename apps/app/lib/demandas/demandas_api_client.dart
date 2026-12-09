import 'package:http/http.dart' as http;

import '../shared/api_http_client.dart';
import 'demandas_models.dart';

abstract interface class DemandasApiClient {
  Future<List<DemandaSemLocalizacaoItem>> listMaisProcuradosSemLocalizacao({
    required String accessToken,
    required String lojaId,
  });
}

class HttpDemandasApiClient implements DemandasApiClient {
  HttpDemandasApiClient({
    required String baseUrl,
    http.Client? httpClient,
  }) : _http = ApiHttpClient(baseUrl: baseUrl, httpClient: httpClient);

  final ApiHttpClient _http;

  @override
  Future<List<DemandaSemLocalizacaoItem>> listMaisProcuradosSemLocalizacao({
    required String accessToken,
    required String lojaId,
  }) async {
    final body = await _http.sendJsonMap(
      'GET',
      '/lojas/$lojaId/demandas/sem-localizacao',
      accessToken: accessToken,
      fallbackErrorMessage: 'Falha ao carregar demandas sem localizacao.',
    );
    final list = body['demandas'] as List<dynamic>? ?? const [];
    return [
      for (final item in list)
        DemandaSemLocalizacaoItem.fromJson(item as Map<String, dynamic>),
    ];
  }
}

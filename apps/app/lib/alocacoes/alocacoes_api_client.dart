import 'package:http/http.dart' as http;

import '../shared/api_http_client.dart';
import 'alocacoes_models.dart';

abstract interface class AlocacoesApiClient {
  Future<LojaCatalogoWorkspace> getLojaCatalogo({
    required String accessToken,
    required String lojaId,
    String? query,
  });

  Future<EanLookupOutcome?> findProdutoByEan({
    required String accessToken,
    required String lojaId,
    required String ean,
  });

  Future<DisponibilidadeUpdateOutcome> setDisponibilidade({
    required String accessToken,
    required String lojaId,
    required String produtoId,
    required bool disponivel,
  });

  Future<UpsertAlocacaoOutcome> upsertAlocacao({
    required String accessToken,
    required String lojaId,
    required String produtoId,
    required String posicaoId,
    required AlocacaoTipo tipo,
    String? dica,
  });

  Future<DeleteAlocacaoOutcome> deleteAlocacao({
    required String accessToken,
    required String lojaId,
    required String alocacaoId,
  });

  Future<DownloadedFile> downloadCsvTemplate({
    required String accessToken,
    required String lojaId,
  });

  Future<AlocacaoCsvPreviewResult> previewCsv({
    required String accessToken,
    required String lojaId,
    required String csvContent,
  });

  Future<AlocacaoCsvConfirmResult> confirmCsv({
    required String accessToken,
    required String lojaId,
    required String csvContent,
  });

  Future<LojaCatalogoWorkspace> rollbackCatalogo({
    required String accessToken,
    required String lojaId,
    required int versao,
  });
}

class HttpAlocacoesApiClient implements AlocacoesApiClient {
  HttpAlocacoesApiClient({
    required String baseUrl,
    http.Client? httpClient,
  }) : _http = ApiHttpClient(baseUrl: baseUrl, httpClient: httpClient);

  final ApiHttpClient _http;

  @override
  Future<LojaCatalogoWorkspace> getLojaCatalogo({
    required String accessToken,
    required String lojaId,
    String? query,
  }) async {
    final trimmed = query?.trim() ?? '';
    final data = await _http.sendJsonMap(
      'GET',
      '/lojas/$lojaId/catalogo',
      accessToken: accessToken,
      query: trimmed.isEmpty ? null : {'q': trimmed},
    );
    return LojaCatalogoWorkspace.fromJson(data);
  }

  @override
  Future<EanLookupOutcome?> findProdutoByEan({
    required String accessToken,
    required String lojaId,
    required String ean,
  }) async {
    final response = await _http.sendRaw(
      'GET',
      '/lojas/$lojaId/catalogo/por-ean/${Uri.encodeComponent(ean.trim())}',
      accessToken: accessToken,
      allow404: true,
    );
    if (response.statusCode == 404) {
      return null;
    }
    final decoded = ApiHttpClient.decodeJsonBytes(response.bodyBytes);
    final map = decoded is Map<String, dynamic> ? decoded : <String, dynamic>{};
    return EanLookupOutcome.fromJson(map);
  }

  @override
  Future<DisponibilidadeUpdateOutcome> setDisponibilidade({
    required String accessToken,
    required String lojaId,
    required String produtoId,
    required bool disponivel,
  }) async {
    final data = await _http.sendJsonMap(
      'PUT',
      '/lojas/$lojaId/catalogo/produtos/$produtoId/disponibilidade',
      accessToken: accessToken,
      body: {'disponivel': disponivel},
    );
    return DisponibilidadeUpdateOutcome.fromJson(data);
  }

  @override
  Future<UpsertAlocacaoOutcome> upsertAlocacao({
    required String accessToken,
    required String lojaId,
    required String produtoId,
    required String posicaoId,
    required AlocacaoTipo tipo,
    String? dica,
  }) async {
    final data = await _http.sendJsonMap(
      'POST',
      '/lojas/$lojaId/alocacoes',
      accessToken: accessToken,
      body: {
        'produto_id': produtoId,
        'posicao_id': posicaoId,
        'tipo': tipo.wireName,
        'dica': dica,
      },
    );
    return UpsertAlocacaoOutcome.fromJson(data);
  }

  @override
  Future<DeleteAlocacaoOutcome> deleteAlocacao({
    required String accessToken,
    required String lojaId,
    required String alocacaoId,
  }) async {
    final data = await _http.sendJsonMap(
      'DELETE',
      '/lojas/$lojaId/alocacoes/$alocacaoId',
      accessToken: accessToken,
    );
    return DeleteAlocacaoOutcome.fromJson(data);
  }

  @override
  Future<DownloadedFile> downloadCsvTemplate({
    required String accessToken,
    required String lojaId,
  }) =>
      _http.downloadFile(
        '/lojas/$lojaId/alocacoes/csv/modelo',
        accessToken: accessToken,
        defaultContentType: 'text/csv; charset=utf-8',
      );

  @override
  Future<AlocacaoCsvPreviewResult> previewCsv({
    required String accessToken,
    required String lojaId,
    required String csvContent,
  }) async {
    final data = await _http.sendJsonMap(
      'POST',
      '/lojas/$lojaId/alocacoes/csv/preview',
      accessToken: accessToken,
      body: {'csv_content': csvContent},
    );
    return AlocacaoCsvPreviewResult.fromJson(data);
  }

  @override
  Future<AlocacaoCsvConfirmResult> confirmCsv({
    required String accessToken,
    required String lojaId,
    required String csvContent,
  }) async {
    final data = await _http.sendJsonMap(
      'POST',
      '/lojas/$lojaId/alocacoes/csv/confirmar',
      accessToken: accessToken,
      body: {'csv_content': csvContent},
    );
    return AlocacaoCsvConfirmResult.fromJson(data);
  }

  @override
  Future<LojaCatalogoWorkspace> rollbackCatalogo({
    required String accessToken,
    required String lojaId,
    required int versao,
  }) async {
    final data = await _http.sendJsonMap(
      'POST',
      '/lojas/$lojaId/catalogo/rollback/$versao',
      accessToken: accessToken,
    );
    return LojaCatalogoWorkspace.fromJson(data);
  }
}

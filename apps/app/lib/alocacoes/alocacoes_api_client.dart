import 'dart:convert';

import 'package:http/http.dart' as http;

import 'alocacoes_models.dart';

class AlocacoesApiException implements Exception {
  const AlocacoesApiException(
    this.statusCode,
    this.message, {
    this.code,
    this.errors = const [],
  });

  final int statusCode;
  final String message;
  final String? code;
  final List<AlocacaoCsvLineError> errors;

  @override
  String toString() => 'AlocacoesApiException($statusCode): $message';
}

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

  Future<UpsertAlocacaoOutcome> updateAlocacao({
    required String accessToken,
    required String lojaId,
    required String alocacaoId,
    required AlocacaoTipo tipo,
    String? dica,
  });

  Future<DeleteAlocacaoOutcome> deleteAlocacao({
    required String accessToken,
    required String lojaId,
    required String alocacaoId,
  });

  Future<AlocacaoDownloadedFile> downloadCsvTemplate({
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
  })  : _baseUrl = baseUrl.endsWith('/')
            ? baseUrl.substring(0, baseUrl.length - 1)
            : baseUrl,
        _client = httpClient ?? http.Client();

  final String _baseUrl;
  final http.Client _client;

  Future<Map<String, dynamic>> _sendJson(
    String method,
    String path, {
    required String accessToken,
    Map<String, dynamic>? body,
  }) async {
    final uri = Uri.parse('$_baseUrl$path');
    final headers = <String, String>{
      'Content-Type': 'application/json',
      'Authorization': 'Bearer $accessToken',
    };
    final encoded = body != null ? jsonEncode(body) : null;

    final http.Response response;
    switch (method) {
      case 'GET':
        response = await _client.get(uri, headers: headers);
      case 'POST':
        response = await _client.post(uri, headers: headers, body: encoded);
      case 'PUT':
        response = await _client.put(uri, headers: headers, body: encoded);
      case 'DELETE':
        response = await _client.delete(uri, headers: headers);
      default:
        throw UnsupportedError('Metodo HTTP nao suportado: $method');
    }

    final decoded =
        response.body.isEmpty ? <String, dynamic>{} : jsonDecode(response.body);
    final map = decoded is Map<String, dynamic> ? decoded : <String, dynamic>{};

    if (response.statusCode < 200 || response.statusCode >= 300) {
      final message = map['error'] is String
          ? map['error'] as String
          : 'Erro HTTP ${response.statusCode}';
      final rawErrors = map['errors'] as List<dynamic>? ?? const [];
      throw AlocacoesApiException(
        response.statusCode,
        message,
        code: map['code'] as String?,
        errors: rawErrors
            .map(
              (e) => AlocacaoCsvLineError.fromJson(e as Map<String, dynamic>),
            )
            .toList(),
      );
    }

    return map;
  }

  @override
  Future<LojaCatalogoWorkspace> getLojaCatalogo({
    required String accessToken,
    required String lojaId,
    String? query,
  }) async {
    final trimmed = query?.trim() ?? '';
    final path = trimmed.isEmpty
        ? '/lojas/$lojaId/catalogo'
        : '/lojas/$lojaId/catalogo?q=${Uri.encodeQueryComponent(trimmed)}';
    final data = await _sendJson('GET', path, accessToken: accessToken);
    return LojaCatalogoWorkspace.fromJson(data);
  }

  @override
  Future<EanLookupOutcome?> findProdutoByEan({
    required String accessToken,
    required String lojaId,
    required String ean,
  }) async {
    final uri = Uri.parse(
      '$_baseUrl/lojas/$lojaId/catalogo/por-ean/${Uri.encodeComponent(ean.trim())}',
    );
    final response = await _client.get(
      uri,
      headers: {'Authorization': 'Bearer $accessToken'},
    );
    if (response.statusCode == 404) {
      return null;
    }
    final decoded =
        response.body.isEmpty ? <String, dynamic>{} : jsonDecode(response.body);
    final map = decoded is Map<String, dynamic> ? decoded : <String, dynamic>{};
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final message = map['error'] is String
          ? map['error'] as String
          : 'Erro HTTP ${response.statusCode}';
      throw AlocacoesApiException(response.statusCode, message);
    }
    return EanLookupOutcome.fromJson(map);
  }

  @override
  Future<DisponibilidadeUpdateOutcome> setDisponibilidade({
    required String accessToken,
    required String lojaId,
    required String produtoId,
    required bool disponivel,
  }) async {
    final data = await _sendJson(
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
    final data = await _sendJson(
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
  Future<UpsertAlocacaoOutcome> updateAlocacao({
    required String accessToken,
    required String lojaId,
    required String alocacaoId,
    required AlocacaoTipo tipo,
    String? dica,
  }) async {
    final data = await _sendJson(
      'PUT',
      '/lojas/$lojaId/alocacoes/$alocacaoId',
      accessToken: accessToken,
      body: {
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
    final data = await _sendJson(
      'DELETE',
      '/lojas/$lojaId/alocacoes/$alocacaoId',
      accessToken: accessToken,
    );
    return DeleteAlocacaoOutcome.fromJson(data);
  }

  @override
  Future<AlocacaoDownloadedFile> downloadCsvTemplate({
    required String accessToken,
    required String lojaId,
  }) async {
    final uri = Uri.parse('$_baseUrl/lojas/$lojaId/alocacoes/csv/modelo');
    final response = await _client.get(
      uri,
      headers: {'Authorization': 'Bearer $accessToken'},
    );
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw AlocacoesApiException(
        response.statusCode,
        'Erro ao baixar planilha CSV modelo (${response.statusCode}).',
      );
    }
    return AlocacaoDownloadedFile(
      bytes: response.bodyBytes,
      contentType: response.headers['content-type'] ?? 'text/csv; charset=utf-8',
    );
  }

  @override
  Future<AlocacaoCsvPreviewResult> previewCsv({
    required String accessToken,
    required String lojaId,
    required String csvContent,
  }) async {
    final data = await _sendJson(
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
    final data = await _sendJson(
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
    final data = await _sendJson(
      'POST',
      '/lojas/$lojaId/catalogo/rollback/$versao',
      accessToken: accessToken,
    );
    return LojaCatalogoWorkspace.fromJson(data);
  }
}

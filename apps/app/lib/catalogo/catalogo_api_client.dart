import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'catalogo_models.dart';

class CatalogoApiException implements Exception {
  const CatalogoApiException(
    this.statusCode,
    this.message, {
    this.code,
    this.errors = const [],
  });

  final int statusCode;
  final String message;
  final String? code;
  final List<CsvLineError> errors;

  @override
  String toString() => 'CatalogoApiException($statusCode): $message';
}

abstract interface class CatalogoApiClient {
  Future<List<ProdutoCatalogo>> listProdutos({
    required String accessToken,
    String? query,
  });

  Future<ProdutoCatalogo> createProduto({
    required String accessToken,
    required ProdutoDraftInput draft,
  });

  Future<ProdutoCatalogo> updateProduto({
    required String accessToken,
    required String produtoId,
    required ProdutoDraftInput draft,
  });

  Future<ProdutoCatalogo> uploadFoto({
    required String accessToken,
    required String produtoId,
    required String fileName,
    required String contentType,
    required Uint8List bytes,
  });

  Future<CatalogoDownloadedFile> downloadCsvTemplate({
    required String accessToken,
  });

  Future<CsvPreviewResult> previewCsv({
    required String accessToken,
    required String csvContent,
  });

  Future<CsvConfirmResult> confirmCsv({
    required String accessToken,
    required String csvContent,
  });
}

class HttpCatalogoApiClient implements CatalogoApiClient {
  HttpCatalogoApiClient({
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
      throw CatalogoApiException(
        response.statusCode,
        message,
        code: map['code'] as String?,
        errors: rawErrors
            .map((e) => CsvLineError.fromJson(e as Map<String, dynamic>))
            .toList(),
      );
    }

    return map;
  }

  @override
  Future<List<ProdutoCatalogo>> listProdutos({
    required String accessToken,
    String? query,
  }) async {
    final trimmed = query?.trim() ?? '';
    final path = trimmed.isEmpty
        ? '/catalogo/produtos'
        : '/catalogo/produtos?q=${Uri.encodeQueryComponent(trimmed)}';
    final data = await _sendJson('GET', path, accessToken: accessToken);
    final raw = data['produtos'] as List<dynamic>? ?? const [];
    return raw
        .map((e) => ProdutoCatalogo.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  @override
  Future<ProdutoCatalogo> createProduto({
    required String accessToken,
    required ProdutoDraftInput draft,
  }) async {
    final data = await _sendJson(
      'POST',
      '/catalogo/produtos',
      accessToken: accessToken,
      body: draft.toJson(),
    );
    return ProdutoCatalogo.fromJson(data);
  }

  @override
  Future<ProdutoCatalogo> updateProduto({
    required String accessToken,
    required String produtoId,
    required ProdutoDraftInput draft,
  }) async {
    final data = await _sendJson(
      'PUT',
      '/catalogo/produtos/$produtoId',
      accessToken: accessToken,
      body: draft.toJson(),
    );
    return ProdutoCatalogo.fromJson(data);
  }

  @override
  Future<ProdutoCatalogo> uploadFoto({
    required String accessToken,
    required String produtoId,
    required String fileName,
    required String contentType,
    required Uint8List bytes,
  }) async {
    final data = await _sendJson(
      'POST',
      '/catalogo/produtos/$produtoId/foto',
      accessToken: accessToken,
      body: {
        'file_name': fileName,
        'content_type': contentType,
        'content_base64': base64Encode(bytes),
      },
    );
    return ProdutoCatalogo.fromJson(data);
  }

  @override
  Future<CatalogoDownloadedFile> downloadCsvTemplate({
    required String accessToken,
  }) async {
    final uri = Uri.parse('$_baseUrl/catalogo/produtos/csv/modelo');
    final response = await _client.get(
      uri,
      headers: {'Authorization': 'Bearer $accessToken'},
    );
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw CatalogoApiException(
        response.statusCode,
        'Erro ao baixar planilha CSV modelo (${response.statusCode}).',
      );
    }
    return CatalogoDownloadedFile(
      bytes: response.bodyBytes,
      contentType: response.headers['content-type'] ?? 'text/csv; charset=utf-8',
    );
  }

  @override
  Future<CsvPreviewResult> previewCsv({
    required String accessToken,
    required String csvContent,
  }) async {
    final data = await _sendJson(
      'POST',
      '/catalogo/produtos/csv/preview',
      accessToken: accessToken,
      body: {'csv_content': csvContent},
    );
    return CsvPreviewResult.fromJson(data);
  }

  @override
  Future<CsvConfirmResult> confirmCsv({
    required String accessToken,
    required String csvContent,
  }) async {
    final data = await _sendJson(
      'POST',
      '/catalogo/produtos/csv/confirmar',
      accessToken: accessToken,
      body: {'csv_content': csvContent},
    );
    return CsvConfirmResult.fromJson(data);
  }
}

import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../shared/api_http_client.dart';
import 'catalogo_models.dart';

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

  Future<DownloadedFile> downloadCsvTemplate({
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
  }) : _http = ApiHttpClient(baseUrl: baseUrl, httpClient: httpClient);

  final ApiHttpClient _http;

  @override
  Future<List<ProdutoCatalogo>> listProdutos({
    required String accessToken,
    String? query,
  }) async {
    final trimmed = query?.trim() ?? '';
    final data = await _http.sendJsonMap(
      'GET',
      '/catalogo/produtos',
      accessToken: accessToken,
      query: trimmed.isEmpty ? null : {'q': trimmed},
    );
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
    final data = await _http.sendJsonMap(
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
    final data = await _http.sendJsonMap(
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
    final data = await _http.sendJsonMap(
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
  Future<DownloadedFile> downloadCsvTemplate({
    required String accessToken,
  }) =>
      _http.downloadFile(
        '/catalogo/produtos/csv/modelo',
        accessToken: accessToken,
        defaultContentType: 'text/csv; charset=utf-8',
      );

  @override
  Future<CsvPreviewResult> previewCsv({
    required String accessToken,
    required String csvContent,
  }) async {
    final data = await _http.sendJsonMap(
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
    final data = await _http.sendJsonMap(
      'POST',
      '/catalogo/produtos/csv/confirmar',
      accessToken: accessToken,
      body: {'csv_content': csvContent},
    );
    return CsvConfirmResult.fromJson(data);
  }
}

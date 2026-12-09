import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

const String appApiBaseUrl = String.fromEnvironment(
  'API_BASE_URL',
  defaultValue: 'http://127.0.0.1:3333',
);

http.Client? _defaultHttpClient;
http.Client get _sharedHttpClient => _defaultHttpClient ??= http.Client();

class CsvLineError {
  const CsvLineError({
    required this.line,
    required this.reason,
  });

  factory CsvLineError.fromJson(Map<String, dynamic> json) {
    return CsvLineError(
      line: (json['line'] as num).toInt(),
      reason: json['reason'] as String,
    );
  }

  final int line;
  final String reason;
}

class DownloadedFile {
  const DownloadedFile({
    required this.bytes,
    required this.contentType,
  });

  final Uint8List bytes;
  final String contentType;
}

class ApiException implements Exception {
  const ApiException(
    this.statusCode,
    this.message, {
    this.code,
    this.impactedProdutosCount,
    this.errors = const [],
  });

  final int statusCode;
  final String message;
  final String? code;
  final int? impactedProdutosCount;
  final List<CsvLineError> errors;

  bool get isUnauthorized => statusCode == 401;

  @override
  String toString() => 'ApiException($statusCode): $message';
}

class ApiHttpClient {
  ApiHttpClient({
    required String baseUrl,
    http.Client? httpClient,
  })  : _baseUrl = baseUrl.endsWith('/')
            ? baseUrl.substring(0, baseUrl.length - 1)
            : baseUrl,
        _client = httpClient ?? _sharedHttpClient;

  final String _baseUrl;
  final http.Client _client;

  Uri buildUri(String pathOrUrl, [Map<String, String>? query]) {
    if (pathOrUrl.startsWith('http://') || pathOrUrl.startsWith('https://')) {
      return Uri.parse(pathOrUrl);
    }
    final normalizedPath = pathOrUrl.startsWith('/') ? pathOrUrl : '/$pathOrUrl';
    final uri = Uri.parse('$_baseUrl$normalizedPath');
    if (query == null || query.isEmpty) return uri;
    return uri.replace(queryParameters: query);
  }

  static dynamic decodeJsonBytes(Uint8List bytes) {
    if (bytes.isEmpty) return null;
    return jsonDecode(utf8.decode(bytes));
  }

  static Never _throwApiError(http.Response response, String? fallbackMessage) {
    String message = fallbackMessage ?? 'Erro HTTP ${response.statusCode}';
    String? code;
    int? impactedCount;
    List<CsvLineError> errors = const [];

    if (response.bodyBytes.isNotEmpty) {
      try {
        final decoded = decodeJsonBytes(response.bodyBytes);
        if (decoded is Map<String, dynamic>) {
          if (decoded['error'] is String) {
            message = decoded['error'] as String;
          }
          code = decoded['code'] as String?;
          impactedCount = (decoded['impacted_produtos_count'] as num?)?.toInt();
          final rawErrors = decoded['errors'];
          if (rawErrors is List<dynamic>) {
            errors = [
              for (final e in rawErrors)
                CsvLineError.fromJson(e as Map<String, dynamic>),
            ];
          }
        }
      } on Object catch (_) {}
    }

    throw ApiException(
      response.statusCode,
      message,
      code: code,
      impactedProdutosCount: impactedCount,
      errors: errors,
    );
  }

  Future<http.Response> sendRaw(
    String method,
    String pathOrUrl, {
    String? accessToken,
    Map<String, String>? headers,
    Object? body,
    Map<String, String>? query,
    String? fallbackErrorMessage,
    bool allow404 = false,
  }) async {
    final uri = buildUri(pathOrUrl, query);
    final mergedHeaders = <String, String>{
      ...?headers,
      if (accessToken != null) 'Authorization': 'Bearer $accessToken',
    };

    final http.Response response;
    switch (method) {
      case 'GET':
        response = await _client.get(uri, headers: mergedHeaders);
      case 'POST':
        response = await _client.post(uri, headers: mergedHeaders, body: body);
      case 'PUT':
        response = await _client.put(uri, headers: mergedHeaders, body: body);
      case 'DELETE':
        response = await _client.delete(uri, headers: mergedHeaders);
      default:
        throw UnsupportedError('Metodo HTTP nao suportado: $method');
    }

    if (allow404 && response.statusCode == 404) {
      return response;
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      _throwApiError(response, fallbackErrorMessage);
    }
    return response;
  }

  Future<dynamic> sendJson(
    String method,
    String path, {
    String? accessToken,
    Map<String, dynamic>? body,
    Map<String, String>? query,
    String? fallbackErrorMessage,
  }) async {
    final response = await sendRaw(
      method,
      path,
      accessToken: accessToken,
      headers: body != null || method == 'POST' || method == 'PUT'
          ? const {'Content-Type': 'application/json'}
          : null,
      body: body != null ? jsonEncode(body) : null,
      query: query,
      fallbackErrorMessage: fallbackErrorMessage,
    );
    if (response.statusCode == 204 || response.bodyBytes.isEmpty) {
      return null;
    }
    return decodeJsonBytes(response.bodyBytes);
  }

  Future<Map<String, dynamic>> sendJsonMap(
    String method,
    String path, {
    String? accessToken,
    Map<String, dynamic>? body,
    Map<String, String>? query,
    String? fallbackErrorMessage,
  }) async {
    final decoded = await sendJson(
      method,
      path,
      accessToken: accessToken,
      body: body,
      query: query,
      fallbackErrorMessage: fallbackErrorMessage,
    );
    return decoded is Map<String, dynamic> ? decoded : <String, dynamic>{};
  }

  Future<DownloadedFile> downloadFile(
    String path, {
    required String accessToken,
    String defaultContentType = 'application/octet-stream',
    Map<String, String>? query,
    String? fallbackErrorMessage,
  }) async {
    final response = await sendRaw(
      'GET',
      path,
      accessToken: accessToken,
      query: query,
      fallbackErrorMessage: fallbackErrorMessage,
    );
    return DownloadedFile(
      bytes: response.bodyBytes,
      contentType: response.headers['content-type'] ?? defaultContentType,
    );
  }

  Future<DownloadedFile?> downloadOptionalFile(
    String path, {
    required String accessToken,
    String defaultContentType = 'application/octet-stream',
  }) async {
    final response = await sendRaw(
      'GET',
      path,
      accessToken: accessToken,
      allow404: true,
    );
    if (response.statusCode == 404) return null;
    return DownloadedFile(
      bytes: response.bodyBytes,
      contentType: response.headers['content-type'] ?? defaultContentType,
    );
  }
}

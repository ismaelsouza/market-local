import 'dart:convert';

import 'package:http/http.dart' as http;
import 'admin_models.dart';

abstract interface class AdminApiClient {
  Future<AuthSession> login({
    required String email,
    required String password,
  });

  Future<AuthSession> refresh({required String refreshToken});

  Future<void> logout({required String refreshToken});

  Future<List<RedeSummary>> listRedes({required String accessToken});

  Future<RedeSummary> createRede({
    required String accessToken,
    required String nome,
    required String slug,
  });

  Future<AdminAccount> createRedeAdmin({
    required String accessToken,
    required String redeId,
    required String email,
    required String password,
  });

  Future<List<LojaSummary>> listLojas({required String accessToken});

  Future<LojaSummary> createLoja({
    required String accessToken,
    required String codigo,
    required String nome,
    double? latitude,
    double? longitude,
  });

  Future<List<AdminAccount>> listOperadores({required String accessToken});

  Future<AdminAccount> createOperador({
    required String accessToken,
    required String email,
    required String password,
    required List<String> lojaIds,
  });

  Future<AdminAccount> reassignOperadorLojas({
    required String accessToken,
    required String accountId,
    required List<String> lojaIds,
  });
}

class HttpAdminApiClient implements AdminApiClient {
  HttpAdminApiClient({
    required String baseUrl,
    http.Client? httpClient,
  })  : _baseUrl = baseUrl.endsWith('/')
            ? baseUrl.substring(0, baseUrl.length - 1)
            : baseUrl,
        _client = httpClient ?? http.Client();

  final String _baseUrl;
  final http.Client _client;

  Future<dynamic> _sendJson(
    String method,
    String path, {
    String? accessToken,
    Map<String, dynamic>? body,
  }) async {
    final uri = Uri.parse('$_baseUrl$path');
    final headers = <String, String>{
      'Content-Type': 'application/json',
      if (accessToken != null) 'Authorization': 'Bearer $accessToken',
    };
    final encodedBody = body != null ? jsonEncode(body) : null;

    final http.Response response;
    switch (method) {
      case 'GET':
        response = await _client.get(uri, headers: headers);
      case 'POST':
        response = await _client.post(uri, headers: headers, body: encodedBody);
      case 'PUT':
        response = await _client.put(uri, headers: headers, body: encodedBody);
      default:
        throw UnsupportedError('Metodo HTTP nao suportado: $method');
    }

    if (response.statusCode == 204 || response.body.isEmpty) {
      if (response.statusCode >= 200 && response.statusCode < 300) {
        return null;
      }
      throw AdminApiException(
        response.statusCode,
        'Erro HTTP ${response.statusCode}',
      );
    }

    final decoded = jsonDecode(response.body);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final message = decoded is Map<String, dynamic> && decoded['error'] is String
          ? decoded['error'] as String
          : 'Erro HTTP ${response.statusCode}';
      throw AdminApiException(response.statusCode, message);
    }
    return decoded;
  }

  @override
  Future<AuthSession> login({
    required String email,
    required String password,
  }) async {
    final data = await _sendJson('POST', '/auth/login', body: {
      'email': email,
      'password': password,
    });
    return AuthSession.fromJson(data as Map<String, dynamic>);
  }

  @override
  Future<AuthSession> refresh({required String refreshToken}) async {
    final data = await _sendJson('POST', '/auth/refresh', body: {
      'refresh_token': refreshToken,
    });
    return AuthSession.fromJson(data as Map<String, dynamic>);
  }

  @override
  Future<void> logout({required String refreshToken}) async {
    await _sendJson('POST', '/auth/logout', body: {
      'refresh_token': refreshToken,
    });
  }

  @override
  Future<List<RedeSummary>> listRedes({required String accessToken}) async {
    final data = await _sendJson('GET', '/redes', accessToken: accessToken);
    return (data as List<dynamic>)
        .map((e) => RedeSummary.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  @override
  Future<RedeSummary> createRede({
    required String accessToken,
    required String nome,
    required String slug,
  }) async {
    final data = await _sendJson(
      'POST',
      '/redes',
      accessToken: accessToken,
      body: {'nome': nome, 'slug': slug},
    );
    return RedeSummary.fromJson(data as Map<String, dynamic>);
  }

  @override
  Future<AdminAccount> createRedeAdmin({
    required String accessToken,
    required String redeId,
    required String email,
    required String password,
  }) async {
    final data = await _sendJson(
      'POST',
      '/redes/$redeId/admins',
      accessToken: accessToken,
      body: {'email': email, 'password': password},
    );
    return AdminAccount.fromJson(data as Map<String, dynamic>);
  }

  @override
  Future<List<LojaSummary>> listLojas({required String accessToken}) async {
    final data = await _sendJson('GET', '/lojas', accessToken: accessToken);
    return (data as List<dynamic>)
        .map((e) => LojaSummary.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  @override
  Future<LojaSummary> createLoja({
    required String accessToken,
    required String codigo,
    required String nome,
    double? latitude,
    double? longitude,
  }) async {
    final data = await _sendJson(
      'POST',
      '/lojas',
      accessToken: accessToken,
      body: {
        'codigo': codigo,
        'nome': nome,
        'latitude': ?latitude,
        'longitude': ?longitude,
      },
    );
    return LojaSummary.fromJson(data as Map<String, dynamic>);
  }

  @override
  Future<List<AdminAccount>> listOperadores({
    required String accessToken,
  }) async {
    final data = await _sendJson('GET', '/operadores', accessToken: accessToken);
    return (data as List<dynamic>)
        .map((e) => AdminAccount.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  @override
  Future<AdminAccount> createOperador({
    required String accessToken,
    required String email,
    required String password,
    required List<String> lojaIds,
  }) async {
    final data = await _sendJson(
      'POST',
      '/operadores',
      accessToken: accessToken,
      body: {
        'email': email,
        'password': password,
        'loja_ids': lojaIds,
      },
    );
    return AdminAccount.fromJson(data as Map<String, dynamic>);
  }

  @override
  Future<AdminAccount> reassignOperadorLojas({
    required String accessToken,
    required String accountId,
    required List<String> lojaIds,
  }) async {
    final data = await _sendJson(
      'PUT',
      '/operadores/$accountId/lojas',
      accessToken: accessToken,
      body: {'loja_ids': lojaIds},
    );
    return AdminAccount.fromJson(data as Map<String, dynamic>);
  }
}

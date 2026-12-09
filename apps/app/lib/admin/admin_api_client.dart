import 'package:http/http.dart' as http;

import '../shared/api_http_client.dart';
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
  }) : _http = ApiHttpClient(baseUrl: baseUrl, httpClient: httpClient);

  final ApiHttpClient _http;

  Future<dynamic> _sendJson(
    String method,
    String path, {
    String? accessToken,
    Map<String, dynamic>? body,
  }) =>
      _http.sendJson(method, path, accessToken: accessToken, body: body);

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
